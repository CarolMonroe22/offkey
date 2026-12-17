import Foundation

enum Command: String {
    case start, stop, sky, enter, openFlow, closeFlow, keepListening, done
    var phrase: String {
        switch self {
        case .start: return "Wispr Flow"
        case .stop: return "Stop Flow"
        case .sky: return "Open Skydive"
        case .enter: return "Enter"
        case .openFlow: return "Open Wispr Flow"
        case .closeFlow: return "Close Wispr Flow"
        case .keepListening: return "Keep listening"
        case .done: return "I'm done"
        }
    }
}

enum DetectorError: Error { case unavailable, stream }

/// All calls for a detector and its stream are serialized on the same worker queue.
final class Detector {
    private let spotter: OpaquePointer
    private let conversation: String

    init(model: URL, keywords: URL, score: Float = 1.1, threshold: Float = 0.25) throws {
        let suffix = "-epoch-12-avg-2-chunk-16-left-64.int8.onnx"
        let files = ["encoder", "decoder", "joiner"].map { model.appendingPathComponent($0 + suffix).path }
            + [model.appendingPathComponent("tokens.txt").path, keywords.path]
        guard files.allSatisfy(FileManager.default.isReadableFile(atPath:)) else { throw DetectorError.unavailable }
        let owned = (files + ["cpu"]).map { strdup($0) }
        defer { owned.forEach { free($0) } }
        var config = SherpaOnnxKeywordSpotterConfig()
        config.feat_config.sample_rate = 16000
        config.feat_config.feature_dim = 80
        config.model_config.transducer.encoder = UnsafePointer(owned[0])
        config.model_config.transducer.decoder = UnsafePointer(owned[1])
        config.model_config.transducer.joiner = UnsafePointer(owned[2])
        config.model_config.tokens = UnsafePointer(owned[3])
        config.keywords_file = UnsafePointer(owned[4])
        config.model_config.provider = UnsafePointer(owned[5])
        config.model_config.num_threads = 1
        config.max_active_paths = 8
        config.num_trailing_blanks = 2
        config.keywords_score = score
        config.keywords_threshold = threshold
        // Keep the original decoding context for Return. Adding conversational
        // phrases to its search graph can make "Enterprise" trigger a send.
        let lines = try String(contentsOf: keywords, encoding: .utf8).split(separator: "\n")
        let base = lines.filter { $0.hasSuffix("@start") || $0.hasSuffix("@stop") || $0.hasSuffix("@sky") }
        conversation = lines.filter { !base.contains($0) }.joined(separator: "/")
        let context = base.joined(separator: "\n") + "\n"
        let created = context.withCString { buffer in
            config.keywords_file = nil
            config.keywords_buf = buffer
            config.keywords_buf_size = Int32(context.utf8.count)
            return SherpaOnnxCreateKeywordSpotter(&config)
        }
        guard let value = created else { throw DetectorError.unavailable }
        spotter = value
    }

    deinit { SherpaOnnxDestroyKeywordSpotter(spotter) }

    private func newStream(enter: Bool) -> OpaquePointer? {
        if !enter {
            if conversation.isEmpty { return SherpaOnnxCreateKeywordStream(spotter) }
            return SherpaOnnxCreateKeywordStreamWithKeywords(spotter, conversation)
        }
        // "Inter" competes acoustically but is deliberately not an action.
        let words = "▁EN TER :0.9 #0.10 @enter/▁IN TER :1.15 #0.1 @ignore/▁C ENT ER :1.2 #0.12 @ignore"
        return SherpaOnnxCreateKeywordStreamWithKeywords(spotter, words)
    }

    func makeStream(enter: Bool = false) throws -> Stream {
        guard let value = newStream(enter: enter) else { throw DetectorError.stream }
        return Stream(detector: self, stream: value, enter: enter)
    }

    /// Short words depend heavily on their position within a decoding block.
    /// During the short post-dictation window, require two distinct alignments
    /// of the same model to agree. The normal listener has no Return keyword.
    final class EnterListener {
        // Leading silence in 20 ms frames. Cover the timings of short,
        // isolated pronunciations without lowering the two-vote threshold.
        private static let offsets = [25, 27, 30, 31, 32]
        private let streams: [Stream]
        private var primed = false
        private(set) var quietDuration = 0.0
        private var elapsed = 0.0
        private var votes = [Int: Double]()

        init(detector: Detector) throws {
            streams = try Self.offsets.map { _ in try detector.makeStream(enter: true) }
        }

        func feed(_ samples: [Float], rate: Int) -> Bool {
            let power = samples.reduce(Float.zero) { $0 + $1 * $1 } / Float(max(1, samples.count))
            quietDuration = power < 0.000001 ? quietDuration + Double(samples.count) / Double(rate) : 0
            if quietDuration >= 1.5 {
                if primed {
                    primed = false
                    votes.removeAll()
                    streams.forEach { $0.restart() }
                }
                return false
            }
            if !primed {
                guard power >= 0.000001 else { return false }
                primed = true
                for (i, stream) in streams.enumerated() {
                    stream.feed(Array(repeating: 0, count: rate * Self.offsets[i] / 50), rate: rate) { _ in }
                }
            }
            elapsed += Double(samples.count) / Double(rate)
            votes = votes.filter { elapsed - $0.value < 0.42 }
            for (i, stream) in streams.enumerated() {
                stream.feed(samples, rate: rate) { if $0 == .enter { votes[i] = elapsed } }
            }
            if votes.count < 2 { return false }
            votes.removeAll()
            return true
        }
    }

    final class Stream {
        private let detector: Detector
        private var stream: OpaquePointer
        private let enter: Bool
        private var elapsed = 0.0
        private var chunksDecoded = 0
        private var levels: [(time: Double, power: Float)] = []
        private var quietSamples = 0
        private var leadIn: [[Float]] = []
        private var leadInCount = 0
        private(set) var sleeping = false
        private var pending: (command: Command, first: Double, last: Double)?

        fileprivate init(detector: Detector, stream: OpaquePointer, enter: Bool) {
            self.enter = enter
            self.detector = detector
            self.stream = stream
        }

        deinit { SherpaOnnxDestroyOnlineStream(stream) }

        // Compare short windows around the keyword against its own volume.
        // A name embedded in a longer sentence should not launch an application.
        private func isolated(command: Command, first: Double, last: Double) -> Bool {
            func peak(_ from: Double, _ to: Double) -> Float {
                levels.lazy.filter { $0.time >= from && $0.time < to }.map(\.power).max() ?? 0
            }
            let voice = peak(first - 0.14, last + 0.10)
            let limit = max(0.000001, voice * 0.025)
            let before = peak(first - 0.62, first - 0.35)
            let after = peak(last + 0.25, last + 0.41)
            // A stop is part of the same utterance as the dictation.
            // Still require an ending, so mentions mid-sentence are ignored.
            return voice > 0 && (command == .stop || before < limit) && after < limit
        }

        fileprivate func restart() {
            guard let next = detector.newStream(enter: enter) else { return }
            SherpaOnnxDestroyOnlineStream(stream)
            stream = next
            elapsed = 0
            chunksDecoded = 0
            levels.removeAll(keepingCapacity: true)
            pending = nil
        }

        // Never bridge a spoken check-in with audio from either side of it.
        // Call on the same serial worker queue as feed().
        func resetAfterPrompt() {
            restart()
            quietSamples = 0
            leadIn.removeAll(keepingCapacity: true)
            leadInCount = 0
            sleeping = false
        }

        func feed(_ samples: [Float], rate: Int, onMatch: (Command) -> Void) {
            guard rate > 0, !samples.isEmpty else { return }
            if enter {
                decode(samples, rate: rate, onMatch: onMatch)
                return
            }
            // In a quiet room only monitor input level. Hold a short lead-in
            // in RAM so even a soft first syllable reaches the detector.
            let power = samples.reduce(Float.zero) { $0 + $1 * $1 } / Float(samples.count)
            if power < 0.000001 {
                quietSamples += samples.count
                if quietSamples >= 2 * rate && pending == nil {
                    if !sleeping { restart(); sleeping = true }
                    leadIn.append(samples)
                    leadInCount += samples.count
                    while let head = leadIn.first, leadInCount - head.count >= rate / 2 {
                        leadInCount -= leadIn.removeFirst().count
                    }
                    return
                }
            } else {
                quietSamples = 0
                if sleeping {
                    sleeping = false
                    for buffer in leadIn { decode(buffer, rate: rate, onMatch: onMatch) }
                    leadIn.removeAll(keepingCapacity: true)
                    leadInCount = 0
                }
            }
            decode(samples, rate: rate, onMatch: onMatch)
        }

        private func decode(_ samples: [Float], rate: Int, onMatch: (Command) -> Void) {
            let spotter = detector.spotter
            let step = max(rate / 50, 1)
            for i in stride(from: 0, to: samples.count, by: step) {
                let chunk = samples[i..<min(samples.count, i+step)]
                let power = chunk.reduce(Float.zero) { $0 + $1 * $1 } / Float(chunk.count)
                let duration = Double(chunk.count) / Double(rate)
                levels.append((elapsed + duration / 2, power))
                elapsed += duration
            }
            if levels.count > 250 { levels.removeFirst(levels.count - 250) }

            SherpaOnnxOnlineStreamAcceptWaveform(stream, Int32(rate), samples, Int32(samples.count))
            while pending == nil && SherpaOnnxIsKeywordStreamReady(spotter, stream) == 1 {
                SherpaOnnxDecodeKeywordStream(spotter, stream)
                chunksDecoded += 1
                guard let result = SherpaOnnxGetKeywordResult(spotter, stream) else { continue }
                defer { SherpaOnnxDestroyKeywordResult(result) }
                let value = result.pointee
                guard value.count > 0, let times = value.timestamps, let text = value.keyword,
                      let command = Command(rawValue: String(cString: text)) else { continue }
                // This model emits eight 40 ms frames per decode and fires on
                // the third blank. Sherpa silently restarts its relative frame
                // clock after long pauses. Anchor to our own chunk count.
                let last = Double(times[Int(value.count) - 1])
                let triggerFrame = Int((last / 0.04).rounded()) + 3
                let base = Double(max(0, chunksDecoded - 1 - triggerFrame / 8)) * 0.32
                pending = (command, base + Double(times[0]), base + last)
            }
            if let match = pending, elapsed >= match.last + 0.41 {
                let accepted = isolated(command: match.command, first: match.first, last: match.last)
                // When rejecting a stop, preserve the stream. It may contain
                // the next word, e.g. a second "Stop Flow" immediately after the first.
                if match.command == .stop && !accepted {
                    pending = nil
                } else {
                    restart()
                }
                if accepted { onMatch(match.command) }
            } else if elapsed >= 600 && pending == nil && levels.suffix(15).allSatisfy({ $0.power < 0.00001 }) {
                // Periodically release the native stream during quiet intervals.
                restart()
            }
        }
    }
}
