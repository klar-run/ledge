import AppKit

/// Focus / Pomodoro countdown. Uses an end date (not tick counting) so it stays exact.
@MainActor
final class TimerService: ObservableObject {
    @Published private(set) var duration: TimeInterval = 25 * 60
    @Published private(set) var remaining: TimeInterval = 25 * 60
    @Published private(set) var isRunning = false
    /// True for a few seconds after a session ends on its own, so the card can say "Time's up".
    @Published private(set) var justFinished = false

    var onFinish: (() -> Void)?
    var onChange: (() -> Void)?
    /// Plays the alarm. Tests swap it out so they stay silent.
    var playAlarm: () -> Void = { Alarm.shared.play() }

    private(set) var endDate: Date?
    private var ticker: Timer?

    var isActive: Bool { isRunning || remaining < duration }
    var progress: Double { duration > 0 ? 1 - remaining / duration : 0 }
    var label: String { Self.format(remaining) }
    var isPaused: Bool { !isRunning && remaining < duration }

    static func format(_ t: TimeInterval) -> String {
        let s = max(0, Int(t.rounded(.up)))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    func set(minutes: Int) { set(seconds: TimeInterval(minutes * 60)) }

    func set(seconds: TimeInterval) {
        stopTicker()
        isRunning = false
        endDate = nil
        duration = max(1, seconds)
        remaining = duration
        onChange?()
    }

    func toggle() { isRunning ? pause() : start() }

    func start() {
        guard !isRunning else { return }
        if remaining <= 0 { remaining = duration }
        justFinished = false
        Alarm.shared.stop()
        endDate = Date().addingTimeInterval(remaining)
        isRunning = true
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        // .common: keep counting while a menu is open or a control is being dragged.
        RunLoop.main.add(t, forMode: .common)
        ticker = t
        onChange?()
    }

    func pause() {
        guard isRunning, let endDate else { return }
        let r = endDate.timeIntervalSinceNow
        if r <= 0 { finish(); return }
        remaining = r                       // exact, so resuming doesn't add time back
        self.endDate = nil
        isRunning = false
        stopTicker()
        onChange?()
    }

    func reset() {
        stopTicker()
        isRunning = false
        endDate = nil
        remaining = duration
        Alarm.shared.stop()
        onChange?()
    }

    /// Runs the clock forward. Internal so tests can drive it without waiting.
    func tick(now: Date = Date()) {
        guard isRunning, let endDate else { return }
        let r = max(0, endDate.timeIntervalSince(now))
        if r <= 0 { finish(); return }
        if Int(r.rounded(.up)) != Int(remaining.rounded(.up)) { remaining = r }
    }

    private func finish() {
        stopTicker()
        isRunning = false
        endDate = nil
        remaining = duration
        justFinished = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(8))
            if self?.isRunning == false { self?.justFinished = false }
        }
        playAlarm()
        onFinish?()
        onChange?()
    }

    private func stopTicker() { ticker?.invalidate(); ticker = nil }
}

/// The end-of-session chime. The sound is kept alive while it plays (a local `NSSound`
/// can be released mid-play and go silent) and rings three times, so it's hard to miss.
@MainActor
final class Alarm: NSObject, NSSoundDelegate {
    static let shared = Alarm()
    private var sound: NSSound?
    private var remainingRings = 0

    func play(name: String = "Glass", rings: Int = 3) {
        stop()
        guard let s = NSSound(named: NSSound.Name(name))?.copy() as? NSSound else { return }
        s.delegate = self
        sound = s
        remainingRings = rings
        ring()
    }

    func stop() {
        remainingRings = 0
        sound?.stop()
        sound = nil
    }

    private func ring() {
        guard let sound, remainingRings > 0 else { return }
        remainingRings -= 1
        let ok = sound.play()
        DebugLog.write("alarm ring ok=\(ok) playing=\(sound.isPlaying) left=\(remainingRings)")
    }

    nonisolated func sound(_ sound: NSSound, didFinishPlaying flag: Bool) {
        MainActor.assumeIsolated {
            guard flag, sound === self.sound else { return }
            if remainingRings > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                    MainActor.assumeIsolated { self?.ring() }
                }
            } else {
                self.sound = nil
            }
        }
    }
}
