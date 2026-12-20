import RealityKit
import UIKit

/// A launch environment variable is opt-in. The production defaults leave every system on.
enum RallyIsolation {
  static let disabled = Set((ProcessInfo.processInfo.environment["RALLY_DISABLE"] ?? "")
    .split(separator:",").map { String($0) })
  static func enabled(_ system: String) -> Bool { !disabled.contains(system) }
}

/// One owner per platform view. No closure queued here may retain the view.
@preconcurrency @MainActor
final class RallySceneCoordinator {
  private(set) var generation = UUID()
  private var rendering = false
  private var pending: [String: @MainActor () -> Void] = [:]
  private var arrivals: [ObjectIdentifier:Arrival] = [:]
  private var previousIDs = Set<Entity.ID>()
  private var lastCensus = -Double.infinity
  private var lastCommit = -Double.infinity
  private var operations: [String] = []
  private var skipped = 0
  var pendingCount: Int { pending.count + arrivals.count }

  func submit(_ key: String, generation token: UUID, _ action: @escaping @MainActor () -> Void) {
    guard token == generation else { return }
    guard pending[key] != nil || pending.count < 8 else { skipped += 1; return }
    pending[key] = action
  }

  func delivery<T>(_ key:String, _ apply:@escaping @MainActor (T)->Void) -> @MainActor (T)->Void {
    let token = generation
    return { [weak self] value in
      self?.submit(key,generation:token) { apply(value) }
    }
  }

  func frame(time: Double, _ update: () -> Void) {
    guard !rendering, time.isFinite else { return }
    rendering = true
    defer { rendering = false }
    let token = generation
    let batch = pending
    pending.removeAll(keepingCapacity:true)
    for key in batch.keys.sorted() where token == generation { batch[key]?() }
    guard token == generation else { return }
    for (id,arrival) in arrivals where arrival.advance(time) { arrivals[id] = nil }
    update()
  }

  func invalidate() {
    generation = UUID()
    pending.removeAll()
    for arrival in arrivals.values { arrival.finish() }
    arrivals.removeAll()
    lastCensus = -.infinity
    record("reset")
  }

  func record(_ action:String, _ object:Entity? = nil) {
    if operations.count == 48 { operations.removeFirst(); skipped += 1 }
    let id = object.map { String(describing:$0.id) } ?? "-"
    operations.append("\(Int(Date().timeIntervalSince1970*1000)) \(action) id=\(id)")
  }

  func remove(_ entity: Entity?) {
    guard let entity, entity.parent != nil || entity.scene != nil else { return }
    record("remove",entity)
    arrivals.removeValue(forKey:ObjectIdentifier(entity))?.finish()
    entity.stopAllAnimations(recursive:true)
    if let anchor = entity as? AnchorEntity, let scene = anchor.scene {
      scene.removeAnchor(anchor)
    } else { entity.removeFromParent() }
  }

  func mount(_ anchor: AnchorEntity, in view: ARView) {
    guard anchor.scene == nil, isFiniteTransform(anchor.transform.matrix) else { return }
    record("anchor.add",anchor)
    view.scene.addAnchor(anchor)
  }

  func fade(_ entity:Entity) {
    guard RallyIsolation.enabled("fades"), !UIAccessibility.isReduceMotionEnabled,
          entity.scene != nil else { return }
    let id = ObjectIdentifier(entity)
    arrivals.removeValue(forKey:id)?.finish()
    guard arrivals.count < 24 else { return }
    arrivals[id] = Arrival(entity)
    record("fade",entity)
  }

  // Snapshot IDs only. Never retain a scene graph for telemetry.
  func checkpoint(_ scene: RealityKit.Scene, time: Double, session: UUID, status: String) {
    if time-lastCensus >= 3 {
      lastCensus = time
      var ids = Set<Entity.ID>(), meshes = Set<ObjectIdentifier>()
      func visit(_ entity:Entity) {
        guard ids.count < 4096 else { return }
        ids.insert(entity.id)
        if let model = (entity as? ModelEntity)?.model { meshes.insert(ObjectIdentifier(model.mesh)) }
        for child in entity.children { visit(child) }
      }
      for anchor in scene.anchors { visit(anchor) }
      let added = ids.subtracting(previousIDs), removed = previousIDs.subtracting(ids)
      record("anchors=\(scene.anchors.count) entities=\(ids.count) meshes=\(meshes.count) added=\(added.count):\(Array(added.prefix(8))) removed=\(removed.count):\(Array(removed.prefix(8)))")
      previousIDs = ids
    }
    guard time-lastCommit >= 1 else { return }
    lastCommit = time
    let batch = operations.reversed().joined(separator:" | ")
    operations.removeAll(keepingCapacity:true)
    let line = "scene=\(generation) pending=\(pendingCount) skipped=\(skipped) \(status) \(batch)"
    skipped = 0
    RallyDiagnostics.shared.sceneSample(line,session:session)
  }

  @MainActor private final class Arrival {
    weak var root: Entity?
    weak var parent: Entity?
    let born = CACurrentMediaTime()
    private var materials: [(ModelEntity,[RealityKit.Material])] = []
    init(_ entity:Entity) {
      root = entity
      parent = entity.parent
      if #available(iOS 18.0, *) {
        entity.components.set(OpacityComponent(opacity:0))
      } else {
        func capture(_ node:Entity) {
          if let model = node as? ModelEntity, let m = model.model?.materials,
             m.contains(where:{ $0 is PhysicallyBasedMaterial }) { materials.append((model,m)) }
          for child in node.children { capture(child) }
        }
        capture(entity)
      }
    }

    private func belongs(_ model: ModelEntity, to root: Entity) -> Bool {
      var cursor: Entity? = model
      while let node = cursor {
        if node === root { return true }
        cursor = node.parent
      }
      return false
    }

    func advance(_ time: Double) -> Bool {
      guard let root, root.scene != nil, root.parent === parent else { return true }
      let t = Float(max(0,(time-born)/0.35))
      if t >= 1 { finish(); return true }
      if #available(iOS 18.0, *) { root.components.set(OpacityComponent(opacity:t)) }
      else {
        for (model,originals) in materials where belongs(model,to:root) {
          model.model?.materials = originals.map { source -> RealityKit.Material in
            guard var material = source as? PhysicallyBasedMaterial else { return source }
            material.blending = .transparent(opacity:.init(floatLiteral:t))
            return material
          }
        }
      }
      return false
    }

    func finish() {
      guard let root, root.scene != nil, root.parent === parent else { return }
      if #available(iOS 18.0, *) { root.components.remove(OpacityComponent.self) }
      else {
        for (model,originals) in materials where belongs(model,to:root) { model.model?.materials = originals }
      }
    }
  }
}
