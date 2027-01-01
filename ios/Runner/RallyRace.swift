import DriveBotJolt
import ARKit
import RealityKit
import AudioToolbox

struct RallyCourse {
  typealias Point = SIMD3<Float>
  let start: Point
  let gates: [Point]
  let normals: [Point]
  var gateHalfWidths: [Float] = []
  static let gateHalfWidth: Float = 0.092
  static let gateHeight: Float = 0.078

  func halfWidth(at index: Int) -> Float {
    gateHalfWidths.indices.contains(index) ? gateHalfWidths[index] : Self.gateHalfWidth
  }

  // Check both feet, the full span and runout on each side of the gate.
  static func fitsGate(at center: Point, normal: Point, halfWidth: Float,
                       map: RallyFloorMap, clear: (Point) -> Bool) -> Bool {
    let side = Point(normal.z,0,-normal.x)
    for depth: Float in [-0.04,0,0.04] {
      let middle = center + normal * depth
      for offset in -4...4 {
        let p = middle + side * ((halfWidth + 0.004) * Float(offset) / 4)
        if !map.covers(p,radius:0.022) || !clear(p) { return false }
      }
    }
    return true
  }
  func gridPosition(_ lane: Int) -> Point {
    let n = normals[0]
    guard lane != 0 else { return start }
    // Leave the central approach and the entire launch ahead of the player clear.
    let row: Float = abs(lane) == 2 ? -0.088 : -0.018
    let side: Float = lane < 0 ? -0.053 : 0.053
    return start+Point(n.z,0,-n.x)*side+n*row
  }
  // Two parallel files. Keep the outside cars behind their respective leaders.
  static let lanes = [-2,-1,1,2]
  func launchTarget(lane:Int) -> Point {
    let n = normals[0], side = Point(n.z,0,-n.x)
    let offset: Float = lane < 0 ? -0.053 : 0.053
    return start + side * offset + n * 0.15
  }
  // A plane can shift after staging. Keep the local flatness test strict.
  func supports(_ p: Point, radius: Float, map: RallyFloorMap) -> Bool {
    guard abs(p.x) < 1000, abs(p.z) < 1000,
          let y = map.floor(RallyCell(p)), abs(y-start.y) < 0.015 else { return false }
    return map.covers([p.x,y,p.z],radius:radius)
  }
  var launchLane: [Point] {
    [Float(0.045),0.085,0.125].map { start + normals[0] * $0 }
  }

  func gridIsClear(_ clear: (Point)->Bool) -> Bool {
    let n = normals[0], right = Point(n.z,0,-n.x)
    guard launchLane.allSatisfy({ center in
      [Float(-0.02),0,0.02].allSatisfy { clear(center + right * $0) }
    }) else { return false }
    for lane in [-1,1] {
      let target = launchTarget(lane:lane)
      for depth: Float in [0,0.04,0.08,0.12] {
        let p = target - n*depth
        for side: Float in [-0.016,0,0.016] where !clear(p+right*side) { return false }
      }
    }
    return (-2...2).allSatisfy { lane in
      let center = gridPosition(lane)
      return [Float(-0.029),0,0.029].allSatisfy { longitudinal in
        [Float(-0.016),0,0.016].allSatisfy { lateral in clear(center+n*longitudinal+right*lateral) }
      }
    }
  }
  var key: String {
    ([start]+gates).map { let c = RallyCell($0); return "\(c.x),\(c.z)" }.joined(separator:";")
  }
  static func plan(near car: Point, map: RallyFloorMap, clear: (Point)->Bool) -> Self? {
    guard [car.x,car.y,car.z].allSatisfy({ $0.isFinite && abs($0)<1000 }) else { return nil }
    let origin = RallyCell(car)
    var shorter: Self?
    func pass(_ p: Point) -> Bool {
      map.covers(p,radius:0.048) && clear(p) &&
        [Point(0.04,0,0),Point(-0.04,0,0),Point(0,0,0.04),Point(0,0,-0.04)].allSatisfy { clear(p+$0) }
    }
    for (dx,dz) in [(2,0),(-2,0),(0,2),(0,-2),(3,2),(-3,-2)] {
      let cell = origin.offset(dx,dz)
      guard let y = map.floor(cell) else { continue }
      let start = cell.point(y)
      guard pass(start),
        RallyFloorMap.validStrip([[car.x,y,car.z],start],clear:{ map.covers($0,radius:0.022) && clear($0) }) else { continue }
      var gates: [Point] = [], normals: [Point] = [], cursor = start
      var widths: [Float] = []
      for i in 0..<12 {
        let directions = [Point(0,0,1),Point(1,0,0),Point(0,0,-1),Point(-1,0,0)]
        var chosen: (Point,Point,Float)?
        // Try every legal direction before shortening the next leg.
        for distance: Float in [0.72,0.56,0.40,0.32] {
          for k in 0..<4 {
            let n = directions[(i+k+Int(cell.seed%4))%4]
            if let previous = normals.last, simd_dot(n,previous) < -0.9 { continue }
            let end = cursor+n*distance
            guard simd_distance(start,end) >= 0.30,
              !gates.contains(where:{ simd_distance($0,end)<0.30 }),
              RallyFloorMap.validStrip([cursor,end],clear:pass),
              let width = [Self.gateHalfWidth,0.062].first(where: {
                fitsGate(at:end,normal:n,halfWidth:$0,map:map,clear:clear)
              }) else { continue }
            chosen = (end,n,width)
            break
          }
          if chosen != nil { break }
        }
        guard let (end,n,width) = chosen else { break }
        widths.append(width)
        gates.append(end)
        normals.append(n)
        cursor = end
      }
      if gates.count >= 2 {
        let candidate = Self(start:start,gates:gates,normals:normals,gateHalfWidths:widths)
        guard candidate.gridIsClear({ map.covers($0,radius:0.006) && clear($0) }) else { continue }
        if gates.count >= 8 { return candidate }
        if gates.count > (shorter?.gates.count ?? 0) { shorter = candidate }
      }
    }
    return shorter
  }
  func crossed(_ index: Int, from a: Point, to b: Point) -> Bool {
    crossingFraction(index,from:a,to:b) >= 0
  }
  func crossingFraction(_ index: Int, from a: Point, to b: Point, carHalfWidth: Float = 0.013) -> Float {
    let n = normals[index], center = gates[index]
    let da = simd_dot(a-center,n), db = simd_dot(b-center,n)
    let across = Point(n.z,0,-n.x)
    return rrGateFraction(da,db,simd_dot(a-center,across),simd_dot(b-center,across),
      a.y-center.y,b.y-center.y,halfWidth(at:index),Self.gateHeight,carHalfWidth)
  }
}

struct RaceDriverInput {
  let id: UUID
  let spawn: SIMD3<Float>
  let heading: Float
  let profile: String
  var throttle: Float = 0
  var steer: Float = 0
  var brake: Float = 1

  mutating func pedals(gas:Float, braking:Float, dt:Float) {
    // Release the grid brake before feeding torque to Jolt, including on the first tick.
    if gas != 0 && braking == 0 {
      brake = 0
      throttle = RallyRaceDriver.approach(throttle,gas,rate:3.5,dt:dt)
    } else {
      throttle = 0
      brake = RallyRaceDriver.approach(brake,braking,rate:7,dt:dt)
    }
  }
}

@preconcurrency @MainActor
final class RallyRace: NSObject {
  typealias Point = SIMD3<Float>
  private enum Phase { case waiting, countdown, running, results }
  private var phase = Phase.waiting { didSet { if phase != oldValue { RallyLog.record("Rennen \(phase) phys_footprintMiB=\(RallyLog.memoryMB)") } } }
  private var course: RallyCourse?
  private var anchor: AnchorEntity?
  private var lamps: [ModelEntity] = []
  private let planner = DispatchQueue(label:"de.drivebot.rally.race-planning",qos:.utility)
  private var planSerial = 0, rankSerial = 0
  var diagnosticProgress: String {
    let moving = cars.filter { $0.speed > 0.01 }.count
    let driving = commands.filter { $0.throttle > 0 && $0.brake == 0 }.count
    let clear = drivers.filter { $0.clear }.count
    let routes = drivers.filter { $0.waypoint != nil }.count
    return "race=\(phase) checkpoint=\(progress[0])/\(course?.gates.count ?? 0) rivals=\(cars.count) routes=\(routes) clear=\(clear) gas=\(driving) moving=\(moving) poses=\(opponentPoses)"
  }
  private var opponentPoses = 0
  var diagnosticJobs: Set<String> {
    var jobs = Set<String>()
    if planning { jobs.insert("NPC-course-\(planSerial)") }
    if rankingPending { jobs.insert("NPC-ranking-\(rankSerial)") }
    return jobs
  }
  private var planning = false
  private var generation = UUID()
  private lazy var gate = RallyGateVisual()
  private(set) var cars: [StreetCar] = []
  private(set) var commands: [RaceDriverInput] = []
  private var drivers = RallyDrivingStyle.opponents.map(RallyRaceDriver.init)
  private var nextDriver = 0
  private var cache: [StreetModel:Entity] = [:]
  private var progress = Array(repeating:0,count:5)
  private var finish = Array<Double?>(repeating:nil,count:5)
  private var clock = 0.0, previousTime: Double?, nextPlan = 0.0, nextHUD = 0.0
  private var previous: Point?
  private var lastCount = 0
  private var nextRanking = 0.0
  private var pressureUntil = 0.0
  func reduceResources(until deadline: Double) {
    if CACurrentMediaTime() >= pressureUntil {
      cache.removeAll()
      gate.releaseUnusedResources()
    }
    pressureUntil = deadline
  }

  private var rankingPending = false
  private var distances: [(gate:Int,remaining:Float)] = []
  private var finalRank: Int?
  var winningRaceID: UUID? { phase == .results && finalRank == 1 && !suppressStandaloneVictoryPrize ? generation : nil }
  var suppressStandaloneVictoryPrize = false
  var missionVariant: RallyMissionRaceVariant?
  var isMissionRaceFinished: Bool { phase == .results }
  var missionPlayerRank: Int? { finalRank }
  var missionCheckpointsPassed: Int { progress[0] }
  var missionTotalCheckpoints: Int { course?.gates.count ?? 0 }
  var isActivelyRacing: Bool { phase == .countdown || phase == .running }
  private var flashUntil = 0.0
  private var previousPhysicsClock: Double?
  private var replayRequested = false
  private var nextGridCheck = 0.0
  private var dismissed: Point?
  private let panel = UIStackView()
  private let label = UILabel()
  private let buttons = UIStackView()
  private var removals: [UUID] = []
  var target: SIMD3<Float>? {
    guard phase == .running, let course else { return nil }
    let i = progress[0]
    return course.gates[i]+[0,RallyCourse.gateHeight*0.55,0]
  }
  var overlay: UIView { panel }
  var reservedLaunchLane: [Point] {
    guard phase == .waiting || phase == .countdown, let course else { return [] }
    return course.launchLane + [-1,1].map { course.launchTarget(lane:$0) }
  }
  var trafficObstacles: [Point] { cars.map { $0.position } }
  var hasEvent: Bool { course != nil }
  var holding: Bool { phase == .countdown }
  var suspendsPursuit: Bool { phase == .countdown || phase == .running || phase == .results }
  private let coordinator: RallySceneCoordinator
  init(root: UIView, telemetry: UIView, coordinator: RallySceneCoordinator? = nil) {
    self.coordinator = coordinator ?? RallySceneCoordinator()
    super.init()
    buttons.distribution = .fillEqually
    let buttonHeight = buttons.heightAnchor.constraint(greaterThanOrEqualToConstant:44)
    buttonHeight.priority = .defaultHigh; buttonHeight.isActive = true
    panel.axis = .vertical
    panel.backgroundColor = ComicControls.ink.withAlphaComponent(0.94)
    ComicControls.outline(panel,radius:10,edge:ComicControls.lemon)
    panel.isLayoutMarginsRelativeArrangement = true
    panel.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8)
    label.textColor = .white
    label.font = .monospacedDigitSystemFont(ofSize:16,weight:.semibold)
    label.numberOfLines = 0
    label.textAlignment = .center
    panel.addArrangedSubview(label)
    for (title,action) in [("Erneut fahren",#selector(replay)),("Weiterfahren",#selector(leave))] {
      let b = UIButton(type:.system)
      b.setTitle(title,for:.normal)
      b.tintColor = .white
      b.addTarget(self,action:action,for:.touchUpInside)
      buttons.addArrangedSubview(b)
    }
    panel.addArrangedSubview(buttons)
    root.addSubview(panel)
    panel.translatesAutoresizingMaskIntoConstraints = false
    let safe = root.safeAreaLayoutGuide
    let centered = panel.centerXAnchor.constraint(equalTo: safe.centerXAnchor)
    centered.priority = UILayoutPriority(900)
    let preferredWidth = panel.widthAnchor.constraint(equalToConstant: 224)
    preferredWidth.priority = .defaultHigh
    NSLayoutConstraint.activate([
      panel.topAnchor.constraint(equalTo: safe.topAnchor, constant: 8),
      panel.leadingAnchor.constraint(greaterThanOrEqualTo: safe.leadingAnchor, constant: 60),
      panel.trailingAnchor.constraint(lessThanOrEqualTo: telemetry.leadingAnchor, constant: -8),
      centered, preferredWidth
    ])
    panel.isHidden = true
  }
  func pause() {
    previousTime = nil; previous = nil; previousPhysicsClock = nil
    panel.isHidden = true
  }
  func reset() {
    removals += cars.map { $0.id }
    // Keep the worker slot occupied until the outstanding plan returns.
    gate.detach()
    coordinator.remove(anchor)
    anchor = nil; course = nil; lamps.removeAll(); generation = UUID()
    opponentPoses = 0
    cars.removeAll(); commands.removeAll(); previous = nil; previousTime = nil
    replayRequested = false; nextGridCheck = 0
    suppressStandaloneVictoryPrize = false; missionVariant = nil
    nextPlan = 0; phase = .waiting; panel.isHidden = true; dismissed = nil
  }

  /// Launches a mission-driven race, time trial, sprint or checkpoint challenge.
  /// Reuses the existing RallyCourse & RallyGateVisual without creating virtual roads.
  func startMissionRace(course plan: RallyCourse, variant: RallyMissionRaceVariant, in view: ARView) {
    reset()
    missionVariant = variant
    suppressStandaloneVictoryPrize = true
    let root = AnchorEntity(world: SIMD3<Float>.zero)
    root.name = "diag.race"
    coordinator.mount(root, in: view)
    anchor = root
    course = plan
    stage(plan)
    clock = 0
    lastCount = 0
    phase = .countdown
    panel.isHidden = false
  }
  func drainRemoved() -> [UUID] { defer { removals.removeAll() }; return removals }
  func apply(_ poses: [String:RallyPose]) {
    guard let track = course else { return }
    opponentPoses = 0
    let preceding = previousPhysicsClock ?? clock
    previousPhysicsClock = clock
    for (i,rival) in cars.enumerated() {
      guard let pose = poses[rival.id.uuidString], let matrix = pose.matrix, pose.speed.isFinite, rival.pose.parent === anchor else { continue }
      opponentPoses += 1
      let old = rival.position
      let next = Point(pose.positionX,pose.positionY,pose.positionZ)
      rival.pose.transform.matrix = matrix
      rival.speed = pose.speed
      rival.absorb(pose)
      let dt = Float(clock-preceding)
      if dt > 0.001 && dt < 0.15 {
        drivers[i].velocity += ((next-old)/dt-drivers[i].velocity)*min(1,dt*10)
      }
      guard phase == .running || phase == .results else { continue }
      var lastFraction: Float = -1
      while finish[i+1] == nil {
        let fraction = track.crossingFraction(progress[i+1],from:old,to:next,carHalfWidth:rival.half.x)
        guard fraction >= 0, fraction > lastFraction else { break }
        lastFraction = fraction
        drivers[i].nextPlan = 0; drivers[i].waypoint = nil; drivers[i].route.removeAll()
        progress[i+1] += 1
        if progress[i+1] == track.gates.count {
          finish[i+1] = preceding+Double(fraction)*(clock-preceding); commands[i].throttle = 0; commands[i].brake = 1
        }
      }
    }
  }
  @objc private func leave() { let p = course?.start; reset(); dismissed = p }
  @objc private func replay() {
    replayRequested = true
    nextGridCheck = 0
  }
  private func box(_ size: Point,_ color: UIColor,_ p: Point,_ parent: Entity) -> ModelEntity {
    let e = ModelEntity(mesh:.generateBox(size:size),materials:[UnlitMaterial(color:color)])
    e.position = p; parent.addChild(e); return e
  }
  private func stage(_ track: RallyCourse) {
    guard let anchor else { return }
    gate.detach()
    for child in Array(anchor.children) { coordinator.remove(child) }
    removals += cars.map { $0.id }; cars.removeAll(); commands.removeAll()
    generation = UUID(); distances.removeAll(); finalRank = nil; nextRanking = 0; flashUntil = 0
    drivers = RallyDrivingStyle.opponents.map(RallyRaceDriver.init)
    nextDriver = 0
    opponentPoses = 0
    progress = Array(repeating:0,count:5); finish = Array(repeating:nil,count:5)
    phase = .waiting; previous = nil; clock = 0; nextHUD = 0
    gate.detach(); buttons.isHidden = true; panel.isHidden = true
    let n = track.normals[0], heading = atan2(n.x,n.z)
    let grid = Entity()
    grid.position = track.start
    grid.orientation = simd_quatf(angle:heading,axis:[0,1,0])
    anchor.addChild(grid)
    _ = box([0.23,0.0006,0.006],.white,[0,0.001,0.027],grid)
    _ = box([0.034,0.0005,0.05],.systemTeal,[0,0.001,0],grid)
    // Two strokes point out the launch direction on the player's marker.
    for side: Float in [-1,1] {
      let arrow = box([0.003,0.0008,0.014],.white,[side*0.004,0.0016,0.009],grid)
      arrow.orientation = simd_quatf(angle:-side*0.6,axis:[0,1,0])
    }
    let housing = box([0.018,0.037,0.012],.darkGray,[0.11,0.052,0.025],grid)
    lamps = [0.011,0,-0.011].enumerated().map { index, y in
      let light = ModelEntity(mesh:.generateSphere(radius:0.005),materials:[UnlitMaterial(color:index == 0 ? .red : .black)])
      light.position = [0,Float(y),0.006]; housing.addChild(light); return light
    }
    _ = box([0.003,0.044,0.003],.darkGray,[0.11,0.022,0.025],grid)
    let spawnRivals = (missionVariant == nil || missionVariant == .npcRace)
    if spawnRivals {
      for (i,lane) in RallyCourse.lanes.enumerated() {
        let model = StreetModel.allCases[i%3], visual = RallyVehicleVisual.street(model,cache:&cache)
        let pose = Entity()
        anchor.addChild(pose); pose.addChild(visual.root)
        pose.position = track.gridPosition(lane)+[0,0.009,0]
        let car = StreetCar(pose:pose,visual:visual,model:model,profile:model.rawValue,floorY:track.start.y)
        pose.orientation = simd_quatf(angle:heading,axis:[0,1,0])
        cars.append(car)
        commands.append(RaceDriverInput(id:car.id,spawn:[pose.position.x,track.start.y,pose.position.z],heading:heading,profile:model.rawValue))
      }
    }
  }
  func prepareOpponentRecovery(_ id: UUID, district: RallyDistrict) -> Bool {
    guard let i = cars.firstIndex(where:{ $0.id == id }), !drivers[i].recovered else { return false }
    let car = cars[i], point = car.position
    guard let y = district.map.floor(RallyCell(point)), district.permits([point.x,y,point.z]) else { return false }
    commands[i] = RaceDriverInput(id:id,spawn:[point.x,y,point.z],heading:car.yaw,profile:car.profile)
    drivers[i] = RallyRaceDriver(drivers[i].style)
    drivers[i].recovered = true
    return true
  }

  func relocateStalled(_ index:Int, to floor:Point) {
    let car = cars[index]
    commands[index] = RaceDriverInput(id:car.id,spawn:floor,heading:car.yaw,profile:car.profile)
    drivers[index] = RallyRaceDriver(drivers[index].style)
    previousPhysicsClock = nil
  }

  func reserves(_ point: SIMD3<Float>) -> Bool {
    guard let course else { return false }
    if hypot(point.x-course.start.x,point.z-course.start.z)<0.23 { return true }
    // Lots are reserved by their center; keep their full footprint outside each opening.
    for (i,center) in course.gates.enumerated() {
      let n = course.normals[i], relative = point-center
      if abs(simd_dot(relative,n)) < 0.15 &&
         abs(simd_dot(relative,Point(n.z,0,-n.x))) < course.halfWidth(at:i)+0.11 { return true }
    }
    for (a,b) in zip([course.start]+course.gates,course.gates) {
      let line = b-a
      let t = max(0,min(1,simd_dot(point-a,line)/simd_length_squared(line)))
      if simd_distance(point,a+t*line)<0.15 { return true }
    }
    return false
  }
  private func showGate(_ track: RallyCourse) {
    guard let anchor else { return }
    let i = progress[0]
    coordinator.record("gate.place.\(i)",anchor)
    gate.place(in:anchor,at:track.gates[i],normal:track.normals[i],halfWidth:track.halfWidth(at:i),
               final:i == track.gates.count-1)
  }
  private func driveRivals(track: RallyCourse,view: ARView,district: RallyDistrict,car: Point,
                           playerForward: Point,playerSpeed: Float,playerHalfWidth: Float,delta: Double,green: Bool) {
    RallyDiagnostics.shared.markMainOperation("NPC-Rennnavigation")
    defer { RallyDiagnostics.shared.markMainOperation(nil) }
    let dt = Float(min(0.08,delta))
    let player = RallyRaceNeighbor(position:car,forward:playerForward,speed:playerSpeed,
                                  radius:max(0.023,playerHalfWidth),priority:-1)
    func neighbor(_ car: StreetCar, priority: Int) -> RallyRaceNeighbor {
      RallyRaceNeighbor(position:car.position,forward:Point(sin(car.yaw),0,cos(car.yaw)),
                        speed:car.speed,radius:car.half.z,priority:priority)
    }
    let traffic = district.fleet.cars.filter { $0.control != .player }.map { neighbor($0,priority:-1) }
    let rivals = cars.enumerated().map { neighbor($0.element,priority:$0.offset) }
    let scheduled = nextDriver
    nextDriver = (nextDriver+1)%4
    for (i,rival) in cars.enumerated() where finish[i+1] == nil {
      guard rival.damage.health > 0 else {
        commands[i].throttle = 0; commands[i].brake = 1
        continue
      }
      let gate = progress[i+1], p = rival.position
      let peers = [player] + traffic + rivals.filter { $0.priority != i }
      var brain = drivers[i]
      defer { drivers[i] = brain }
      let launching = brain.updateLaunch(position:p,gate:gate,lane:RallyCourse.lanes[i],track:track)
      let needsRoute = !launching && brain.nextPlan == 0
      if !launching && (needsRoute || i == scheduled) && clock >= brain.nextPlan {
        brain.plan(from:[p.x,track.start.y,p.z],gate:gate,track:track,half:rival.half,
                   neighbors:peers,map:district.map,boxes:district.buildings)
        brain.nextPlan = clock + (brain.localOnly ? 0.20 : 0.50+Double(i)*0.045)
      }
      while let waypoint = brain.route.first, brain.route.count > 1,
            hypot(waypoint.x-p.x,waypoint.z-p.z) < 0.018 { brain.route.removeFirst() }
      brain.waypoint = brain.route.first
      let aim = brain.waypoint ?? track.gates[gate]
      let heading = atan2(aim.x-p.x,aim.z-p.z)
      func open(_ direction: Point,length: Float) -> Bool {
        let probe = p+direction*length
        let floor = Point(probe.x,track.start.y,probe.z)
        guard district.permits(floor) else { return false }
        let mapped = track.supports(floor,radius:rival.half.x+0.003,map:district.map)
        if simd_distance(view.cameraTransform.translation,p)>2.6 { return mapped }
        return district.fleet.navigable(view:view,car:rival,look:probe,
          heading:atan2(direction.x,direction.z),mappedFloor:mapped)
      }
      if green || needsRoute || (i == scheduled && clock >= rival.nextProbe) {
        brain.avoidance = nil; brain.clear = false
        let probeLength = min(0.078,0.036+rival.speed*0.16)
        let side: Float = brain.lane < 0 ? -1 : 1
        let probes: [Float] = launching ? [0] : [0,side*0.55,-side*0.55]
        for angle in probes {
          let dir = Point(sin(heading+angle),0,cos(heading+angle))
          if open(dir,length:probeLength) {
            brain.clear = true
            if angle != 0 { brain.avoidance = p+dir*probeLength }
            break
          }
        }
        rival.nextProbe = clock+0.10
      }
      let target = brain.avoidance ?? aim
      let yaw = atan2(target.x-p.x,target.z-p.z)
      let dir = Point(sin(yaw),0,cos(yaw))
      let error = atan2(sin(yaw-rival.yaw),cos(yaw-rival.yaw))
      let next = min(gate+1,track.gates.count-1)
      let bend = 1-simd_dot(track.normals[gate],track.normals[next])
      let distance = hypot(track.gates[gate].x-p.x,track.gates[gate].z-p.z)
      let cornerSpeed = brain.style.targetSpeed(bend:bend,distance:distance,headingError:error)
      let following = peers.reduce(brain.style.cruise) {
        min($0,$1.followingLimit(from:p,direction:dir,speed:rival.speed,style:brain.style,priority:i))
      }
      // A local target may end at a hole in the map. Stop short until
      // planning verifies the next strip instead of turning back to the old one.
      let remaining = hypot(aim.x-p.x,aim.z-p.z)
      let limit = brain.localOnly ? min(cornerSpeed,max(0,remaining-0.015)*2) : cornerSpeed
      let desired = brain.clear && brain.waypoint != nil ? min(limit,following) : 0
      let forward = rivals[i].forward, right = Point(forward.z,0,-forward.x)
      let longitudinal = simd_dot(brain.velocity,forward)
      let slip = longitudinal > 0.045 ? atan2(simd_dot(brain.velocity,right),longitudinal) : 0
      var steer = max(-1,min(1,-(error+0.55*slip)/0.62))
      // Accelerate harder only on a clear exit. Keep the existing turn and traffic limits.
      let clearExit = abs(error) < 0.26 && following >= cornerSpeed && abs(slip) < 0.18
      let gain: Float = clearExit ? 4.1 : 3.5
      var gas = min(clearExit ? 0.76 : 0.68,max(0,(desired-rival.speed)*gain))
      var brake = min(1,max(0,(rival.speed-desired)*6))
      if desired <= 0.002 { brake = max(brake,0.5) }

      // Waiting for a higher-priority vehicle isn't a recovery manoeuvre.
      let yielding = peers.contains { peer in
        peer.priority < i && peer.speed > 0.035 &&
          peer.followingLimit(from:p,direction:dir,speed:rival.speed,style:brain.style,priority:i) < 0.02
      }
      if !yielding && clock >= brain.reverseUntil && simd_dot(brain.velocity,dir) < 0.01 &&
         (gas > 0.08 || !brain.clear || following < 0.02 || brain.waypoint == nil) {
        brain.stalled += Double(dt)
      } else { brain.stalled = 0 }
      let back = -forward, rearPoint = p+back*0.045
      let rearFree = !peers.contains { peer in
        let diff = rearPoint-peer.position
        return hypot(diff.x,diff.z) < rival.half.z+peer.radius+0.002
      }
      if brain.stalled > 1.05 && i == scheduled {
        brain.stalled = 0; brain.nextPlan = 0
        brain.lane = brain.lane >= 0 ? -0.85 : 0.85
        if rearFree && open(back,length:0.045) {
          brain.reverseUntil = clock+0.48; brain.reverseSteer = brain.lane
        }
      }
      if clock < brain.reverseUntil {
        if rearFree && (i != scheduled || open(back,length:0.038)) {
          gas = -0.26; brake = 0; steer = brain.reverseSteer
        } else {
          brain.reverseUntil = clock; gas = 0; brake = 1
        }
      }
      commands[i].steer = RallyRaceDriver.approach(commands[i].steer,steer,rate:5,dt:dt)
      commands[i].pedals(gas:gas*rival.damage.power,braking:brake,dt:dt)
    }
  }
  private func updateDistances(positions: [Point],track: RallyCourse,district: RallyDistrict) {
    guard !rankingPending, clock >= nextRanking else { return }
    rankSerial &+= 1
    rankingPending = true
    nextRanking = clock + (CACurrentMediaTime() < pressureUntil ? 1.5 : 0.5)
    let map = district.map, boxes = district.buildings, token = generation, indices = progress
    planner.async { [weak self] in
      let result: [(gate:Int,remaining:Float)] = positions.enumerated().map { i,position in
        let index = indices[i]
        guard index < track.gates.count else { return (index,0) }
        let goal = track.gates[index], start = Point(position.x,goal.y,position.z)
        func clear(_ p: Point) -> Bool {
          !boxes.contains { p.x > $0.min.x-0.016 && p.x < $0.max.x+0.016 &&
                            p.z > $0.min.z-0.016 && p.z < $0.max.z+0.016 }
        }
        if RallyFloorMap.validStrip([start,goal],clear:{ map.covers($0,radius:0.02) && clear($0) }) {
          return (index,simd_distance(start,goal))
        }
        guard let path = map.path(from:start,to:goal,radius:0.02,clear:clear) else { return (index,.infinity) }
        return (index,zip(path,path.dropFirst()).reduce(Float.zero) { $0+simd_distance($1.0,$1.1) })
      }
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        self.rankingPending = false
        if self.generation == token { self.distances = result }
      }
    }
  }
  func tick(view: ARView,district: RallyDistrict,car: SIMD3<Float>,playerForward: Point,speed: Float,playerHalfWidth: Float = 0.013,time: Double,decisionDelta: Double?) {
    let delta = max(0,time-(previousTime ?? time)); previousTime = time
    guard let track = course else {
      guard time >= nextPlan else { return }
      nextPlan = time+2
      if let dismissed, simd_distance(dismissed,car)<0.8 { return }
      guard !planning else { return }
      planSerial &+= 1
      planning = true
      let map = district.map, boxes = district.buildings, token = generation
      let sceneGeneration = coordinator.generation, request = planSerial
      planner.async { [weak self] in
        let plan = RallyCourse.plan(near:car,map:map) { p in
          !boxes.contains { p.x > $0.min.x-0.022 && p.x < $0.max.x+0.022 &&
                            p.z > $0.min.z-0.022 && p.z < $0.max.z+0.022 }
        }
        DispatchQueue.main.async { [weak self, weak view, weak district] in
          guard let self else { return }
          guard request == self.planSerial else { return }
          self.planning = false
          guard self.generation == token, self.coordinator.generation == sceneGeneration else { return }
          self.coordinator.submit("race",generation:sceneGeneration) { [weak self,weak view,weak district] in
            guard let self, self.planSerial == request else { return }
            guard self.generation == token, let plan, let view, let district,
              plan.gridIsClear({ district.map.covers($0,radius:0.006) && district.permits($0) }),
              plan.gates.indices.allSatisfy({ index in
                RallyCourse.fitsGate(at:plan.gates[index],normal:plan.normals[index],
                  halfWidth:plan.halfWidth(at:index),map:district.map) { p in
                    !district.buildings.contains { p.x > $0.min.x-0.022 && p.x < $0.max.x+0.022 &&
                                                  p.z > $0.min.z-0.022 && p.z < $0.max.z+0.022 }
                  }
              }) else { return }
            let root = AnchorEntity(world:SIMD3<Float>.zero)
            root.name = "diag.race"
            self.coordinator.mount(root,in:view); self.anchor = root; self.course = plan; self.stage(plan)
          }
        }
      }
      return
    }
    if replayRequested, time >= nextGridCheck {
      nextGridCheck = time + 0.5
      let clear = track.gridIsClear { district.map.covers($0,radius:0.006) && district.permits($0) }
      let awayFromRivals = [-2,-1,1,2].allSatisfy { lane in
        let slot = track.gridPosition(lane)
        return hypot(slot.x-car.x,slot.z-car.z) > 0.05
      }
      if clear && awayFromRivals {
        replayRequested = false
        stage(track)
      }
    }
    if phase != .waiting { panel.isHidden = false }
    if phase == .waiting {
      if simd_distance(car,track.start)>1.8 { reset(); nextPlan = time+2; return }
      let inBox = hypot(car.x-track.start.x,car.z-track.start.z)<0.017
      guard inBox, speed <= 0.01 else { panel.isHidden = true; return }
      guard simd_dot(playerForward,track.normals[0]) >= 0.5 else {
        label.text = "Zum ersten Tor ausrichten"; panel.isHidden = false; return
      }
      clock = 0; lastCount = 0; phase = .countdown; panel.isHidden = false
    } else { clock += delta }
    let green = phase == .countdown && clock >= 3
    if phase == .countdown {
      let count = max(0,3-Int(clock))
      if count != lastCount {
        AudioServicesPlaySystemSound(count == 0 ? 1057 : 1104)
        label.text = count == 0 ? "GO!" : String(count)
        let active = count == 0 ? 2 : count == 3 ? 0 : 1
        let colors: [UIColor] = [.red,.yellow,.green]
        for (i,light) in lamps.enumerated() { light.model?.materials = [UnlitMaterial(color:i == active ? colors[i] : .black)] }
        lastCount = count
      }
      guard count == 0 else { return }
      phase = .running; clock = 0; previousPhysicsClock = 0; previous = car; nextHUD = 0.5; showGate(track)
    }
    if green || decisionDelta != nil {
      driveRivals(track:track,view:view,district:district,car:car,playerForward:playerForward,
        playerSpeed:speed,playerHalfWidth:playerHalfWidth,delta:green ? 1.0/15 : (decisionDelta ?? 0),green:green)
    }
    if phase == .running {
      var lastFraction: Float = -1
      while let previous, phase == .running {
        let fraction = track.crossingFraction(progress[0],from:previous,to:car,carHalfWidth:playerHalfWidth)
        guard fraction >= 0, fraction > lastFraction else { break }
        lastFraction = fraction
        AudioServicesPlaySystemSound(1057)
        flashUntil = clock+0.24
        progress[0] += 1
        if progress[0] == track.gates.count {
          let crossingTime = max(0,clock-delta*(1-Double(fraction)))
          finish[0] = crossingTime; phase = .results; nextHUD = clock; buttons.isHidden = false
          if time < pressureUntil { gate.detach() } else { gate.celebrate(at:clock) }
          let key = RRSlots.key("rally.best."+track.key), best = UserDefaults.standard.double(forKey:key)
          UserDefaults.standard.set(best == 0 ? crossingTime : min(best,crossingTime),forKey:key)
        } else { showGate(track) }
      }
      previous = car
    }
    gate.update(time:clock)
    guard clock >= nextHUD else { return }
    nextHUD = clock+0.1
    let positions = [car]+cars.map { $0.position }
    if phase == .running { updateDistances(positions:positions,track:track,district:district) }
    let rank = 1+(cars.indices.map { $0 + 1 }).filter { i in
      if let t = finish[i] { return t < (finish[0] ?? .infinity) }
      if progress[i] != progress[0] { return progress[i] > progress[0] }
      guard progress[0]<track.gates.count else { return false }
      let p = track.gates[progress[0]]
      if distances.count == cars.count + 1, distances[i].gate == progress[i], distances[0].gate == progress[0] {
        return distances[i].remaining < distances[0].remaining
      }
      return simd_distance(p,positions[i]) < simd_distance(p,car)
    }.count
    if phase == .results, finalRank == nil {
      finalRank = rank
      UserDefaults.standard.set(rank,forKey:RRSlots.key("rally.lastRank."+track.key))
    }
    label.textColor = clock < flashUntil ? .systemGreen : .white
    let rankLabel = cars.isEmpty ? "Solo" : "Platz \(finalRank ?? rank)/\(cars.count + 1)"
    label.text = String(format:"%@   ·   Tor %d/%d\n%02d:%05.2f", rankLabel, progress[0],track.gates.count, Int(finish[0] ?? clock)/60,(finish[0] ?? clock).truncatingRemainder(dividingBy:60))
    if phase == .results {
      if finalRank == 1 && !suppressStandaloneVictoryPrize { label.text! += "   +$\(RallyInventory.victoryPrize)" }
      label.text! += String(format:"\nBestzeit %.2f s",UserDefaults.standard.double(forKey:RRSlots.key("rally.best."+track.key)))
      for i in cars.indices { label.text! += "\nNPC \(i + 1)  "+(finish[i + 1].map { String(format:"%.2f s",$0) } ?? "unterwegs") }
      if replayRequested { label.text! += "\nStartaufstellung belegt" }
    }
  }
}
