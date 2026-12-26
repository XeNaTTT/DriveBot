import QuartzCore
import DriveBotJolt
import ARKit
import RealityKit

enum StreetModel: String, CaseIterable {
  case convertible, pickup, sedan
  var title: String {
    switch self { case .convertible: return "Marina Cabrio"; case .pickup: return "Bay Pickup"; case .sedan: return "Ocean Sedan" }
  }
  var length: Float { self == .pickup ? 0.043 : self == .sedan ? 0.039 : 0.035 }
  var topSpeed: Float { DBJoltWorld.normalSpeed(for:rawValue) }
  var cruise: Float { self == .pickup ? 0.016 : self == .sedan ? 0.0195 : 0.024 }
  var half: SIMD3<Float> { [length * 0.24,0.008,length / 2] }
}

struct RallyTrafficInput: Sendable {
  let id:UUID
  let profile:String
  let position,velocity,spin,input:SIMD3<Float>
  let rotation:SIMD4<Float>
}

enum StreetControl { case parked, driving, waiting, reserved, vacant, player }

@preconcurrency @MainActor
final class StreetCar {
  let stallMonitor = RallyStuckMonitor()
  let id = UUID()
  let pose: Entity
  var visual: RallyVehicleVisual
  let model: StreetModel?
  let profile: String
  var title: String { isBike ? "Sunset Moto" : model?.title ?? "Wohnmobil" }
  var isBike: Bool { profile == "motorcycle" }
  var half: SIMD3<Float> { isBike ? [0.006,0.010,0.017] : model?.half ?? [0.013,0.012,0.025] }
  var door: SIMD3<Float> { [-half.x - 0.003,0,half.z * 0.32] }
  var control: StreetControl = .parked
  var speed: Float = 0
  var cooldown: Float = 0
  var goal = 0
  var waypoints: [SIMD3<Float>] = []
  var nextProbe: TimeInterval = 0
  var desiredYaw: Float = 0
  var yielding = false
  var physicsFaulted = false
  var simulated = false
  var coasting = false
  var motion = SIMD3<Float>.zero
  var spin = SIMD3<Float>.zero
  var input = SIMD3<Float>.zero
  var clear = false
  var route: [SIMD3<Float>] = []
  var nextFloorRoute: TimeInterval = 0
  var nextRoute: TimeInterval = 0
  var departed: RallyWalker?
  var walkingAway: Float = 0
  var awayDirection = SIMD3<Float>.zero
  var previousControl: StreetControl = .parked
  var driver: Entity?
  var floorY: Float
  var damage = RallyCarDamage()
  var claimed=false
  var isMissionVehicle=false
  var colorName:String="Silber"
  var resumeAfter=0.0
  var gear = RallyInstalledGear()
  var canBeHit: Bool {
    !isMissionVehicle && model != nil && departed == nil && (control == .parked || control == .waiting || control == .driving)
  }
  var position: SIMD3<Float> { pose.position(relativeTo: nil) }
  var yaw: Float {
    let forward = pose.orientation(relativeTo: nil).act(SIMD3<Float>(0,0,1))
    return atan2(forward.x,forward.z)
  }

  init(pose: Entity, visual: RallyVehicleVisual, model: StreetModel?, profile: String, floorY: Float) {
    self.pose = pose
    self.visual = visual
    self.model = model
    self.profile = profile
    self.floorY = floorY
  }

  func absorb(_ state:RallyPose) {
    if let matrix = state.matrix, state.axles.count == 4, visual.wheels.count == 4,
       visual.root.scale.x.isFinite, visual.root.scale.x > 0 {
      let inverse = matrix.inverse
      for (wheel,axle) in zip(visual.wheels,state.axles) where wheel.parent === visual.root {
        var local = rallyWheelModelTransform(chassisLocal:inverse*axle,visualScale:visual.root.scale.x)
        if isBike { local.columns.3.x = 0 }
        if isFiniteTransform(local) { wheel.transform.matrix = local }
      }
    }
    guard state.contactSpeed > 0 else { return }
    let local = pose.convert(position:state.contactPoint,from:nil)
    let panel = RallyPanel.nearest(local,half:half)
    if damage.impact(speed:state.contactSpeed,at:CACurrentMediaTime(),panel:panel) {
      if state.contactSpeed>0.18 { resumeAfter=CACurrentMediaTime()+0.75 }
      visual.showDamage(damage,profile:profile)
    }
  }

  func accessible(from point: SIMD3<Float>) -> Bool {
    guard control != .reserved, control != .driving, speed < 0.012 else { return false }
    let local = pose.convert(position: point, from: nil)
    return StreetMotion.inReach(local,half:half)
  }
}

@preconcurrency @MainActor
final class RallyTraffic {
  private let coordinator:RallySceneCoordinator
  init(coordinator: RallySceneCoordinator? = nil) { self.coordinator = coordinator ?? RallySceneCoordinator() }
  static let carLimit = 12
  var activeCarLimit: Int = RallyTraffic.carLimit
  private var effectiveCarLimit: Int { max(1, min(Self.carLimit, activeCarLimit)) }
  var cars: [StreetCar] = []
  var priorityLane: RallyPriorityLane?
  var emergencyLanes:[RallyPriorityLane]=[]
  var reservedPolice=0
  var pedestrian: SIMD3<Float>?
  private var bays: [SIMD3<Float>] = []
  private var floorStopCount = 0
  var hasFloorStopCapacity: Bool { floorStopCount < max(9, effectiveCarLimit * 4) }
  private var nextLocalPlan: TimeInterval = 0
  private var nextFloorPlan: TimeInterval = 0
  private var updateCursor = 0
  private var prototypes: [StreetModel: Entity] = [:]
  private let probe = ShapeResource.generateBox(size: [0.021,0.011,0.035])


  func target(from origin: SIMD3<Float>, heading: SIMD3<Float>, range: Float, police:[StreetCar]=[]) -> (StreetCar,Float)? {
    var closest: (StreetCar,Float)?
    for car in cars+police where car.canBeHit {
      let p = car.pose.convert(position:origin,from:nil)
      let v = car.pose.convert(direction:heading,from:nil)
      guard abs(p.y) < 0.023 else { continue }
      var near: Float = 0, far = closest?.1 ?? range
      for axis in [0,2] {
        let half = car.half[axis]+0.002
        if abs(v[axis]) < 0.00001 {
          if abs(p[axis]) > half { far = -1; break }
        } else {
          let a = (-half-p[axis])/v[axis], b = (half-p[axis])/v[axis]
          near = max(near,min(a,b))
          far = min(far,max(a,b))
        }
      }
      if near <= far { closest = (car,near) }
    }
    return closest
  }

  private var replacements = 0
  private var replaceAfter = 0.0
  var needsTraffic: Bool { hasFloorStopCapacity || replacements > 0 }

  func replaceDestroyed(at point: SIMD3<Float>, in parent: Entity, yaw: Float) -> Bool {
    guard replacements > 0, CACurrentMediaTime() >= replaceAfter,
          !bays.isEmpty, cars.filter({ $0.model != nil }).count+reservedPolice < effectiveCarLimit else { return false }
    addCar(in:parent,local:parent.convert(position:point,from:nil),floorY:point.y,yaw:yaw)
    replacements -= 1
    replaceAfter = CACurrentMediaTime()+3
    return true
  }

  func destroy(_ car: StreetCar) {
    if replacements == 0 { replaceAfter = CACurrentMediaTime()+12 }
    replacements = min(Self.carLimit,replacements+1)
    car.departed?.stop()
    coordinator.remove(car.departed?.root)
    car.departed = nil
    cars.removeAll { $0 === car }
    coordinator.remove(car.pose)
  }

  func trimDistant(from camera: SIMD3<Float>, keeping protected: [StreetCar]) -> [UUID] {
    prototypes.removeAll()
    let unused = cars.filter { car in
      !car.isMissionVehicle && car.model != nil && car.departed == nil && car.control != .player && car.control != .reserved &&
        car.control != .vacant && simd_distance(car.position,camera)>1.8 && !protected.contains { $0 === car }
    }
    let ids = Set(unused.map { $0.id })
    for car in unused { coordinator.remove(car.pose) }
    cars.removeAll { ids.contains($0.id) }
    return Array(ids)
  }

  func reset() {
    priorityLane = nil
    pedestrian = nil
    for car in cars {
      car.departed?.stop()
      coordinator.remove(car.departed?.root)
      car.departed = nil
      if car.model != nil || car.isBike { coordinator.remove(car.pose) }
    }
    cars.removeAll()
    bays.removeAll()
    replacements = 0
    floorStopCount = 0
    nextLocalPlan = 0
    nextFloorPlan = 0
    updateCursor = 0
  }

  func spawn(tile: Entity, block: Int, count: Int, center: SIMD3<Float>? = nil,
             orientation: simd_quatf = simd_quatf(angle:0,axis:[0,1,0]),
             clear: (SIMD3<Float>) -> Bool = { _ in true }) {
    func world(_ local: SIMD3<Float>) -> SIMD3<Float> {
      if let center { return center + orientation.act(local) }
      return tile.convert(position:local,to:nil)
    }
    for slot in 0..<2 {
      let spot = SIMD3<Float>(slot == 0 ? -0.048 : 0.048,0,0)
      let bay = world(spot)
      guard clear(bay) else { continue }
      bays.append(bay)
      guard slot < count else { continue }
      addCar(in:tile, local:spot, floorY:bay.y, yaw:0)
    }
  }

  /// Leave two spare destinations for each car introduced on the open floor.
  /// Stops have no render entity or physics body.
  @discardableResult func addFloorStop(_ point: SIMD3<Float>, in parent: Entity, yaw: Float) -> Bool {
    guard hasFloorStopCapacity, !bays.contains(where: { simd_distance($0,point) < 0.15 }) else { return false }
    bays.append(point)
    floorStopCount += 1
    if floorStopCount.isMultiple(of: 3),
       cars.filter({ $0.model != nil && simd_distance($0.position,point) < 0.45 }).count < max(1, min(5, effectiveCarLimit / 2)) {
      addCar(in:parent, local:parent.convert(position:point,from:nil), floorY:point.y, yaw:yaw)
    }
    return true
  }

  private func addCar(in parent: Entity, local: SIMD3<Float>, floorY: Float, yaw: Float) {
    guard RallyIsolation.enabled("traffic") else { return }
    let population = cars.filter { $0.model != nil }.count
    guard population+reservedPolice < effectiveCarLimit else { return }
    let model = StreetModel.allCases[population % StreetModel.allCases.count]
    let pose = Entity()
    pose.name = "diag.traffic"
    parent.addChild(pose)
    pose.position = local + [0,0.009,0]
    pose.orientation = simd_quatf(angle:yaw,axis:[0,1,0])
    let visual = RallyVehicleVisual.street(model, cache: &prototypes)
    pose.addChild(visual.root)
    coordinator.record("traffic.add",pose)
    coordinator.fade(visual.root)
    let car = StreetCar(pose:pose, visual:visual, model:model, profile:model.rawValue, floorY:floorY)
    car.driver = visual.root.findEntity(named:"driver")
    car.goal = bays.count - 1
    car.cooldown = 0.4 + Float(population % 5) * 0.35
    cars.append(car)
  }

  func walkAway(dt: Float, surface: RallyWalkingSurface, reconstruction: Bool,
                allowed: (SIMD3<Float>) -> Bool) {
    for car in cars where car.walkingAway > 0 {
      guard let walker = car.departed else { car.walkingAway = 0; continue }
      defer {
        if car.walkingAway <= 0 {
          walker.stop()
          coordinator.remove(walker.root)
          car.departed = nil
        }
      }
      car.walkingAway = max(0,car.walkingAway-dt)
      guard car.walkingAway > 0 else { continue }
      let p = walker.root.position(relativeTo: nil)
      let velocity = car.awayDirection * 0.012
      if let next = surface.position(p+velocity*dt,from: p,vehiclePose: nil,hasSceneReconstruction: reconstruction),
         allowed(next) {
        walker.root.setPosition(next,relativeTo: nil)
        walker.animate(dt: dt,velocity:velocity)
      } else {
        car.walkingAway = 0
        walker.animate(dt: dt,velocity: .zero)
      }
    }
  }

  // Hysteresis prevents repeated constraint replacement at the radius boundary.
  func isolate(_ id:UUID) -> Bool {
    guard let car = cars.first(where:{ $0.id == id }), !car.physicsFaulted else { return false }
    car.physicsFaulted = true
    car.simulated = false; car.coasting = false
    car.motion = .zero; car.spin = .zero; car.speed = 0
    car.control = .vacant
    return true
  }

  func selectPhysics(around points:[SIMD3<Float>], pressured:Bool, slots:Int=4) {
    var candidates: [(StreetCar,Float)] = []
    for car in cars {
      guard !car.physicsFaulted, car.control != .player, car.control != .reserved else { car.simulated = false; continue }
      let p = car.position
      let distance = points.reduce(Float.infinity) { min($0,simd_distance(p,$1)) }
      let rank = StreetMotion.physicsRank(distance:distance,active:car.simulated,pressured:pressured)
      if let rank { candidates.append((car,rank)) }
    }
    let chosen = Set(candidates.sorted { $0.1 < $1.1 }.prefix(max(0,slots)).map { $0.0.id })
    for car in cars {
      let next = chosen.contains(car.id)
      if !next && car.simulated {
        car.coasting = true
        car.nextRoute = 0
      }
      if next && !car.simulated && !car.coasting {
        car.motion = car.pose.orientation(relativeTo:nil).act([0,0,car.speed])
        car.spin = .zero
        car.input = .zero
      }
      if next { car.coasting = false }
      car.simulated = next
    }
  }

  var commands:[RallyTrafficInput] {
    cars.compactMap { car in
      guard car.simulated, car.control != .player, car.control != .reserved else { return nil }
      return RallyTrafficInput(id:car.id,profile:car.profile,position:car.position,velocity:car.motion,
        spin:car.spin,input:car.input,rotation:car.pose.orientation(relativeTo:nil).vector)
    }
  }

  func apply(_ poses:[String:RallyPose]) {
    for car in cars where car.simulated && car.control != .reserved && car.control != .player {
      guard let state = poses[car.id.uuidString], let matrix = state.matrix, car.pose.parent != nil else { continue }
      car.pose.setTransformMatrix(matrix,relativeTo:nil)
      car.absorb(state)
      car.motion = state.velocity; car.spin = state.spin; car.speed = state.speed
    }
  }

  func nearby(_ point: SIMD3<Float>) -> StreetCar? {
    cars.filter { $0.control != .player && $0.accessible(from: point) }.min {
      simd_distance($0.position,point) < simd_distance($1.position,point)
    }
  }

  func tick(view: ARView, dt: Float, time: TimeInterval, camera: SIMD3<Float>, obstacles: [SIMD3<Float>],
            buildings: [BoundingBox], mappedFloor: (SIMD3<Float>,Float)->Bool, floorRoute: (SIMD3<Float>, SIMD3<Float>) -> [SIMD3<Float>]?, publish: (UUID,SIMD3<Float>,SIMD3<Float>,Float) -> Void) {
    RallyDiagnostics.shared.markMainOperation("NPC-Verkehr")
    defer { RallyDiagnostics.shared.markMainOperation(nil) }
    advance(dt: dt,time: time,camera: camera,obstacles: obstacles,buildings: buildings,floorRoute: floorRoute,publish: publish) { car,look,heading in
      if simd_distance(camera,look) > 2.6 {
        return mappedFloor([look.x,car.floorY,look.z],car.half.z)
      }
      return self.navigable(view: view,car: car,look: look,heading: heading,
        mappedFloor:car.yielding && mappedFloor([look.x,car.floorY,look.z],car.half.z))
    }
  }

  func navigable(view: ARView, car: StreetCar, look: SIMD3<Float>, heading: Float, mappedFloor: Bool = false) -> Bool {
    let p = car.position
    let dir = SIMD3<Float>(sin(heading),0,cos(heading))
    let edge = SIMD3(dir.z,0,-dir.x)*car.half.x
    guard mappedFloor || [look-edge,look+edge].allSatisfy({ point in
      let query = ARRaycastQuery(origin: point + [0,0.035,0], direction: [0,-1,0],
        allowing: .existingPlaneGeometry, alignment: .horizontal)
      guard let hit = view.session.raycast(query).first, let plane = hit.anchor as? ARPlaneAnchor,
            abs(hit.worldTransform.columns.3.y-car.floorY) < 0.004 else { return false }
      switch plane.classification {
      case .table,.seat,.ceiling,.wall,.door,.window: return false
      default: return true
      }
    }) else { return false }
    let wall = ARRaycastQuery(origin: p,direction: dir,allowing: .existingPlaneGeometry,alignment: .vertical)
    if let hit = view.session.raycast(wall).first {
      let w = hit.worldTransform.columns.3
      if simd_distance(p,[w.x,w.y,w.z]) < simd_distance(p,look)+car.half.z { return false }
    }
    let q = simd_quatf(angle: heading, axis: [0,1,0])
    // A settled chassis rides only millimetres above the scanned floor.
    // Probe the body above the tyres, not the contact patch itself.
    let lift: Float = mappedFloor ? max(0,car.floorY+0.013-p.y) : 0
    let offset = SIMD3<Float>(0,lift,0)
    guard view.scene.convexCast(convexShape: probe, fromPosition: p+offset, fromOrientation: q,
      toPosition: look+offset, toOrientation: q, query: .any, mask: .sceneUnderstanding, relativeTo: nil).isEmpty else { return false }

    return true
  }

  func advance(dt: Float, time: TimeInterval, camera: SIMD3<Float>, obstacles: [SIMD3<Float>],
               buildings: [BoundingBox], floorRoute: (SIMD3<Float>, SIMD3<Float>) -> [SIMD3<Float>]? = { _, goal in [goal] }, publish: (UUID,SIMD3<Float>,SIMD3<Float>,Float) -> Void,
               navigable: (StreetCar,SIMD3<Float>,Float) -> Bool) {
    var probes = 0
    guard !cars.isEmpty else { return }
    updateCursor = (updateCursor+1) % cars.count
    for offset in cars.indices {
      let car = cars[(offset+updateCursor) % cars.count]
      guard car.control != .player else { continue }
      car.input = [0,0,0.55]
      defer { if car.control != .reserved && !car.simulated { publish(car.id,car.position,car.half,car.yaw) } }
      guard car.control != .reserved else { continue }
      if car.coasting {
        // Preserve the last solver pose and momentum through handoff. A
        // rolled chassis waits for full physics instead of being yaw-snapped.
        let residual = car.motion * dt
        if simd_length(residual) < 0.06 {
          car.pose.setPosition(car.position + residual,relativeTo:nil)
        }
        let rate = simd_length(car.spin)
        if rate > 0.001 && rate < 1000 {
          let delta = simd_quatf(angle:rate*dt,axis:car.spin/rate)
          car.pose.setOrientation(delta * car.pose.orientation(relativeTo:nil),relativeTo:nil)
        }
        car.motion *= max(0,1-7*dt)
        car.spin *= max(0,1-8*dt)
        car.speed = hypot(car.motion.x,car.motion.z)
        if car.speed > 0.01 || rate > 0.08 || car.pose.orientation(relativeTo:nil).act([0,1,0]).y < 0.98 { continue }
        car.coasting = false
      }
      if car.damage.health == 0 { car.control = .vacant; continue }
      if time<car.resumeAfter { car.nextRoute=0; continue }
      guard car.control != .vacant, let model = car.model else { continue }
      guard bays.indices.contains(car.goal) else { continue }
      // Leave a stopped vehicle available while the player is beside it.
      if let pedestrian, StreetMotion.inReach(car.pose.convert(position:pedestrian,from:nil),half:car.half) {
        if !car.simulated { car.speed = StreetMotion.advance(speed:car.speed,target:0,dt:dt) }
        if car.control == .driving { car.control = .waiting }
        car.clear = false
        car.nextProbe = 0
        continue
      }
      if car.control == .parked, priorityLane?.escape(from:car.position) != nil { continue }
      if car.control == .parked {
        car.cooldown -= dt
        guard car.cooldown <= 0, time >= nextFloorPlan else { continue }
        car.cooldown = 0.9
        let available = bays.indices.filter { i in
          i != car.goal && !cars.contains { other in
            other !== car && ((other.model != nil && other.control != .player && other.goal == i) ||
              simd_distance(other.position,bays[i]) < 0.043)
          }
        }
        let local = available.filter { simd_distance(bays[$0],car.position) < 0.72 }
        let candidates = !local.isEmpty && Int.random(in:0..<5) != 0 ? local : available
        guard let target = candidates.randomElement() else { continue }
        nextFloorPlan = time + 0.35
        car.route.removeAll()
        car.nextRoute = 0
        guard let path = floorRoute(bays[car.goal], bays[target]) else { continue }
        car.waypoints = path
        car.goal = target
        car.control = .driving
      }
      let p = car.position
      if car.control == .waiting, time >= car.nextFloorRoute, time >= nextFloorPlan {
        nextFloorPlan = time + 0.35
        car.nextFloorRoute = time + 2
        if let detour = floorRoute([p.x,car.floorY,p.z],bays[car.goal]) {
          car.waypoints = detour
          car.nextRoute = 0
        }
      }
      while let next = car.waypoints.first, hypot(next.x-p.x,next.z-p.z) < 0.016 {
        car.waypoints.removeFirst()
        car.nextRoute = 0
      }
      let destination = car.waypoints.first ?? bays[car.goal]
      var delta = destination - p
      delta.y = 0
      var distance = simd_length(delta)
      if car.waypoints.isEmpty && distance < 0.004 && car.speed < 0.009 {
        car.speed = 0
        car.control = .parked
        car.cooldown = .random(in: 1.5...4)
        continue
      }
      let neighbors = obstacles + cars.filter { $0 !== car && $0.control != .player }.map { $0.position }
      if time >= car.nextRoute, time >= nextLocalPlan {
        nextLocalPlan = time + 0.10
        car.route = StreetRoute.plan(from: p, to: destination, clearance: car.half.x + 0.003,
          buildings: buildings, obstacles: neighbors)
        car.nextRoute = time + (car.control == .waiting ? 0.85 : 2.5)
      }
      while let first = car.route.first, simd_distance(SIMD2(p.x,p.z),SIMD2(first.x,first.z)) < 0.009 {
        car.route.removeFirst()
      }
      if let waypoint = car.route.first { delta = waypoint-p; delta.y = 0 }
      let pullOver = priorityLane?.escape(from:p) ?? emergencyLanes.lazy.compactMap { $0.escape(from:p) }.first
      if car.yielding != (pullOver != nil) {
        car.yielding = pullOver != nil
        car.nextProbe = 0
        car.clear = false
        car.nextRoute = 0
      }
      if let pullOver {
        delta = pullOver
        distance = simd_length(delta)
        if distance < 0.002 {
          if !car.simulated { car.speed = StreetMotion.advance(speed:car.speed,target:0,dt:dt) }
          car.control = .waiting
          continue
        }
      }
      let yaw = car.yaw
      if time >= car.nextProbe, probes < 2 {
        probes += 1
        car.nextProbe = time + (simd_distance(camera,p) > 0.8 ? 0.32 : 0.14)
        let target = atan2(delta.x,delta.z)
        car.clear = false
        let turns: [Float] = car.yielding ? [0,0.45,-0.45] : [0,0.58,-0.58,1.18,-1.18,1.75,-1.75]
        for offset in turns {
          let heading = target + offset
          let dir = SIMD3<Float>(sin(heading),0,cos(heading))
          let look = p + dir * min(distance,0.034)
          guard !neighbors.contains(where: { abs(look.y-$0.y) < 0.025 && hypot(look.x-$0.x,look.z-$0.z) < car.half.x + 0.014 }), !buildings.contains(where: { box in
            let extent = SIMD2(abs(dir.z)*car.half.x + abs(dir.x)*car.half.z,
                               abs(dir.x)*car.half.x + abs(dir.z)*car.half.z)
            return abs(look.x-box.center.x) < box.extents.x/2 + extent.x &&
              abs(look.z-box.center.z) < box.extents.z/2 + extent.y
          }) else { continue }
          guard navigable(car,look,heading) else { continue }
          car.desiredYaw = heading
          car.clear = true
          break
        }
      }
      let error = atan2(sin(car.desiredYaw-yaw),cos(car.desiredYaw-yaw))
      let turn = min(2.6*dt,max(-2.6*dt,error))
      let heading = yaw + turn
      let forward = SIMD3<Float>(sin(heading),0,cos(heading))
      let blocked = neighbors.contains { other in
        let d = other-p
        let ahead = simd_dot(d,forward)
        return abs(d.y) < 0.027 && ahead >= 0 && ahead < car.half.z + 0.032 &&
          abs(d.x*forward.z-d.z*forward.x) < car.half.x + 0.015
      }
      let targetSpeed: Float = car.clear && time < car.nextProbe+0.12 && !blocked && (car.simulated || abs(error) < 0.33) ? min(car.yielding ? 0.085 : model.cruise, distance*1.5) : 0
      if car.simulated {
        let forwardSpeed = simd_dot(car.motion,forward)
        let gas = targetSpeed > 0 ? min(0.55,max(0,(targetSpeed-forwardSpeed)*5)) : 0
        let brake:Float = targetSpeed == 0 ? 0.65 : min(1,max(0,(forwardSpeed-targetSpeed)*5))
        car.input = [gas * car.damage.power,max(-1,min(1,-error/0.55)),brake]
        car.control = targetSpeed == 0 && car.speed < 0.001 ? .waiting : .driving
        continue
      }
      car.speed = StreetMotion.advance(speed: car.speed, target: targetSpeed * car.damage.power, dt: dt)
      if car.clear { car.pose.setOrientation(simd_quatf(angle: heading,axis: [0,1,0]), relativeTo: nil) }
      car.pose.setPosition(p + forward * (dt*car.speed), relativeTo: nil)
      car.control = targetSpeed == 0 && car.speed < 0.001 ? .waiting : .driving
    }
  }
}


struct RallyPriorityLane {
  let origin: SIMD3<Float>
  let yaw: Float

  // A zero vector asks traffic on the shoulder to wait until the player passes.
  func escape(from p: SIMD3<Float>) -> SIMD3<Float>? {
    let v = p-origin
    let forward = SIMD3<Float>(sin(yaw),0,cos(yaw))
    let right = SIMD3<Float>(forward.z,0,-forward.x)
    let along = simd_dot(v,forward), lateral = simd_dot(v,right)
    guard abs(v.y)<0.04, along > -0.035, along < 0.65, abs(lateral)<0.11 else { return nil }
    let distance = max(0,0.075-abs(lateral))
    return right * (lateral < 0 ? -distance : distance)
  }
}

enum StreetMotion {
  static func physicsRank(distance:Float,active:Bool,pressured:Bool) -> Float? {
    let rank = distance - (active ? 0.12 : 0)
    return rank < (pressured ? 0.35 : 0.55) ? rank : nil
  }

  static func inReach(_ local: SIMD3<Float>, half: SIMD3<Float>) -> Bool {
    abs(local.y) < 0.026 && hypot(max(0,abs(local.x)-half.x),max(0,abs(local.z)-half.z)) <= 0.024
  }

  static func advance(speed: Float, target: Float, dt: Float) -> Float {
    let step = max(0,min(dt,0.08))
    return max(0,speed + min(step*0.055,max(-step*0.16,target-speed)))
  }
}

// A bounded local grid supplies intermediate goals. Each executed segment also checks live AR geometry.
enum StreetRoute {
  static func plan(from start: SIMD3<Float>, to goal: SIMD3<Float>, clearance: Float,
                   buildings: [BoundingBox], obstacles: [SIMD3<Float>]) -> [SIMD3<Float>] {
    guard [start.x,start.y,start.z,goal.x,goal.y,goal.z].allSatisfy({ $0.isFinite && abs($0)<1000 }) else { return [] }
    let step: Float = 0.018
    let margin = 5
    let origin = SIMD2(min(start.x,goal.x),min(start.z,goal.z)) - SIMD2(repeating: Float(margin)*step)
    let width = min(48,Int(abs(goal.x-start.x)/step)+2*margin+2)
    let height = min(48,Int(abs(goal.z-start.z)/step)+2*margin+2)
    func cell(_ p: SIMD3<Float>) -> Int {
      let xy = (SIMD2(p.x,p.z)-origin)/step
      return min(height-1,max(0,Int(xy.y.rounded())))*width + min(width-1,max(0,Int(xy.x.rounded())))
    }
    func point(_ i: Int) -> SIMD3<Float> {
      [origin.x+Float(i%width)*step,start.y,origin.y+Float(i/width)*step]
    }
    let first = cell(start), last = cell(goal)
    var parent = Array(repeating: -1,count: width*height)
    parent[first] = first
    var queue = [first], head = 0
    while head < queue.count && parent[last] == -1 {
      let i = queue[head]
      head += 1
      for (dx,dz) in [(1,0),(0,1),(-1,0),(0,-1)] {
        let x = i%width + dx, z = i/width + dz
        guard x >= 0, x < width, z >= 0, z < height else { continue }
        let next = z*width+x
        guard parent[next] == -1 else { continue }
        let p = point(next)
        guard !buildings.contains(where: { abs(p.x-$0.center.x) <= $0.extents.x/2+clearance &&
          abs(p.z-$0.center.z) <= $0.extents.z/2+clearance }),
          !obstacles.contains(where: { abs(p.y-$0.y)<0.03 && hypot(p.x-$0.x,p.z-$0.z)<clearance+0.014 }) else { continue }
        parent[next] = i
        queue.append(next)
      }
    }
    guard parent[last] != -1 else { return [] }
    var route = [goal], i = last
    while i != first {
      let previous = parent[i]
      if previous != first && i-previous != previous-parent[previous] { route.append(point(previous)) }
      i = previous
    }
    return Array(route.reversed())
  }
}
