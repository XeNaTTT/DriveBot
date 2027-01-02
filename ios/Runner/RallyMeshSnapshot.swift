import ARKit

// Capture only validated byte ranges before dispatching work off the session callback.
struct RallyMeshSnapshot {
  let vertices: Data
  let vertexCount: Int
  let stride: Int
  let faces: Data
  let indexWidth: Int
  let classes: Data?
  let classStride: Int
  let classCount: Int

  init?(_ mesh: ARMeshGeometry) {
    let source = mesh.vertices
    let triangles = mesh.faces
    guard triangles.buffer.storageMode == .shared else { return nil }
    let packedSize = 3 * MemoryLayout<Float>.size
    guard source.count <= 65536, triangles.count <= 131072, source.format == .float3,
          let v = Self.copy(source, width: packedSize),
          triangles.primitiveType == .triangle, triangles.indexCountPerPrimitive == 3,
          [2,4].contains(triangles.bytesPerIndex), triangles.count > 0,
          triangles.count <= triangles.buffer.length / (3 * triangles.bytesPerIndex),
          UInt32(exactly: source.count) != nil else { return nil }
    vertices = v
    vertexCount = source.count
    stride = source.stride
    indexWidth = triangles.bytesPerIndex
    faces = Data(bytes: triangles.buffer.contents(), count: triangles.count * 3 * triangles.bytesPerIndex)
    if let c = mesh.classification, c.format == .uchar {
      classes = Self.copy(c, width: 1)
      classStride = c.stride
      classCount = c.count
    } else {
      classes = nil
      classStride = 0
      classCount = 0
    }
  }

  private static func copy(_ source: ARGeometrySource, width: Int) -> Data? {
    guard source.buffer.storageMode == .shared else { return nil }
    let length = source.buffer.length
    guard source.count > 0, source.offset >= 0, source.stride >= width,
          source.offset <= length, width <= length - source.offset,
          source.count - 1 <= (length - source.offset - width) / source.stride else { return nil }
    guard (source.count - 1) * source.stride + width <= 2_097_152 else { return nil }
    return Data(bytes: source.buffer.contents().advanced(by: source.offset),
                count: (source.count - 1) * source.stride + width)
  }

  // ARKit packs float3 into twelve bytes. Swift SIMD3<Float> occupies sixteen.
  static func packedVertex(_ bytes: UnsafeRawBufferPointer, offset: Int) -> SIMD3<Float> {
    SIMD3(bytes.loadUnaligned(fromByteOffset: offset, as: Float.self),
          bytes.loadUnaligned(fromByteOffset: offset + 4, as: Float.self),
          bytes.loadUnaligned(fromByteOffset: offset + 8, as: Float.self))
  }

  static func validFace(_ a: UInt32,_ b: UInt32,_ c: UInt32,points: [SIMD3<Float>]) -> Bool {
    guard a < points.count, b < points.count, c < points.count else { return false }
    let area = simd_length_squared(simd_cross(points[Int(b)]-points[Int(a)],points[Int(c)]-points[Int(a)]))
    return area.isFinite && area > 1e-16
  }

  func decode(transform: simd_float4x4, includeFloor: Bool = false, sampleFloor: ((SIMD3<Float>) -> Void)? = nil) -> ([SIMD3<Float>], [UInt32])? {
    let faceCount = faces.count / (3*indexWidth)
    // Obstacle-only callers may omit floor faces. Gameplay keeps all valid slopes and levels.
    if !includeFloor, let classes, classCount >= faceCount,
       (0..<faceCount).allSatisfy({ Int(classes[$0*classStride]) == ARMeshClassification.floor.rawValue }) {
      return ([],[])
    }
    var points: [SIMD3<Float>] = []
    points.reserveCapacity(vertexCount)
    let valid = vertices.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> Bool in
      for i in 0..<vertexCount {
        let offset = i * stride
        let p = transform * SIMD4(Self.packedVertex(bytes, offset: offset), 1)
        guard p.x.isFinite, p.y.isFinite, p.z.isFinite else { return false }
        points.append([p.x,p.y,p.z])
      }
      return true
    }
    guard valid else { return nil }
    var indices: [UInt32] = []
    indices.reserveCapacity(faces.count / indexWidth)
    faces.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
      for face in 0..<(bytes.count / (3 * indexWidth)) {
        if !includeFloor, let classes, face < classCount,
           Int(classes[face * classStride]) == ARMeshClassification.floor.rawValue { continue }
        func index(_ corner: Int) -> UInt32 {
          let offset = (3 * face + corner) * indexWidth
          return indexWidth == 2 ? UInt32(bytes.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
                                 : bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
        }
        let a = index(0), b = index(1), c = index(2)
        guard Self.validFace(a,b,c,points:points) else { continue }
        if let sampleFloor, let classes, face < classCount,
           Int(classes[face*classStride]) == ARMeshClassification.floor.rawValue {
          let u = points[Int(a)], v = points[Int(b)], w = points[Int(c)]
          let normal = simd_normalize(simd_cross(v-u,w-u))
          if abs(normal.y)>0.94 {
            let center = (u+v+w)/3
            if simd_length_squared(center)<10000 { sampleFloor(center) }
          }
        }
        indices.append(a)
        indices.append(b)
        indices.append(c)
      }
    }
    if indices.isEmpty { return ([],[]) }
    if indices.count < points.count {
      Self.compactReferenced(points:&points,indices:&indices)
    }
    return (points, indices)
  }
  // Indices have already passed validFace. Keep world-space shape and winding.
  static func compactReferenced(points: inout [SIMD3<Float>], indices: inout [UInt32]) {
    var remap = [Int32](repeating:-1,count:points.count)
    for index in indices { remap[Int(index)] = 0 }
    var used = 0
    for i in points.indices where remap[i] == 0 {
      remap[i] = Int32(used)
      points[used] = points[i]
      used += 1
    }
    points.removeLast(points.count-used)
    for i in indices.indices { indices[i] = UInt32(remap[Int(indices[i])]) }
  }
}
