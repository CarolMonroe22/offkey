import Foundation

@main struct FlowPauseTests {
    static func main() {
        typealias Session = FlowPause
        func route(_ cmd: Command, phase: Session.Phase = .idle, flow: Session.Input = .idle,
                   sky: Session.Input = .idle, pending: Bool = false, resume: Bool = false) -> Session.Route {
            Session.route(cmd, phase: phase, flow: flow, sky: sky, openingSky: pending, canResume: resume)
        }
        precondition(route(.start) == .perform(.start) && route(.openFlow) == .perform(.start))
        precondition(route(.closeFlow) == .perform(.stop) && route(.stop) == .perform(.stop))
        precondition(Actions.url(for: .openFlow) == Actions.url(for: .start))
        precondition(Actions.url(for: .closeFlow) == Actions.url(for: .stop))
        precondition(Actions.url(for: .keepListening) == nil && Actions.url(for: .done) == nil)
        precondition(route(.sky) == .perform(.sky))
        precondition(route(.sky, flow: .active) != .perform(.sky))
        precondition(route(.sky, phase: .starting) != .perform(.sky))
        precondition(route(.start, sky: .active) != .perform(.start))
        precondition(route(.start, pending: true) != .perform(.start))
        precondition(route(.start, flow: .active) != .perform(.start))
        precondition(route(.done) == .ignore && route(.keepListening) == .ignore)
        precondition(route(.keepListening, phase: .idle, resume: true) == .ignore)
        precondition(route(.closeFlow, phase: .stopping, flow: .active) == .finishAfterStop)
        precondition(route(.done, phase: .dictating, flow: .active) == .perform(.stop))
        precondition(route(.done, phase: .waiting) == .dismiss)
        precondition(route(.keepListening, phase: .waiting) == .ignore)
        precondition(route(.keepListening, phase: .waiting, resume: true) == .perform(.start))
        precondition(route(.keepListening, phase: .speaking) == .ignore)

        func speaking(enabled: Bool = true) -> Session {
            var session = Session()
            session.start(now: 0, ask: enabled)
            precondition(session.poll(input: .active, now: 0.1) == .none)
            for frame in 0..<20 {
                session.sample(power: 0.0004, time: 1 + Double(frame) * 0.05, duration: 0.05)
            }
            for frame in 0..<120 {
                let t = 2 + Double(frame) * 0.05
                session.sample(power: 0.0000002, time: t, duration: 0.05)
                if frame < 119 { precondition(session.poll(input: .active, now: t) == .none) }
            }
            session.sample(power: 0, time: 8, duration: 0.05)
            return session
        }
        var idle = Session()
        idle.start(now: 0, ask: true)
        precondition(idle.poll(input: .idle, now: 6) == .unavailable)
        idle.start(now: 7, ask: true)
        precondition(idle.poll(input: .active, now: 7.1) == .none)
        idle.sample(power: 0, time: 15, duration: 0.1)
        precondition(idle.poll(input: .active, now: 15) == .none)
        var disabled = speaking(enabled: false)
        precondition(disabled.poll(input: .active, now: 8) == .none)
        var uninterrupted = Session()
        uninterrupted.start(now: 0, ask: true)
        precondition(uninterrupted.poll(input: .active, now: 0.1) == .none)
        let duration = 2048.0 / 48000
        for frame in 0..<280 {
            let time = 1 + Double(frame) * duration
            uninterrupted.sample(power: 0.0001, time: time, duration: duration)
            precondition(uninterrupted.poll(input: .active, now: time) == .none)
        }
        var manualStop = speaking()
        precondition(manualStop.poll(input: .idle, now: 8) == .finish)
        var stale = speaking()
        precondition(stale.poll(input: .active, now: 10) == .none)
        var continued = speaking()
        continued.sample(power: 0.0004, time: 8.05, duration: 0.05)
        precondition(continued.poll(input: .active, now: 8.1) == .none)

        var session = speaking()
        precondition(session.poll(input: .active, now: 8) == .stopFlow)
        precondition(session.poll(input: .active, now: 8.3) == .none)
        var failed = session
        precondition(failed.poll(input: .active, now: 14) == .unavailable)
        precondition(failed.poll(input: .idle, now: 16) == .none)
        var explicitStop = session
        explicitStop.disableQuestion()
        precondition(explicitStop.poll(input: .active, now: 8.4) == .none)
        precondition(explicitStop.poll(input: .idle, now: 8.5) == .none)
        precondition(explicitStop.poll(input: .idle, now: 9.2) == .finish)
        precondition(session.poll(input: .idle, now: 8.5) == .none)
        precondition(session.poll(input: .unknown, now: 9) == .none)
        precondition(session.poll(input: .idle, now: 9.2) == .none)
        precondition(session.poll(input: .idle, now: 9.9) == .ask)
        precondition(session.poll(input: .idle, now: 10.1) == .none)
        precondition(!session.acceptsReply(now: 10.2))
        session.didAsk(now: 11)
        precondition(session.acceptsReply(now: 11.1))
        var cancelled = session
        cancelled.cancel()
        precondition(!cancelled.acceptsReply(now: 12))
        precondition(!session.acceptsReply(now: 23))
        precondition(session.poll(input: .idle, now: 23) == .finish)
        precondition(session.phase == .idle)
        print("Flow pause, input release, voice replies, cancellation and microphone conflict checks passed.")
    }
}
