import ARKit

/// Owns the resident solid floor slabs and bounds publication to the serial solver.
/// All state is touched on the AR session's main delegate queue.
final class RallyFloorColliders {
  private let physics: SerializedJoltWorld
  private(set) var slabs: [UUID:RallyFloorSlab] = [:]
  private var nextFloorSelection: TimeInterval = 0
  private(set) var batchPending = false
  private var floorCursor = 0

  init(physics: SerializedJoltWorld) { self.physics = physics }

  func installSupport(_ plane: ARPlaneAnchor) {
    if let slab = floorSlab(plane) { installFloor(slab,id:plane.identifier) }
  }

  func forget(_ id: UUID) -> Bool { slabs.removeValue(forKey:id) != nil }

  private func floorSlab(_ plane: ARPlaneAnchor) -> RallyFloorSlab? {
    let center = plane.transform * SIMD4(plane.center.x, plane.center.y, plane.center.z, 1)
    let forward = plane.transform.columns.2
    var heading = atan2(forward.x, forward.z)
    var extent = SIMD2(plane.extent.x, plane.extent.z)
    if #available(iOS 16.0, *) {
      heading += plane.planeExtent.rotationOnYAxis
      extent = SIMD2(plane.planeExtent.width, plane.planeExtent.height)
    }
    return RallyFloorSlab(center:[center.x,center.y,center.z],extent:extent,heading:heading)
  }

  private func installFloor(_ slab: RallyFloorSlab, id: UUID) {
    guard slabs[id]?.matches(slab) != true else { return }
    slabs[id] = slab
    physics.replaceFloor(at:slab.center,extent:slab.extent,heading:slab.heading,identifier:id)
  }

  /// Pull latest AR values only when Jolt has consumed the preceding batch.
  /// Direct placement still queues its supporting slab before the vehicle.
  func refresh(time: TimeInterval, pressured: Bool, frame: @autoclosure () -> ARFrame?,
               interests: () -> [SIMD3<Float>]) {
    guard time >= nextFloorSelection, !batchPending,
          let frame = frame(), case .normal = frame.camera.trackingState else { return }
    nextFloorSelection = time + (pressured ? 0.5 : 0.25)
    let interests = interests()
    var candidates: [(id:UUID,slab:RallyFloorSlab,distance:Float)] = []
    for case let plane as ARPlaneAnchor in frame.anchors where plane.alignment == .horizontal {
      guard plane.extent.x > 0.3, plane.extent.z > 0.3, let slab = floorSlab(plane) else { continue }
      let distance = interests.reduce(Float.infinity) { min($0,slab.distanceSquared(to:$1)) }
      if distance < 16 { candidates.append((plane.identifier,slab,distance)) }
    }
    candidates.sort {
      $0.distance == $1.distance ? $0.id.uuidString < $1.id.uuidString : $0.distance < $1.distance
    }
    let local = candidates.prefix(48)
    let removed = Set(slabs.keys).subtracting(local.map { $0.id })
    for id in removed {
      slabs[id] = nil
      physics.removeStaticMesh(id)
    }
    var installed = 0
    for _ in local.indices {
      floorCursor %= local.count
      let candidate = local[floorCursor]
      floorCursor += 1
      guard slabs[candidate.id]?.matches(candidate.slab) != true else { continue }
      installFloor(candidate.slab,id:candidate.id)
      installed += 1
      if installed == 4 { break }
    }
    if installed > 0 || !removed.isEmpty {
      batchPending = true
      physics.afterPendingOperations { [weak self] in self?.batchPending = false }
    }
  }
}
