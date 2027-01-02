import Foundation

@main
struct BridgeHarness {
  @MainActor static func main() throws {
    let dir = URL(fileURLWithPath:CommandLine.arguments[1])
    let store = try GrandPrixController(directory:dir,vehicle:"offroad")
    if CommandLine.arguments[2] == "load" {
      let expectedRound = Int(CommandLine.arguments[3])!
      try store.update { state in
        if state.phase == .garage || state.phase == .returnToAR { try state.advance(to:.arExploration) }
        precondition(state.round == expectedRound)
        try state.complete(.phone)
        while let mission = state.mission { try state.reach(mission) }
        precondition(state.phase == .arMission)
      }
      var samples = [FloorSample]()
      for x in 0..<18 {
        for z in 0..<32 { samples.append(FloorSample(x:x,z:z,height:0)) }
      }
      let course = try TrackGenerationPipeline.generate(samples,round:expectedRound,track:store.campaign.tracks[expectedRound])
      try store.update { state in
        for stage in GPBuild.allCases.dropFirst() { try state.processed(stage,track:course.track) }
      }
      let payload = try store.payload(#"{"cells":[[0,0]],"surfaces":[{"photo":"private"}],"floorPhoto":"private"}"#,descriptor:course)
      precondition(!payload.contains("private"))
      try Data(payload.utf8).write(to:dir.appendingPathComponent("load.json"))
    } else {
      // Reopening after raceLoading recovers to portalReady. Re-enter with the same course.
      let data = try Data(contentsOf:dir.appendingPathComponent("load.json"))
      let map = try JSONSerialization.jsonObject(with:data) as! [String:Any]
      let gp = map["grandPrix"] as! [String:Any]
      let course = try JSONDecoder().decode(TrackDescriptor.self,from:JSONSerialization.data(withJSONObject:gp["track"]!))
      _ = try store.payload("{}",descriptor:course)
      let events = try String(contentsOf:dir.appendingPathComponent("events"),encoding:.utf8).split(separator:"\n").map(String.init)
      precondition(events.prefix(2) == ["ready","gp:start"] && events.last == "back")
      var credits = 0
      for event in events { try store.event(event) { _,_ in credits += 1 } }
      precondition(credits == 1 && store.campaign.phase == .results)
      do { try store.event(events.first { $0.hasPrefix("gp:finish:") }!) { _,_ in fatalError() }; fatalError("duplicate") }
      catch GPError.invalidResult {}
      print(store.summary)
      try store.update { try $0.advance(to:$0.history.count==4 ? .grandPrixFinished : .returnToAR) }
    }
  }
}
