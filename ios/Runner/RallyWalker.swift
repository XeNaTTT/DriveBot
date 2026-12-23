import RealityKit
import UIKit
import simd

struct RallyStamina {
  private(set) var level: Float = 1
  private(set) var exhausted = false

  mutating func advance(dt: Float, running: Bool) {
    guard dt.isFinite, dt > 0 else { return }
    if running && !exhausted {
      level = max(0,level-dt/5)
      if level < 0.0001 { level = 0; exhausted = true }
    } else {
      level = min(1,level+dt/8)
      if level >= 0.30 { exhausted = false }
    }
  }
}

enum RallyWalking {
  static func speedText(_ metresPerSecond: Float) -> String {
    String(format:"%.1f km/h",metresPerSecond * 3.6)
  }

  static func canEnter(distance: Float, localX: Float) -> Bool {
    localX < -0.012 && distance < 0.032
  }

  static func horizontalRight(_ current: SIMD3<Float>, previous: SIMD3<Float>) -> SIMD3<Float> {
    let flat = SIMD3(current.x, 0, current.z)
    let length = simd_length(flat)
    return length.isFinite && length > 0.1 ? flat / length : previous
  }

  static func velocity(input: SIMD2<Float>, cameraRight: SIMD3<Float>) -> SIMD3<Float> {
    let horizontal = SIMD3(cameraRight.x, 0, cameraRight.z)
    guard simd_length(horizontal).isFinite, simd_length(horizontal) > 0.1,
          simd_length(input).isFinite else { return .zero }
    let right = simd_normalize(horizontal)
    let stick = input / max(1, simd_length(input))
    return (right * stick.x + SIMD3(-right.z, 0, right.x) * stick.y) * 0.030
  }
}

/// Animated pilot with a procedural fallback. The root sits at the soles of the shoes.
@preconcurrency @MainActor
final class RallyWalker {
  let root: Entity
  let handAnchor = Entity()
  private let hips: Entity
  private var legs: [Entity] = []
  private var arms: [Entity] = []
  private var pilot: Entity?
  private weak var skin: ModelEntity?
  private var handChain: [Int] = []
  private var gait: AnimationPlaybackController?
  private var phase: Float = 0
  private var boots: [Entity] = []
  private var gloves: [Entity] = []
  private var playerPip: Entity?
  private var markerTime: Float = 0

  private static let driverTemplate = loadTemplate("SunsetDriver")
  private static let streetTemplate = loadTemplate("StreetDriver")

  private static func loadTemplate(_ name:String) -> Entity? {
    guard let url = Bundle.main.url(forResource:name,withExtension:"usdz",
                                    subdirectory:"RallyAssets") else { return nil }
    return try? Entity.load(contentsOf:url)
  }

  // Pivot translations are authored in metres. Only the model is scaled.
  // Keep the grip in root space so equipped objects retain their original size.
  private func installDriver(_ template: Entity?) -> Bool {
    guard let driver = template?.clone(recursive:true) else { return false }
    let bounds = driver.visualBounds(relativeTo:driver)
    guard (1.79...1.82).contains(bounds.extents.y), bounds.min.y.isFinite else { return false }
    func pair(_ name:String) -> [Entity] {
      ["L","R"].compactMap { driver.findEntity(named:name+$0) }
    }
    let thighs = pair("Thigh"), sleeves = pair("Sleeve")
    let shoes = pair("Boot"), hands = pair("Glove")
    guard [thighs,sleeves,shoes,hands].allSatisfy({ $0.count == 2 }),
          let suit = driver.findEntity(named:"Suit"), let parent = suit.parent,
          (thighs+sleeves+shoes+hands).allSatisfy({
            $0.parent === parent && isFiniteTransform($0.transform.matrix)
          }) else { return false }
    for i in 0..<2 {
      let knee = shoes[i].position - thighs[i].position
      let elbow = hands[i].position - sleeves[i].position
      thighs[i].addChild(shoes[i])
      sleeves[i].addChild(hands[i])
      shoes[i].position = knee
      hands[i].position = elbow
    }
    legs = thighs
    arms = sleeves
    boots = shoes
    gloves = hands
    let scale = RallyScale.metres(1.8) / bounds.extents.y
    driver.scale = SIMD3(repeating:scale)
    driver.position.y = -bounds.min.y * scale
    hips.position.y = 0
    hips.addChild(driver)
    updateGrip()
    return true
  }

  private func updateGrip() {
    guard let hand = gloves.last else { return }
    let p = hand.convert(position:[0,-0.29,0.12],to:root)
    if simd_length(p).isFinite { handAnchor.position = p }
  }

  @MainActor private static let pilotTemplate: Entity? = {
    guard let url = Bundle.main.url(forResource: "RallyPilot", withExtension: "usdz", subdirectory: "RallyAssets") else { return nil }
    return try? Entity.load(contentsOf: url)
  }()

  @MainActor init(background: Bool = false) {
    root = Entity()
    handAnchor.name = "RightHandGrip"
    handAnchor.position = [0.0035,0.006,0.001]
    root.addChild(handAnchor)
    hips = Entity()
    root.addChild(hips)
    hips.position.y = 0.008
    if !background { installPlayerMarker() }
    if installDriver(background ? Self.streetTemplate : Self.driverTemplate) { return }
    if let model = Self.pilotTemplate?.clone(recursive: true) {
      let bounds = model.visualBounds(relativeTo: model)
      if bounds.extents.y > 0 {
        let scale = RallyScale.metres(1.8) / bounds.extents.y
        model.scale = SIMD3(repeating: scale)
        model.position.y = -bounds.min.y * scale
        root.addChild(model)
        pilot = model
        func bind(_ entity: Entity) {
          if let mesh = entity as? ModelEntity,
             let hand = mesh.jointNames.first(where: { $0.hasSuffix("Skeleton_arm_joint_R__3_") }) {
            let segments = hand.split(separator: "/")
            handChain = segments.indices.compactMap { index in
              mesh.jointNames.firstIndex(of: segments[...index].joined(separator: "/"))
            }
            self.skin = mesh
          }
          for child in entity.children { bind(child) }
        }
        bind(model)
        return
      }
    }
    let denim = SimpleMaterial(color: background ? UIColor(white: 0.20, alpha: 1) : UIColor(white: 0.12, alpha: 1), isMetallic: false)
    let jacket = SimpleMaterial(color: background ? UIColor(red: 0.42, green: 0.45, blue: 0.50, alpha: 1) : .systemMint, isMetallic: false)
    let skin = SimpleMaterial(color: UIColor(red: 0.60, green: 0.37, blue: 0.25, alpha: 1), isMetallic: false)
    func part(_ parent: Entity, _ size: SIMD3<Float>, _ center: SIMD3<Float>, _ material: SimpleMaterial) {
      let entity = ModelEntity(mesh: .generateBox(size: size, cornerRadius: min(size.x, min(size.y, size.z)) * 0.35),
                               materials: [material])
      entity.position = center
      parent.addChild(entity)
    }
    part(hips, [0.0045,0.006,0.0027], [0,0.003,0], jacket)
    if !background {
      let stripe = ModelEntity(mesh: .generateBox(size: [0.0012, 0.0058, 0.0030]),
                               materials: [UnlitMaterial(color: .systemPink)])
      stripe.position = [0, 0.003, 0]
      hips.addChild(stripe)
    }
    let head = ModelEntity(mesh: .generateSphere(radius: 0.0017), materials: [skin])
    head.position.y = 0.008
    hips.addChild(head)
    if !background {
      let visor = ModelEntity(mesh: .generateBox(size: [0.0030, 0.0008, 0.0016]),
                              materials: [UnlitMaterial(color: .systemYellow)])
      visor.position = [0, 0.0082, 0.0012]
      hips.addChild(visor)
    }
    for side: Float in [-1, 1] {
      let leg = Entity()
      hips.addChild(leg)
      leg.position.x = side * 0.0011
      part(leg, [0.0018,0.007,0.002], [0,-0.0035,0], denim)
      part(leg, [0.002,0.001,0.003], [0,-0.0075,0.0005], denim)
      legs.append(leg)
      let arm = Entity()
      hips.addChild(arm)
      arm.position = [side * 0.0028, 0.005, 0]
      part(arm, [0.0014,0.004,0.0015], [0,-0.002,0], jacket)
      part(arm, [0.0012,0.002,0.0012], [0,-0.005,0], skin)
      arms.append(arm)
    }
  }

  private func installPlayerMarker() {
    let marker = Entity()
    marker.name = "player.marker"

    let ring = Entity()
    ring.name = "player.ring"
    ring.position.y = 0.0006
    let ringMat = UnlitMaterial(color: .systemMint)
    for i in 0..<8 {
      let angle = Float(i) * (.pi / 4)
      let seg = ModelEntity(mesh: .generateBox(size: [0.0046, 0.0005, 0.0010]), materials: [ringMat])
      seg.position = [sin(angle) * 0.0062, 0, cos(angle) * 0.0062]
      seg.orientation = simd_quatf(angle: angle, axis: [0, 1, 0])
      ring.addChild(seg)
    }
    marker.addChild(ring)

    let pip = Entity()
    pip.name = "player.pip"
    pip.position.y = 0.0185
    let outer = ModelEntity(mesh: .generateBox(size: [0.0028, 0.0028, 0.0028]),
                            materials: [UnlitMaterial(color: .cyan)])
    outer.orientation = simd_quatf(angle: .pi / 4, axis: [1, 1, 0])
    let inner = ModelEntity(mesh: .generateBox(size: [0.0014, 0.0014, 0.0014]),
                            materials: [UnlitMaterial(color: .white)])
    inner.orientation = simd_quatf(angle: .pi / 4, axis: [1, 1, 0])
    pip.addChild(outer)
    pip.addChild(inner)
    marker.addChild(pip)

    root.addChild(marker)
    playerPip = pip
  }

  func stop() {
    gait?.stop()
    gait = nil
    root.stopAllAnimations(recursive:true)
  }

  @MainActor func animate(dt: Float, velocity: SIMD3<Float>) {
    guard dt.isFinite, dt >= 0, dt <= 1, simd_length(velocity).isFinite else { return }
    if let skin, !handChain.isEmpty {
      let joints = skin.jointTransforms
      var hand = matrix_identity_float4x4
      for index in handChain where index < joints.count { hand = hand * joints[index].matrix }
      let p = hand.columns.3
      let basis = skin.transformMatrix(relativeTo:root) * hand
      let position = skin.convert(position:[p.x,p.y,p.z],to:root)
      guard isFiniteTransform(basis), simd_length(position).isFinite,
            abs(simd_determinant(basis)) > 1e-14 else { return }
      let rotation = Transform(matrix:basis).rotation
      guard abs(simd_length(rotation.vector)-1) < 0.001 else { return }
      handAnchor.position = position
      handAnchor.orientation = rotation
    }
    let speed = simd_length(velocity)
    if let pilot {
      if RallyIsolation.enabled("gait"), speed > 0 && gait == nil, let walk = pilot.availableAnimations.first {
        gait = pilot.playAnimation(walk.repeat())
      } else if speed == 0 {
        gait?.stop()
        gait = nil
      }
    }
    let walking = speed > 0 && RallyIsolation.enabled("gait")
    let effort: Float = walking ? min(1,speed / 0.0555) : 0
    let cadence: Float = walking ? 6 + effort*10 : 2
    phase = (phase + dt*cadence).truncatingRemainder(dividingBy:2 * .pi)
    let swing: Float = walking ? sin(phase) * (0.28 + 0.36*effort) : 0
    hips.position.y = (boots.isEmpty ? 0.008 : 0) + abs(swing) * 0.00055
    for index in legs.indices {
      let angle = index == 0 ? swing : -swing
      legs[index].orientation = simd_quatf(angle:angle,axis:[1,0,0])
      arms[index].orientation = simd_quatf(angle:-angle,axis:[1,0,0])
      if !boots.isEmpty {
        let lift = walking ? max(0,cos(phase) * (index == 0 ? -1 : 1)) : 0
        boots[index].orientation = simd_quatf(angle:lift * effort * 0.92,axis:[1,0,0])
        gloves[index].orientation = simd_quatf(angle:-effort * 0.52,axis:[1,0,0])
      }
    }
    updateGrip()
    if let pip = playerPip {
      if UIAccessibility.isReduceMotionEnabled {
        pip.position.y = 0.0185
      } else {
        markerTime += dt
        pip.position.y = 0.0185 + 0.0010 * sin(markerTime * 4.2)
        pip.orientation = simd_quatf(angle: markerTime * 1.6, axis: [0, 1, 0])
      }
    }
    if speed > 0 {
      let facing = simd_quatf(angle: atan2(velocity.x, velocity.z), axis: [0,1,0])
      root.setOrientation(simd_slerp(root.orientation(relativeTo: nil), facing, min(1, dt * 14)),
                          relativeTo: nil)
    }
  }
}
