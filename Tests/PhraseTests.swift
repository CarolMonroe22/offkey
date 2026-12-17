import AVFoundation

@main struct PhraseTests {
    static func main() throws {
        let detector = try Detector(model: URL(fileURLWithPath: ".build/model"),
                                    keywords: URL(fileURLWithPath: "Sources/keywords.txt"))
        var failures = 0
        var total = 0
        let dir = URL(fileURLWithPath: ".build/phrases")
        for url in try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            where url.pathExtension == "aiff" {
            let tag = url.deletingPathExtension().lastPathComponent.split(separator: "-").last
            let expected: [Command] = tag == "sky" ? [.sky] : tag == "mention" ? [] : [.stop]
            let a = try AVAudioFile(forReading: url)
            let buffer = AVAudioPCMBuffer(pcmFormat: a.processingFormat, frameCapacity: UInt32(a.length))!
            try a.read(into: buffer)
            let rate = Int(a.processingFormat.sampleRate)
            precondition(a.length > rate / 4)
            let silence = Array(repeating: Float.zero, count: rate)
            let speech = Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(a.length)))
            let audio = silence + speech + silence
            let stream = try detector.makeStream()
            var commands: [Command] = []
            for start in stride(from: 0, to: audio.count, by: rate/50) {
                stream.feed(Array(audio[start..<min(start + rate/50, audio.count)]), rate: rate) { commands.append($0) }
            }
            total += 1
            if commands != expected {
                failures += 1
                print("Unexpected response for", url.lastPathComponent, commands)
            }
        }
        print("Phrase test failures \(failures) of \(total)")
        precondition(total >= 26 && failures == 0)
    }
}
