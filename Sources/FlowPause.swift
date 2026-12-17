import Foundation

/// A check-in belongs to one dictation started by Offkey. Silence alone
/// cannot start another recording, send a message or authorize Return.
struct FlowPause {
    enum Phase { case idle, starting, dictating, stopping, speaking, waiting }
    enum Effect { case none, stopFlow, ask, finish, unavailable }
    enum Input { case idle, active, unknown }
    enum Route: Equatable { case perform(Command), dismiss, finishAfterStop, ignore, warn(String) }
    static let silence: TimeInterval = 6
    static let responseTime: TimeInterval = 12
    private(set) var phase: Phase = .idle
    private var deadline: TimeInterval = 0
    private var enabled = true
    private var started: TimeInterval = 0
    private var voiced: TimeInterval = 0
    private var lastSound: TimeInterval?
    private var lastSample: TimeInterval?
    private var quietSince: TimeInterval?
    private var noiseFloor: Float = 0.000001

    // Replies are meaningful only during a session we own. In particular,
    // “Keep listening” is never a general-purpose microphone wake phrase.
    static func route(_ command: Command, phase: Phase, flow: Input, sky: Input,
                      openingSky: Bool, canResume: Bool) -> Route {
        if phase == .speaking { return .ignore }
        if command == .keepListening && (phase != .waiting || !canResume) { return .ignore }
        switch command {
        case .openFlow, .start, .keepListening:
            guard !openingSky, sky == .idle else { return .warn("Mute Skydive before dictating") }
            guard phase != .starting, phase != .stopping, flow == .idle else {
                return .warn("Check the current dictation in Wispr Flow")
            }
            return .perform(.start)
        case .done, .closeFlow, .stop:
            if phase == .waiting { return .dismiss }
            if phase == .stopping { return .finishAfterStop }
            if command == .done && (phase != .dictating || flow != .active) { return .ignore }
            return .perform(.stop)
        case .sky:
            guard !openingSky else { return .ignore }
            guard flow == .idle, phase != .starting, phase != .stopping else {
                return .warn("Finish dictation with “Stop Flow” before opening Skydive")
            }
            return .perform(.sky)
        case .enter: return .perform(.enter)
        }
    }

    mutating func start(now: TimeInterval, ask: Bool) {
        self = FlowPause()
        phase = .starting
        deadline = now + 6
        enabled = ask
    }

    mutating func cancel() { self = FlowPause() }

    mutating func disableQuestion() { enabled = false }

    /// Ignore the start chime and brief clicks. A gap in delivery is not silence.
    mutating func sample(power: Float, time: TimeInterval, duration: TimeInterval) {
        guard enabled, phase == .dictating, time >= started + 0.65 else { return }
        if let previous = lastSample, time - previous > 0.45 {
            lastSound = nil
            voiced = 0
        }
        lastSample = time
        // Never teach the quiet baseline to treat sustained speech as silence.
        guard power > max(0.000004, noiseFloor * 5) else {
            noiseFloor += (min(power, 0.000004) - noiseFloor) * (power < noiseFloor ? 0.12 : 0.008)
            return
        }
        voiced += min(duration, 0.12)
        lastSound = time
    }

    mutating func poll(input: Input, now: TimeInterval) -> Effect {
        switch phase {
        case .idle: return .none
        case .starting:
            if input == .active {
                phase = .dictating
                started = now
            } else if now >= deadline { return end(.unavailable) }
        case .dictating:
            guard input == .active else { return end(.finish) }
            if enabled, voiced >= 0.3, let sound = lastSound, let sample = lastSample,
               now - sample <= 0.35, sample - sound >= Self.silence {
                phase = .stopping
                deadline = now + 6
                return .stopFlow
            }
        case .stopping:
            if now >= deadline { return end(.unavailable) }
            guard input == .idle else { quietSince = nil; return .none }
            if quietSince == nil { quietSince = now }
            if let since = quietSince, now - since >= 0.6 {
                guard enabled else { return end(.finish) }
                phase = .speaking
                deadline = now + 8
                return .ask
            }
        case .speaking:
            if input != .idle || now >= deadline { return end(.unavailable) }
        case .waiting:
            if input != .idle || now >= deadline { return end(.finish) }
        }
        return .none
    }

    mutating func didAsk(now: TimeInterval) {
        guard phase == .speaking else { return }
        phase = .waiting
        deadline = now + Self.responseTime
    }

    func acceptsReply(now: TimeInterval) -> Bool {
        phase == .waiting && now < deadline
    }

    private mutating func end(_ effect: Effect) -> Effect {
        cancel()
        return effect
    }
}
