import ARKit

extension ARPlaneAnchor.Classification {
  func isRallyFloor(allowUnclassified: Bool = true) -> Bool {
    switch self {
    case .floor: return true
    case .none(_): return allowUnclassified
    default: return false
    }
  }
}

/// Owns the resident solid floor slabs and bounds publication to the serial solver.
/// All state is touched on the AR session's main delegate queue.
final class RallyFloorColliders {
  private let physics: SerializedJoltWorld
  private(set) var slabs: [UUID:RallyFloorSlab] = [:]
  private var nextFloorSelection: TimeInterval = 0
  private(set) var batchPending = false
  private var floorCursor = 0
  var reconstruction = false
  private var placementHeight: Float?
  private var footprints: [UUID:Int] = [:]
  var residentCount:Int { slabs.count + footprints.count }

  init(physics: SerializedJoltWorld) { self.physics = physics }

  func installSupport(_ plane: ARPlaneAnchor) {
    guard let slab = floorSlab(plane) else { return }
    placementHeight = slab.center.y
    if reconstruction { _ = installFootprint(plane) }
    else { installFloor(slab,id:plane.identifier) }
  }

  func forget(_ id: UUID) -> Bool {
    let removed = footprints.removeValue(forKey:id)
    return slabs.removeValue(forKey:id) != nil || removed != nil
  }

  // With reconstruction use only the measured base footprint, never a thick
  // rectangle across stairs, furniture, table legs or gaps between planes.
  // ARPlaneGeometry provides Swift value arrays, never MTLBuffer pointers.
  private func installFootprint(_ plane:ARPlaneAnchor) -> Bool {
    let geometry = plane.geometry, transform = plane.transform
    let points = geometry.vertices, faces = geometry.triangleIndices
    guard (3...8192).contains(points.count), !faces.isEmpty, faces.count <= 49152,
          faces.count.isMultiple(of:3) else { return false }
    var world:[SIMD3<Float>] = []
    var hash = Hasher()
    for point in points {
      let q = transform * SIMD4<Float>(point,1)
      guard simd_length(q).isFinite, simd_length(q)<1000 else { return false }
      let v = SIMD3<Float>(q.x,q.y,q.z)
      world.append(v)
      hash.combine(Int((v.x*1000).rounded()))
      hash.combine(Int((v.y*1000).rounded()))
      hash.combine(Int((v.z*1000).rounded()))
    }
    var indices:[UInt32] = []
    for i in stride(from:0,to:faces.count,by:3) {
      let a = Int(faces[i]), b = Int(faces[i+1]), c = Int(faces[i+2])
      guard world.indices.contains(a), world.indices.contains(b), world.indices.contains(c) else { return false }
      let normal = simd_cross(world[b]-world[a],world[c]-world[a])
      guard abs(normal.y)>1e-8 else { continue }
      indices += [UInt32(a),UInt32(normal.y > 0 ? b : c),UInt32(normal.y > 0 ? c : b)]
    }
    hash.combine(indices)
    let key = hash.finalize(), id = plane.identifier
    guard !indices.isEmpty, footprints[id] != key else { return false }
    footprints[id] = key
    physics.replaceStaticMesh(id,vertices:world.withUnsafeBytes { Data($0) },
                              indices:indices.withUnsafeBytes { Data($0) })
    return true
  }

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
    var candidates: [(id:UUID,slab:RallyFloorSlab,distance:Float,plane:ARPlaneAnchor)] = []
    for case let plane as ARPlaneAnchor in frame.anchors where plane.alignment == .horizontal {
      guard plane.extent.x > 0.3, plane.extent.z > 0.3, let slab = floorSlab(plane) else { continue }
      guard plane.classification.isRallyFloor() else { continue }
      if reconstruction {
        guard let y = placementHeight, abs(slab.center.y-y)<0.012 else { continue }
      }
      let distance = interests.reduce(Float.infinity) { min($0,slab.distanceSquared(to:$1)) }
      if distance < 16 { candidates.append((plane.identifier,slab,distance,plane)) }
    }
    candidates.sort {
      $0.distance == $1.distance ? $0.id.uuidString < $1.id.uuidString : $0.distance < $1.distance
    }
    let local = candidates.prefix(48)
    let removed = Set(slabs.keys).union(footprints.keys).subtracting(local.map { $0.id })
    for id in removed {
      footprints[id] = nil
      slabs[id] = nil
      physics.removeStaticMesh(id)
    }
    var installed = 0
    for _ in local.indices.prefix(reconstruction ? 4 : 48) {
      floorCursor %= local.count
      let candidate = local[floorCursor]
      floorCursor += 1
      if reconstruction {
        if installFootprint(candidate.plane) { installed += 1 }
        continue
      }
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
