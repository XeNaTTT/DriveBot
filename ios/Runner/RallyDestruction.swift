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

  func reset() {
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
  func spark(at hit:SIMD3<Float>,stage:Entity) {
    guard !UIAccessibility.isReduceMotionEnabled, simd_length(hit).isFinite else { return }
    sparkStart = CACurrentMediaTime()
    sparkOrigin = stage.convert(position:hit,from:nil)
    if sparks.isEmpty {
      let mesh = MeshResource.generateBox(size:[0.00045,0.00045,0.003])
      sparks = (0..<6).map { _ in ModelEntity(mesh:mesh,materials:[UnlitMaterial(color:.systemYellow)]) }
    }
    for (i,spark) in sparks.enumerated() {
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
      shot.entity.setPosition(shot.start+(shot.end-shot.start)*t,relativeTo:nil)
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

@preconcurrency @MainActor
final class RallyCashDrops {
  private var bills: [Entity] = []
  private lazy var note: Entity = {
    let paper = ModelEntity(mesh:.generateBox(size:[0.010,0.005,0.0005]),
                            materials:[UnlitMaterial(color:.systemGreen)])
    let band = ModelEntity(mesh:.generateBox(size:[0.002,0.0051,0.0006]),
                           materials:[UnlitMaterial(color:.yellow)])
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
