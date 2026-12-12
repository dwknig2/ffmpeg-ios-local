import AVFoundation
import Foundation
import Observation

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
    private(set) var isExternalPlayback = false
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
    @ObservationIgnored private var canvasConnected = false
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
        observePlayerState()
        installTimeObserver()
    }

    deinit {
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
        canvasConnected = connected
        player.allowsExternalPlayback = !connected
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
        if isPlaying || isWaiting { pause() } else { play() }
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
        isExternalPlayback = player.isExternalPlaybackActive
    }

    private func saveCurrentPosition() {
        if time.isFinite { savedPositions[selection] = max(0, time) }
    }

    private func fail(_ message: String) {
        error = message
        phase = .failed(message)
    }
}
