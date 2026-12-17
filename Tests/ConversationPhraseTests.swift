import AVFoundation

@main struct ConversationPhraseTests {
    static func main() throws {
        let detector = try Detector(model: URL(fileURLWithPath: ".build/model"),
                                    keywords: URL(fileURLWithPath: "Sources/keywords.txt"))
        let folder = URL(fileURLWithPath: ".build/conversation")
        let phrases: [String: Command] = ["openFlow": .openFlow, "closeFlow": .closeFlow,
                                          "keepListening": .keepListening, "done": .done]
        var hits = 0, controls = 0, failures = 0
        for url in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            where url.pathExtension == "aiff" {
            let name = url.deletingPathExtension().lastPathComponent
            let expected = phrases[String(name.split(separator: "-").last!)]
            let file = try AVAudioFile(forReading: url)
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: UInt32(file.length))!
            try file.read(into: buffer)
            let rate = Int(file.processingFormat.sampleRate)
            let speech = Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(file.length)))
            precondition(speech.count > rate / 4)
            for delay in [0.52, 1.0, 3.0] {
                let stream = try detector.makeStream()
                let input = Array(repeating: Float.zero, count: Int(Double(rate) * delay))
                    + speech + Array(repeating: 0, count: rate)
                var heard: [Command] = []
                let chunk = delay == 1.0 ? rate / 50 : 2048
                for i in stride(from: 0, to: input.count, by: chunk) {
                    stream.feed(Array(input[i..<min(i + chunk, input.count)]), rate: rate) { heard.append($0) }
                }
                if heard != [expected].compactMap({ $0 }) {
                    failures += 1
                    print("Unexpected recognition", name, delay, heard.map(\.rawValue))
                } else if expected == nil {
                    controls += 1
                } else {
                    hits += 1
                }
            }
        }
        print("Conversation phrases: \(hits) detected, \(controls) controls rejected, \(failures) failures.")
        if hits < 60 || controls < 195 || failures > 0 { exit(1) }

        let stream = try detector.makeStream()
        let quiet = [Float](repeating: 0, count: 2048)
        for _ in 0..<50 {
            stream.feed(quiet, rate: 48000) { _ in fatalError("Recognition in silence") }
        }
        precondition(stream.sleeping)
        stream.resetAfterPrompt()
        precondition(!stream.sleeping)
        stream.feed(quiet, rate: 48000) { _ in fatalError("Stale prompt recognition") }
        precondition(!stream.sleeping)
    }
}
