import Foundation

enum GrandPrixFeature {
  static var enabled: Bool { (UserDefaults.standard.object(forKey: "roomRalley.grandPrix.v3") as? Bool) ?? true }
}

enum GPPhase: String, Codable {
  case garage, arExploration, arMission, portalReady, portalTransition
  case raceLoading, startGrid, countdown, racing, raceFinished, results, returnToAR, grandPrixFinished
}

enum GPBuild: String, Codable, CaseIterable {
  case awaitingScan, reconstruction, trackGenerating, geometry, textures, collisions, trackValidating, saved
}

enum GPError: Error { case invalidState, invalidResult, invalidSave }

struct MissionSequenceDirector {
  enum Step: String, Codable { case phone, survey, taxi, delivery, transport, portal }
  static let chains: [[Step]] = [
    [.phone,.survey,.transport,.portal],
    [.phone,.taxi,.survey,.portal],
    [.phone,.survey,.delivery,.taxi,.portal],
    [.phone,.transport,.survey,.delivery,.portal]
  ]
}

struct GPDriver: Codable, Equatable {
  let name, vehicle, color, style: String
  static func grid(_ vehicle: String) -> [Self] {
    let campers = ["sport","offroad","compact"]
    let cars = [campers.contains(vehicle) ? vehicle : campers[0]] +
      campers.filter { $0 != vehicle }.prefix(2) + ["sedan","pickup","convertible"]
    let names = ["Du","Luz","Rio","Mika","Nico","Sol"]
    let colors = ["ffffff","ff5062","34e8de","fed541","854dff","53dc74"]
    let styles = ["player","attack","precision","defense","stunt","strategy"]
    return names.indices.map { Self(name:names[$0],vehicle:cars[$0],color:colors[$0],style:styles[$0]) }
  }
}

struct GPResult: Codable {
  let track: UUID
  // Indexed by driver. Missing times represent DNF.
  let times: [Int?]
  let bestLap: Int?
  var toll: Int? = nil
  let passes, driftMS, pickups: Int
  var valid: Bool {
    (0...3).contains(toll ?? 0) && times.count == 6 && times.allSatisfy { ($0 ?? 1) > 0 && ($0 ?? 1) <= 86_400_000 } &&
      [passes,driftMS,pickups].allSatisfy { (0...86_400_000).contains($0) } &&
      (bestLap.map { $0 > 0 && $0 <= (times.first.flatMap { $0 } ?? 0) } ?? true)
  }
  func rank(_ driver: Int) -> Int {
    guard let time = times[driver] else { return 7 }
    return 1 + times.indices.filter { i in
      guard let other = times[i] else { return false }
      return other < time || (other == time && i < driver)
    }.count
  }
  func points(_ driver: Int) -> Int { [15,12,9,6,3,1,0][rank(driver)-1] }
}

struct GrandPrixStandings {
  let results: [GPResult]
  func points(_ id: Int) -> Int { results.reduce(0) { $0 + $1.points(id) } }
  var order: [Int] {
    (0..<6).sorted { a,b in
      if points(a) != points(b) { return points(a) > points(b) }
      for place in 1...3 {
        let x = results.filter { $0.rank(a) == place }.count
        let y = results.filter { $0.rank(b) == place }.count
        if x != y { return x > y }
      }
      let x = results.compactMap { $0.times[a] }, y = results.compactMap { $0.times[b] }
      if x.count == y.count && x.reduce(0,+) != y.reduce(0,+) { return x.reduce(0,+) < y.reduce(0,+) }
      if let last = results.last, last.rank(a) != last.rank(b) { return last.rank(a) < last.rank(b) }
      return a < b
    }
  }
}

struct GrandPrixCampaign: Codable {
  static let titles = ["Sunset Circuit","Downtown Rush","Midnight Heights","Paradise Finale"]
  private(set) var version = 3
  private(set) var id = UUID()
  private(set) var tracks = (0..<4).map { _ in UUID() }
  private(set) var drivers: [GPDriver]
  private(set) var phase = GPPhase.garage
  private(set) var build = GPBuild.awaitingScan
  private(set) var step = 0
  private(set) var checkpoint: Int? = nil
  private(set) var history = [GPResult]()
  private(set) var records = [String:Int]()
  private(set) var rewards = Set<String>()
  var standings: GrandPrixStandings { GrandPrixStandings(results: history) }
  var round: Int { min(3, history.count) }
  var chain: [MissionSequenceDirector.Step] { MissionSequenceDirector.chains[round] }
  var mission: MissionSequenceDirector.Step? {
    if phase == .portalReady { return .portal }
    guard [.arExploration,.arMission].contains(phase), step < chain.count-1 else { return nil }
    return chain[step]
  }
  init(vehicle: String) { drivers = GPDriver.grid(vehicle) }

  mutating func select(vehicle: String) throws {
    guard [.garage,.arExploration,.arMission,.portalReady].contains(phase) else { throw GPError.invalidState }
    drivers = GPDriver.grid(vehicle)
  }

  mutating func advance(to next: GPPhase) throws {
    switch (phase,next) {
    case (.garage,.arExploration), (.returnToAR,.arExploration),
         (.portalReady,.portalTransition), (.portalTransition,.raceLoading),
         (.raceLoading,.startGrid), (.startGrid,.countdown), (.countdown,.racing),
         (.raceFinished,.results): break
    case (.results,.returnToAR) where history.count < 4: break
    case (.results,.grandPrixFinished) where history.count == 4: break
    default: throw GPError.invalidState
    }
    phase = next
  }

  mutating func reach(_ objective: MissionSequenceDirector.Step) throws {
    guard objective == mission, objective != .phone, objective != .portal else { throw GPError.invalidState }
    let next = (checkpoint ?? 0)+1
    if next == (objective == .survey ? 3 : 2) { try complete(objective) }
    else { checkpoint = next }
  }

  mutating func complete(_ objective: MissionSequenceDirector.Step) throws {
    guard mission == objective, objective != .portal else { throw GPError.invalidState }
    checkpoint = nil
    step += 1
    phase = .arMission
    unlock()
  }

  mutating func processed(_ stage: GPBuild, track: UUID) throws {
    let stages = GPBuild.allCases
    guard [.arExploration,.arMission].contains(phase), track == tracks[round],
          let i = stages.firstIndex(of:build), stages.dropFirst(i+1).first == stage else {
      throw GPError.invalidState
    }
    build = stage
    unlock()
  }

  private mutating func unlock() {
    if build == .saved && step == chain.count-1 { phase = .portalReady }
  }

  mutating func finish(_ result: GPResult) throws {
    guard phase == .racing, history.count < 4, result.track == tracks[round], result.valid else {
      throw GPError.invalidResult
    }
    let title = Self.titles[round]
    if let time = result.times[0] { records[title] = min(records[title] ?? time,time) }
    history.append(result)
    if history.count == 4, let rank = standings.order.firstIndex(of:0), rank < 3 {
      rewards.insert(["gold","silver","bronze"][rank])
    }
    phase = .raceFinished
    step = 0
    build = .awaitingScan
  }

  mutating func restart(vehicle: String) throws {
    guard phase == .grandPrixFinished else { throw GPError.invalidState }
    var next = Self(vehicle:vehicle)
    next.records = records
    next.rewards = rewards
    self = next
  }

  mutating func recover() throws {
    guard version == 3, tracks.count == 4, Set(tracks).count == 4, drivers.count == 6,
          drivers == GPDriver.grid(drivers[0].vehicle), history.count <= 4,
          history.enumerated().allSatisfy({ $0.element.valid && $0.element.track == tracks[$0.offset] }),
          chain.indices.contains(step), (0...(chain[step] == .survey ? 2 : 1)).contains(checkpoint ?? 0), history.count < 4 || [.raceFinished,.results,.grandPrixFinished].contains(phase)
    else { throw GPError.invalidSave }
    if [.portalTransition,.raceLoading,.startGrid,.countdown,.racing].contains(phase) { phase = .portalReady }
    if phase == .portalReady && (build != .saved || step != chain.count-1) { throw GPError.invalidSave }
    if phase == .raceFinished { phase = .results }
  }
}
