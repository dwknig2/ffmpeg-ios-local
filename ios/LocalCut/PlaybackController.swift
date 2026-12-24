import AVFoundation
import Foundation
import Observation
import UIKit
import OSLog

struct PlaybackRoute: Equatable {
    var externalVideo = false
    var airPlayAudio = false
    var mirrored = false
    var canvasID: String?

    var label: String {
        var labels: [String] = []
        if externalVideo { labels.append("External video") }
        if airPlayAudio { labels.append("AirPlay audio") }
        if mirrored { labels.append("Screen mirroring") }
        if canvasID != nil { labels.append("Independent display") }
        return labels.isEmpty ? "Local playback" : labels.joined(separator: " · ")
    }
}


/// Owns one transport and swaps its item when the user chooses Source or Output.
/// Player state is derived from AVPlayer's state machine, not inferred from `rate`.
@MainActor
@Observable
final class PlaybackController {
    enum Selection: String, CaseIterable, Identifiable {
        case source = "Source"
        case output = "Output"
        var id: String { rawValue }
    }

    enum Phase: Equatable {
        case empty
        case loading
        case ready
        case playing
        case waiting
        case paused
        case ended
        case failed(String)
    }

    let player = AVPlayer()
    private(set) var selection: Selection = .source
    private(set) var phase: Phase = .empty
    private(set) var time: Double = 0
    private(set) var duration: Double = 0
    private(set) var isScrubbing = false
    @ObservationIgnored private let routeLog = Logger(subsystem: "com.dwknig2.LocalCut", category: "Routing")
    // A picker request may precede the audio and external-video notifications.
    private(set) var prefersNativeRoute = false
    private var automaticCanvas = false
    private(set) var route = PlaybackRoute() {
        didSet {
            if route != oldValue { routeLog.info("Route changed to \(self.route.label, privacy: .public)") }
        }
    }
    var isExternalPlayback: Bool { route.externalVideo }
    @ObservationIgnored private var videoRouteObserver: NSKeyValueObservation?
    @ObservationIgnored private var routeObservers: [NSObjectProtocol] = []
    private(set) var error: String?
    var rate: Float = 1 {
        didSet {
            guard rate.isFinite, rate > 0 else { rate = oldValue; return }
            if phase == .playing { player.rate = rate }
        }
    }
    var volume: Float = 1 {
        didSet { player.volume = min(1, max(0, volume.isFinite ? volume : 1)) }
    }
    var muted = false {
        didSet { player.isMuted = muted }
    }

    private var sourceItem: AVPlayerItem?
    private var outputItem: AVPlayerItem?
    @ObservationIgnored private var savedPositions: [Selection: Double] = [:]
    @ObservationIgnored private var resumeAfterScrub = false
    @ObservationIgnored private var periodicObserver: Any?
    @ObservationIgnored private var itemStatusObservation: NSKeyValueObservation?
    @ObservationIgnored private var timeControlObservation: NSKeyValueObservation?
    @ObservationIgnored private var endObserver: NSObjectProtocol?

    var hasSource: Bool { sourceItem != nil }
    var hasOutput: Bool { outputItem != nil }
    var hasSelection: Bool { activeItem != nil }
    var isPlaying: Bool { phase == .playing }
    var isWaiting: Bool { phase == .waiting || phase == .loading }

    private var activeItem: AVPlayerItem? {
        selection == .source ? sourceItem : outputItem
    }

    init() {
        player.automaticallyWaitsToMinimizeStalling = true
        player.actionAtItemEnd = .pause
        player.volume = volume
        player.isMuted = muted
        player.allowsExternalPlayback = true
        player.usesExternalPlaybackWhileExternalScreenIsActive = false
        videoRouteObserver = player.observe(\.isExternalPlaybackActive, options: [.initial, .new]) { [weak self] _, _ in
            Task { @MainActor in self?.refreshExternalPlaybackState(); self?.routeNotification?() }
        }
        for event in [AVAudioSession.routeChangeNotification, UIScreen.didConnectNotification,
                      UIScreen.didDisconnectNotification, UIScreen.modeDidChangeNotification, UIApplication.didBecomeActiveNotification] {
            routeObservers.append(NotificationCenter.default.addObserver(forName: event, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refreshExternalPlaybackState(); self?.routeNotification?() }
            })
        }
        observePlayerState()
        installTimeObserver()
    }

    deinit {
        for observer in routeObservers { NotificationCenter.default.removeObserver(observer) }
        if let periodicObserver { player.removeTimeObserver(periodicObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
    }

    func setSource(_ item: AVPlayerItem?) {
        sourceItem = item
        savedPositions[.source] = 0
        if selection == .source {
            installSelectedItem(at: 0)
        }
    }

    func setSourceVideoComposition(_ composition: AVVideoComposition?) {
        sourceItem?.videoComposition = composition
    }

    func setOutput(_ url: URL?) {
        outputItem = url.map { AVPlayerItem(url: $0) }
        savedPositions[.output] = 0
        if outputItem == nil, selection == .output {
            select(.source)
        } else if selection == .output {
            installSelectedItem(at: 0)
        }
    }

    func select(_ next: Selection) {
        guard next != .output || outputItem != nil else { return }
        guard selection != next || player.currentItem !== activeItem else { return }
        saveCurrentPosition()
        selection = next
        installSelectedItem(at: savedPositions[next] ?? 0)
    }

    func setCanvasConnected(_ connected: Bool) {
        selectCanvas(connected ? "independent" : nil)
    }

    @ObservationIgnored var routeNotification:(() -> Void)?
    @ObservationIgnored var pickerPresented:(() -> Void)?
    func clearNativePreference() { prefersNativeRoute = false }

    func prepareNativeRoute() {
        prefersNativeRoute = true
        selectCanvas(nil)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    func selectCanvas(_ id: String?, automatic: Bool = false) {
        if id != nil { prefersNativeRoute = false }
        automaticCanvas = automatic && id != nil
        route.canvasID = id
        player.allowsExternalPlayback = id == nil
        refreshExternalPlaybackState()
    }

    func play() {
        guard let item = player.currentItem else { return }
        if case .failed = phase { return }
        if phase == .ended || (duration > 0 && time >= duration - 0.12) {
            seek(to: 0, resume: true, exact: false)
            return
        }
        guard item.status != .failed else {
            fail(item.error?.localizedDescription ?? "The video could not be played.")
            return
        }
        try? AVAudioSession.sharedInstance().setActive(true)
        player.playImmediately(atRate: rate)
        updatePhaseFromPlayer()
    }

    func pause() {
        player.pause()
        updatePhaseFromPlayer()
    }

    func toggle() {
        if isPlaying || phase == .waiting { pause() } else { play() }
    }

    func pauseAll() { pause() }

    func beginScrub() {
        resumeAfterScrub = isPlaying
        isScrubbing = true
        pause()
    }

    func endScrub(at seconds: Double) {
        let shouldResume = resumeAfterScrub
        resumeAfterScrub = false
        isScrubbing = false
        seek(to: seconds, resume: shouldResume, exact: true)
    }

    func skip(_ seconds: Double) {
        guard seconds.isFinite else { return }
        seek(to: time + seconds, resume: isPlaying, exact: false)
    }

    func seek(to seconds: Double, resume: Bool = false, exact: Bool = false) {
        guard player.currentItem != nil, seconds.isFinite else { return }
        let target = max(0, min(duration > 0 ? duration : seconds, seconds))
        let position = CMTime(seconds: target, preferredTimescale: 600)
        let tolerance = exact ? CMTime.zero : .positiveInfinity
        let selected = selection
        let item = player.currentItem
        time = target
        player.seek(to: position, toleranceBefore: tolerance, toleranceAfter: tolerance) { [weak self] finished in
            Task { @MainActor in
                guard let self, finished, self.selection == selected, self.player.currentItem === item else { return }
                self.refreshTime()
                if resume { self.play() }
            }
        }
    }

    func refresh() {
        refreshTime()
        refreshExternalPlaybackState()
        if let item = player.currentItem, item.status == .failed {
            fail(item.error?.localizedDescription ?? "The video could not be played.")
        } else {
            updatePhaseFromPlayer()
        }
    }

    static func timestamp(_ seconds: Double) -> String {
        let value = seconds.isFinite ? max(0, Int(seconds)) : 0
        return value >= 3600
            ? String(format: "%d:%02d:%02d", value / 3600, (value / 60) % 60, value % 60)
            : String(format: "%d:%02d", value / 60, value % 60)
    }

    private func installSelectedItem(at seconds: Double) {
        let item = activeItem
        player.pause()
        itemStatusObservation?.invalidate()
        itemStatusObservation = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        player.replaceCurrentItem(with: item)
        time = max(0, seconds)
        if let seconds = item?.duration.seconds, seconds.isFinite {
            duration = max(0, seconds)
        } else {
            duration = 0
        }
        error = nil
        guard let item else {
            phase = .empty
            duration = 0
            time = 0
            return
        }
        phase = .loading
        itemStatusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] observed, _ in
            Task { @MainActor in self?.handleItemStatus(observed) }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.player.currentItem === item else { return }
                self.saveCurrentPosition()
                self.phase = .ended
                self.refreshTime()
            }
        }
        if seconds > 0 {
            player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600), toleranceBefore: .positiveInfinity, toleranceAfter: .positiveInfinity)
        }
    }

    private func observePlayerState() {
        timeControlObservation = player.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] player, _ in
            Task { @MainActor in
                guard let self else { return }
                self.updatePhaseFromPlayer()
                self.refreshExternalPlaybackState()
                if player.timeControlStatus == .playing { self.error = nil }
            }
        }
    }

    private func installTimeObserver() {
        periodicObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refreshTime() }
        }
    }

    private func handleItemStatus(_ item: AVPlayerItem) {
        guard player.currentItem === item else { return }
        switch item.status {
        case .readyToPlay:
            duration = item.duration.seconds.isFinite ? max(0, item.duration.seconds) : 0
            if phase == .loading { phase = .ready }
        case .failed:
            fail(item.error?.localizedDescription ?? "The video could not be played.")
        case .unknown:
            phase = .loading
        @unknown default:
            phase = .loading
        }
    }

    private func updatePhaseFromPlayer() {
        guard player.currentItem != nil else { phase = .empty; return }
        if case .failed = phase { return }
        switch player.timeControlStatus {
        case .playing: phase = .playing
        case .waitingToPlayAtSpecifiedRate: phase = .waiting
        case .paused: if phase != .ended { phase = player.currentItem?.status == .readyToPlay ? .paused : .loading }
        @unknown default: phase = .loading
        }
    }

    private func refreshTime() {
        guard let item = player.currentItem else { time = 0; duration = 0; return }
        let current = player.currentTime().seconds
        let length = item.duration.seconds
        if !isScrubbing { time = current.isFinite ? max(0, current) : 0 }
        duration = length.isFinite ? max(0, length) : 0
        if !isScrubbing { savedPositions[selection] = time }
    }

    private func refreshExternalPlaybackState() {
        let audio = AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .airPlay }
        let mirrored = UIScreen.screens.contains { $0.mirrored != nil }
        updateRoute(video: player.isExternalPlaybackActive, audio: audio, mirrored: mirrored)
    }

    func updateRoute(video: Bool, audio: Bool, mirrored: Bool) {
        if mirrored || (automaticCanvas && (audio || video)) {
            automaticCanvas = false
            route.canvasID = nil
            if !player.allowsExternalPlayback { player.allowsExternalPlayback = true }
        }
        let next = PlaybackRoute(externalVideo: video, airPlayAudio: audio, mirrored: mirrored, canvasID: route.canvasID)
        if route != next { route = next }
    }

    private func saveCurrentPosition() {
        if time.isFinite { savedPositions[selection] = max(0, time) }
    }

    private func fail(_ message: String) {
        error = message
        phase = .failed(message)
    }
}
