import AVFoundation

/// One engine and one stream per listening session. Never reuse queued
/// samples across pauses, device changes, screen locks, or mode switches.
final class Microphone {
    enum Failure: Error { case missingInput }
    private let engine = AVAudioEngine()
    private let worker = DispatchQueue(label: "com.carolmonroe.offkey.spotter", qos: .userInitiated)
    private let slots = DispatchSemaphore(value: 4)
    private var observer: NSObjectProtocol?
    private var tapped = false
    private var session = UUID()
    // Accessed only on the model worker queue.
    private var enterListener: Detector.EnterListener?
    private var suppressRecognition = false
    private var resetAfterPrompt = false

    /// Flush both ends of local speech playback. Do not let the prompt
    /// complete a keyword started before the pause.
    func suppressPrompt(_ suppress: Bool) {
        worker.async { [weak self] in
            self?.suppressRecognition = suppress
            self?.resetAfterPrompt = true
        }
    }

    func listenForEnter(_ enabled: Bool, detector: Detector) {
        worker.async { [weak self] in
            self?.enterListener = enabled ? try? Detector.EnterListener(detector: detector) : nil
        }
    }
    var isRunning: Bool { engine.isRunning }
    private(set) var lastInput = ProcessInfo.processInfo.systemUptime

    func start(detector: Detector, changed: @escaping () -> Void,
               level: @escaping (Float, TimeInterval, TimeInterval) -> Void,
               recognized: @escaping (Command, TimeInterval) -> Void) throws {
        let stream = try detector.makeStream()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        let rate = Int(format.sampleRate)
        guard rate > 0, format.channelCount > 0, format.commonFormat == .pcmFormatFloat32 else {
            throw Failure.missingInput
        }
        let key = session
        let queue = worker
        let capacity = slots
        input.installTap(onBus: 0, bufferSize: 2048, format: nil) { [weak self] buffer, _ in
            guard let channel = buffer.floatChannelData?[0], buffer.frameLength > 0,
                  Int(buffer.format.sampleRate) == rate, capacity.wait(timeout: .now()) == .success else { return }
            let samples: [Float]
            let count = Int(buffer.frameLength)
            if buffer.stride == 1 {
                samples = Array(UnsafeBufferPointer(start: channel, count: count))
            } else {
                samples = (0..<count).map { channel[$0 * buffer.stride] }
            }
            let captured = ProcessInfo.processInfo.systemUptime
            queue.async { [weak self] in
                defer { capacity.signal() }
                guard let self, ProcessInfo.processInfo.systemUptime - captured < 0.65 else { return }
                if self.suppressRecognition {
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.session == key else { return }
                        self.lastInput = captured
                    }
                    return
                }
                if self.resetAfterPrompt {
                    stream.resetAfterPrompt()
                    self.resetAfterPrompt = false
                }
                let power = samples.reduce(Float.zero) { $0 + $1 * $1 } / Float(count)
                var match: Command?
                var spokenAt = captured
                stream.feed(samples, rate: rate) { match = $0 }
                if match == nil, let listener = self.enterListener, listener.feed(samples, rate: rate) {
                    match = .enter
                    spokenAt -= listener.quietDuration
                }
                DispatchQueue.main.async { [weak self, match, spokenAt] in
                    guard let self, self.session == key else { return }
                    self.lastInput = captured
                    if let match, ProcessInfo.processInfo.systemUptime - captured < 0.8 { recognized(match, spokenAt) }
                    level(power, captured, Double(count) / Double(rate))
                }
            }
        }
        tapped = true
        do {
            try engine.start()
        } catch {
            stop()
            throw error
        }
        lastInput = ProcessInfo.processInfo.systemUptime
        observer = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange,
                                                          object: engine, queue: .main) { [weak self] _ in
            guard self?.session == key else { return }
            changed()
        }
    }

    func stop() {
        session = UUID()
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        if tapped {
            engine.inputNode.removeTap(onBus: 0)
            tapped = false
        }
        engine.stop()
    }

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
}
