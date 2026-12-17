import AppKit
import AVFoundation
import ServiceManagement

@main
@MainActor final class Offkey: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var item: NSStatusItem!
    private let menu = NSMenu()
    private var detector: Detector?
    private var mic: Microphone?
    private var state = "Starting the microphone"
    private var last = ""
    private var paused = UserDefaults.standard.bool(forKey: "Paused")
    private var practice = false
    private var pendingPermission = false
    private var askedAboutCleanup = false
    private var blocked = Set<String>()
    private var lastCommand = -Double.infinity
    private var previousCommand: Command?
    private var cleanup: DictationCleanup?
    private var startField: DictationCleanup?
    private let skydiveVoice = SkydiveVoice()
    private let flowSession = FlowSession()
    private var askOnPause = UserDefaults.standard.object(forKey: "AskOnPause") as? Bool ?? true
    private var actionID = UUID()
    private var timer: Timer?
    private var retry: DispatchWorkItem?
    private var feedback: DispatchWorkItem?
    private var uptime: Double { ProcessInfo.processInfo.systemUptime }

    static func main() {
        let app = NSApplication.shared
        let delegate = Offkey()
        if CommandLine.arguments.contains("--check") {
            do {
                let detector = try loadDetector()
                _ = try detector.makeStream()
                for command in [Command.start, .stop, .sky] {
                    guard let path = Actions.application(for: command) else {
                        print("Missing app for \(command.phrase)")
                        exit(1)
                    }
                    print("\(command.phrase) → \(path.path) \(Actions.url(for: command)?.absoluteString ?? "")")
                }
                print("Enter → \(ReturnGate.prompt) when ↩ appears, once in the same field")
                print("Open Wispr Flow / Close Wispr Flow → start / stop dictation")
                print("Pause replies → Keep listening / I'm done")
                print("Local model ready. Microphone unused.")
                exit(0)
            } catch {
                print("Model error \(error)")
                exit(1)
            }
        }
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    private static func loadDetector() throws -> Detector {
        guard let resources = Bundle.main.resourceURL else { throw DetectorError.unavailable }
        return try Detector(model: resources, keywords: resources.appendingPathComponent("keywords.txt"))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.menu = menu
        menu.delegate = self
        menu.autoenablesItems = false
        flowSession.feedback = { [weak self] message in
            self?.last = message
            self?.refresh()
        }
        flowSession.suppressPrompt = { [weak self] in self?.mic?.suppressPrompt($0) }
        observeSession()
        do { detector = try Self.loadDetector() }
        catch {
            state = "Couldn’t load the local model"
            refresh()
            return
        }
        listen()
        timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if let mic = self.mic, !mic.isRunning || self.uptime - mic.lastInput > 5 {
                    self.resetAudio()
                } else if self.mic == nil, !self.paused, self.blocked.isEmpty, self.retry == nil,
                          AVCaptureDevice.authorizationStatus(for: .audio) == .authorized {
                    self.listen()
                }
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
        stopAudio()
    }

    private func observeSession() {
        let center = NSWorkspace.shared.notificationCenter
        let distributed = DistributedNotificationCenter.default()
        func setBlocked(_ name: String, _ flag: Bool) {
            if flag { blocked.insert(name) } else { blocked.remove(name) }
            stopAudio()
            listen()
        }
        let signals: [(Notification.Name, Notification.Name, String)] = [
            (NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification, "sleep"),
            (NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification, "display"),
            (NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification, "session")
        ]
        for (off, on, name) in signals {
            _ = center.addObserver(forName: off, object: nil, queue: .main) { _ in MainActor.assumeIsolated { setBlocked(name, true) } }
            _ = center.addObserver(forName: on, object: nil, queue: .main) { _ in MainActor.assumeIsolated { setBlocked(name, false) } }
        }
        for (event, flag) in [("screenIsLocked", true), ("screenIsUnlocked", false)] {
            _ = distributed.addObserver(forName: NSNotification.Name("com.apple." + event),
                                             object: nil, queue: .main) { _ in MainActor.assumeIsolated { setBlocked("lock", flag) } }
        }
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        if session?["CGSSessionScreenIsLocked"] as? Bool == true { blocked.insert("lock") }
    }

    private func stopAudio() {
        actionID = UUID()
        flowSession.cancel()
        skydiveVoice.cancel()
        startField = nil
        cleanup?.cancel()
        cleanup = nil
        retry?.cancel()
        retry = nil
        feedback?.cancel()
        feedback = nil
        mic?.stop()
        mic = nil
    }

    private func resetAudio(delay: TimeInterval = 0.65) {
        stopAudio()
        state = "Waiting for a microphone"
        refresh()
        let next = DispatchWorkItem { [weak self] in
            self?.retry = nil
            self?.listen()
        }
        retry = next
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: next)
    }

    private func listen() {
        defer { refresh() }
        guard let detector, mic == nil else { return }
        guard !paused && blocked.isEmpty else { state = "Paused"; return }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .notDetermined:
            state = "Waiting for microphone access"
            guard !pendingPermission else { return }
            pendingPermission = true
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] _ in
                DispatchQueue.main.async {
                    self?.pendingPermission = false
                    self?.listen()
                }
            }
            return
        case .authorized: break
        default:
            state = "Microphone access needed"
            return
        }
        let audio = Microphone()
        do {
            try audio.start(detector: detector, changed: { [weak self] in self?.resetAudio() },
                            level: { [weak self] in self?.flowSession.sample(power: $0, time: $1, duration: $2) },
                            recognized: { [weak self] in self?.handle($0, spokenAt: $1) })
            mic = audio
            if practice { audio.listenForEnter(true, detector: detector) }
            if CommandLine.arguments.contains("--setup-cleanup"), !askedAboutCleanup {
                askedAboutCleanup = true
                if !DictationCleanup.allowed { DictationCleanup.requestPermission() }
            }
            state = practice ? "Test mode" : "Listening on this Mac"
        } catch {
            resetAudio(delay: 5)
        }
    }

    private func handle(_ heard: Command, spokenAt: TimeInterval? = nil) {
        guard !paused, blocked.isEmpty, mic != nil else { return }
        let command: Command
        if practice || heard == .enter {
            command = heard
        } else {
            let route = FlowPause.route(heard, phase: flowSession.phase, flow: FlowAudio.flow,
                                        sky: FlowAudio.sky, openingSky: skydiveVoice.isPending,
                                        canResume: heard == .keepListening && flowSession.canResume)
            switch route {
            case .ignore: return
            case .finishAfterStop:
                flowSession.disableQuestion()
                last = "Waiting for Wispr Flow to finish"
                refresh()
                return
            case .warn(let message):
                last = message
                refresh(symbol: "exclamationmark.circle")
                return
            case .dismiss:
                flowSession.cancel()
                startField = nil
                last = "Dictation finished"
                refresh()
                return
            case .perform(let action): command = action
            }
        }
        if command == .enter && !practice {
            guard let spokenAt, cleanup?.pressReturn(spokenAt: spokenAt) == true else { refresh(); return }
        } else {
            let interval = command == .stop && previousCommand == .start ? 0.55 : 1.25
            guard uptime - lastCommand > interval else { return }
        }
        actionID = UUID()
        let action = actionID
        flowSession.cancel()
        skydiveVoice.cancel()
        if !practice && command != .enter {
            cleanup?.cancel()
            if let detector { mic?.listenForEnter(false, detector: detector) }
        }
        previousCommand = command
        lastCommand = uptime
        last = (practice ? "Recognized “" : "Last heard “") + heard.phrase + "”"
        feedback?.cancel()
        refresh(symbol: "checkmark.circle.fill")
        let done = DispatchWorkItem { [weak self] in self?.refresh() }
        feedback = done
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: done)
        if !practice && command != .enter {
            // An idle Flow can acknowledge a stop URL. Never arm Return for
            // unrelated typing after such a request.
            cleanup = command == .stop && FlowAudio.flow == .active ? DictationCleanup.capture(startedIn: startField) : nil
            startField = command == .start ? DictationCleanup.capture() : nil
            if command == .sky {
                skydiveVoice.start { [weak self] message in
                    guard let self, self.actionID == action else { return }
                    self.last = message
                    self.refresh()
                }
                return
            }
            let watch = cleanup
            if command == .start, let owner = NSWorkspace.shared.frontmostApplication {
                flowSession.begin(owner: owner, field: startField, ask: askOnPause)
            }
            Actions.perform(command) { [weak self] _, error in
                guard let self, self.actionID == action else { return }
                if let error {
                    self.flowSession.cancel()
                    self.last = error
                    self.refresh(symbol: "exclamationmark.circle")
                } else if let watch, self.cleanup === watch {
                    watch.start(doneCommand: heard == .done) { [weak self, weak watch] phase in
                        guard let self, let watch, self.cleanup === watch else { return }
                        switch phase {
                        case .settling:
                            // Catch the first syllable while the pasted text settles.
                            if let detector = self.detector { self.mic?.listenForEnter(true, detector: detector) }
                        case .ready:
                            self.last = ReturnGate.prompt
                        case .processing:
                            self.last = ""
                        case .unavailable, .finished:
                            if let detector = self.detector { self.mic?.listenForEnter(false, detector: detector) }
                            self.last = phase == .unavailable ? "Couldn’t verify the text for Enter" : ""
                        }
                        self.refresh()
                    }
                } else if command == .stop {
                    self.last = DictationCleanup.allowed ? "Enter unavailable in this field" : "Allow access for cleanup and Enter"
                    self.refresh()
                }
            }
        }
    }

    private func refresh(symbol: String? = nil) {
        let listening = cleanup?.ready == true ? "return" : "ear"
        let icon = symbol ?? (mic == nil ? "mic.slash" : practice ? "ear.badge.checkmark" : listening)
        let image = NSImage(systemSymbolName: icon, accessibilityDescription: state)
            ?? NSImage(systemSymbolName: "ear", accessibilityDescription: state)
        image?.isTemplate = true
        item.button?.image = image
        item.button?.toolTip = "Offkey · " + state + (last.isEmpty ? "" : "\n" + last)
        // Keep the menu stable while the user is pointing at an action.
        if menu.numberOfItems >= 2 {
            menu.item(at: 0)?.title = "Offkey · " + state
            menu.item(at: 1)?.title = last.isEmpty ? "Say one of the phrases below" : last
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        @discardableResult
        func row(_ title: String, _ action: Selector? = nil, _ key: String = "") -> NSMenuItem {
            let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
            entry.isEnabled = action != nil
            entry.target = self
            menu.addItem(entry)
            return entry
        }
        row("Offkey · " + state)
        row(last.isEmpty ? "Say one of the phrases below" : last)
        menu.addItem(.separator())
        if [.restricted, .denied].contains(AVCaptureDevice.authorizationStatus(for: .audio)) {
            row("Allow microphone access in Settings…", #selector(settings))
        }
        row(paused ? "Resume listening" : "Pause listening", #selector(togglePause))
        row("Test without opening apps", #selector(togglePractice)).state = practice ? .on : .off
        row("Ask after \(Int(FlowPause.silence)) seconds of silence", #selector(toggleQuestions)).state = askOnPause ? .on : .off
        menu.addItem(.separator())
        row("“Wispr Flow” or “Open Wispr Flow” starts dictation")
        row("“Stop Flow” or “Close Wispr Flow” finishes it")
        row("After a pause, say “Keep listening” or “I’m done”")
        row("Say “Enter” as soon as ↩ appears (\(Int(ReturnGate.lifetime)) seconds)")
        row("“Open Skydive” starts voice input", mic != nil && !practice ? #selector(openSkydive) : nil)
        if !DictationCleanup.allowed {
            row("Enable device control…", #selector(permitCleanup))
        }
        menu.addItem(.separator())
        let login = SMAppService.mainApp.status
        row(login == .requiresApproval ? "Review login items…" : "Open at login",
            #selector(toggleLogin)).state = login == .enabled ? .on : .off
        row("Quit Offkey", #selector(quit), "q")
    }

    @objc private func togglePause() {
        paused.toggle()
        UserDefaults.standard.set(paused, forKey: "Paused")
        stopAudio()
        listen()
    }

    @objc private func togglePractice() {
        practice.toggle()
        if practice { paused = false }
        else { paused = UserDefaults.standard.bool(forKey: "Paused") }
        last = ""
        stopAudio()
        listen()
    }

    @objc private func openSkydive() { handle(.sky) }

    @objc private func toggleQuestions() {
        askOnPause.toggle()
        UserDefaults.standard.set(askOnPause, forKey: "AskOnPause")
        if !askOnPause { flowSession.disableQuestion() }
        last = askOnPause ? "Check-ins on for your next dictation" : "Pause check-ins off"
        refresh()
    }

    @objc private func permitCleanup() { DictationCleanup.requestPermission() }

    @objc private func settings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default: try service.register()
            }
        } catch {
            last = "Review login items in System Settings"
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
