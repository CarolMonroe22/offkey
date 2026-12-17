import Foundation
@main struct Bench {
 static func main() throws {
    let detector = try Detector(model: URL(fileURLWithPath: ".build/model"), keywords: URL(fileURLWithPath: "Sources/keywords.txt"))
    let stream = try detector.makeStream()
    var rng: UInt32 = 42
    for phase in ["quiet","noise"] {
      let data: [Float] = (0..<4800).map { _ in rng = 1664525 &* rng &+ 1013904223; return (Float(rng)/Float(UInt32.max)-0.5)*(phase == "quiet" ? 0.0002 : 0.012) }
      let t = clock()
      for _ in 0..<1200 {
        stream.feed(data,rate:48000) { _ in fatalError("Unexpected action") }
      }
      print(phase, Double(clock()-t)/Double(CLOCKS_PER_SEC),"CPU seconds over 120 seconds of simulated audio",stream.sleeping)
    }
 }
}
