import AVFoundation

@main struct DetectorTests {
    static func main() throws {
        let detector = try Detector(model: URL(fileURLWithPath: ".build/model"),
                                    keywords: URL(fileURLWithPath: "Sources/keywords.txt"))
        let folder = URL(fileURLWithPath: ".build/samples")
        let voices = ["Daniel", "Karen", "Moira", "Tessa", "Samantha"]
        let positives: [(String, Command?)] = [("start", .start), ("sky", .sky), ("sky2", .sky), ("stop", .stop)]
        let cases = positives + (1...12).map { ("no\($0)", nil) }
        var failures = 0, hits = 0, negatives = 0
        for voice in voices {
            for (sample, target) in cases {
                let file = try AVAudioFile(forReading: folder.appendingPathComponent("\(voice)-\(sample).aiff"))
                let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: UInt32(file.length))!
                try file.read(into: buffer)
                let rate = Int(file.processingFormat.sampleRate)
                let speech = Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(file.length)))
                precondition(speech.count > rate/4)
                for offset in [1.0, 0.52, 1.24, 1.79, 8.32] {
                    let stream = try detector.makeStream()
                    let input = Array(repeating: Float.zero, count: Int(Double(rate)*offset)) + speech
                        + Array(repeating: 0, count: rate)
                    var matches: [Command] = []
                    let chunk = offset == 1 ? rate/50 : rate/10
                    for i in stride(from: 0, to: input.count, by: chunk) {
                        stream.feed(Array(input[i..<min(i+chunk, input.count)]), rate: rate) { matches.append($0) }
                    }
                    if matches != [target].compactMap({ $0 }) {
                        failures += 1
                        print("Failed \(voice) \(sample) \(offset) → \(matches.map { $0.rawValue })")
                    } else if target != nil { hits += 1 } else { negatives += 1 }
                }
            }
        }
        let standby = try detector.makeStream()
        let silence = Array(repeating: Float.zero, count: 4800)
        for _ in 0..<600 {
            standby.feed(silence, rate: 48000) { _ in fatalError("Unexpected activation in silence") }
        }
        precondition(standby.sleeping)
        print("Positive matches \(hits), correct rejections \(negatives), failures \(failures).")
        if failures > 0 { exit(1) }
    }
}
