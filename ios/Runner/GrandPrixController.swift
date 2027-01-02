import Foundation

// One controller per active slot. Publish changes only after the atomic write.
@MainActor
final class GrandPrixController {
  private let file: URL
  private(set) var campaign: GrandPrixCampaign

  #if os(iOS)
  static func garageTitle() throws -> String? {
    guard GrandPrixFeature.enabled else { return nil }
    let base = try FileManager.default.url(for:.applicationSupportDirectory, in:.userDomainMask,
                                           appropriateFor:nil, create:true)
    let file = base.appendingPathComponent(RRSlots.key("GrandPrix-v3")).appendingPathComponent("campaign.json")
    guard FileManager.default.fileExists(atPath:file.path) else { return "GRAND PRIX STARTEN" }
    var state = try JSONDecoder().decode(GrandPrixCampaign.self,from:Data(contentsOf:file))
    try state.recover()
    if state.history.count == 4 { return "NEUER GRAND PRIX" }
    return "GRAND PRIX · \(state.round+1)/4 · \(state.standings.points(0)) GP"
  }

  static func current(vehicle: String) throws -> GrandPrixController {
    let base = try FileManager.default.url(for:.applicationSupportDirectory, in:.userDomainMask,
                                           appropriateFor:nil, create:true)
    return try Self(directory:base.appendingPathComponent(RRSlots.key("GrandPrix-v3")),vehicle:vehicle)
  }
  #endif

  init(directory: URL, vehicle: String) throws {
    let fm = FileManager.default
    try fm.createDirectory(at:directory,withIntermediateDirectories:true)
    #if os(iOS)
    var folder = directory
    var flags = URLResourceValues()
    flags.isExcludedFromBackup = true
    try folder.setResourceValues(flags)
    #endif
    file = directory.appendingPathComponent("campaign.json")
    if fm.fileExists(atPath:file.path) {
      campaign = try JSONDecoder().decode(GrandPrixCampaign.self,from:Data(contentsOf:file))
      try campaign.recover()
    } else {
      campaign = GrandPrixCampaign(vehicle:vehicle)
      try update { _ in }
    }
  }

  func update(_ change: (inout GrandPrixCampaign) throws -> Void) throws {
    var next = campaign
    try change(&next)
    try JSONEncoder().encode(next).write(to:file,options:[.atomic,.completeFileProtection])
    campaign = next
  }
}

extension GrandPrixController {
  func payload(_ source: String, descriptor: TrackDescriptor) throws -> String {
    guard campaign.phase == .portalReady, descriptor.track == campaign.tracks[campaign.round],
          descriptor.round == campaign.round, TrackValidator.valid(descriptor),
          var map = try JSONSerialization.jsonObject(with:Data(source.utf8)) as? [String:Any]
      else { throw GPError.invalidState }
    let course = try JSONSerialization.jsonObject(with:JSONEncoder().encode(descriptor))
    map["grandPrix"] = ["track":course,"profiles":campaign.drivers.map(\.vehicle),
                        "paints":campaign.rewards.sorted()] as [String:Any]
    map.removeValue(forKey:"floorPhoto")
    if let surfaces = map["surfaces"] as? [[String:Any]] {
      map["surfaces"] = surfaces.map { $0.filter { $0.key != "photo" } }
    }
    let data = try JSONSerialization.data(withJSONObject:map)
    try update { try $0.advance(to:.portalTransition); try $0.advance(to:.raceLoading) }
    return String(decoding:data,as:UTF8.self)
  }

  var summary: String {
    let board = campaign.standings
    guard let last = campaign.history.last else { return "" }
    let final = campaign.history.count == 4
    let place = (board.order.firstIndex(of:0) ?? 5)+1
    let cup = ["GOLD","SILBER","BRONZE","4. Platz","5. Platz","6. Platz"][place-1]
    let title = GrandPrixCampaign.titles[campaign.history.count-1]
    let record = Double(campaign.records[title] ?? 0)/1000
    var rows = [final ? "GRAND PRIX   ·   "+cup : title+"   ·   Gesamtwertung"]
    rows.append(String(format:"Rang %d   %.2f s    Rekord %.2f s",last.rank(0),Double(last.times[0] ?? 0)/1000,record))
    for (index,id) in board.order.enumerated() {
      rows.append("\(index+1).   \(campaign.drivers[id].name)      +\(last.points(id)) GP      Σ \(board.points(id)) GP")
    }
    let laps = campaign.history.compactMap(\.bestLap)
    let drift = campaign.history.map(\.driftMS).max() ?? 0
    rows.append(String(format:"Runde %.2f s    Drift %.1f s    %d Items    %d Überholungen",
      Double(laps.min() ?? 0)/1000,Double(drift)/1000,campaign.history.reduce(0){$0+$1.pickups},
      campaign.history.reduce(0){$0+$1.passes}))
    rows.append("Prämie  $\(last.points(0)*100+(last.toll ?? 0)*50)")
    return rows.joined(separator:"\n")
  }

  func event(_ event: String, credit: (String,Int)->Void) throws {
    if event == "ready" {
      try update { try $0.advance(to:.startGrid); try $0.advance(to:.countdown) }
    } else if event == "gp:start" {
      try update { try $0.advance(to:.racing) }
    } else if event.hasPrefix("gp:finish:"), event.utf8.count<2048 {
      let result = try JSONDecoder().decode(GPResult.self,from:Data(event.dropFirst(10).utf8))
      try update { try $0.finish(result); try $0.advance(to:.results) }
      credit("gp-"+result.track.uuidString,100*result.points(0)+(result.toll ?? 0)*50)
    }
  }

}
