import RealityKit
import UIKit
import simd

/// Pooled, iOS-15-safe RealityKit visuals for mission givers, props, precision cones and beacons.
/// Owns a single AnchorEntity under RallySceneCoordinator and never creates text meshes per frame.
@preconcurrency @MainActor
final class RallyMissionVisuals {
  private let coordinator: RallySceneCoordinator
  private var anchor: AnchorEntity?
  private var markerEntities: [UUID: (root: Entity, baseY: Float, badge: Entity)] = [:]
  private var initialMeshCache: [RallyMissionGiverID: MeshResource] = [:]
  private var conePool: [ModelEntity] = []
  private var activeCones: [ModelEntity] = []
  private var waypointBeacon: Entity?
  private var parcelEntity: Entity?
  private var briefcaseEntity: Entity?
  private var treasureEntity: Entity?
  private var missionNPC: RallyWalker?
  private var hazardMarker: Entity?
  private var targetRing: Entity?
  private var lastAnimTime: TimeInterval = 0

  private static let maxCones = 8

  init(coordinator: RallySceneCoordinator) {
    self.coordinator = coordinator
  }

  private func ensureAnchor(in view: ARView) -> AnchorEntity {
    if let anchor, anchor.scene != nil { return anchor }
    let created = AnchorEntity(world: SIMD3<Float>.zero)
    created.name = "diag.missions"
    coordinator.mount(created, in: view)
    anchor = created
    return created
  }

  // MARK: - Floating Giver Offer Markers

  func syncOffers(_ offers: [RallyMissionOffer], in view: ARView) {
    let root = ensureAnchor(in: view)
    let activeIDs = Set(offers.map(\.id))

    for (id, entry) in markerEntities where !activeIDs.contains(id) {
      coordinator.remove(entry.root)
      markerEntities.removeValue(forKey: id)
    }

    for offer in offers {
      let p = offer.markerPosition
      guard [p.x, p.y, p.z].allSatisfy(\.isFinite) else { continue }
      if let existing = markerEntities[offer.id] {
        existing.root.position = [p.x, p.y, p.z]
        continue
      }
      let giver = RallyMissionGiver.giver(for: offer.definition.giverID)
      let holder = Entity()
      holder.name = "mission.marker"
      holder.position = [p.x, p.y, p.z]

      let badge = buildGiverMarker(giver: giver)
      let baseY: Float = offer.buildingIndex != nil ? 0.068 : 0.048
      badge.position = [0, baseY, 0]
      holder.addChild(badge)

      // Subtle ground ring directly under the marker
      let ring = buildRing(radius: 0.022, thickness: 0.0025, color: giver.uiColor.withAlphaComponent(0.75))
      ring.position = [0, 0.001, 0]
      holder.addChild(ring)

      root.addChild(holder)
      markerEntities[offer.id] = (holder, baseY, badge)
    }
  }

  private func buildGiverMarker(giver: RallyMissionGiver) -> Entity {
    let group = Entity()
    var mat = PhysicallyBasedMaterial()
    mat.baseColor = .init(tint: giver.uiColor)
    mat.emissiveColor = .init(color: giver.uiColor)
    mat.emissiveIntensity = 0.35

    let diamond = ModelEntity(
      mesh: .generateBox(size: [0.016, 0.016, 0.004], cornerRadius: 0.002),
      materials: [mat]
    )
    diamond.orientation = simd_quatf(angle: .pi / 4, axis: [0, 0, 1])
    group.addChild(diamond)

    let mesh = initialMesh(for: giver)
    let letter = ModelEntity(mesh: mesh, materials: [UnlitMaterial(color: .white)])
    let bounds = letter.visualBounds(relativeTo: letter)
    let maxDim = max(0.001, max(bounds.extents.x, bounds.extents.y))
    let s: Float = 0.011 / maxDim
    letter.scale = SIMD3(repeating: s)
    letter.position = [-bounds.center.x * s, -bounds.center.y * s, 0.0028]
    group.addChild(letter)
    return group
  }

  private func initialMesh(for giver: RallyMissionGiver) -> MeshResource {
    if let cached = initialMeshCache[giver.id] { return cached }
    let mesh = MeshResource.generateText(
      giver.initial,
      extrusionDepth: 0.08,
      font: .systemFont(ofSize: 1, weight: .black),
      containerFrame: .zero,
      alignment: .center,
      lineBreakMode: .byClipping
    )
    initialMeshCache[giver.id] = mesh
    return mesh
  }

  func animate(time: TimeInterval, treasurePulse: Float?) {
    guard time - lastAnimTime >= 0.032 else { return }
    lastAnimTime = time
    let reduceMotion = UIAccessibility.isReduceMotionEnabled
    if !reduceMotion {
      for (index, entry) in markerEntities.values.enumerated() {
        let phase = Float(time * 2.1) + Float(index) * 1.1
        entry.badge.position.y = entry.baseY + sin(phase) * 0.0045
        entry.badge.orientation = simd_quatf(angle: sin(phase * 0.5) * 0.35, axis: [0, 1, 0])
      }
      if let beacon = waypointBeacon {
        let bob = sin(Float(time * 3.0)) * 0.004
        beacon.position.y = bob
      }
    }
    if let treasure = treasureEntity {
      let glow = Double(treasurePulse ?? 0.5)
      let frequency = 2.5 + glow * 8.0
      let pulse = reduceMotion ? 0.0 : sin(time * frequency)
      let scale = Float(1.0 + pulse * 0.14)
      treasure.scale = SIMD3(repeating: scale)
    }
  }

  // MARK: - Active Mission Props

  func showWaypoint(at point: SIMD3<Float>?, color: UIColor, in view: ARView) {
    guard let point, [point.x, point.y, point.z].allSatisfy(\.isFinite) else {
      coordinator.remove(waypointBeacon)
      waypointBeacon = nil
      return
    }
    let root = ensureAnchor(in: view)
    if waypointBeacon == nil {
      let container = Entity()
      container.name = "mission.waypoint"
      let ring = buildRing(radius: 0.036, thickness: 0.0035, color: color)
      ring.position = [0, 0.0015, 0]
      container.addChild(ring)
      var mat = PhysicallyBasedMaterial()
      mat.baseColor = .init(tint: color)
      mat.emissiveColor = .init(color: color)
      mat.emissiveIntensity = 0.38
      let pillar = ModelEntity(mesh: .generateBox(size: [0.006, 0.045, 0.006], cornerRadius: 0.002), materials: [mat])
      pillar.position = [0, 0.035, 0]
      container.addChild(pillar)
      root.addChild(container)
      waypointBeacon = container
    }
    waypointBeacon?.position = [point.x, point.y, point.z]
  }

  func showParcel(at point: SIMD3<Float>?, attachedTo parent: Entity?, in view: ARView) {
    if let parent {
      let parcel = parcelEntity ?? makeParcel()
      if parcel.parent !== parent {
        parcel.removeFromParent()
        parent.addChild(parcel)
      }
      parcel.position = [0, 0.017, -0.004]
      parcelEntity = parcel
      return
    }
    guard let point, [point.x, point.y, point.z].allSatisfy(\.isFinite) else {
      coordinator.remove(parcelEntity)
      parcelEntity = nil
      return
    }
    let root = ensureAnchor(in: view)
    let parcel = parcelEntity ?? makeParcel()
    if parcel.parent !== root {
      parcel.removeFromParent()
      root.addChild(parcel)
    }
    parcel.position = [point.x, point.y + 0.006, point.z]
    parcelEntity = parcel
  }

  func showBriefcase(attachedTo parent: Entity?) {
    guard let parent else {
      coordinator.remove(briefcaseEntity)
      briefcaseEntity = nil
      return
    }
    let bag = briefcaseEntity ?? makeBriefcase()
    if bag.parent !== parent {
      bag.removeFromParent()
      parent.addChild(bag)
    }
    bag.position = [0, 0.004, 0.002]
    briefcaseEntity = bag
  }

  func showTreasure(at point: SIMD3<Float>?, color: UIColor, in view: ARView) {
    guard let point, [point.x, point.y, point.z].allSatisfy(\.isFinite) else {
      coordinator.remove(treasureEntity)
      treasureEntity = nil
      return
    }
    let root = ensureAnchor(in: view)
    if treasureEntity == nil {
      let container = Entity()
      container.name = "mission.treasure"
      var mat = PhysicallyBasedMaterial()
      mat.baseColor = .init(tint: UIColor(red: 1, green: 0.82, blue: 0.22, alpha: 1))
      mat.emissiveColor = .init(color: color)
      mat.emissiveIntensity = 0.45
      let chest = ModelEntity(mesh: .generateBox(size: [0.016, 0.010, 0.011], cornerRadius: 0.002), materials: [mat])
      chest.position = [0, 0.006, 0]
      container.addChild(chest)
      let orb = ModelEntity(mesh: .generateSphere(radius: 0.0055), materials: [UnlitMaterial(color: color.withAlphaComponent(0.75))])
      orb.position = [0, 0.018, 0]
      container.addChild(orb)
      root.addChild(container)
      treasureEntity = container
    }
    treasureEntity?.position = [point.x, point.y, point.z]
  }

  func showNPC(at point: SIMD3<Float>?, heading: Float, in view: ARView) {
    guard let point, [point.x, point.y, point.z, heading].allSatisfy(\.isFinite) else {
      missionNPC?.stop()
      coordinator.remove(missionNPC?.root)
      missionNPC = nil
      return
    }
    let root = ensureAnchor(in: view)
    if missionNPC == nil {
      let walker = RallyWalker(background: true)
      walker.root.name = "mission.npc"
      root.addChild(walker.root)
      missionNPC = walker
    }
    missionNPC?.root.position = [point.x, point.y, point.z]
    missionNPC?.root.orientation = simd_quatf(angle: heading, axis: [0, 1, 0])
  }

  func showBreakdownHazard(at point: SIMD3<Float>?, in view: ARView) {
    guard let point, [point.x, point.y, point.z].allSatisfy(\.isFinite) else {
      coordinator.remove(hazardMarker)
      hazardMarker = nil
      return
    }
    let root = ensureAnchor(in: view)
    if hazardMarker == nil {
      let e = Entity()
      e.name = "mission.hazard"
      let tri = ModelEntity(
        mesh: .generateBox(size: [0.014, 0.014, 0.003], cornerRadius: 0.001),
        materials: [UnlitMaterial(color: .systemOrange)]
      )
      tri.orientation = simd_quatf(angle: .pi / 4, axis: [0, 0, 1])
      tri.position = [0, 0.010, 0]
      e.addChild(tri)
      root.addChild(e)
      hazardMarker = e
    }
    hazardMarker?.position = [point.x, point.y, point.z]
  }

  func showPrecisionLayout(_ layout: RallyPrecisionLayout?, color: UIColor, in view: ARView) {
    for cone in activeCones {
      cone.removeFromParent()
      if conePool.count < Self.maxCones { conePool.append(cone) }
    }
    activeCones.removeAll()
    coordinator.remove(targetRing)
    targetRing = nil

    guard let layout else { return }
    let root = ensureAnchor(in: view)
    for point in layout.cones.prefix(Self.maxCones) {
      guard [point.x, point.y, point.z].allSatisfy(\.isFinite) else { continue }
      let cone = conePool.popLast() ?? makeCone()
      cone.position = [point.x, point.y + 0.007, point.z]
      root.addChild(cone)
      activeCones.append(cone)
    }
    let ring = buildRing(radius: layout.zoneRadius, thickness: 0.004, color: color)
    ring.position = [layout.targetZone.x, layout.targetZone.y + 0.0015, layout.targetZone.z]
    root.addChild(ring)
    targetRing = ring
  }

  func toppleCone(at index: Int) {
    guard activeCones.indices.contains(index) else { return }
    let cone = activeCones[index]
    var t = cone.transform
    t.rotation = simd_quatf(angle: .pi / 2.2, axis: [1, 0, 0])
    t.translation.y -= 0.003
    if UIAccessibility.isReduceMotionEnabled {
      cone.transform = t
    } else {
      cone.move(to: t, relativeTo: cone.parent, duration: 0.16)
    }
  }

  func clearActiveProps() {
    coordinator.remove(waypointBeacon); waypointBeacon = nil
    coordinator.remove(parcelEntity); parcelEntity = nil
    coordinator.remove(briefcaseEntity); briefcaseEntity = nil
    coordinator.remove(treasureEntity); treasureEntity = nil
    missionNPC?.stop()
    coordinator.remove(missionNPC?.root); missionNPC = nil
    coordinator.remove(hazardMarker); hazardMarker = nil
    coordinator.remove(targetRing); targetRing = nil
    for cone in activeCones {
      cone.removeFromParent()
      if conePool.count < Self.maxCones { conePool.append(cone) }
    }
    activeCones.removeAll()
  }

  func reduceResources() {
    conePool.removeAll()
    initialMeshCache.removeAll()
  }

  func reset() {
    clearActiveProps()
    for entry in markerEntities.values { coordinator.remove(entry.root) }
    markerEntities.removeAll()
    coordinator.remove(anchor)
    anchor = nil
    conePool.removeAll()
    initialMeshCache.removeAll()
  }

  // MARK: - Primitive Builders (iOS 15 safe, no generateCylinder)

  private func makeParcel() -> Entity {
    let e = Entity()
    e.name = "mission.parcel"
    let box = ModelEntity(
      mesh: .generateBox(size: [0.013, 0.009, 0.013], cornerRadius: 0.0015),
      materials: [SimpleMaterial(color: UIColor(red: 0.78, green: 0.56, blue: 0.30, alpha: 1), isMetallic: false)]
    )
    let tape = ModelEntity(
      mesh: .generateBox(size: [0.014, 0.002, 0.004]),
      materials: [SimpleMaterial(color: RallyStoryArt.enamel, isMetallic: false)]
    )
    tape.position = [0, 0.0045, 0]
    e.addChild(box)
    e.addChild(tape)
    return e
  }

  private func makeBriefcase() -> Entity {
    let e = Entity()
    e.name = "mission.briefcase"
    let body = ModelEntity(
      mesh: .generateBox(size: [0.012, 0.008, 0.004], cornerRadius: 0.001),
      materials: [SimpleMaterial(color: UIColor(red: 0.16, green: 0.16, blue: 0.19, alpha: 1), isMetallic: true)]
    )
    let trim = ModelEntity(
      mesh: .generateBox(size: [0.005, 0.0018, 0.0045]),
      materials: [SimpleMaterial(color: UIColor(red: 0.78, green: 0.63, blue: 0.40, alpha: 1), isMetallic: true)]
    )
    trim.position = [0, 0.0042, 0]
    e.addChild(body)
    e.addChild(trim)
    return e
  }

  private func makeCone() -> ModelEntity {
    let cone = ModelEntity(
      mesh: .generateBox(size: [0.009, 0.014, 0.009], cornerRadius: 0.0028),
      materials: [UnlitMaterial(color: .systemOrange)]
    )
    let stripe = ModelEntity(
      mesh: .generateBox(size: [0.0095, 0.003, 0.0095]),
      materials: [UnlitMaterial(color: .white)]
    )
    stripe.position = [0, 0.002, 0]
    cone.addChild(stripe)
    return cone
  }

  private func buildRing(radius: Float, thickness: Float, color: UIColor) -> Entity {
    let ring = Entity()
    var mat = PhysicallyBasedMaterial()
    mat.baseColor = .init(tint: color)
    mat.emissiveColor = .init(color: color)
    mat.emissiveIntensity = 0.26
    mat.roughness = 0.53
    mat.metallic = 0.36
    let segments = 12
    let segLen = 2 * radius * sin(.pi / Float(segments))
    let mesh = MeshResource.generateBox(size: [segLen, 0.0012, thickness])
    for i in 0..<segments {
      let a = Float(i) * (2 * .pi / Float(segments))
      let piece = ModelEntity(mesh: mesh, materials: [mat])
      piece.position = [sin(a) * radius, 0, cos(a) * radius]
      piece.orientation = simd_quatf(angle: a, axis: [0, 1, 0])
      ring.addChild(piece)
    }
    return ring
  }
}
