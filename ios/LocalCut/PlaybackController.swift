import AVFoundation
import Combine
import Foundation

/// Owns source/output playback and routing. Views display a player but never create one.
@MainActor
final class PlaybackController: ObservableObject {
    enum Selection: String, CaseIterable, Identifiable {
        case source = "Source", output = "Output"
        var id: String { rawValue }
    }
    let sourcePlayer = AVPlayer()
    let outputPlayer = AVPlayer()
    @Published private(set) var selection: Selection = .source
    @Published private(set) var hasSource = false
    @Published private(set) var hasOutput = false
    @Published private(set) var time: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var isPlaying = false
    @Published private(set) var isScrubbing = false
    @Published private(set) var isExternalPlayback = false
    @Published private(set) var error: String?
    @Published var rate: Float = 1 { didSet { if activePlayer.timeControlStatus == .playing { activePlayer.rate = rate } } }
    @Published var volume: Float = 1 { didSet { sourcePlayer.volume = volume; outputPlayer.volume = volume } }
    @Published var muted = false { didSet { sourcePlayer.isMuted = muted; outputPlayer.isMuted = muted } }
    private var canvasConnected = false
    private var resumeAfterScrub = false
    private var readinessObservation: NSKeyValueObservation?
    private var observers: [(AVPlayer, Any)] = []
    var activePlayer: AVPlayer { selection == .source ? sourcePlayer : outputPlayer }
    var hasSelection: Bool { selection == .source ? hasSource : hasOutput }

    init() {
        for player in [sourcePlayer, outputPlayer] {
            let observer = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.2, preferredTimescale: 600), queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            }
            observers.append((player, observer))
        }
        updateRouting()
    }
    deinit { for (player, observer) in observers { player.removeTimeObserver(observer) } }

    func setSource(_ item: AVPlayerItem?) {
        pauseAll()
        sourcePlayer.replaceCurrentItem(with: item)
        hasSource = item != nil
        select(.source)
        refresh()
    }
    func setOutput(_ url: URL?) {
        readinessObservation?.invalidate(); readinessObservation = nil
        outputPlayer.pause()
        outputPlayer.replaceCurrentItem(with: url.map { AVPlayerItem(url: $0) })
        hasOutput = url != nil
        // A new export does not hijack an existing source/canvas session.
        if url == nil && selection == .output { select(.source) }
        refresh()
    }
    func select(_ next: Selection) {
        guard next != .output || hasOutput else { return }
        readinessObservation?.invalidate(); readinessObservation = nil
        pauseAll()
        selection = next
        isScrubbing = false; resumeAfterScrub = false
        updateRouting()
        refresh()
    }
    func setCanvasConnected(_ connected: Bool) {
        canvasConnected = connected
        updateRouting()
        refresh()
    }
    private func updateRouting() {
        // Only the selected player may stream. A dedicated canvas scene renders locally instead.
        sourcePlayer.allowsExternalPlayback = !canvasConnected && selection == .source
        outputPlayer.allowsExternalPlayback = !canvasConnected && selection == .output && hasOutput
    }
    func pauseAll() {
        sourcePlayer.pause(); outputPlayer.pause(); isPlaying = false
    }
    func play() {
        guard hasSelection else { return }
        guard let item = activePlayer.currentItem else { return }
        guard item.status == .readyToPlay else {
            guard item.status != .failed else { error = item.error?.localizedDescription; return }
            let requestedSelection = selection
            readinessObservation?.invalidate()
            readinessObservation = item.observe(\.status, options: [.new, .initial]) { [weak self] observed, _ in
                guard observed.status != .unknown else { return }
                Task { @MainActor [weak self] in
                    guard let self, self.selection == requestedSelection, self.activePlayer.currentItem === observed else { return }
                    self.readinessObservation?.invalidate(); self.readinessObservation = nil
                    if observed.status == .readyToPlay { self.play() }
                    else { self.error = observed.error?.localizedDescription ?? "The video could not be played." }
                }
            }
            return
        }
        readinessObservation?.invalidate(); readinessObservation = nil
        try? AVAudioSession.sharedInstance().setActive(true)
        refresh()
        if duration > 0 && time >= duration - 0.1 { seek(to: 0, resume: true) }
        else { activePlayer.play(); isPlaying = true }
    }
    func pause() { activePlayer.pause(); isPlaying = false }
    func toggle() { if activePlayer.rate > 0 { pause() } else { play() } }
    func beginScrub() {
        resumeAfterScrub = activePlayer.rate > 0
        isScrubbing = true
        pause()
    }
    func endScrub(at seconds: Double) {
        let resume = resumeAfterScrub
        isScrubbing = false; resumeAfterScrub = false
        seek(to: seconds, resume: resume)
    }
    func skip(_ seconds: Double) { seek(to: time + seconds, resume: activePlayer.rate > 0) }
    func seek(to seconds: Double, resume: Bool = false) {
        guard hasSelection, seconds.isFinite else { return }
        let position = max(0, min(duration > 0 ? duration : seconds, seconds))
        let player = activePlayer, selected = selection, item = activePlayer.currentItem
        time = position
        player.seek(to: CMTime(seconds: position, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
            Task { @MainActor in
                guard let self, self.selection == selected, self.activePlayer.currentItem === item else { return }
                if finished && resume { player.playImmediately(atRate: self.rate) }
                self.refresh()
            }
        }
    }
    func refresh() {
        let player = activePlayer
        let seconds = player.currentTime().seconds
        let length = player.currentItem?.duration.seconds ?? 0
        if !isScrubbing { time = seconds.isFinite ? max(0, seconds) : 0 }
        duration = length.isFinite ? max(0, length) : 0
        isPlaying = player.rate > 0
        isExternalPlayback = player.isExternalPlaybackActive
        error = player.currentItem?.error?.localizedDescription
    }
    static func timestamp(_ seconds: Double) -> String {
        let value = seconds.isFinite ? max(0, Int(seconds)) : 0
        return value >= 3600 ? String(format: "%d:%02d:%02d", value / 3600, (value / 60) % 60, value % 60) : String(format: "%d:%02d", value / 60, value % 60)
    }
}
