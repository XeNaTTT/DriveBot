import Foundation

@main
struct CampaignTests {
  @MainActor static func main() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at:directory) }
    func open() throws -> GrandPrixController { try GrandPrixController(directory:directory,vehicle:"compact") }
    var controller = try open()
    let id = controller.campaign.id
    precondition(Set(controller.campaign.drivers.map(\.vehicle)).count == 6)
    for race in 0..<4 {
      let track = controller.campaign.tracks[race]
      try controller.update { state in
        try state.advance(to:.arExploration)
        try state.complete(.phone)
        try state.reach(state.mission!)
      }
      controller = try open()
      precondition(controller.campaign.checkpoint == 1)
      try controller.update { state in
        while let objective = state.mission { try state.reach(objective) }
        precondition(state.phase == .arMission)
        for stage in GPBuild.allCases.dropFirst() { try state.processed(stage,track:track) }
        precondition(state.mission == .portal)
      }
      for _ in 0..<2 {
        controller = try open()
        try controller.update { state in
          for phase in [GPPhase.portalTransition,.raceLoading,.startGrid,.countdown,.racing] {
            try state.advance(to:phase)
          }
        }
      }
      let result = GPResult(track:track,times:[120000,121000,122000,123000,124000,race == 3 ? nil : 125000],
                            bestLap:39000,passes:3,driftMS:2000,pickups:2)
      try controller.update { try $0.finish(result) }
      controller = try open()
      do { try controller.update { try $0.finish(result) }; fatalError("duplicate") }
      catch GPError.invalidResult {}
      precondition(controller.campaign.history.count == race+1)
      try controller.update { try $0.advance(to:race == 3 ? .grandPrixFinished : .returnToAR) }
    }
    let table = controller.campaign.standings
    precondition(table.order.map(table.points) == [60,48,36,24,12,3])
    try controller.update { try $0.restart(vehicle:"sport") }
    controller = try open()
    let next = controller.campaign
    precondition(next.id != id && next.history.isEmpty && next.records.count == 4 && next.rewards.contains("gold"))
    func result(_ times: [Int?]) -> GPResult {
      GPResult(track:UUID(),times:times,bestLap:nil,passes:0,driftMS:0,pickups:0)
    }
    let win = result([100,110,120,130,140,150])
    let reverse = result([110,100,120,130,140,150])
    let latest = GrandPrixStandings(results:[win,reverse])
    precondition(latest.order[0] == 1)
    let faster = GrandPrixStandings(results:[win,result([109,100,120,130,140,150])])
    precondition(faster.order[0] == 0)
    let wins = GrandPrixStandings(results:[win,result([130,110,100,140,150,160])])
    precondition(wins.points(0) == wins.points(1) && wins.order.firstIndex(of:0)! < wins.order.firstIndex(of:1)!)
    let independent = try GrandPrixController(directory:directory.appendingPathComponent("second"),vehicle:"sport")
    precondition(independent.campaign.records.isEmpty && independent.campaign.id != next.id)
    print("Campaign passed")
  }
}
