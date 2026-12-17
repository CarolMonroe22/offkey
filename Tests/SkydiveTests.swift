import AppKit

/// Fake process, launcher and clock. No UI, keyboard or microphone access.
private final class Fixture {
    var time = 0.0
    var trusted = true
    var input = SkydiveVoice.Input.idle
    var visible = true
    var duringSearch: (() -> Void)?
    var opened: ((SkydiveVoice.Target?, String?) -> Void)?
    var opens = 0
    var searches = 0
    var presses = 0
    var reports: [String] = []
    lazy var voice = SkydiveVoice(now: { [unowned self] in time },
                                   trusted: { [unowned self] in trusted })

    func start(deferOpen: Bool = false) {
        voice.start(input: input, open: { callback in
            opens += 1
            opened = callback
            if !deferOpen { callback(target, nil) }
        }, completion: { [unowned self] message in reports.append(message) })
    }

    var target: SkydiveVoice.Target {
        .init(input: { [unowned self] in input }, findStart: { [unowned self] in
            searches += 1
            duringSearch?()
            guard visible else { return nil }
            return { [unowned self] in presses += 1 }
        })
    }

    func poll(_ time: Double) {
        self.time = time
        voice.poll()
    }
}

@main struct SkydiveTests {
    static func main() {
        let speak = "Speak to Skydive"
        precondition(VoiceControl.hasStartName(description: speak, title: "", help: nil))
        precondition(VoiceControl.hasStartName(description: nil, title: " ", help: speak))
        precondition(!VoiceControl.hasStartName(description: "Cancel voice connection", title: nil, help: speak))
        precondition(!VoiceControl.hasStartName(description: speak, title: "Mute", help: nil))
        precondition(!VoiceControl.hasStartName(description: nil, title: "Microphone", help: speak))
        let panel = CGRect(x: -550, y: 55, width: 460, height: 200)
        func window(_ pid: Int32 = 42, shown: Bool = true, alpha: Double = 1) -> [String: Any] {
            [kCGWindowOwnerPID as String: NSNumber(value: pid), kCGWindowIsOnscreen as String: shown,
             kCGWindowAlpha as String: alpha, kCGWindowBounds as String: panel.dictionaryRepresentation]
        }
        let frames = VoiceControl.visibleFrames(pid: 42, windows: [
            window(100), window(shown: false), window(alpha: 0), [:], window()
        ])
        precondition(frames == [panel])
        precondition(VoiceControl.isVisible(panel.offsetBy(dx: 0.5, dy: 0), in: frames))
        precondition(!VoiceControl.isVisible(panel.offsetBy(dx: 30, dy: 0), in: frames))
        precondition(!VoiceControl.isVisible(panel, in: []))

        func tree(_ node: String) -> (Bool, [String])? {
            switch node {
            case "panel": return (false, ["group", "Mute"])
            case "group": return (false, ["Speak to Skydive"])
            case "second": return (false, ["Hablar con Skydive"])
            case "broken": return nil
            case "overflow": return (false, Array(repeating: "other", count: 160))
            default: return (VoiceControl.isStart(node), [])
            }
        }
        let one = VoiceControl.uniqueStart(windows: ["panel"], inspect: tree)
        precondition(one?.0 == "panel" && one?.1 == "Speak to Skydive")
        for roots in [[], ["Mute"], ["panel", "second"], ["panel", "broken"], ["panel", "overflow"]] {
            precondition(VoiceControl.uniqueStart(windows: roots, inspect: tree) == nil)
        }

        let active = Fixture()
        active.input = .active
        active.start()
        precondition(active.opens == 0 && active.presses == 0 && active.reports == ["Skydive microphone is on"])

        let request = Fixture()
        request.visible = false
        request.start(deferOpen: true)
        request.start()
        request.opened?(request.target, nil)
        precondition(request.opens == 1 && request.presses == 0)
        request.visible = true
        request.poll(0.5)
        request.poll(1.5)
        request.start()
        precondition(request.opens == 1 && request.presses == 1 && request.reports.isEmpty)
        request.input = .active
        request.poll(3)
        precondition(request.reports == ["Skydive microphone is on"] && !request.voice.isPending)
        request.start()
        precondition(request.opens == 1 && request.presses == 1)

        let race = Fixture()
        race.duringSearch = { [unowned race] in race.input = .active }
        race.start()
        race.poll(0.25)
        precondition(race.presses == 0 && race.reports == ["Skydive microphone is on"])

        let timeout = Fixture()
        timeout.start()
        for n in 1...30 { timeout.poll(Double(n) / 4) }
        precondition(timeout.presses == 1 && timeout.searches == 1)
        precondition(timeout.reports == ["Check the microphone in Skydive"])

        let late = Fixture()
        late.duringSearch = { [unowned late] in late.time = 7 }
        late.start()
        late.poll(7)
        precondition(!late.voice.isPending && late.presses == 0)

        let cancelled = Fixture()
        cancelled.start(deferOpen: true)
        let stale = cancelled.opened
        cancelled.voice.cancel()
        cancelled.start(deferOpen: true)
        stale?(cancelled.target, nil)
        cancelled.poll(7)
        cancelled.opened?(cancelled.target, nil)
        precondition(cancelled.reports == ["Skydive took too long to open"] && cancelled.presses == 0)

        let denied = Fixture()
        denied.trusted = false
        denied.start()
        precondition(denied.searches == 0 && denied.presses == 0 && !denied.voice.isPending)
        for state in [SkydiveVoice.Input.closed, .unavailable, .active] {
            let changed = Fixture()
            changed.start(deferOpen: true)
            changed.input = state
            changed.opened?(changed.target, nil)
            changed.poll(7)
            precondition(changed.searches == 0 && changed.presses == 0 && !changed.voice.isPending)
        }
        print("Skydive simulations passed. Visible panel, unique action, duplicate requests, input, timeouts and cancellation.")
    }
}
