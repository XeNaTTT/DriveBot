import RealityKit
import UIKit
import simd

/// Visual debris only. Gameplay collision and impact detection stay in Jolt.
@preconcurrency @MainActor
final class RallyDestruction {
  private struct Fragment {
    let body: ModelEntity
    let born: Double
  }
  private struct Burst {
    let root: Entity
    let born: Double
  }
  private let fragmentGroup = CollisionGroup(rawValue:1 << 22)
  private let floorGroup = CollisionGroup(rawValue:1 << 21)
  private var floor: ModelEntity?

  // Only decorative fragments see this placement plane, including on non-LiDAR phones.
  private func ensureFloor(on stage: Entity) {
    guard floor == nil else { return }
    let base = ModelEntity()
    let shape = ShapeResource.generateBox(size:[10,0.002,10])
    base.position.y = -0.001
    base.collision = CollisionComponent(shapes:[shape],filter:CollisionFilter(group:floorGroup,mask:fragmentGroup))
    base.physicsBody = PhysicsBodyComponent(shapes:[shape],mass:1,mode:.static)
    stage.addChild(base)
    floor = base
  }

  private var fragments: [Fragment] = []
  private var bursts: [Burst] = []
  private var projectile: (entity: Entity, start: SIMD3<Float>, end: SIMD3<Float>, born: Double, duration: Double, target: Int?)?
  private var nextLaunch = 0.0
  private lazy var sphere = MeshResource.generateSphere(radius:1)
  private let ash = SimpleMaterial(color: .darkGray, isMetallic:false)
  private let exhaust = RallyTrail(smoke:true,capacity:56,lifetime:3)
  private var arcs = [ModelEntity]()
  private var arcLevel = -1
  private var lastArc = 0.0

  func stopArcs() {
    guard arcLevel >= 0 else { return }
    for node in arcs { node.removeFromParent() }
    arcLevel = -1
  }

  func driftArcs(_ wheels:[RallyPose], in stage:Entity, level:Int, color:UIColor, time:Double) {
    guard wheels.count == 4, wheels[2].grounded, wheels[3].grounded else { stopArcs(); return }
    let left=wheels[2].contactPoint, right=wheels[3].contactPoint
    let axle=right-left
    let width=simd_length(axle)
    guard width>0.004, width<0.15, simd_length(left).isFinite else { stopArcs(); return }
    let across=axle/width
    let rear=simd_cross(SIMD3<Float>(0,1,0),across)
    lastArc=time
    if arcs.isEmpty {
      let mesh=MeshResource.generateBox(size:1)
      arcs=(0..<14).map { _ in ModelEntity(mesh:mesh,materials:[UnlitMaterial(color:color)]) }
    }
    if arcLevel != level {
      let glow=UnlitMaterial(color:color), core=UnlitMaterial(color:.white)
      for (i,node) in arcs.enumerated() { node.model?.materials=[i%4==0 ? core : glow] }
      arcLevel=level
    }
    let phase=Float(time.truncatingRemainder(dividingBy:1))*6
    for (i,node) in arcs.enumerated() {
      if node.parent !== stage { stage.addChild(node) }
      let side:Float=i<7 ? -1 : 1
      let age=(phase+Float(i)*0.382).truncatingRemainder(dividingBy:1)
      let spread=0.25+Float(i%3)*0.32
      var path=rear+across*(side*spread)
      path.y=0.34+Float(i%4)*0.24
      let offset=path*(age*(0.012+Float(level)*0.003))
      let start:SIMD3<Float> = i<7 ? left : right
      node.setPosition(start+offset+[0,0.001,0],relativeTo:nil)
      node.setOrientation(simd_quatf(from:SIMD3<Float>(0,0,1),to:simd_normalize(path)),relativeTo:nil)
      let r=0.0015*(1-age)
      node.scale=[r,r,4*r]
    }
  }

  private let tracks = RallyTrail(smoke:false,capacity:80,lifetime:5)
  private var previousTyres: [SIMD3<Float>?] = [nil,nil]
  private var nextTrack = 0.0
  private var nextPuff = 0.0
  private var lastPuff = SIMD3<Float>.zero

  func breakTracks() {
    previousTyres[0] = nil
    previousTyres[1] = nil
  }

  func drawTracks(_ wheels:[RallyPose], in stage:Entity, time:Double) {
    guard wheels.count == 4, time >= nextTrack else { return }
    nextTrack = time + 0.05
    for i in 0..<2 {
      let wheel = wheels[i+2]
      guard wheel.grounded, simd_length(wheel.contactPoint).isFinite else {
        previousTyres[i] = nil
        continue
      }
      let p = wheel.contactPoint + SIMD3<Float>(0,0.00035,0)
      defer { previousTyres[i] = p }
      guard let old = previousTyres[i] else { continue }
      let delta = p-old
      let length = simd_length(delta)
      guard length > 0.0005, length < 0.085, abs(delta.y) < 0.008 else { continue }
      let mark = tracks.emit(at:(old+p)*0.5, in:stage, time:time)
      mark.scale = [0.0032,0.00018,length+0.0004]
      mark.setOrientation(simd_quatf(from:SIMD3<Float>(0,0,1),to:delta/length),relativeTo:nil)
    }
  }

  func reset() {
    exhaust.reset()
    stopArcs()
    tracks.reset()
    breakTracks()
    nextPuff = 0
    nextTrack = 0
    sparks.forEach { $0.removeFromParent() }; sparks.removeAll()
    projectile?.entity.removeFromParent()
    projectile = nil
    fragments.forEach { $0.body.removeFromParent() }
    bursts.forEach { $0.root.removeFromParent() }
    fragments.removeAll()
    floor?.removeFromParent()
    floor = nil
    bursts.removeAll()
    nextLaunch = 0
  }

  func launch(from start: SIMD3<Float>, to end: SIMD3<Float>, target: Int?, stage: Entity) {
    let now = CACurrentMediaTime()
    let distance = simd_distance(start,end)
    guard projectile == nil, now >= nextLaunch, distance.isFinite, distance > 0 else { return }
    nextLaunch = now+0.85
    lastPuff = start
    nextPuff = now+0.05
    let rocket = ModelEntity(mesh:sphere,materials:[UnlitMaterial(color:.systemOrange)])
    stage.addChild(rocket)
    rocket.setPosition(start,relativeTo:nil)
    rocket.scale = [0.0016,0.0016,0.005]
    rocket.setOrientation(simd_quatf(from:[0,0,1],to:(end-start)/distance),relativeTo:nil)
    projectile = (rocket,start,end,now,max(0.06,Double(distance)/1.8),target)
  }

  func explode(at point: SIMD3<Float>, stage: Entity, view: ARView) {
    guard simd_length(point).isFinite, RallyIsolation.enabled("bursts") else { return }
    if bursts.count >= 3 { bursts.removeFirst().root.removeFromParent() }
    let root = Entity()
    stage.addChild(root)
    root.setPosition(point,relativeTo:nil)
    let flash = ModelEntity(mesh:sphere, materials:[UnlitMaterial(color:.systemYellow)])
    flash.scale = SIMD3(repeating:0.022)
    root.addChild(flash)
    for i in 0..<7 {
      let puff = ModelEntity(mesh:sphere,materials:[ash])
      let a = Float(i)*2.4
      puff.position = [cos(a)*0.012,Float(i)*0.003,sin(a)*0.012]
      puff.scale = SIMD3(repeating:0.006)
      root.addChild(puff)
    }
    bursts.append(Burst(root:root,born:CACurrentMediaTime()))
  }

  private var sparks: [ModelEntity] = []
  private var sparkOrigin = SIMD3<Float>.zero
  private var sparkStart = 0.0
  func spark(at hit:SIMD3<Float>,stage:Entity, color:UIColor = .systemYellow) {
    guard !UIAccessibility.isReduceMotionEnabled, simd_length(hit).isFinite else { return }
    sparkStart = CACurrentMediaTime()
    sparkOrigin = stage.convert(position:hit,from:nil)
    if sparks.isEmpty {
      let mesh = MeshResource.generateBox(size:[0.00045,0.00045,0.003])
      sparks = (0..<6).map { _ in ModelEntity(mesh:mesh,materials:[UnlitMaterial(color:.systemYellow)]) }
    }
    let material = UnlitMaterial(color:color)
    for (i,spark) in sparks.enumerated() {
      spark.model?.materials = [material]
      stage.addChild(spark)
      spark.setPosition(hit,relativeTo:nil)
      spark.orientation = simd_quatf(angle:Float(i)*2.4,axis:[0,1,0])
    }
  }

  func eject(_ part: Entity, from hit: SIMD3<Float>, stage: Entity, lift: Float = 0.42) {
    guard RallyIsolation.enabled("debris"), lift.isFinite,
          isFiniteTransform(part.transformMatrix(relativeTo:nil)),
          isFiniteTransform(stage.transformMatrix(relativeTo:nil)) else { return }
    let orientation = part.orientation(relativeTo:nil)
    guard abs(simd_length(orientation.vector)-1) < 0.01 else { return }
    let bounds = part.visualBounds(relativeTo:part)
    let center = part.convert(position:bounds.center,to:nil)
    let scale = part.scale(relativeTo:nil)
    let size: SIMD3<Float> = bounds.extents * SIMD3<Float>(abs(scale.x),abs(scale.y),abs(scale.z))
    guard size.x > 0, size.y > 0, size.z > 0,
          simd_length(size).isFinite, simd_distance(center,hit).isFinite else { return }
    if fragments.count >= 48 { fragments.removeFirst().body.removeFromParent() }
    let body = ModelEntity()
    stage.addChild(body)
    body.setPosition(center,relativeTo:nil)
    body.setOrientation(orientation,relativeTo:nil)
    body.addChild(part,preservingWorldTransform:true)
    let shape = ShapeResource.generateBox(size:simd_max(size,SIMD3(repeating:0.001)))
    ensureFloor(on:stage)
    body.collision = CollisionComponent(shapes:[shape],filter:CollisionFilter(group:fragmentGroup,mask:floorGroup))
    let mass: Float = 0.012
    body.physicsBody = PhysicsBodyComponent(shapes:[shape],mass:mass,mode:.dynamic)
    let delta = center-hit
    let radial = delta / max(0.001,simd_length(delta))
    body.physicsMotion = PhysicsMotionComponent(linearVelocity:.zero,angularVelocity:[radial.z*9,4,-radial.x*9])
    body.applyLinearImpulse((radial*0.32 + [0,lift,0])*mass,relativeTo:nil)
    fragments.append(Fragment(body:body,born:CACurrentMediaTime()))
  }

  func tick(time: Double, onHit: (Int?,SIMD3<Float>)->Void) {
    exhaust.tick(time)
    if time-lastArc>0.12 { stopArcs() }
    tracks.tick(time)
    if sparks.first?.parent != nil {
      let age = Float(max(0,time-sparkStart))
      for spark in sparks {
        if age > 0.16 { spark.removeFromParent(); continue }
        let point = spark.orientation.act(SIMD3<Float>(0,age*(0.15-age),age*0.12))
        spark.position = sparkOrigin + point
      }
    }
    if let shot = projectile {
      let t = Float(min(1,max(0,(time-shot.born)/shot.duration)))
      let p = shot.start+(shot.end-shot.start)*t
      shot.entity.setPosition(p,relativeTo:nil)
      if let stage = shot.entity.parent, time >= nextPuff || t >= 1 {
        nextPuff = time+0.06
        let length = simd_distance(lastPuff,p)
        if length > 0.0001 {
          let cloud = exhaust.emit(at:(lastPuff+p)*0.5,in:stage,time:time)
          cloud.scale = [0.003,0.003,length*0.52]
          cloud.setOrientation(shot.entity.orientation(relativeTo:nil),relativeTo:nil)
          lastPuff = p
        }
      }
      if t >= 1 {
        projectile = nil
        shot.entity.removeFromParent()
        onHit(shot.target,shot.end)
      }
    }
    bursts.removeAll { burst in
      let age = Float(max(0,time-burst.born))
      if age > 0.72 { burst.root.removeFromParent(); return true }
      for (i,child) in burst.root.children.enumerated() {
        if i == 0 { child.isEnabled = age < 0.09 }
        else {
          child.position.y = Float(i)*0.003 + age*0.07
          child.scale = SIMD3(repeating:0.004+0.011*sin(age*4.36))
        }
      }
      return false
    }
    fragments.removeAll { piece in
      let age = time-piece.born
      if age >= 6.6 { piece.body.removeFromParent(); return true }
      if age > 6 {
        let opacity = Float((6.6-age)/0.6)
        if #available(iOS 18.0, *) {
          piece.body.components.set(OpacityComponent(opacity:opacity))
        } else {
          func fade(_ entity: Entity) {
            if let model = entity as? ModelEntity, let materials = model.model?.materials {
              model.model?.materials = materials.map { source -> RealityKit.Material in
                var material = (source as? PhysicallyBasedMaterial) ?? PhysicallyBasedMaterial()
                material.blending = .transparent(opacity:.init(floatLiteral:opacity))
                return material
              }
            }
            for child in entity.children { fade(child) }
          }
          fade(piece.body)
        }
      }
      return false
    }
    if fragments.isEmpty {
      floor?.removeFromParent()
      floor = nil
    }
  }
}

/// Fixed capacity, no physics bodies. Material steps work on iOS 15 as well.
@MainActor
final class RallyTrail {
  private struct Slot {
    let node: ModelEntity
    var born: Double
    var level: Int
  }
  private let smoke: Bool
  private let capacity: Int
  private let lifetime: Double
  private var slots: [Slot] = []
  private var cursor = 0
  private lazy var mesh = smoke ? MeshResource.generateSphere(radius:1) : MeshResource.generateBox(size:1)
  private lazy var shades: [UnlitMaterial] = (0..<16).map { index in
    var material = UnlitMaterial(color: UIColor(white:self.smoke ? 0.68 : 0.065,alpha:1))
    let alpha = Float(16-index) / 16
    material.blending = .transparent(opacity: .init(floatLiteral: alpha * 0.62))
    return material
  }

  init(smoke:Bool, capacity:Int, lifetime:Double) {
    self.smoke = smoke
    self.capacity = capacity
    self.lifetime = lifetime
  }
  @discardableResult func emit(at p:SIMD3<Float>, in parent:Entity, time:Double) -> ModelEntity {
    if cursor == slots.count {
      slots.append(Slot(node:ModelEntity(mesh:mesh,materials:[shades[0]]),born:time,level:0))
    }
    let node = slots[cursor].node
    if node.parent !== parent { parent.addChild(node) }
    node.setPosition(p,relativeTo:nil)
    node.model?.materials = [shades[0]]
    slots[cursor].born = time
    slots[cursor].level = 0
    cursor = (cursor+1)%capacity
    return node
  }
  func tick(_ time:Double) {
    for i in slots.indices where slots[i].level >= 0 {
      let age = max(0,time-slots[i].born)/lifetime
      let node = slots[i].node
      if age >= 1 {
        node.removeFromParent()
        slots[i].level = -1
        continue
      }
      let level = Int(age*16)
      guard level != slots[i].level else { continue }
      slots[i].level = level
      node.model?.materials = [shades[level]]
      if smoke {
        let radius = 0.003 + Float(age)*0.012
        node.scale = [radius,radius,node.scale.z]
      }
    }
  }
  func reset() {
    for slot in slots { slot.node.removeFromParent() }
    slots.removeAll()
    cursor = 0
  }
}

@preconcurrency @MainActor
final class RallyCashDrops {
  private var bills: [Entity] = []
  private lazy var note: Entity = {
    var paperStock = PhysicallyBasedMaterial()
    paperStock.baseColor = .init(tint: .systemGreen)
    paperStock.roughness = 0.81
    paperStock.emissiveColor = .init(color: .systemGreen)
    paperStock.emissiveIntensity = 0.34
    let paper = ModelEntity(mesh:.generateBox(size:[0.010,0.005,0.0005],cornerRadius:0.00018),
                            materials:[paperStock])
    let band = ModelEntity(mesh:.generateBox(size:[0.002,0.0051,0.0006],cornerRadius:0.00012),
                           materials:[SimpleMaterial(color:.systemYellow,roughness:0.28,isMetallic:true)])
    paper.addChild(band)
    return paper
  }()

  func scatter(at p: SIMD3<Float>, stage: Entity) {
    for x: Float in [-0.012,0,0.012] {
      if bills.count >= 48 { bills.removeFirst().removeFromParent() }
      let bill = note.clone(recursive:true)
      stage.addChild(bill)
      bill.setPosition(p+[x,0.008,0],relativeTo:nil)
      bills.append(bill)
    }
  }

  func tick(time: Double, walker: SIMD3<Float>?) -> Int {
    let count = bills.count
    let spin = simd_quatf(angle:Float(time.truncatingRemainder(dividingBy:Double.pi))*2,axis:[0,1,0])
    let tilt = simd_quatf(angle:-0.65,axis:[1,0,0])
    bills.removeAll { bill in
      bill.orientation = spin * tilt
      guard let walker, simd_distance(walker,bill.position(relativeTo:nil)) < 0.021 else { return false }
      bill.removeFromParent()
      return true
    }
    return count - bills.count
  }

  func reset() {
    bills.forEach { $0.removeFromParent() }
    bills.removeAll()
  }
}

/// Free glowing rifle pickup placed deterministically at the outer edge of the scanned floor.
/// Uses only iOS-15-safe box and sphere meshes (never generateCylinder).
@preconcurrency @MainActor
final class RallyRiflePickup {
  private let coordinator: RallySceneCoordinator
  private var entity: Entity?
  private var weaponModel: Entity?
  private var glowOrb: Entity?
  private var outerRing: Entity?
  private var beam: Entity?
  private(set) var position: SIMD3<Float>?
  private(set) var placedCell: RallyCell?
  private var placedAt: TimeInterval = 0
  private var nextPlacementCheck: TimeInterval = 0
  private(set) var collected = false

  init(coordinator: RallySceneCoordinator? = nil) {
    self.coordinator = coordinator ?? RallySceneCoordinator()
  }

  func reset() {
    coordinator.remove(entity)
    entity = nil
    weaponModel = nil
    glowOrb = nil
    outerRing = nil
    beam = nil
    position = nil
    placedCell = nil
    placedAt = 0
    nextPlacementCheck = 0
    collected = false
  }

  @discardableResult
  func tick(
    time: TimeInterval,
    stage: Entity?,
    map: RallyFloorMap,
    floorY: Float?,
    origin: SIMD3<Float>,
    player: SIMD3<Float>,
    alreadyOwned: Bool,
    permits: (SIMD3<Float>) -> Bool
  ) -> Bool {
    if alreadyOwned || collected {
      if let current = entity {
        coordinator.remove(current)
        entity = nil
        weaponModel = nil
        glowOrb = nil
        outerRing = nil
        beam = nil
      }
      position = nil
      placedCell = nil
      return false
    }

    if let pos = position,
       hypot(player.x - pos.x, player.z - pos.z) < 0.044,
       abs(player.y - pos.y) < 0.055 {
      collected = true
      coordinator.remove(entity)
      entity = nil
      weaponModel = nil
      glowOrb = nil
      outerRing = nil
      beam = nil
      position = nil
      placedCell = nil
      return true
    }

    if let stage, let floorY, time >= nextPlacementCheck {
      nextPlacementCheck = time + 0.65
      guard entity != nil || map.stableCount >= 12 else { return false }
      let needsRelocate: Bool
      if entity == nil || placedCell == nil {
        needsRelocate = true
      } else if let pos = position, !permits(pos) {
        needsRelocate = true
      } else if let cell = placedCell, let pos = position,
                !map.isEdgeCell(cell), time - placedAt >= 4.0,
                simd_distance(player, pos) > 0.25 {
        needsRelocate = true
      } else {
        needsRelocate = false
      }
      if needsRelocate, let candidate = map.scanEdgePosition(near: origin, floorY: floorY, permits: permits) {
        if entity == nil {
          let visual = makeVisual()
          stage.addChild(visual)
          entity = visual
          coordinator.record("pickup.rifle", visual)
        }
        entity?.setPosition(candidate.point, relativeTo: nil)
        position = candidate.point
        placedCell = candidate.cell
        placedAt = time
      }
    }

    guard entity != nil else { return false }
    if UIAccessibility.isReduceMotionEnabled {
      weaponModel?.position.y = 0.015
      glowOrb?.scale = SIMD3(repeating: 1)
      outerRing?.scale = SIMD3(repeating: 1)
      beam?.scale = SIMD3(repeating: 1)
    } else {
      let t = Float(time)
      weaponModel?.position.y = 0.015 + 0.0032 * sin(t * 3.1)
      weaponModel?.orientation = simd_quatf(angle: t * 1.45, axis: [0, 1, 0])
      glowOrb?.scale = SIMD3(repeating: 1.06 + 0.18 * sin(t * 4.2))
      outerRing?.scale = SIMD3(repeating: 1.04 + 0.10 * sin(t * 3.4))
      beam?.scale = [1, 1.0 + 0.08 * sin(t * 5.0), 1]
    }
    return false
  }

  private func makeVisual() -> Entity {
    let root = Entity()
    root.name = "pickup.rifle"

    let cyan = UnlitMaterial(color: UIColor(red: 0.20, green: 0.96, blue: 1.0, alpha: 0.95))
    let softCyan = UnlitMaterial(color: UIColor(red: 0.20, green: 0.96, blue: 1.0, alpha: 0.45))
    let gold = UnlitMaterial(color: UIColor(red: 1.0, green: 0.92, blue: 0.32, alpha: 0.95))

    let ring = Entity()
    ring.name = "rifle.ring"
    ring.position.y = 0.0012
    for i in 0..<8 {
      let angle = Float(i) * (.pi / 4)
      let outerSeg = ModelEntity(mesh: .generateBox(size: [0.019, 0.0012, 0.0026]), materials: [cyan])
      outerSeg.position = [sin(angle) * 0.023, 0, cos(angle) * 0.023]
      outerSeg.orientation = simd_quatf(angle: angle, axis: [0, 1, 0])
      ring.addChild(outerSeg)

      let innerSeg = ModelEntity(mesh: .generateBox(size: [0.012, 0.0014, 0.0020]), materials: [gold])
      innerSeg.position = [sin(angle) * 0.014, 0.0002, cos(angle) * 0.014]
      innerSeg.orientation = simd_quatf(angle: angle, axis: [0, 1, 0])
      ring.addChild(innerSeg)
    }
    root.addChild(ring)
    outerRing = ring

    let orb = ModelEntity(mesh: .generateSphere(radius: 0.014), materials: [softCyan])
    orb.name = "rifle.glow"
    orb.position.y = 0.015
    root.addChild(orb)
    glowOrb = orb

    let beacon = Entity()
    beacon.name = "rifle.beam"
    let column = ModelEntity(mesh: .generateBox(size: [0.0024, 0.072, 0.0024]), materials: [softCyan])
    column.position.y = 0.038
    beacon.addChild(column)
    let star = ModelEntity(mesh: .generateBox(size: [0.0055, 0.0055, 0.0055]), materials: [gold])
    star.position.y = 0.076
    star.orientation = simd_quatf(angle: .pi / 4, axis: [1, 1, 0])
    beacon.addChild(star)
    root.addChild(beacon)
    beam = beacon

    let holder = Entity()
    holder.name = "rifle.model"
    holder.position.y = 0.015
    if let model = RallyItem.blaster.model() {
      model.scale *= 2.2
      holder.addChild(model)
    } else {
      let body = ModelEntity(mesh: .generateBox(size: [0.005, 0.006, 0.022]), materials: [cyan])
      let barrel = ModelEntity(mesh: .generateBox(size: [0.003, 0.003, 0.012]), materials: [gold])
      barrel.position = [0, 0.001, 0.014]
      holder.addChild(body)
      holder.addChild(barrel)
    }
    root.addChild(holder)
    weaponModel = holder
    return root
  }
}
