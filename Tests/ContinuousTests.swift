import AVFoundation
@main struct ContinuousTests {
    static func main() throws {
        let d = try Detector(model: URL(fileURLWithPath: ".build/model"), keywords: URL(fileURLWithPath: "Sources/keywords.txt"))
        var failures = 0
        for voice in ["Samantha", "Tessa", "Karen", "Moira", "Daniel"] {
            for rate in [16000, 44100, 48000] {
                let rng: [Float] = (0..<rate).map { Float(sin(2 * Double.pi * Double($0) / Double(rate) * 60)) * 0.0003 }
                let stream = try d.makeStream()
                var input: [Float] = rng + rng + rng
                for sample in ["start", "no5", "no8", "stop", "sky2"] {
                   let file = try AVAudioFile(forReading: URL(fileURLWithPath:".build/samples/\(voice)-\(sample).aiff"))
                   let buffer = AVAudioPCMBuffer(pcmFormat:file.processingFormat,frameCapacity:UInt32(file.length))!
                   try file.read(into:buffer)
                   let samples = buffer.floatChannelData![0]
                   let ratio = file.processingFormat.sampleRate / Double(rate)
                   for i in 0..<Int(Double(file.length-1)/ratio) {
                       let index = Double(i) * ratio
                       let lo = Int(index)
                       let f = Float(index - Double(lo))
                       input.append((samples[lo] * (1-f) + samples[lo+1] * f)*0.25 + rng[i%rate])
                   }
                   input += rng
                }
                var found: [Command] = []
                for i in stride(from:0,to:input.count,by:2048) {
                   stream.feed(Array(input[i..<min(i+2048,input.count)]),rate:rate) { found.append($0) }
                }
                if found != [.start, .stop, .sky] {
                    print(voice, rate, found.map { $0.rawValue })
                    failures += 1
                }
            }
        }
        print("Continuous input failures \(failures) of 15")
        if failures > 0 { exit(1) }
    }
}
