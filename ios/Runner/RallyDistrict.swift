import ARKit
import RealityKit

enum RallyScale {
  static let factor: Float = 0.05 / 6.5
  static func metres(_ fullSize: Float) -> Float { fullSize * factor }
}

@preconcurrency @MainActor
final class RallyDistrict {
  var grandPrixCityOpen: Bool?
  private var cityUnlocked: Bool { grandPrixCityOpen ?? RallyRecords.shared.chapter.cityUnlocked }
  private var anchors: [AnchorEntity] = []
  private var details: [(anchor: AnchorEntity, parts: [Entity], visible: Bool)] = []
  private var lastLOD: TimeInterval = -.infinity
  private var highlighted: Int?
  private var lastAttempt: TimeInterval = -.infinity
  private struct LotRender {
    let parent: Entity
    let center: SIMD3<Float>
    let district, kind, floors, slot: Int
    var front: Entity?
    var stage: Entity?
    let facadeBounds: BoundingBox
    let entryZ: Float
    let colliderID: UUID
    var resident = true
    var silhouette: Entity? = nil
  }
  private lazy var palmCrown: Entity? = {
    guard let url = Bundle.main.url(forResource:"PalmCrown",withExtension:"usdz",subdirectory:"RallyAssets") else { return nil }
    return try? Entity.load(contentsOf:url)
  }()
  private var scenery: [LotRender] = []
  private lazy var distantFacade: Entity = {
    if let url = Bundle.main.url(forResource:"DistantFacade",withExtension:"usdz",subdirectory:"RallyAssets"),
       let model = try? Entity.load(contentsOf:url) { return model }
    RallyLog.record("DistantFacade fehlt")
    let shell = Entity()
    box([0.06,0.022,0.04],RallyStoryArt.sand,at:[0,0.011,0],in:shell)
    box([0.063,0.002,0.044],.white,at:[0,0.023,0],in:shell)
    box([0.052,0.012,0.002],.darkGray,at:[0,0.01,0.02],in:shell)
    return shell
  }()

  private func facade(size: SIMD3<Float>) -> Entity {
    let model = distantFacade.clone(recursive:true)
    let bounds = model.visualBounds(relativeTo:model)
    model.scale = size / simd_max(bounds.extents,SIMD3(repeating:0.0001))
    model.position = -bounds.center * model.scale
    let root = Entity()
    root.addChild(model)
    return root
  }

  private func storefront(_ item: RallyItem) -> Entity {
    let id = item.storefrontID
    let name = "Shop"+String(id)
    if let template = shopTemplates[id] { return template.clone(recursive:true) }
    if let url = Bundle.main.url(forResource:name,withExtension:"usdz",subdirectory:"RallyAssets"),
       let model = try? Entity.load(contentsOf:url) {
      model.name = name
      shopTemplates[id] = model
      return model.clone(recursive:true)
    }
    RallyLog.record("Laden fehlt " + name)
    let model = facade(size:[0.06384,0.026,0.04846])
    model.position.y = 0.013
    return model
  }

  let fleet: RallyTraffic
  let coordinator: RallySceneCoordinator
  init(coordinator: RallySceneCoordinator? = nil) {
    let owner = coordinator ?? RallySceneCoordinator()
    self.coordinator = owner
    fleet = RallyTraffic(coordinator:owner)
  }
  private var floorTrafficAnchor: AnchorEntity?
  private var floorTrafficCursor = 0
  private var nextTrafficSample: TimeInterval = 0

  var pressureUntil: TimeInterval = 0
  var freezeCityGrowth = false
  func releaseUnusedResources() {
    hideSamples()
    // Keep USDZ templates while lots exist so LOD reloads never re-parse USDZ on Main Thread
    // or allocate duplicate CoreRE GPU mesh/texture handles.
    if scenery.isEmpty {
      residenceTemplates.removeAll()
      shopTemplates.removeAll()
      signMeshes.removeAll()
    }
  }

  func reset() {
    hideSamples()
    blockedCells.removeAll()
    fleet.reset()
    coordinator.remove(floorTrafficAnchor)
    floorTrafficAnchor = nil
    floorTrafficCursor = 0
    nextTrafficSample = 0
    map = RallyFloorMap()
    roomDensity = .forCells(0)
    RallyLog.record("Viertel entfernt: \(neighborhoods.count)")
    neighborhoods.removeAll()
    savedLayout = Layout()
    visited.removeAll()
    rewards.removeAll()
    scenery.removeAll()
    nextSample = 0
    samplingCenter = nil
    scanCursor = 0
    planCursor = 0
    for actor in traffic { actor.walker?.stop() }
    for anchor in anchors { coordinator.remove(anchor) }
    anchors.removeAll()
    details.removeAll()
    traffic.removeAll()
    buildings.removeAll()
    originalBoxes.removeAll()
    destroyed.removeAll()
    lastFrame = nil
    lastLOD = -.infinity
    highlighted = nil
    lastAttempt = -.infinity
    freezeCityGrowth = false
    boxMeshes.removeAll()
    boxMaterials.removeAll()
  }

  func updateDetail(view: ARView, camera: SIMD3<Float>, time: TimeInterval, walkerPosition: SIMD3<Float>?, parkedCar: Entity?,
                    decisionDelta: Float? = nil, raceCars: [SIMD3<Float>] = [],
                    install: (UUID,[SIMD3<Float>],[UInt32])->Void, unload: (UUID)->Void,
                    updateActor: (UUID, SIMD3<Float>, SIMD3<Float>, Float) -> Void) {
    guard case .normal = view.session.currentFrame?.camera.trackingState else {
      lastFrame = time
      return
    }
    let dt = Float(min(0.08, max(0, time - (lastFrame ?? time))))
    lastFrame = time
    let obstacles = [walkerPosition, parkedCar?.position(relativeTo:nil)].compactMap { $0 }
      + traffic.map { $0.entity.position(relativeTo:nil) } + raceCars
    if cityUnlocked, RallyIsolation.enabled("traffic"), time >= pressureUntil, time >= nextTrafficSample,
       case .normal = view.session.currentFrame?.camera.trackingState {
      fleet.activeCarLimit = roomDensity.streetCarCap
      if fleet.needsTraffic {
        nextTrafficSample = time + 0.45
        let player = walkerPosition ?? parkedCar?.position(relativeTo:nil) ?? camera
        let focus = hypot(camera.x-player.x,camera.z-player.z) < 0.9 ? player : camera
        populateFloor(near:focus, in:view, avoiding:obstacles)
      }
    }
    fleet.pedestrian = walkerPosition
    if let decisionDelta {
      fleet.tick(view: view, dt:min(0.08,decisionDelta), time: time, camera: camera,
        obstacles: obstacles,
        buildings: buildings, mappedFloor: map.covers, floorRoute: { start, goal in
          let clear = { (p: SIMD3<Float>) in
            !self.buildings.contains { bounds in
              p.x > bounds.min.x-0.012 && p.x < bounds.max.x+0.012 &&
              p.z > bounds.min.z-0.012 && p.z < bounds.max.z+0.012
            }
          }
          let pass = { (p: SIMD3<Float>) in self.map.covers(p,radius: 0.012) && clear(p) }
          if RallyFloorMap.validStrip([start,goal],clear: pass) { return [goal] }
          return self.map.path(from:start,to:goal,radius:0.012,clear:clear)
        }, publish: updateActor)
    }
    for index in traffic.indices {
      let actor = traffic[index]
      let speed: Float = actor.walker == nil ? 0.045 : 0.010
      let phase = actor.phase + dt * speed
      let (point, yaw) = Self.loop(phase, radius: actor.radius)
      let next = actor.center + point
      var blocked = false
      if let parent = actor.entity.parent {
        let world = parent.convert(position: next, to: nil)
        if let walkerPosition {
          let delta = walkerPosition - world
          let local = simd_quatf(angle: -yaw, axis: [0,1,0]).act(delta)
          if abs(local.y) < 0.018 && abs(local.x) < actor.half.x + 0.003 &&
             abs(local.z) < actor.half.z + 0.003 { blocked = true }
        }
        if fleet.cars.contains(where: { car in
          let local = car.pose.convert(position: world, from: nil)
          return abs(local.y) < 0.025 && abs(local.x) < car.half.x + 0.003 && abs(local.z) < car.half.z + 0.003
        }) { blocked = true }
        if let parkedCar {
          let local = parkedCar.convert(position: world, from: nil)
          let radius = max(actor.half.x, actor.half.z)
          if abs(local.y) < 0.022 && abs(local.x) < 0.013 + radius &&
             abs(local.z) < 0.025 + radius { blocked = true }
        }
      }
      if !blocked {
        traffic[index].phase = phase
        actor.entity.position = next
        actor.entity.orientation = simd_quatf(angle: yaw, axis: [0,1,0])
      }
      let center = actor.entity.convert(position: [0,actor.half.y,0], to: nil)
      let forward = actor.entity.orientation(relativeTo:nil).act(SIMD3<Float>(0, 0, 1))
      updateActor(actor.id, center, actor.half, atan2(forward.x, forward.z))
      let near = simd_distance(center,camera) < (actor.entity.isEnabled ? 2.85 : 2.45)
      actor.entity.isEnabled = near
      if near { actor.walker?.animate(dt: dt, velocity: blocked ? .zero : forward * speed) }
    }
    guard time - lastLOD > 0.35 else { return }
    lastLOD = time
    let vehicles = fleet.cars.filter { $0.control == .driving || $0.control == .waiting }.map(\.position)
    let interests = [camera] + [walkerPosition,parkedCar?.position(relativeTo:nil)].compactMap { $0 } + raceCars + vehicles
    streamColliders(near:interests,install:install,unload:unload)
    updateScenery(camera:camera,time:time,player:walkerPosition ?? parkedCar?.position(relativeTo:nil))
  }

  func updateScenery(camera: SIMD3<Float>, time: TimeInterval, player: SIMD3<Float>? = nil) {
    func range(_ point:SIMD3<Float>) -> Float {
      let delta = camera - point
      let eye = simd_length(SIMD2(delta.x,delta.z))
      guard let player else { return eye }
      return min(eye,hypot(player.x-point.x,player.z-point.z))
    }
    let expanded = scenery.count > 16
    let pressured = time < pressureUntil
    let detailedRange: Float = pressured ? 1.05 : expanded ? 1.85 : 2.35
    let reloadRange: Float = pressured ? 0.80 : expanded ? 1.55 : 2.0
    // Keep a shared low-detail facade even when physics or full meshes stream out.
    for i in scenery.indices {
      guard !destroyed.contains(i) else { continue }
      let lot = scenery[i], distance = range(lot.center)
      if (distance > detailedRange || lot.front == nil) && lot.silhouette == nil {
        let shell = facade(size:lot.facadeBounds.extents)
        shell.name = "Street silhouette"
        shell.position = lot.facadeBounds.center
        lot.parent.addChild(shell)
        scenery[i].silhouette = shell
      }
      if distance > detailedRange, let front = lot.front {
        coordinator.remove(front)
        coordinator.remove(lot.parent.findEntity(named:"collectible"))
        coordinator.remove(lot.stage)
        scenery[i].front = nil
        scenery[i].stage = nil
        details[i].parts.removeAll()
      } else if distance < reloadRange, lot.front == nil {
        let templateCached = rewards[i].map { shopTemplates[$0.storefrontID] != nil }
          ?? (residenceTemplates[lot.kind * 16 + lot.floors] != nil)
        guard !pressured || templateCached || distance < 0.55 else { continue }
        coordinator.remove(scenery[i].silhouette)
        scenery[i].silhouette = nil
        let model = rewards[i].map { storefront($0) } ?? residence(floors:lot.floors,kind:lot.kind)
        lot.parent.addChild(model)
        scenery[i].front = model
        if let item = rewards[i], !visited.contains(i) {
          present(item,on:lot.parent,roof:lot.facadeBounds.max.y)
        }
        details[i].parts = facadeDetails(in:model)
        details[i].visible = true
        scenery[i].stage = streetscape(parent:lot.parent,slot:lot.slot,district:lot.district,
                                       kind:lot.kind,item:rewards[i],facade:lot.entryZ)
        break
      }
    }
    for index in details.indices {
      let visible = range(details[index].anchor.position(relativeTo: nil)) < (details[index].visible ? 0.95 : 0.82)
      if details[index].visible != visible {
        for part in details[index].parts { part.isEnabled = visible }
        details[index].visible = visible
      }
    }
  }

  static func clearSite(_ p: SIMD3<Float>, player: SIMD3<Float>, car: SIMD3<Float>,
                        occupied: [SIMD3<Float>]) -> Bool {
    simd_distance(p, player) > 0.09 && simd_distance(p, car) > 0.09 &&
      occupied.allSatisfy { simd_distance($0, p) > 0.12 }
  }

  private func populateFloor(near camera: SIMD3<Float>, in view: ARView, avoiding obstacles: [SIMD3<Float>]) {
    guard [camera.x,camera.z].allSatisfy({ $0.isFinite && abs($0)<1000 }) else { return }
    let origin = RallyCell(camera)
    for _ in 0..<12 {
      let offset = Self.offsets[floorTrafficCursor]
      floorTrafficCursor = (floorTrafficCursor+1) % Self.offsets.count
      let cell = origin.offset(offset.x,offset.z)
      guard let y = map.floor(cell), abs(y-lastFloor)<0.045 else { continue }
      let point = cell.point(y)
      guard clearForTraffic(point, radius:0.03),
            !obstacles.contains(where: { simd_distance(point,$0) < 0.09 }),
            !fleet.cars.contains(where: { simd_distance(point,$0.position) < 0.075 }) else { continue }
      if floorTrafficAnchor == nil {
        let anchor = AnchorEntity(world: SIMD3<Float>.zero)
        coordinator.mount(anchor,in:view)
        floorTrafficAnchor = anchor
      }
      let yaw = Float(cell.seed % 360) * .pi / 180
      if let anchor = floorTrafficAnchor {
        if fleet.replaceDestroyed(at:point,in:anchor,yaw:yaw) { return }
        if fleet.addFloorStop(point,in:anchor,yaw:yaw) { return }
      }
    }
  }

  func motorcycleSpot(near exit: SIMD3<Float>, in view: ARView) -> SIMD3<Float>? {
    for radius:Float in [0.038,0.063,0.088] {
      for i in 0..<8 {
        let a = Float(i) * .pi / 4
        let p = exit + SIMD3<Float>(sin(a),0,cos(a))*radius
        guard clearForTraffic(p,radius:0.021),
              !fleet.cars.contains(where:{ simd_distance($0.position,p)<0.05 }),
              !traffic.contains(where:{ simd_distance($0.entity.position(relativeTo:nil),p)<0.03 }) else { continue }
        let query = ARRaycastQuery(origin:p+[0,0.04,0],direction:[0,-1,0],
                                   allowing:.existingPlaneGeometry,alignment:.horizontal)
        if let hit = view.session.raycast(query).first, abs(hit.worldTransform.columns.3.y-p.y)<0.008 {
          return [p.x,hit.worldTransform.columns.3.y,p.z]
        }
      }
    }
    return nil
  }

  private func clearForTraffic(_ p: SIMD3<Float>, radius: Float) -> Bool {
    guard map.covers(p,radius:radius), raceReservation?(p) != true else { return false }
    return !buildings.contains { bounds in
      p.x > bounds.min.x-radius && p.x < bounds.max.x+radius &&
      p.z > bounds.min.z-radius && p.z < bounds.max.z+radius
    }
  }

  private var originalBoxes: [BoundingBox] = []
  private var destroyed: Set<Int> = []
  private(set) var buildings: [BoundingBox] = []

  private func publishBuildings() {
    buildings = originalBoxes.indices.compactMap { destroyed.contains($0) ? nil : originalBoxes[$0] }
  }

  func rocketTarget(origin: SIMD3<Float>, direction: SIMD3<Float>, range: Float) -> (Int?,Float) {
    var best: (Int?,Float) = (nil,range)
    for index in originalBoxes.indices where !destroyed.contains(index) {
      let lot = scenery[index], box = lot.facadeBounds
      let localOrigin = lot.parent.convert(position:origin,from:nil)
      let localDirection = lot.parent.convert(direction:direction,from:nil)
      var near: Float = 0, far = best.1
      for axis in 0..<3 {
        let v = localDirection[axis]
        if abs(v) < 0.00001 {
          if localOrigin[axis] < box.min[axis] || localOrigin[axis] > box.max[axis] { far = -1; break }
        } else {
          let a = (box.min[axis]-localOrigin[axis])/v, b = (box.max[axis]-localOrigin[axis])/v
          near = max(near,min(a,b))
          far = min(far,max(a,b))
        }
      }
      if near <= far && near < best.1 { best = (index,near) }
    }
    return best
  }

  func contactBox(collider: UUID, point: SIMD3<Float>) -> Int? {
    guard let index = scenery.firstIndex(where:{ $0.colliderID == collider }),
          !destroyed.contains(index) else { return nil }
    let box = originalBoxes[index]
    return simd_distance(point,simd_clamp(point,box.min,box.max)) < 0.004 ? index : nil
  }

  func demolish(_ index: Int, at point: SIMD3<Float>, stage: Entity, effects: RallyDestruction,
                unload: (UUID)->Void) -> Bool {
    guard scenery.indices.contains(index), !destroyed.contains(index), rewards[index] == nil else { return false }
    let lot = scenery[index], floors = lot.floors
    let name = "House_\(Self.houseStyles[lot.kind])_\(floors)_fractured"
    guard let url = Bundle.main.url(forResource:name,withExtension:"usdz",subdirectory:"RallyAssets"),
          let pieces = try? Entity.load(contentsOf:url) else { return false }
    coordinator.record("house.fracture",lot.parent)
    let parts = (0..<12).compactMap { pieces.findEntity(named:String(format:"Shard%02d",$0)) }
    guard parts.count == 12 else { return false }
    lot.parent.addChild(pieces)
    for part in parts { effects.eject(part,from:point,stage:stage) }
    pieces.removeFromParent()
    destroyed.insert(index)
    publishBuildings()
    coordinator.remove(lot.front)
    coordinator.remove(lot.silhouette)
    coordinator.remove(lot.stage)
    scenery[index].front = nil
    scenery[index].silhouette = nil
    scenery[index].stage = nil
    details[index].parts.removeAll()
    if lot.resident {
      scenery[index].resident = false
      unload(lot.colliderID)
    }
    return true
  }
  private var traffic: [(entity: Entity, walker: RallyWalker?, center: SIMD3<Float>, phase: Float, radius: Float, id: UUID, half: SIMD3<Float>)] = []
  var actorIDs: [UUID] { traffic.map { $0.id } + fleet.cars.map { $0.id } }
  private var lastFrame: TimeInterval?
  var colliderIDs: [UUID] { scenery.map(\.colliderID) }
  var residentLotCount: Int { scenery.filter(\.resident).count }

  static func loop(_ distance: Float, radius: Float) -> (SIMD3<Float>, Float) {
    let side = 2 * radius
    let along = distance.truncatingRemainder(dividingBy: side)
    switch Int(distance / side) % 4 {
    case 0: return ([-radius + along,0,-radius], .pi / 2)
    case 1: return ([radius,0,-radius + along], 0)
    case 2: return ([radius - along,0,radius], -.pi / 2)
    default: return ([-radius,0,radius - along], .pi)
    }
  }

  private(set) var map = RallyFloorMap()
  private var neighborhoods: [RallyNeighborhood] = []
  struct Layout: Codable, Sendable {
    var streets: [RallyNeighborhood] = []
    var shops: [String:Int] = [:]
    var collected = Set<String>()
    var ruins = Set<String>()
    var valid: Bool {
      streets.count <= 4096 && streets.allSatisfy { street in
        (2...7).contains(street.lots.count) && street.angles.count == street.lots.count &&
        street.angles.allSatisfy { $0.isFinite } && street.lots.allSatisfy { simd_length($0) < 1500 } &&
        simd_length(street.center) < 1500 && (0..<6).contains(street.kind)
      }
    }
  }
  private var savedLayout = Layout()
  func archiveLayout() -> Layout {
    var result = savedLayout
    result.streets = neighborhoods
    for (i,lot) in scenery.enumerated() {
      let key = "\(lot.district)/\(lot.slot)"
      if let reward = rewards[i] { result.shops[key] = reward.rawValue }
      if visited.contains(i) { result.collected.insert(key) }
      if destroyed.contains(i) { result.ruins.insert(key) }
    }
    return result
  }

  func restoreLayout(_ layout: Layout) {
    guard layout.valid, scenery.isEmpty else { return }
    savedLayout = layout
    neighborhoods = layout.streets
    // Rebuild only on newly confirmed support. Old colliders are never trusted.
    for i in neighborhoods.indices { neighborhoods[i].built.removeAll() }
  }
  private var planCursor = 0
  private static let shops: [RallyItem] = [.nos,.siren,.motorcycle,.wings,.rocket]
  private var nextSample: Double = 0
  private var samplingCenter: RallyCell?
  private var scanCursor = 0
  private var shopTemplates: [Int:Entity] = [:]
  private var visited = Set<Int>()
  private var rewards: [Int:RallyItem] = [:]
  private let scanHull = ShapeResource.generateBox(size: [0.08,0.09,0.08])
  private static let offsets: [(x:Int,z:Int)] = (-7...7).flatMap { z in (-7...7).map { (x:$0,z:z) } }.sorted {
    max(abs($0.x),abs($0.z)) < max(abs($1.x),abs($1.z))
  }

  private var blockedCells = Set<RallyCell>()
  private var sampleOverlay: AnchorEntity?
  private var candidateCount = 0
  private var rejection = "Boden wird vermessen"
  func hideSamples() { coordinator.remove(sampleOverlay); sampleOverlay = nil }
  func showSamples(near camera: SIMD3<Float>,in view: ARView) {
    hideSamples()
    guard [camera.x,camera.z].allSatisfy({ $0.isFinite && abs($0)<1000 }) else { return }
    let overlay = AnchorEntity(world:SIMD3<Float>.zero)
    let mesh = MeshResource.generateBox(size:[0.065,0.0005,0.065])
    let origin = RallyCell(camera)
    for offset in Self.offsets.prefix(64) {
      let cell = origin.offset(offset.x,offset.z)
      guard let y = map.floor(cell) ?? (blockedCells.contains(cell) ? lastFloor : nil) else { continue }
      let color: UIColor = blockedCells.contains(cell) ? .systemRed : .systemGreen
      let tile = ModelEntity(mesh:mesh,materials:[SimpleMaterial(color:color.withAlphaComponent(0.35),isMetallic:false)])
      tile.position = cell.point(y+0.002)
      overlay.addChild(tile)
    }
    coordinator.mount(overlay,in:view); sampleOverlay = overlay
  }
  private var lastFloor: Float = 0
  var scanSummary: String {
    let rendered = scenery.filter { $0.front?.scene != nil || $0.silhouette?.scene != nil }.count
    return String(format:"Boden %.2f m² · stabil %.2f m²", Float(map.observedCount+blockedCells.count)*0.0064,Float(map.stableCount)*0.0064)
      + "\nViertel \(neighborhoods.count) · Häuser \(scenery.count - destroyed.count) · sichtbar \(rendered)"
      + "\nShopmodelle \(shopTemplates.count)"
      + "\nHinderniszellen \(blockedCells.count) · Kandidaten \(candidateCount)"
      + "\n" + rejection
  }

  func reward(_ index: Int) -> RallyItem? { rewards[index] }

  var missionFloorY: Float { lastFloor }
  func wallCell(_ c:RallyCell) -> Bool { blockedCells.contains(c) }
  var blockedCellCount: Int { blockedCells.count }
  var missionObstacles: [RallyObstacleBox] {
    buildings.map { RallyObstacleBox(min: $0.min, max: $0.max) }
  }
  var missionBuildings: [RallyReachableBuilding] {
    scenery.indices.compactMap { index in
      guard !destroyed.contains(index) else { return nil }
      let lot = scenery[index]
      // Move only the mission meeting point. The real doorway and visit ID stay fixed.
      for depth: Float in [0.048,0.062,0.08] {
        let meeting = lot.parent.convert(position: [0, 0, lot.entryZ+depth], to: nil)
        if clearForTraffic(meeting,radius:0.045) {
          return RallyReachableBuilding(index:index,entry:meeting,center:lot.center,isShop:rewards[index] != nil)
        }
      }
      return nil
    }
  }
  func isBuildingIntact(_ index: Int) -> Bool {
    scenery.indices.contains(index) && !destroyed.contains(index)
  }
  func missionVisit(_ index: Int, from start: SIMD3<Float>, now: TimeInterval) -> RallyVisit? {
    guard isBuildingIntact(index) else { return nil }
    let lot = scenery[index]
    let entry = lot.parent.convert(position: [0, 0, lot.entryZ], to: nil)
    let exit = lot.parent.convert(position: [0, 0, lot.entryZ + RallyScale.metres(4.6 - 2.75)], to: nil)
    return RallyVisit(index: index, start: start, entry: entry, exit: exit, began: now)
  }

  var raceReservation: ((SIMD3<Float>)->Bool)?
  var missionReservation: ((RallyObstacleBox)->Bool)?
  private(set) var roomDensity: RallyRoomDensity = .forCells(0)
  static func remainingLots(near focus: SIMD3<Float>, streets: [RallyNeighborhood], density: RallyRoomDensity? = nil,
                            connected: Set<RallyCell>? = nil) -> Int {
    let localCap = density?.localLotCap ?? 36
    // Keep explored addresses in other rooms without charging them to the new room.
    let totalCap = connected == nil ? (density?.totalLotCap ?? 108) : 36
    var total = 0, local = 0
    for street in streets {
      total += street.lots.count
      for p in street.lots {
        if connected?.contains(RallyCell(p)) ?? (hypot(p.x-focus.x,p.z-focus.z) < 1.5) { local += 1 }
      }
    }
    return max(0,min(localCap-local,totalCap-total))
  }

  func explore(in view: ARView, time: Double, floorY: Float, player: SIMD3<Float>, car: SIMD3<Float>,
               install: (UUID,[SIMD3<Float>],[UInt32])->Void) {
    let camera = view.cameraTransform.translation
    guard RallyIsolation.enabled("city") else { return }
    guard time >= nextSample, case .normal = view.session.currentFrame?.camera.trackingState,
          camera.x.isFinite, camera.z.isFinite, abs(camera.x)<1000, abs(camera.z)<1000, floorY.isFinite,
          simd_length(player).isFinite, simd_length(car).isFinite else { return }
    nextSample = time + (time < pressureUntil ? 0.12 : 0.045)
    // Sample ahead of the camera even if the player vehicle was left in another room.
    let z = view.cameraTransform.matrix.columns.2
    guard camera.y.isFinite, z.x.isFinite, z.z.isFinite else { return }
    let flat = SIMD3<Float>(-z.x,0,-z.z)
    let ahead = camera + flat * (0.38 / max(0.25,simd_length(flat)))
    var focus = hypot(player.x-camera.x,player.z-camera.z) < 0.65 ? player : ahead
    var sampleY = floorY
    let down = ARRaycastQuery(origin:[focus.x,camera.y,focus.z],direction:[0,-1,0],
                              allowing:.existingPlaneGeometry,alignment:.horizontal)
    if let hit = view.session.raycast(down).first(where: { hit in
      guard let plane = hit.anchor as? ARPlaneAnchor else { return false }
      return plane.classification.isRallyFloor(
        allowUnclassified: abs(hit.worldTransform.columns.3.y-floorY) < 0.055)
    }) {
      let p = hit.worldTransform.columns.3
      if p.y.isFinite { sampleY = p.y }
    }
    focus.y = sampleY
    guard simd_length(focus).isFinite else { return }
    lastFloor = sampleY
    // Keep the grid stable through normal camera jitter. Prioritize a small
    // central strip twice before filling the outer ring in a newly seen area.
    let center = RallyCell(focus)
    if samplingCenter == nil || simd_distance((samplingCenter ?? center).point(sampleY),focus) > 0.28 {
      samplingCenter = center
      scanCursor = 0
      planCursor = 0
    }
    let origin = samplingCenter ?? center
    for _ in 0..<3 {
      let offset = Self.offsets[scanCursor < 49 ? scanCursor : scanCursor-49]
      scanCursor = (scanCursor+1) % (Self.offsets.count+49)
      if scanCursor == 98 { planCursor = 0 }
      let cell = origin.offset(offset.x,offset.z)
      let p = cell.point(sampleY)
      blockedCells.remove(cell)
      map.observe(cell,floor: sampleFloor(p,in: view),time: time)
    }
    guard cityUnlocked, time >= pressureUntil, time-lastAttempt >= 0.42 else { return }
    lastAttempt = time
    let connected = map.localFloor(near: center, height: sampleY)
    roomDensity = .forCells(connected.count)
    let occupied = fleet.cars.map { $0.position } + traffic.map { $0.entity.position(relativeTo:nil) }
    func available(_ p: SIMD3<Float>) -> Bool {
      raceReservation?(p) != true && Self.clearSite(p,player:player,car:car,occupied:occupied)
        && !reservedForMission(p)
    }
    // A passing car can defer one address without blocking the rest of the row.
    for ordinal in neighborhoods.indices {
      let street = neighborhoods[ordinal]
      for i in street.lots.indices where !street.built.contains(i) {
        let address = "\(ordinal)/\(i)"
        if savedLayout.ruins.contains(address) {
          neighborhoods[ordinal].built.insert(i)
          continue
        }
        let p = street.lots[i]
        guard hypot(p.x-camera.x,p.z-camera.z) < 1.3, street.supported(i,on:map), available(p) else { continue }
        let shop = street.isShop(i)
        let item: RallyItem? = shop ? (savedLayout.shops[address].flatMap { RallyItem(rawValue:$0) } ?? Self.shops[rewards.count % Self.shops.count]) : nil
        let style = street.style(i)
        if addLot(center:p,angle:street.angles[i],district:ordinal,kind:style.kind,item:item,
                  slot:i,floors:style.floors,in:view,install:install) {
          neighborhoods[ordinal].built.insert(i)
          if savedLayout.collected.contains(address) { finish(scenery.count-1) }
          if i == 0, let lot = scenery.last {
            populateStreet(lot.parent,center:p,district:ordinal,avoiding:occupied + [player,car])
          }
          rejection = "Gebäude platziert"
        }
        return
      }
    }

    let density = roomDensity
    fleet.activeCarLimit = density.streetCarCap
    guard !freezeCityGrowth else { return }
    let remaining = Self.remainingLots(near: focus, streets: neighborhoods, density: density, connected: connected)
    guard remaining >= density.minBlockLots else { return }
    candidateCount = 0
    rejection = "Freie Straßenfront wird gesucht"
    // Rotate the search window. Never scan the full floor or instantiate trial entities.
    var windowCandidates: [(cell: RallyCell, floor: Float, point: SIMD3<Float>, edgeAdjacent: Bool)] = []
    for _ in 0..<18 {
      let offset = Self.offsets[planCursor]
      planCursor = (planCursor + 1) % Self.offsets.count
      let cell = origin.offset(offset.x,offset.z)
      guard connected.contains(cell), let y = map.floor(cell) else { continue }
      let p = cell.point(y)
      guard map.covers(p,radius:0.048), available(p) else { continue }
      candidateCount += 1
      let nearEdge = map.isEdgeCell(cell) || [cell.offset(1,0), cell.offset(-1,0), cell.offset(0,1), cell.offset(0,-1)].contains(where: { map.isEdgeCell($0) })
      windowCandidates.append((cell, y, p, nearEdge))
    }
    if density.tier == .compact || density.tier == .small {
      windowCandidates.sort { lhs, rhs in
        if lhs.edgeAdjacent != rhs.edgeAdjacent { return lhs.edgeAdjacent }
        return false
      }
    }
    var trials = 0
    let span = max(1, density.maxBlockLots - density.minBlockLots + 1)
    for candidate in windowCandidates {
      let cell = candidate.cell, y = candidate.floor, p = candidate.point
      let ordinal = neighborhoods.count
      let preferred = min(remaining, density.minBlockLots + Int((cell.seed >> 6) % UInt32(span)))
      let axis = Float.pi/2
      let observer = simd_distance(player,p) < 1.3 ? player : camera
      let toward = (atan2(observer.x-p.x,observer.z-p.z)/axis).rounded()*axis
      let tilt = Float(Int(cell.seed % 7)-3)*0.035
      for count in stride(from:preferred,through:density.minBlockLots,by:-1) {
        for turn: Float in [0,1,-1,2] {
          guard trials < 40 else { return }
          trials += 1
          let next = RallyNeighborhood(cell:cell,floor:y,ordinal:ordinal,count:count,
                                       heading:toward + turn*axis + tilt)
          guard next.fits(map:map,existing:neighborhoods,available:available) else { continue }
          neighborhoods.append(next)
          rejection = "Straßenzug bestätigt"
          RallyLog.record("Straße \(ordinal) Häuser=\(count) Typ=\(next.kind) phys_footprintMiB=\(RallyLog.memoryMB)")
          return
        }
      }
    }
  }

  private func sampleFloor(_ p: SIMD3<Float>, in view: ARView) -> Float? {
    var level: Float?
    for dx: Float in [-0.039,0.039] {
      for dz: Float in [-0.039,0.039] {
        let q = ARRaycastQuery(origin: p+[dx,0.075,dz],direction: [0,-1,0],allowing: .existingPlaneGeometry,alignment: .horizontal)
        guard let hit = view.session.raycast(q).first, let plane = hit.anchor as? ARPlaneAnchor,
              plane.classification.isRallyFloor() else { return nil }
        let y = hit.worldTransform.columns.3.y
        guard y.isFinite,abs(y-p.y)<0.055,abs(y-(level ?? y))<0.003 else { return nil }
        level = y
      }
    }
    guard let y = level else { return nil }
    let base = SIMD3(p.x,y,p.z)
    let q = simd_quatf(angle:0,axis:[0,1,0])
    func blocked() -> Float? {
      if blockedCells.count < 16384 { blockedCells.insert(RallyCell(p)) }; return nil
    }
    guard view.scene.convexCast(convexShape: scanHull,fromPosition: base+[0,0.049,0],fromOrientation:q,
      toPosition: base+[0,0.047,0],toOrientation:q,query:.any,mask:.sceneUnderstanding,relativeTo:nil).isEmpty else { return blocked() }
    for dir: SIMD3<Float> in [[1,0,0],[-1,0,0],[0,0,1],[0,0,-1]] {
      let start = base+[0,0.025,0]
      let query = ARRaycastQuery(origin:start,direction:dir,allowing:.existingPlaneGeometry,alignment:.vertical)
      if let wall = view.session.raycast(query).first {
        let w = wall.worldTransform.columns.3
        if simd_distance(start,[w.x,w.y,w.z]) < 0.058 { return blocked() }
      }
    }
    return y
  }

  private func present(_ item:RallyItem,on lot:Entity,roof:Float) {
    guard let display = item.model() else { return }
    display.name = "collectible"
    display.position = [0,roof + 0.009,0]
    display.scale *= item == .motorcycle ? 0.85 : 1.8
    lot.addChild(display)
  }

  private func reservedForMission(_ center:SIMD3<Float>) -> Bool {
    let padding = SIMD3<Float>(0.045,0.15,0.045)
    return missionReservation?(RallyObstacleBox(min:center-padding,max:center+padding)) == true
  }

  func addLot(center: SIMD3<Float>, angle: Float, district: Int, kind: Int, item: RallyItem?,
              slot: Int = 0, floors: Int? = nil, in view: ARView,
              install: (UUID,[SIMD3<Float>],[UInt32])->Void) -> Bool {
    guard Self.houseStyles.indices.contains(kind), district >= 0, simd_length(center).isFinite,
          angle.isFinite else { return false }
    let height = floors ?? floorsForLot(kind)
    guard !reservedForMission(center) else { return false }
    let model = item.map { storefront($0) } ?? residence(floors:height,kind:kind)
    let bounds = model.visualBounds(relativeTo:model)
    guard simd_length(bounds.extents).isFinite, simd_length(bounds.center).isFinite,
          bounds.extents.x > 0, bounds.extents.z > 0 else { return false }
    let id = UUID(), index = anchors.count
    let anchor = AnchorEntity(world:center + [0,0.0008,0])
    anchor.name = "diag.lot"
    let lot = Entity()
    lot.orientation = simd_quatf(angle:angle,axis:[0,1,0])
    anchor.addChild(lot)
    lot.addChild(model)
    let facade = max(bounds.max.z,RallyScale.metres(2.75))
    if let item {
      rewards[index] = item
      present(item,on:lot,roof:bounds.max.y)
      let marker = ModelEntity(mesh:.generateBox(size:[0.012,0.0004,0.002]),
                               materials:[UnlitMaterial(color:ComicControls.mint)])
      marker.position = [0,0.0005,facade + RallyScale.metres(0.7)]
      marker.name = "Entrance light"
      lot.addChild(marker)
    }
    for (name, depth) in [("Rally entry", Float(0)), ("Rally exit", RallyScale.metres(1.85))] {
      let point = Entity()
      point.name = name
      point.position.z = facade + depth
      lot.addChild(point)
    }
    let stage = streetscape(parent:lot,slot:slot,district:district,kind:kind,item:item,facade:facade)
    details.append((anchor,facadeDetails(in:model),true))
    coordinator.mount(anchor,in:view)
    anchors.append(anchor)
    originalBoxes.append(model.visualBounds(relativeTo:nil))
    publishBuildings()
    scenery.append(LotRender(parent:lot,center:center,district:district,kind:kind,floors:height,slot:slot,
                             front:model,stage:stage,facadeBounds:bounds,entryZ:facade,colliderID:id))
    installBox(index,id:id,install:install)
    coordinator.fade(lot)
    RallyLog.record("Grundstück \(index) Straße=\(district) Modell=\(model.name) NPC=\(fleet.cars.count) phys_footprintMiB=\(RallyLog.memoryMB)")
    return true
  }

  private func facadeDetails(in model: Entity) -> [Entity] {
    var parts: [Entity] = []
    func visit(_ entity: Entity) {
      if ["Seam","Sill","Mullion","Pull","Stock_shelving"].contains(where: { entity.name.hasPrefix($0) }) {
        parts.append(entity)
      }
      for child in entity.children { visit(child) }
    }
    visit(model)
    return parts
  }

  func streamColliders(near interests: [SIMD3<Float>],install: (UUID,[SIMD3<Float>],[UInt32])->Void,unload: (UUID)->Void) {
    guard !interests.isEmpty else { return }
    for i in scenery.indices {
      let lot = scenery[i]
      guard !destroyed.contains(i) else { continue }
      let range: Float = lot.resident ? 2.6 : 1.9
      let needed = interests.contains { simd_distance_squared($0,lot.center) < range*range }
      guard needed != lot.resident else { continue }
      scenery[i].resident = needed
      if needed { installBox(i,id:lot.colliderID,install:install) }
      else { unload(lot.colliderID) }
    }
  }

  private func installBox(_ index: Int,id: UUID,install: (UUID,[SIMD3<Float>],[UInt32])->Void) {
    // Keep broad-phase bounds for navigation, but rotate the actual collider with the facade.
    let lot = scenery[index], box = lot.facadeBounds
    var vertices: [SIMD3<Float>] = []
    for y in [box.min.y,box.max.y] {
      for z in [box.min.z,box.max.z] {
        for x in [box.min.x,box.max.x] {
          vertices.append(lot.parent.convert(position:[x,y,z],to:nil))
        }
      }
    }
    install(id,vertices,[0,1,2,1,3,2,4,6,5,5,6,7,0,4,1,1,4,5,2,3,6,3,7,6,
                         0,2,4,2,6,4,1,5,3,3,5,7])
  }

  private struct BoxMeshKey: Hashable { let sx, sy, sz: Int }
  private var boxMeshes: [BoxMeshKey: MeshResource] = [:]
  private var boxMaterials: [UInt32: SimpleMaterial] = [:]
  private lazy var pavingMaterial = SimpleMaterial(color: UIColor(red:0.88,green:0.73,blue:0.66,alpha:1), isMetallic: false)

  private func cachedMaterial(for color: UIColor) -> SimpleMaterial {
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 1
    color.getRed(&r, green: &g, blue: &b, alpha: &a)
    let key = (UInt32(max(0, min(255, Int((r * 255).rounded())))) << 24)
      | (UInt32(max(0, min(255, Int((g * 255).rounded())))) << 16)
      | (UInt32(max(0, min(255, Int((b * 255).rounded())))) << 8)
      | UInt32(max(0, min(255, Int((a * 255).rounded()))))
    if let cached = boxMaterials[key] { return cached }
    let mat = SimpleMaterial(color: color, isMetallic: false)
    if boxMaterials.count < 32 { boxMaterials[key] = mat }
    return mat
  }

  @discardableResult private func box(_ size: SIMD3<Float>, _ color: UIColor, at point: SIMD3<Float>, in parent: Entity) -> ModelEntity {
    let key = BoxMeshKey(
      sx: Int((size.x * 10000).rounded()),
      sy: Int((size.y * 10000).rounded()),
      sz: Int((size.z * 10000).rounded())
    )
    let mesh: MeshResource
    if let cached = boxMeshes[key] {
      mesh = cached
    } else {
      let created = MeshResource.generateBox(size: size, cornerRadius: min(size.x,min(size.y,size.z))*0.13)
      if boxMeshes.count < 64 { boxMeshes[key] = created }
      mesh = created
    }
    let part = ModelEntity(mesh: mesh, materials: [cachedMaterial(for: color)])
    part.position = point
    parent.addChild(part)
    return part
  }

  static let houseStyles = ["Ocean", "Downtown", "Palm", "Motor", "Market", "Cinema"]
  private var residenceTemplates: [Int:Entity] = [:]
  private func residence(floors: Int,kind: Int) -> Entity {
    let key = kind*16+floors
    if let template = residenceTemplates[key] { return template.clone(recursive:true) }
    let name = "House_\(Self.houseStyles[kind])_\(floors)"
    if let url = Bundle.main.url(forResource:name,withExtension:"usdz",subdirectory:"RallyAssets"),
       let model = try? Entity.load(contentsOf:url) {
      model.name = name
      residenceTemplates[key] = model
      return model.clone(recursive:true)
    }
    RallyLog.record("Wohnhaus fehlt " + name)
    let height = Float(floors)*0.016
    let house = facade(size:[0.054,height,0.026])
    house.name = name
    house.children.first?.position.y += height/2
    residenceTemplates[key] = house
    return house.clone(recursive:true)
  }

  private func floorsForLot(_ kind: Int) -> Int { kind == 1 ? 6 : kind == 2 ? 1 : 3 }

  private struct SignKey: Hashable { let text: String; let depth: Float }
  private var signMeshes: [SignKey:MeshResource] = [:]

  private func signMesh(_ text: String, depth: Float) -> MeshResource {
    let key = SignKey(text:text,depth:depth)
    if let cached = signMeshes[key] { return cached }
    let mesh = MeshResource.generateText(text,extrusionDepth:depth,font:.boldSystemFont(ofSize:1),
                                         containerFrame:.zero,alignment:.left,lineBreakMode:.byClipping)
    if signMeshes.count < 32 { signMeshes[key] = mesh }
    return mesh
  }

  private func streetscape(parent:Entity,slot:Int,district:Int,kind:Int,item:RallyItem?,facade:Float) -> Entity {
    let stage = Entity()
    parent.addChild(stage)
    // Keep the real road visible. Only the sidewalk between each pair of seams is paved.
    if neighborhoods.indices.contains(district), neighborhoods[district].lots.indices.contains(slot) {
      let corners = neighborhoods[district].paving(slot)
      if corners.allSatisfy({ simd_length($0) < 0.1 }) {
        var path = MeshDescriptor(name:"Sidewalk")
        // A single mesh with narrow expansion joints, even on bends.
        var vertices: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        for tile in 0..<4 {
          let a = Float(tile) * 0.25 + 0.003
          let b = a + 0.244
          let i = UInt32(vertices.count)
          for fraction in [a,b] {
            vertices.append(corners[0] + (corners[2]-corners[0])*fraction)
            vertices.append(corners[1] + (corners[3]-corners[1])*fraction)
          }
          indices += [i,i+1,i+2,i+2,i+1,i+3]
        }
        path.positions = MeshBuffers.Positions(vertices)
        path.primitives = .triangles(indices)
        if let mesh = try? MeshResource.generate(from:[path]) {
          stage.addChild(ModelEntity(mesh:mesh,materials:[pavingMaterial]))
        }
      }
    }
    let accent: UIColor = district.isMultiple(of:2) ? RallyStoryArt.cream : RallyStoryArt.sand
    if let item {
      let shops = ["PALM MOTOR WORKS","SUNSET MOTO","BLUE PATROL","KEYS AIR","ROCKET CLUB"]
      let letters = ModelEntity(mesh:signMesh(shops[item.storefrontID],depth:0.012),
                                materials:[UnlitMaterial(color:accent)])
      let width = letters.visualBounds(relativeTo:letters).extents.x
      letters.scale = SIMD3(repeating:0.043/max(1,width))
      letters.position = [-0.0215,0.024,facade+0.002]
      box([0.047,0.008,0.002],RallyStoryArt.enamel,at:[0,0.026,facade+0.0005],in:stage)
      stage.addChild(letters)
      // Canvas over the storefront, above the entry clearance.
      let awning = box([0.048,0.001,0.009],RallyStoryArt.clay,at:[0,0.021,facade+0.005],in:stage)
      awning.orientation = simd_quatf(angle:0.19,axis:[1,0,0])
      box([0.048,0.001,0.001],RallyStoryArt.cream,at:[0,0.0195,facade+0.009],in:stage)
    }
    if slot == 0 {
      box([0.001,0.019,0.001],.lightGray,at:[-0.041,0.010,0.035],in:stage)
      box([0.023,0.005,0.001],RallyStoryArt.enamel,at:[-0.041,0.019,0.035],in:stage)
      let name = RallyNeighborhood.names[district % RallyNeighborhood.names.count]
      let sign = ModelEntity(mesh:signMesh(name.uppercased(),depth:0.01),materials:[UnlitMaterial(color:.white)])
      sign.scale = SIMD3(repeating:0.021/max(1,sign.visualBounds(relativeTo:sign).extents.x))
      sign.position = [-0.0515,0.018,0.0356]
      stage.addChild(sign)
    }
    // Shared street furniture occupies the gaps between lots, away from doors.
    if (slot+district).isMultiple(of:3) || kind == 2 {
      box([0.012,0.001,0.015],UIColor(red:0.32,green:0.45,blue:0.23,alpha:1),at:[0.041,0.0001,0.014],in:stage)
      box([0.002,0.029,0.002],UIColor(red:0.47,green:0.35,blue:0.26,alpha:1),at:[0.041,0.015,0.014],in:stage)
      if let crown = palmCrown?.clone(recursive:true) {
        crown.position = [0.041,0.029,0.014]
        crown.orientation = simd_quatf(angle:Float(slot + district)*2.4,axis:[0,1,0])
        stage.addChild(crown)
      }
    } else if slot.isMultiple(of:2) {
      box([0.001,0.029,0.001],.darkGray,at:[0.041,0.015,0.026],in:stage)
      box([0.005,0.002,0.002],.white,at:[0.041,0.030,0.026],in:stage)
    }
    return stage
  }

  private func populateStreet(_ lot:Entity,center:SIMD3<Float>,district:Int,avoiding:[SIMD3<Float>]) {
    let road = center + lot.orientation.act([0,0,0.116])
    guard !avoiding.contains(where:{ simd_distance($0,road) < 0.11 }),
          clearForTraffic(road,radius:0.036) else { return }
    let actors = Entity()
    lot.addChild(actors)
    actors.position = [0,-0.0008,0.116]
    let density = roomDensity
    fleet.activeCarLimit = density.streetCarCap
    let carCount = fleet.cars.filter({ $0.model != nil }).count < density.streetCarCap ? 1 : 0
    fleet.spawn(tile:actors,block:district,count:carCount,center:road,orientation:lot.orientation) { p in
      self.clearForTraffic(p,radius:0.023) && !self.fleet.cars.contains { simd_distance(p,$0.position)<0.055 }
    }
    guard traffic.count < density.pedestrianCap else { return }
    let walker = RallyWalker(background:true)
    actors.addChild(walker.root)
    walker.root.position = [-0.032,0,-0.032]
    traffic.append((walker.root,walker,[0,0,0],0,0.032,UUID(),[0.0025,0.007,0.0025]))
  }

  static func canReach(_ p: SIMD3<Float>, item: SIMD3<Float>) -> Bool {
    simd_distance(p, item) <= RallyScale.metres(1.3)
  }

  static func nearEntrance(_ local: SIMD3<Float>) -> Bool {
    let halfWidth = RallyScale.metres(4.5)
    let depth = RallyScale.metres(5)
    return abs(local.y) < RallyScale.metres(2) && abs(local.x) <= halfWidth
      && (0...depth).contains(local.z)
  }

  func entry(at p: SIMD3<Float>) -> Int? {
    rewards.keys.filter { i in
      let lot = self.scenery[i]
      guard simd_distance_squared(p,lot.center) < 0.25 else { return false }
      return Self.nearEntrance(lot.parent.convert(position:p,from:nil) - [0,0,lot.entryZ])
    }.min { simd_distance(p, anchors[$0].position(relativeTo: nil)) < simd_distance(p, anchors[$1].position(relativeTo: nil)) }
  }

  func highlight(_ i: Int?) {
    guard highlighted != i else { return }
    if let old = highlighted { anchors[old].findEntity(named: "Entrance light")?.scale = SIMD3(repeating: 1) }
    highlighted = i
    if let i { anchors[i].findEntity(named: "Entrance light")?.scale = SIMD3(repeating: 1.4) }
  }

  func visit(_ index: Int, from start: SIMD3<Float>, now: TimeInterval) -> RallyVisit? {
    guard entry(at:start) == index else { return nil }
    let lot = scenery[index]
    let entry = lot.parent.convert(position:[0,0,lot.entryZ],to:nil)
    let exit = lot.parent.convert(position:[0,0,lot.entryZ+RallyScale.metres(4.6-2.75)],to:nil)
    return RallyVisit(index:index,start:start,entry:entry,exit:exit,began:now)
  }

  func exitPosition(_ route: RallyVisit, surface: (SIMD3<Float>) -> SIMD3<Float>?) -> SIMD3<Float> {
    let lot = scenery[route.index]
    for depth: Float in [0.014,0.022,0.032,0.043] {
      for side: Float in [0,-0.012,0.012,-0.024,0.024] {
        let p = lot.parent.convert(position:[side,0,lot.entryZ+depth],to:nil)
        if permits(p), let floor = surface(p), permits(floor) { return floor }
      }
    }
    return route.start
  }

  func finish(_ index: Int) {
    visited.insert(index)
    RallyLog.record("Gebäudebesuch \(index)")
    highlight(nil)
    coordinator.remove(anchors[index].findEntity(named: "collectible"))
    if let light = anchors[index].findEntity(named: "Entrance light") as? ModelEntity {
      light.model?.materials = [UnlitMaterial(color: ComicControls.lemon)]
      light.isEnabled = true
    }
  }
  func permits(_ p: SIMD3<Float>) -> Bool {
    for car in fleet.cars where car.control != .player {
      let local = car.pose.convert(position: p, from: nil)
      if abs(local.x) < car.half.x + 0.002 && abs(local.z) < car.half.z + 0.002 && abs(local.y) < 0.025 { return false }
    }
    for actor in traffic {
      let local = actor.entity.convert(position: p, from: nil)
      if abs(local.x) < actor.half.x + 0.002 && abs(local.z) < actor.half.z + 0.002 &&
         abs(local.y - actor.half.y) < actor.half.y + 0.003 { return false }
    }
    for index in originalBoxes.indices where !destroyed.contains(index) {
      let box = originalBoxes[index]
      guard p.x > box.min.x-0.002, p.x < box.max.x+0.002,
            p.z > box.min.z-0.002, p.z < box.max.z+0.002 else { continue }
      // A rotated shop's world-aligned box can extend beyond its door.
      let lot = scenery[index]
      let local = lot.parent.convert(position:p,from:nil)
      let bounds = lot.facadeBounds
      if local.z >= bounds.max.z+0.002 || local.z <= bounds.min.z-0.002 ||
         local.x >= bounds.max.x+0.002 || local.x <= bounds.min.x-0.002 { continue }
      return false
    }
    return true
  }
}

/// Positions are AR-world metres. Start the wait on the frame that reaches the threshold.
struct RallyVisit {
  let index: Int
  let start, entry, exit: SIMD3<Float>
  let began: TimeInterval
  private(set) var entered: TimeInterval? = nil

  mutating func sample(at now: TimeInterval) -> (position: SIMD3<Float>, hidden: Bool, done: Bool) {
    let approach = Double(simd_distance(start, exit)) / 0.035
    let crossing = max(0.15, Double(simd_distance(exit, entry)) / 0.035)
    func lerp(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ fraction: Double) -> SIMD3<Float> {
      a + (b-a) * Float(max(0,min(1,fraction)))
    }
    if entered == nil {
      let elapsed = now - began
      if elapsed < approach { return (lerp(start,exit,elapsed / approach),false,false) }
      if elapsed < approach + crossing { return (lerp(exit,entry,(elapsed-approach)/crossing),false,false) }
      entered = now
    }
    let returning = now - (entered ?? now) - 2
    if returning < 0 { return (entry,true,false) }
    return (lerp(entry,exit,returning/crossing),false,returning >= crossing)
  }
}
