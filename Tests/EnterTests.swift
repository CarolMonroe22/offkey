import AVFoundation
@main struct EnterTests {
    static func main() throws {
        let model = try Detector(model: URL(fileURLWithPath: ".build/model"),
                                 keywords: URL(fileURLWithPath: "Sources/keywords.txt"))
        let folder = URL(fileURLWithPath: ".build/enter/samples")
        var hits = 0, falseHits = 0, total = 0, controls = 0
        var immediateHits = 0, extraControls = 0
        for url in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            where url.pathExtension == "aiff" {
            let audio = try AVAudioFile(forReading: url)
            let b = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: UInt32(audio.length))!
            try audio.read(into: b)
            let rate = Int(audio.processingFormat.sampleRate)
            let speech = Array(UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(audio.length)))
            let positive = url.lastPathComponent.hasSuffix("-enter.aiff")
            for offset in [0.1, 1.0, 2.3] {
                let listener = try Detector.EnterListener(detector: model)
                let samples = Array(repeating: Float.zero, count: Int(Double(rate) * offset)) + speech + Array(repeating: 0, count: rate)
                var heard = false
                for i in stride(from: 0, to: samples.count, by: 2048) {
                    let end = min(i+2048, samples.count)
                    if listener.feed(Array(samples[i..<end]), rate: rate) {
                        heard = true
                        if positive {
                            let now = Double(end) / Double(rate)
                            let field = Insertion(selection: NSRange(location: 2, length: 0), length: 2)
                            var token = ReturnGate(position: field, inserted: NSRange(location: 0, length: 2),
                                                   tail: "Hi", now: 0)
                            precondition(ReturnGate.take(&token, field: field, tail: "Hi", now: now,
                                                         spokenAt: now - listener.quietDuration))
                        }
                        break
                    }
                }
                if heard != positive { print(url.lastPathComponent, offset, heard) }
                if positive { total += 1; hits += heard ? 1 : 0 }
                else { controls += 1; falseHits += heard ? 1 : 0 }
                if positive && offset == 0.1 && heard { immediateHits += 1 }
            }
            // These words can sound like Enter at a different input rate or
            // buffer boundary. Render them in memory, never through a speaker.
            let name = url.lastPathComponent
            if ["Daniel-no10.aiff", "Samantha-no10.aiff", "Moira-no2.aiff", "Tessa-no8.aiff"].contains(name) {
                for micRate in [44100, 48000] {
                    let ratio = Double(rate) / Double(micRate)
                    var input: [Float] = []
                    for i in 0..<Int(Double(speech.count - 1) / ratio) {
                        let sample = Double(i) * ratio
                        let index = Int(sample)
                        let f = Float(sample - Double(index))
                        input.append((speech[index] * (1 - f) + speech[index + 1] * f) * 0.25)
                    }
                    for padding in [0, 511, 1023, 1535] {
                        let listener = try Detector.EnterListener(detector: model)
                        let samples = Array(repeating: Float.zero, count: padding) + input +
                            Array(repeating: 0, count: micRate)
                        for i in stride(from: 0, to: samples.count, by: 2048) {
                            let chunk = Array(samples[i..<min(i+2048, samples.count)])
                            precondition(!listener.feed(chunk, rate: micRate), "False Enter: \(name) at \(micRate), offset \(padding)")
                        }
                        extraControls += 1
                    }
                }
            }
        }
        print("Enter hits \(hits)/\(total), false triggers \(falseHits)/\(controls)")
        print("Immediate Enter hits \(immediateHits)/5. Additional microphone-rate controls passed: \(extraControls)")
        if falseHits > 0 || controls < 150 || total < 15 || hits < 14 || immediateHits < 4 || extraControls != 32 { exit(1) }
    }
}
