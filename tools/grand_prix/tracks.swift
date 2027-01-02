import Foundation

@main
struct TrackTests {
  static func main() throws {
    let id = UUID()
    for fixture in 0..<100 {
      let w = 2+fixture%50, h = 2+fixture*17%63
      var samples = [FloorSample(x:Int.max,z:1,height:.nan)]
      for x in 0..<w {
        for z in 0..<h where fixture%3 != 1 || x != w/2 || z == h/2 {
          samples.append(FloorSample(x:x,z:z,height:Double(x)*0.005))
        }
      }
      var previous = Set<[[Double]]>()
      for race in 0..<4 {
        let track = try TrackGenerationPipeline.generate(samples,round:race,track:id)
        let data = try JSONEncoder().encode(track)
        if let folder = ProcessInfo.processInfo.environment["GP_FIXTURES"] {
          try data.write(to:URL(fileURLWithPath:folder).appendingPathComponent(String(fixture*4+race)+".json"))
        }
        let decoded = try JSONDecoder().decode(TrackDescriptor.self,from:data)
        precondition(TrackValidator.valid(decoded) && previous.insert(track.line).inserted)
        let repeated = try TrackGenerationPipeline.generate(samples.reversed(),round:race,track:id)
        precondition(repeated.line == track.line)
      }
    }
    do { _ = try TrackGenerationPipeline.generate([],round:0,track:id); fatalError() }
    catch TrackGenerationPipeline.Failure.insufficientFloor {}
    print("400 circuits passed including 100 repeated room fixtures")
  }
}
