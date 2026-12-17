import ARKit
import RealityKit

enum RallyScale {
  static let factor: Float = 0.05 / 6.5
  static func metres(_ fullSize: Float) -> Float { fullSize * factor }
}

@preconcurrency @MainActor
final class RallyDistrict {
  private var anchors: [AnchorEntity] = []
  private var details: [(anchor: AnchorEntity, parts: [Entity], visible: Bool)] = []
  private var lastLOD: TimeInterval = -.infinity
  private var highlighted: Int?
  private var lastAttempt: TimeInterval = -.infinity
  private struct LotRender {
    let parent: Entity
    let center: SIMD3<Float>
    let style, district, kind: Int
    var front: Entity?
    var stage: Entity?
    let facadeBounds: BoundingBox
    let entryZ: Float
    let collisionBoxes: Range<Int>
    let colliderID: UUID
    var resident = true
    var silhouette: ModelEntity? = nil
  }
  private lazy var palmCrown: Entity? = {
    guard let url = Bundle.main.url(forResource:"PalmCrown",withExtension:"usdz",subdirectory:"RallyAssets") else { return nil }
    return try? Entity.load(contentsOf:url)
  }()
  private var scenery: [LotRender] = []
  private lazy var distantFacade = ModelEntity(mesh:.generateBox(size:1),
    materials:[SimpleMaterial(color:.systemTeal,isMetallic:false)])


  let fleet = RallyTraffic()
  private var floorTrafficAnchor: AnchorEntity?
  private var floorTrafficCursor = 0
  private var nextTrafficSample: TimeInterval = 0

  var pressureUntil: TimeInterval = 0
  func releaseUnusedResources() {
    hideSamples()
    residenceTemplates.removeAll()
    signMeshes.removeAll()
  }

  func reset() {
    hideSamples()
    blockedCells.removeAll()
    fleet.reset()
    floorTrafficAnchor?.removeFromParent()
    floorTrafficAnchor = nil
    floorTrafficCursor = 0
    nextTrafficSample = 0
    map = RallyFloorMap()
    RallyLog.record("Viertel entfernt: \(neighborhoods.count)")
    neighborhoods.removeAll()
    rewards.removeAll()
    scenery.removeAll()
    nextSample = 0
    scanCursor = 0
    builtCounts.removeAll()
    for anchor in anchors { anchor.removeFromParent() }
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
  }

  func updateDetail(view: ARView, camera: SIMD3<Float>, time: TimeInterval, walkerPosition: SIMD3<Float>?, parkedCar: Entity?,
                    raceCars: [SIMD3<Float>] = [],
                    install: (UUID,[SIMD3<Float>],[UInt32])->Void, unload: (UUID)->Void,
                    updateActor: (UUID, SIMD3<Float>, SIMD3<Float>, Float) -> Void) {
    let dt = Float(min(0.08, max(0, time - (lastFrame ?? time))))
    lastFrame = time
    let obstacles = [walkerPosition, parkedCar?.position(relativeTo:nil)].compactMap { $0 }
      + traffic.map { $0.entity.position(relativeTo:nil) } + raceCars
    if time >= pressureUntil, time >= nextTrafficSample, fleet.hasFloorStopCapacity,
       case .normal = view.session.currentFrame?.camera.trackingState {
      nextTrafficSample = time + 0.45
      let player = walkerPosition ?? parkedCar?.position(relativeTo:nil) ?? camera
      let focus = hypot(camera.x-player.x,camera.z-player.z) < 0.9 ? player : camera
      populateFloor(near:focus, in:view, avoiding:obstacles)
    }
    fleet.tick(view: view, dt: dt, time: time, camera: camera,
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
      let near = simd_distance(center,camera) < 2.6
      actor.entity.isEnabled = near
      if near { actor.walker?.animate(dt: dt, velocity: blocked ? .zero : forward * speed) }
    }
    guard time - lastLOD > 0.35 else { return }
    lastLOD = time
    let vehicles = fleet.cars.filter { $0.control == .driving || $0.control == .waiting }.map(\.position)
    let interests = [camera] + [walkerPosition,parkedCar?.position(relativeTo:nil)].compactMap { $0 } + raceCars + vehicles
    streamColliders(near:interests,install:install,unload:unload)
    updateScenery(camera:camera,time:time)
  }

  func updateScenery(camera: SIMD3<Float>, time: TimeInterval) {
    for i in scenery.indices {
      let lot = scenery[i], distance = simd_distance(camera,lot.center)
      let detailedRange: Float = time < pressureUntil ? 1.2 : 3.0
      let unloadRange: Float = time < pressureUntil ? 1.8 : 4.0
      if !destroyed.contains(lot.collisionBoxes.upperBound-2) && lot.front == nil && distance >= detailedRange && distance < unloadRange && lot.silhouette == nil {
        let shell = distantFacade.clone(recursive:false)
        shell.position = lot.facadeBounds.center
        shell.scale = lot.facadeBounds.extents
        lot.parent.addChild(shell)
        scenery[i].silhouette = shell
      } else if distance >= unloadRange {
        lot.silhouette?.removeFromParent()
        scenery[i].silhouette = nil
      }
      if distance > detailedRange, let front = lot.front {
        front.removeFromParent()
        lot.stage?.removeFromParent()
        scenery[i].front = nil
        scenery[i].stage = nil
        details[i].parts.removeAll()
      } else if distance < (time < pressureUntil ? 0.85 : 2.6), lot.front == nil {
        lot.silhouette?.removeFromParent()
        scenery[i].silhouette = nil
        let model = shopTemplates[lot.style]?.clone(recursive:true) ?? residence(floors:floorsForLot(lot.kind),kind:lot.kind)
        if shopTemplates[lot.style] != nil { model.scale = SIMD3(repeating:RallyScale.factor) }
        lot.parent.addChild(model)
        scenery[i].front = model
        details[i].parts = facadeDetails(in:model)
        details[i].visible = true
        scenery[i].stage = buildBlock(lot.style,district:lot.district,kind:lot.kind,center:lot.center,
          anchor:lot.parent,front:model,lotIndex:i,firstLoad:false)
        hideRuins(i)
        break
      }
    }
    for index in details.indices {
      let visible = simd_distance(details[index].anchor.position(relativeTo: nil), camera) < (details[index].visible ? 0.95 : 0.82)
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
        view.scene.addAnchor(anchor)
        floorTrafficAnchor = anchor
      }
      let yaw = Float(cell.seed % 360) * .pi / 180
      if let anchor = floorTrafficAnchor, fleet.addFloorStop(point,in:anchor,yaw:yaw) { return }
    }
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
      let box = originalBoxes[index]
      var near: Float = 0, far = best.1
      for axis in 0..<3 {
        let v = direction[axis]
        if abs(v) < 0.00001 {
          if origin[axis] < box.min[axis] || origin[axis] > box.max[axis] { far = -1; break }
        } else {
          let a = (box.min[axis]-origin[axis])/v, b = (box.max[axis]-origin[axis])/v
          near = max(near,min(a,b))
          far = min(far,max(a,b))
        }
      }
      if near <= far && near < best.1 { best = (index,near) }
    }
    return best
  }

  func contactBox(collider: UUID, point: SIMD3<Float>) -> Int? {
    guard let lot = scenery.first(where:{ $0.colliderID == collider }) else { return nil }
    func distance(_ index: Int) -> Float {
      let box = originalBoxes[index]
      return simd_distance(point,simd_clamp(point,box.min,box.max))
    }
    guard let hit = lot.collisionBoxes.filter({ !destroyed.contains($0) }).min(by:{ distance($0)<distance($1) }),
          distance(hit) < 0.004 else { return nil }
    return hit
  }

  private func hideRuins(_ i: Int) {
    let lot = scenery[i], rear = lot.collisionBoxes.upperBound-1
    if destroyed.contains(rear) {
      lot.stage?.findEntity(named:"Rear building")?.removeFromParent()
      for sign in Array(lot.stage?.children.map { $0 } ?? []) where sign.name == "Rear sign" {
        sign.removeFromParent()
      }
    }
    if destroyed.contains(rear-1) {
      lot.front?.removeFromParent()
      lot.silhouette?.removeFromParent()
      scenery[i].silhouette = nil
      scenery[i].front = Entity()
      lot.parent.findEntity(named:"Entrance light")?.removeFromParent()
      details[i].parts.removeAll()
    }
  }

  func demolish(_ index: Int, at point: SIMD3<Float>, stage: Entity, effects: RallyDestruction,
                install: (UUID,[SIMD3<Float>],[UInt32])->Void, unload: (UUID)->Void) -> Bool {
    guard !destroyed.contains(index), let i = scenery.firstIndex(where:{ $0.collisionBoxes.contains(index) }) else { return false }
    let lot = scenery[i], rear = lot.collisionBoxes.upperBound-1
    guard index == rear || (index == rear-1 && rewards[i] == nil) else { return false }
    let floors = index == rear ? rearFloors(lot.kind,i) : floorsForLot(lot.kind)
    let name = "House_\(Self.houseStyles[lot.kind])_\(floors)_fractured"
    guard let url = Bundle.main.url(forResource:name,withExtension:"usdz",subdirectory:"RallyAssets"),
          let pieces = try? Entity.load(contentsOf:url) else { return false }
    let parts = (0..<12).compactMap { pieces.findEntity(named:String(format:"Shard%02d",$0)) }
    guard parts.count == 12 else { return false }
    lot.parent.addChild(pieces)
    if index == rear {
      pieces.position = [0,0,-0.073]
      pieces.scale = rearScale(lot.kind,lot.center)
    }
    for part in parts { effects.eject(part,from:point,stage:stage) }
    pieces.removeFromParent()
    destroyed.insert(index)
    publishBuildings()
    hideRuins(i)
    if lot.resident {
      if lot.collisionBoxes.allSatisfy({ destroyed.contains($0) }) {
        scenery[i].resident = false
        unload(lot.colliderID)
      } else {
        installBoxes(lot.collisionBoxes,id:lot.colliderID,install:install)
      }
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
  private var builtCounts: [Int:Int] = [:]
  private var nextSample: Double = 0
  private var scanCursor = 0
  private var shopTemplates: [Int:Entity] = [:]
  private var rewards: [Int:RallyItem] = [:]
  private let scanHull = ShapeResource.generateBox(size: [0.08,0.09,0.08])
  private static let offsets: [(x:Int,z:Int)] = (-7...7).flatMap { z in (-7...7).map { (x:$0,z:z) } }.sorted {
    max(abs($0.x),abs($0.z)) < max(abs($1.x),abs($1.z))
  }

  private var blockedCells = Set<RallyCell>()
  private var sampleOverlay: AnchorEntity?
  private var candidateCount = 0
  private var rejection = "Boden wird vermessen"
  func hideSamples() { sampleOverlay?.removeFromParent(); sampleOverlay = nil }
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
    view.scene.addAnchor(overlay); sampleOverlay = overlay
  }
  private var lastFloor: Float = 0
  var scanSummary: String {
    let rendered = scenery.reduce(0) { count,lot in
      let front = lot.front?.scene != nil ? 1 : 0
      let rear = lot.stage?.findEntity(named:"Rear building")?.scene != nil ? 1 : 0
      return count+front+rear
    }
    return String(format:"Boden %.2f m² · stabil %.2f m²", Float(map.observedCount+blockedCells.count)*0.0064,Float(map.stableCount)*0.0064)
      + "\nViertel \(neighborhoods.count) · Häuser \(scenery.count * 2) · sichtbar \(rendered)"
      + "\nShopmodelle \(shopTemplates.count)"
      + "\nHinderniszellen \(blockedCells.count) · Kandidaten \(candidateCount)"
      + "\n" + rejection
  }

  func reward(_ index: Int) -> RallyItem? { rewards[index] }

  var raceReservation: ((SIMD3<Float>)->Bool)?
  func explore(in view: ARView, time: Double, floorY: Float, player: SIMD3<Float>, car: SIMD3<Float>,
               install: (UUID,[SIMD3<Float>],[UInt32])->Void) {
    let camera = view.cameraTransform.translation
    guard time >= pressureUntil else { return }
    lastFloor = floorY
    guard time >= nextSample, case .normal = view.session.currentFrame?.camera.trackingState,
          camera.x.isFinite, camera.z.isFinite, abs(camera.x)<1000, abs(camera.z)<1000, floorY.isFinite else { return }
    nextSample = time + 0.045
    var focus = car, sampleY = floorY
    if hypot(car.x-camera.x,car.z-camera.z) > 0.9 {
      focus = camera
      if let hit = view.raycast(from:CGPoint(x:view.bounds.midX,y:view.bounds.midY),allowing:.existingPlaneGeometry,alignment:.horizontal).first {
        let p = hit.worldTransform.columns.3
        if p.y.isFinite, hypot(p.x-camera.x,p.z-camera.z)<1.2,
           (hit.anchor as? ARPlaneAnchor)?.classification == .floor || abs(p.y-floorY)<0.055 {
          focus = [p.x,p.y,p.z]; sampleY = p.y
        }
      }
    }
    let origin = RallyCell(focus)
    for _ in 0..<3 {
      let offset = Self.offsets[scanCursor]
      scanCursor = (scanCursor+1) % Self.offsets.count
      let cell = origin.offset(offset.x,offset.z)
      let p = cell.point(sampleY)
      blockedCells.remove(cell)
      map.observe(cell,floor: sampleFloor(p,in: view),time: time)
    }
    guard time-lastAttempt >= 0.42 else { return }
    lastAttempt = time
    for ordinal in neighborhoods.indices {
      let district = neighborhoods[ordinal], builtLots = builtCounts[ordinal,default:0]
      guard builtLots < district.lots.count else { continue }
      let center = district.lots[builtLots]
      guard raceReservation?(center) != true, hypot(center.x-camera.x,center.z-camera.z) < 1.3, map.covers(center,radius: 0.095),
            Self.clearSite(center,player: player,car: car,occupied: fleet.cars.map { $0.position }) else { continue }
      let item = RallyItem(rawValue: rewards.count)
      if addLot(center: center,angle: district.angles[builtLots],district: ordinal,kind: district.kind,
                item: item,in: view,install: install) {
        rejection = "Gebäude platziert"
        builtCounts[ordinal] = builtLots+1
      }
      return
    }
    guard neighborhoods.count < 12 else { return }
    candidateCount = 0
    rejection = "Stabiler Boden oder freie Grundstücksfläche fehlt"
    for offset in Self.offsets {
      let cell = origin.offset(offset.x,offset.z)
      guard let y = map.floor(cell) else { continue }
      let p = cell.point(y)
      guard neighborhoods.allSatisfy({ simd_distance($0.center,p)>0.74 }),
            map.covers(p,radius: 0.047) else { continue }
      candidateCount += 1
      let next = RallyNeighborhood(cell: cell,floor: y,ordinal: neighborhoods.count,compact: !map.covers(p,radius:0.25))
      guard let lot = next.lots.first, raceReservation?(lot) != true, map.covers(lot,radius:0.095), Self.clearSite(lot,player: player,car: car,occupied: []) else { continue }
      rejection = "Bauplatz bestätigt"
      neighborhoods.append(next)
      RallyLog.record("Viertel \(neighborhoods.count) Typ=\(next.kind) phys_footprintMiB=\(RallyLog.memoryMB)")
      return
    }
  }

  private func sampleFloor(_ p: SIMD3<Float>, in view: ARView) -> Float? {
    var level: Float?
    for dx: Float in [-0.039,0.039] {
      for dz: Float in [-0.039,0.039] {
        let q = ARRaycastQuery(origin: p+[dx,0.075,dz],direction: [0,-1,0],allowing: .existingPlaneGeometry,alignment: .horizontal)
        guard let hit = view.session.raycast(q).first, let plane = hit.anchor as? ARPlaneAnchor,
              plane.classification == .floor || plane.classification == .none else { return nil }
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

  func addLot(center: SIMD3<Float>, angle: Float, district: Int, kind: Int,item: RallyItem?, in view: ARView,
                      install: (UUID,[SIMD3<Float>],[UInt32])->Void) -> Bool {
        let index = item == .rocket ? 2 : (item?.rawValue ?? 4)
        let model: Entity
        if let item {
          if shopTemplates[index] == nil, let url = Bundle.main.url(forResource:"Shop"+String(index),withExtension:"usdz",subdirectory:"RallyAssets") {
            shopTemplates[index] = try? Entity.load(contentsOf:url)
          }
          if let shop = shopTemplates[index] {
            model = shop.clone(recursive:true)
            model.scale = SIMD3(repeating:RallyScale.factor)
          } else { model = residence(floors:floorsForLot(kind),kind:kind) }
          rewards[anchors.count] = item
        } else { model = residence(floors:floorsForLot(kind),kind:kind) }
        let rotation = simd_quatf(angle:angle,axis:[0,1,0])
        let p = center + rotation.act([0,0.0008,0.016])
        let anchor = AnchorEntity(world:p)
        anchor.name = "diag.lot"
        let lot = Entity()
        lot.orientation = rotation
        anchor.addChild(lot)
        lot.addChild(model)
        if let item, let display = item.model() {
          display.name = "collectible"
          display.position = [0,RallyScale.metres(4.5),0]
          display.scale *= 1.8
          lot.addChild(display)
        }
        let facade = max(model.visualBounds(relativeTo: lot).max.z, RallyScale.metres(2.75))
        for (name, z) in [("Rally entry", Float(2.75)), ("Rally exit", Float(4.6))] {
          let point = Entity()
          point.name = name
          point.position.z = facade + RallyScale.metres(z - 2.75)
          lot.addChild(point)
        }
        let marker = ModelEntity(mesh: .generateBox(size: [0.012,0.0004,0.002]),
                                 materials: [UnlitMaterial(color: .systemTeal)])
        marker.position = [0,0.0005,facade + RallyScale.metres(0.7)]
        marker.name = "Entrance light"
        marker.isEnabled = item != nil
        lot.addChild(marker)
        details.append((anchor,facadeDetails(in:model),true))
        view.scene.addAnchor(anchor)
        anchors.append(anchor)
        let firstBox = originalBoxes.count
        let stage = buildBlock(index,district:district,kind:kind,center:center,anchor:lot,front:model,
          lotIndex:anchors.count-1,firstLoad:true)
        let id = UUID(), range = firstBox..<originalBoxes.count
        publishBuildings()
        scenery.append(LotRender(parent:lot,center:center,style:index,district:district,kind:kind,front:model,stage:stage,
          facadeBounds:model.visualBounds(relativeTo:lot),entryZ:facade,collisionBoxes:range,colliderID:id))
        installBoxes(range,id:id,install:install)
        RallyLog.record("Grundstück \(anchors.count) Viertel=\(district) NPC=\(fleet.cars.count) phys_footprintMiB=\(RallyLog.memoryMB)")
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
      guard lot.collisionBoxes.contains(where:{ !destroyed.contains($0) }) else { continue }
      let range: Float = lot.resident ? 3.8 : 2.8
      let needed = interests.contains { simd_distance_squared($0,lot.center) < range*range }
      guard needed != lot.resident else { continue }
      scenery[i].resident = needed
      if needed { installBoxes(lot.collisionBoxes,id:lot.colliderID,install:install) }
      else { unload(lot.colliderID) }
    }
  }

  private func installBoxes(_ range: Range<Int>,id: UUID,install: (UUID,[SIMD3<Float>],[UInt32])->Void) {
      var vertices: [SIMD3<Float>] = []
      var indices: [UInt32] = []
      for index in range where !destroyed.contains(index) {
        let box = originalBoxes[index]
        let base = UInt32(vertices.count)
        for y in [box.min.y,box.max.y] {
          for z in [box.min.z,box.max.z] {
            for x in [box.min.x,box.max.x] { vertices.append([x,y,z]) }
          }
        }
        let faces: [UInt32] = [0,1,2,1,3,2,4,6,5,5,6,7,0,4,1,1,4,5,2,3,6,3,7,6,
                               0,2,4,2,6,4,1,5,3,3,5,7]
        indices.append(contentsOf: faces.map { base + $0 })
      }
      if !indices.isEmpty { install(id, vertices, indices) }
  }

  @discardableResult private func box(_ size: SIMD3<Float>, _ color: UIColor, at point: SIMD3<Float>, in parent: Entity) -> ModelEntity {
    let part = ModelEntity(mesh: .generateBox(size: size, cornerRadius: min(size.x,min(size.y,size.z))*0.13), materials: [SimpleMaterial(color: color, isMetallic: false)])
    part.position = point
    parent.addChild(part)
    return part
  }

  private func repeatedBoxes(_ centers: [SIMD3<Float>], size: SIMD3<Float>, color: UIColor, parent: Entity) {
    var positions: [SIMD3<Float>] = [], normals: [SIMD3<Float>] = [], indices: [UInt32] = []
    for center in centers {
      for axis in 0..<3 {
        for sign: Float in [-1,1] {
          var normal = SIMD3<Float>.zero, u = normal, v = normal
          normal[axis] = sign
          u[(axis+1)%3] = sign
          v[(axis+2)%3] = 1
          let base = UInt32(positions.count)
          for corner in [normal-u-v,normal+u-v,normal+u+v,normal-u+v] {
            positions.append(center+corner*size*0.5); normals.append(normal)
          }
          indices += [base,base+1,base+2,base,base+2,base+3]
        }
      }
    }
    var mesh = MeshDescriptor(name:"Facade")
    mesh.positions = MeshBuffers.Positions(positions)
    mesh.normals = MeshBuffers.Normals(normals)
    mesh.primitives = .triangles(indices)
    if let resource = try? MeshResource.generate(from:[mesh]) {
      parent.addChild(ModelEntity(mesh:resource,materials:[SimpleMaterial(color:color,isMetallic:false)]))
    } else {
      for center in centers { box(size,color,at:center,in:parent) }
    }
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
    let house = Entity()
    let paints: [UIColor] = [UIColor(red: 0.96,green: 0.72,blue: 0.66,alpha: 1), .systemTeal, .systemPink, UIColor(red: 0.62,green: 0.85,blue: 0.75,alpha: 1), .systemBrown]
    // The shell spans all floors. Repeated glazing and ledges share one mesh per finish.
    let shellHeight = Float(floors)*0.016
    box([0.052,shellHeight,0.024], paints[(floors-1)%paints.count], at:[0,shellHeight/2,0], in:house)
    var ledges: [SIMD3<Float>] = [], windows: [SIMD3<Float>] = []
    for level in 0..<floors {
      let y = Float(level) * 0.016
      ledges.append([0,y+0.015,0])
      if level == 0 {
        for side: Float in [-1,1] {
          let awning = ModelEntity(mesh: .generateBox(size: [0.021,0.0008,0.009],cornerRadius: 0.00035),
            materials: [SimpleMaterial(color: floors.isMultiple(of: 2) ? .systemPink : .systemTeal,isMetallic: false)])
          awning.position = [side*0.014,0.013,0.015]
          awning.orientation = simd_quatf(angle: 0.22,axis: [1,0,0])
          house.addChild(awning)
        }
      }
      for x: Float in [-0.017,0,0.017] {
        windows.append([x,y+0.009,0])
      }
    }
    repeatedBoxes(ledges,size:[0.054,0.0013,0.026],color:.white,parent:house)
    repeatedBoxes(windows,size:[0.009,0.007,0.0245],color:.darkGray,parent:house)
    let roofY = Float(floors)*0.016
    let ivory = UIColor(red:0.98,green:0.93,blue:0.81,alpha:1)
    let glazing = UIColor(red:0.17,green:0.39,blue:0.40,alpha:1)
    if kind == 0 {
      // Stepped parapets, porthole glazing and horizontal bands along Ocean Drive.
      for tier in 0..<3 {
        let width = 0.036-Float(tier)*0.009
        box([width,0.0025,0.017],ivory,at:[0,roofY+Float(tier)*0.0025,0],in:house)
      }
      for side: Float in [-1,1] {
        let window = ModelEntity(mesh:.generateSphere(radius:1),materials:[SimpleMaterial(color:glazing,isMetallic:true)])
        window.scale = [0.003,0.003,0.0006]; window.position = [side*0.02,roofY-0.006,0.0125]; house.addChild(window)
      }
    } else if kind == 1 {
      for column: Float in [-0.022,-0.011,0,0.011,0.022] {
        box([0.001,roofY,0.0014],ivory,at:[column,roofY/2,0.0125],in:house)
      }
      box([0.026,0.006,0.014],glazing,at:[0.006,roofY+0.003,0],in:house)
    } else if kind == 2 {
      let tile = SimpleMaterial(color:UIColor(red:0.67,green:0.31,blue:0.20,alpha:1),isMetallic:false)
      for side: Float in [-1,1] {
        let slope = ModelEntity(mesh:.generateBox(size:[0.058,0.0018,0.016]),materials:[tile])
        slope.position = [0,roofY+0.0035,side*0.007]
        slope.orientation = simd_quatf(angle:side*0.36,axis:[1,0,0]); house.addChild(slope)
      }
    }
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

  private func rearFloors(_ kind: Int, _ index: Int) -> Int {
    kind == 1 ? 5 + index%3 : kind == 2 ? 1 + index%2 : 2 + index%3
  }

  private func rearScale(_ kind: Int, _ center: SIMD3<Float>) -> SIMD3<Float> {
    let width = 0.88 + Float(RallyCell(center).seed % 23) * 0.01
    return [width*(kind == 2 ? 1.22 : 1),1,kind == 1 ? 1.27 : 1]
  }

  private func buildBlock(_ index: Int, district: Int, kind: Int, center: SIMD3<Float>, anchor: Entity,
                          front: Entity,lotIndex: Int,firstLoad: Bool) -> Entity {
    let stage = Entity()
    anchor.addChild(stage)
    stage.position = [0,-0.0008,-0.016]
    let rear = residence(floors: rearFloors(kind,lotIndex),kind:kind)
    let seed = RallyCell(center).seed
    rear.name = "Rear building"
    rear.scale = rearScale(kind,center)
    rear.position = [0,0.0008,-0.057]
    // Soft, oval landscaped lots leave the surrounding scanned floor open.
    let green = ModelEntity(mesh:.generateSphere(radius:1),materials:[SimpleMaterial(
      color: kind == 1 ? .lightGray : UIColor(red:0.32,green:0.53,blue:0.36,alpha:1),isMetallic:false)])
    green.scale = [kind == 2 ? 0.056 : 0.040,0.00055,0.032]
    green.position = [0,0.0002,-0.052]
    stage.addChild(green)
    stage.addChild(rear)
    let shops = ["PALM MOTOR WORKS","CORAL CURIOS","TIDE SUPPLY","KEYS AIR","SURF MOTEL"]
    let venueNames = [["BAY DINER","OCEAN HOTEL"],["TRADE CENTER","GRAND ARCADE","METRO TOWER"],
      ["PALM VILLA","GARDEN COURT"],["SERVICE BAY","MOTOR CLUB"],["MARKET HALL","CORAL PLAZA"],["CINEMA","SUNSET CLUB"]]
    let venue = venueNames[kind][(lotIndex + Int(seed % 7)) % venueNames[kind].count]
    let builtInFacade = front.name.hasPrefix("House_")
    let rearSignZ = rear.position.z + 0.0186 * rear.scale.z
    var signs = [(venue,rearSignZ,Float(0.013))]
    if !builtInFacade {
      let label = rewards[lotIndex] == .rocket ? "ROCKET CLUB" : shops[index]
      signs.append((label,0.039,0.027))
    }
    for (text, z, y) in signs {
      let letters = ModelEntity(mesh:signMesh(text,depth:0.012),
        materials: [UnlitMaterial(color: index.isMultiple(of: 2) ? .cyan : .systemPink)])
      let width = letters.visualBounds(relativeTo: letters).extents.x
      letters.scale = SIMD3(repeating: 0.043/max(1,width))
      letters.position = [-0.0215,y,z+0.001]
      let backing = box([0.047,0.008,0.002], .darkGray, at: [0,y+0.002,z], in: stage)
      if z == rearSignZ {
        letters.name = "Rear sign"
        backing.name = "Rear sign"
      }
      stage.addChild(letters)
    }
    // Facade elements sit on either side of the existing +Z entrance.
    let coral = UIColor(red: 0.89,green: 0.46,blue: 0.43,alpha: 1)
    let cream = UIColor(red: 0.98,green: 0.93,blue: 0.81,alpha: 1)
    let frontage: [UIColor] = [cream,coral,.darkGray,.lightGray,.systemTeal]
    if !builtInFacade {
      var slats: [SIMD3<Float>] = []
      for side: Float in [-1,1] {
        box([0.017,0.024,0.002], frontage[index], at: [side*0.022,0.013,0.038], in: stage)
        if index == 0 || index == 3 {
          for slat in 0..<8 {
            slats.append([side*0.022,0.004+Float(slat)*0.0024,0.0394])
          }
        } else {
          box([0.015,0.017,0.001], .systemTeal, at: [side*0.022,0.012,0.0394], in: stage)
          box([0.019,0.002,0.005], cream, at: [side*0.022,0.023,0.040], in: stage)
        }
      }
      if !slats.isEmpty { repeatedBoxes(slats,size:[0.015,0.0012,0.001],color:.gray,parent:stage) }
    }
    if index == 0 || index == 3 {
      let bayX: Float = -0.048
      for x: Float in [-0.014,0.014] {
        for z: Float in [-0.023,0.023] {
          let post = SIMD3<Float>(bayX+x,0.015,z)
          box([0.0015,0.029,0.0015], cream, at: post, in: stage)
          let half = SIMD3<Float>(0.00075,0.0145,0.00075)
          if firstLoad {
            let world = center + anchor.orientation.act(post)
            originalBoxes.append(BoundingBox(min:world-half,max:world+half))
          }
        }
      }
      box([0.032,0.002,0.052], frontage[index], at: [bayX,0.031,0], in: stage)
    }
    if kind == 2 && index == 0 {
      for x: Float in [-0.016,0.016] {
        box([0.004,0.014,0.004], cream, at: [x,0.008,-0.010], in: stage)
        box([0.007,0.007,0.005], coral, at: [x,0.006,-0.010], in: stage)
      }
      box([0.045,0.002,0.012], cream, at: [0,0.016,-0.010], in: stage)
    }
    let streetSign = Entity()
    streetSign.position = [0.052,0,0.052]
    stage.addChild(streetSign)
    box([0.001,0.019,0.001], .lightGray, at: [0,0.010,0], in: streetSign)
    box([0.014,0.004,0.0008], .systemGreen, at: [0,0.019,0], in: streetSign)
    let streetName = ModelEntity(mesh:signMesh(RallyNeighborhood.names[kind].uppercased(),depth:0.01), materials: [UnlitMaterial(color: .white)])
    streetName.scale = SIMD3(repeating: 0.012/max(1,streetName.visualBounds(relativeTo: streetName).extents.x))
    streetName.position = [-0.006,0.018,0.00045]
    streetSign.addChild(streetName)
    for side: Float in [-1,1] {
      let x = side * 0.045
      box([0.016,0.001,0.017], .systemGreen, at: [x,0.001,-0.040], in: stage)
      box([0.002,0.029,0.002], .brown, at: [x,0.015,-0.04], in: stage)
      if let crown = palmCrown?.clone(recursive:true) {
        crown.position = [x,0.029,-0.04]
        stage.addChild(crown)
      } else {
        for n in 0..<8 {
          let angle = Float(n) * .pi / 4
          let frond = ModelEntity(mesh: .generateSphere(radius: 0.009), materials: [SimpleMaterial(color: .systemGreen,isMetallic: false)])
          frond.scale = [0.25,0.10,1]
          frond.position = [x+sin(angle)*0.006,0.029,-0.04+cos(angle)*0.006]
          frond.orientation = simd_quatf(angle: angle, axis: [0,1,0]) * simd_quatf(angle: 0.25, axis: [1,0,0])
          stage.addChild(frond)
        }
      }
      box([0.001,0.029,0.001], .darkGray, at: [side*0.059,0.015,0.048], in: stage)
      box([0.005,0.002,0.002], .white, at: [side*0.059,0.030,0.048], in: stage)
    }
    guard firstLoad else { return stage }
    let actors = Entity()
    anchor.addChild(actors)
    actors.position = stage.position
    for building in [front, rear] {
      originalBoxes.append(building.visualBounds(relativeTo:nil))
    }

    let population = district == 1 && builtCounts[district,default:0] == 0 ? 2 : 1
    fleet.spawn(tile:actors,block:district,count:population,center:center,orientation:anchor.orientation) { p in
      self.clearForTraffic(p,radius:0.023) && !self.fleet.cars.contains { simd_distance(p,$0.position)<0.055 }
    }
    for slot in 0..<(anchors.count <= 6 ? 1 : 0) {
      let walker = RallyWalker()
      actors.addChild(walker.root)
      traffic.append((walker.root,walker,[0,0.0008,0],Float(slot)*0.224,0.056,UUID(),[0.0025,0.007,0.0025]))
    }
    return stage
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
    anchors.indices.filter { i in
      guard rewards[i] != nil else { return false }
      let lot = scenery[i]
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

  func finish(_ index: Int) {
    RallyLog.record("Gebäudebesuch \(index)")
    highlight(nil)
    anchors[index].findEntity(named: "collectible")?.removeFromParent()
    if let light = anchors[index].findEntity(named: "Entrance light") as? ModelEntity {
      light.model?.materials = [UnlitMaterial(color: .systemGreen)]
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
    for box in buildings where p.x > box.min.x - 0.002 && p.x < box.max.x + 0.002 &&
      p.z > box.min.z - 0.002 && p.z < box.max.z + 0.002 { return false }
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
