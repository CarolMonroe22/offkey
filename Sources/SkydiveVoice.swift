import AppKit
import CoreAudio

/// One outstanding request, from the first launch callback through confirmation.
/// Only CoreAudio input on the process returned by macOS confirms success.
final class SkydiveVoice {
    enum Input { case idle, active, unavailable, closed }
    struct Target {
        let input: () -> Input
        let findStart: () -> (() -> Void)?
    }

    private let now: () -> TimeInterval
    private let trusted: () -> Bool
    private var timer: Timer?
    private var target: Target?
    private var completion: ((String) -> Void)?
    private var pressed = false
    private var stopAt: TimeInterval = 0
    var isPending: Bool { timer != nil }

    init(now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         trusted: @escaping () -> Bool = { AXIsProcessTrusted() }) {
        self.now = now
        self.trusted = trusted
    }

    func cancel() {
        timer?.invalidate()
        timer = nil
        target = nil
        completion = nil
    }

    deinit { timer?.invalidate() }

    private func finish(_ message: String) {
        let report = completion
        cancel()
        report?(message)
    }

    func start(completion: @escaping (String) -> Void) {
        guard !isPending else { return }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: Actions.skyID)
        guard running.count <= 1 else { completion("Check which Skydive is running"); return }
        let input = running.first.map { Self.input($0.processIdentifier) } ?? .idle
        start(input: input, open: { opened in
            // Reuse a visible launcher and recheck it on poll. Input may
            // also have started during the accessibility query.
            if let sky = running.first {
                let current = Self.target(for: sky)
                if (trusted() && current.findStart() != nil) || current.input() != .idle {
                    opened(current, nil)
                    return
                }
            }
            Actions.perform(.sky) { sky, error in
                guard let sky, error == nil, sky.bundleIdentifier == Actions.skyID else {
                    opened(nil, error ?? "Couldn’t open Skydive")
                    return
                }
                opened(Self.target(for: sky), nil)
            }
        }, completion: completion)
    }

    private static func target(for sky: NSRunningApplication) -> Target {
        let pid = sky.processIdentifier
        return Target(input: {
            guard !sky.isTerminated, sky.bundleIdentifier == Actions.skyID else { return .closed }
            return Self.input(pid)
        }, findStart: { VoiceControl.startAction(pid: pid) })
    }

    func start(input: Input, open: (@escaping (Target?, String?) -> Void) -> Void,
               completion: @escaping (String) -> Void) {
        guard !isPending else { return }
        if input == .active { completion("Skydive microphone is on"); return }
        guard input == .idle else { completion("Couldn’t check Skydive audio"); return }
        self.completion = completion
        pressed = false
        stopAt = now() + 6
        let request = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.poll()
        }
        timer = request
        open { [weak self] target, error in
            guard let self, self.timer === request else { return }
            guard let target, error == nil else { self.finish(error ?? "Couldn’t open Skydive"); return }
            self.target = target
            self.poll()
        }
    }

    func poll() {
        guard isPending else { return }
        guard let target else {
            if now() >= stopAt { finish("Skydive took too long to open") }
            return
        }
        let input = target.input()
        if input == .closed { finish("Skydive closed"); return }
        if input == .active { finish("Skydive microphone is on"); return }
        if now() >= stopAt {
            if input == .unavailable { finish("Couldn’t check Skydive audio") }
            else if pressed { finish("Check the microphone in Skydive") }
            else { finish("Couldn’t find a visible Speak to Skydive button") }
            return
        }
        guard !pressed, input == .idle else { return }
        guard trusted() else { finish("Allow device control to start Skydive voice"); return }
        // The launcher is a floating panel. It can be visible without taking focus.
        guard let press = target.findStart(), isPending, now() < stopAt else { return }
        switch target.input() {
        case .active: finish("Skydive microphone is on"); return
        case .closed: finish("Skydive closed"); return
        case .unavailable: return
        case .idle: break
        }
        // Even if AX times out, the press may have reached Skydive.
        pressed = true
        stopAt = now() + 6
        press()
    }

    static func input(_ pid: pid_t) -> Input {
        var process = pid
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslatePIDToProcessObject,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        var id: AudioObjectID = 0
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr,
                                         UInt32(MemoryLayout<pid_t>.size), &process, &size, &id) == noErr
        else { return .unavailable }
        // A process that hasn't connected to CoreAudio has no process object yet.
        if id == kAudioObjectUnknown { return .idle }
        addr.mSelector = kAudioProcessPropertyIsRunningInput
        var flag: UInt32 = 0
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &flag) == noErr else { return .unavailable }
        return flag == 0 ? .idle : .active
    }
}
