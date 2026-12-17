import AppKit
import AVFoundation
import CoreAudio

/// Only observe process input flags. Flow's companion may own the microphone
/// even when the main application has no CoreAudio object.
enum FlowAudio {
    static func input(for ids: [String]) -> FlowPause.Input {
        var unknown = false
        for id in ids {
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: id) {
                switch SkydiveVoice.input(app.processIdentifier) {
                case .active: return .active
                case .unavailable: unknown = true
                default: break
                }
            }
        }
        return unknown ? .unknown : .idle
    }

    static var flow: FlowPause.Input {
        input(for: [Actions.flowID, Actions.flowID + ".accessibility-mac-app"])
    }

    static var sky: FlowPause.Input { input(for: [Actions.skyID]) }

    // Do not speak into a meeting, a live Skydive session or another recorder.
    static func canSpeak() -> Bool {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr, size > 0 else { return false }
        let stride = MemoryLayout<AudioObjectID>.stride
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / stride)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &objects) == noErr else { return false }
        for object in objects.prefix(Int(size) / stride) {
            addr.mSelector = kAudioProcessPropertyIsRunningInput
            var flag: UInt32 = 0
            var bytes = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(object, &addr, 0, nil, &bytes, &flag) == noErr else { return false }
            if flag == 0 { continue }
            addr.mSelector = kAudioProcessPropertyPID
            var pid: pid_t = 0
            guard AudioObjectGetPropertyData(object, &addr, 0, nil, &bytes, &pid) == noErr,
                  pid == getpid() else { return false }
        }
        return true
    }
}

@MainActor final class FlowSession: NSObject, AVSpeechSynthesizerDelegate {
    private let speaker = AVSpeechSynthesizer()
    private var question: AVSpeechUtterance?
    private var panel: PauseQuestion?
    private var watch: Timer?
    private var generation = UUID()
    private var pause = FlowPause()
    private var owner: NSRunningApplication?
    private var field: DictationCleanup?
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    var feedback: ((String) -> Void)?
    var suppressPrompt: ((Bool) -> Void)?
    var phase: FlowPause.Phase { pause.phase }

    override init() {
        super.init()
        speaker.delegate = self
    }

    func begin(owner: NSRunningApplication, field: DictationCleanup?, ask: Bool) {
        cancel()
        self.owner = owner
        self.field = field
        pause.start(now: now, ask: ask)
        watch = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.poll() } }
        poll()
    }

    func cancel() {
        generation = UUID()
        watch?.invalidate()
        watch = nil
        owner = nil
        field = nil
        pause.cancel()
        panel?.hide()
        panel = nil
        if question != nil {
            question = nil
            speaker.stopSpeaking(at: .immediate)
            suppressPrompt?(false)
        }
    }

    func sample(power: Float, time: TimeInterval, duration: TimeInterval) {
        pause.sample(power: power, time: time, duration: duration)
    }

    func disableQuestion() {
        if phase == .speaking || phase == .waiting { cancel() }
        else { pause.disableQuestion() }
    }

    private var sameApp: Bool {
        guard let owner, !owner.isTerminated else { return false }
        return owner.processIdentifier == NSWorkspace.shared.frontmostApplication?.processIdentifier
    }

    private var sameTarget: Bool { sameApp && (field?.hasFocus() ?? true) }

    var canResume: Bool {
        pause.acceptsReply(now: now) && sameTarget && FlowAudio.flow == .idle && FlowAudio.sky == .idle
    }

    private func poll() {
        guard sameApp else {
            cancel()
            feedback?("Listening for commands")
            return
        }
        let status = FlowAudio.flow
        if phase == .speaking || phase == .waiting {
            guard status == .idle, FlowAudio.sky == .idle, sameTarget else {
                cancel()
                feedback?("Listening for commands")
                return
            }
        }
        if phase == .speaking && !FlowAudio.canSpeak() {
            question = nil
            speaker.stopSpeaking(at: .immediate)
            suppressPrompt?(false)
            showSilentQuestion()
            return
        }
        switch pause.poll(input: status, now: now) {
        case .none: break
        case .finish:
            cancel()
            feedback?("Listening for commands")
        case .unavailable:
            cancel()
            feedback?("Check dictation in Wispr Flow")
        case .stopFlow:
            guard sameTarget, FlowAudio.flow == .active, FlowAudio.sky == .idle else {
                cancel()
                feedback?("Check dictation in Wispr Flow")
                return
            }
            let id = generation
            Actions.perform(.stop) { [weak self] _, error in
                guard let self, self.generation == id, let error else { return }
                self.cancel()
                self.feedback?(error)
            }
        case .ask:
            guard sameTarget, FlowAudio.flow == .idle, FlowAudio.sky == .idle else {
                cancel()
                feedback?("Dictation stopped. Say “Wispr Flow” to start again.")
                return
            }
            guard FlowAudio.canSpeak() else { showSilentQuestion(); return }
            let utterance = AVSpeechUtterance(string: "Would you like to continue dictating?")
            utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
            question = utterance
            suppressPrompt?(true)
            feedback?("Would you like to continue dictating?")
            speaker.speak(utterance)
        }
    }

    private func showSilentQuestion() {
        let prompt = PauseQuestion()
        panel = prompt
        prompt.show()
        pause.didAsk(now: now)
        feedback?("Say “Keep listening” or “I’m done”")
    }

    private func completeQuestion(_ id: ObjectIdentifier, cancelled: Bool) {
        guard let question = self.question, ObjectIdentifier(question) == id else { return }
        if cancelled { cancel(); return }
        self.question = nil
        suppressPrompt?(false)
        guard sameTarget, FlowAudio.flow == .idle, FlowAudio.sky == .idle else { cancel(); return }
        pause.didAsk(now: now)
        feedback?("Say “Keep listening” or “I’m done”")
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        DispatchQueue.main.async { [weak self] in self?.completeQuestion(id, cancelled: false) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        DispatchQueue.main.async { [weak self] in self?.completeQuestion(id, cancelled: true) }
    }
}
