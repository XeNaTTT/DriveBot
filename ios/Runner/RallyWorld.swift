import Foundation
import simd

/// Session gameplay values. Rendering and native body handles live with their systems.
struct RallyGameWorld {
  enum Phase { case scanning, aiming, placing, building, ready, interrupted }
  enum PlayMode { case driving, exiting, onFoot, entering, visiting, takingOver }

  var phase = Phase.scanning
  var mode = PlayMode.driving
  var inventory = RallyInventory.starter()
  var damage = RallyCarDamage()
}

struct RallyCarDamage {
  private(set) var percent = 0
  private var lastHit: TimeInterval = -.infinity
  var health: Int { 100 - percent }
  var bodyState: String { health < 30 ? "wreck" : health < 70 ? "dented" : "intact" }
  var smokeLevel: Int { health < 20 ? 2 : health < 40 ? 1 : 0 }
  static let detachmentSpeed: Float = 0.48
  static let demolitionSpeed: Float = 0.70

  mutating func impact(speed: Float, at time: TimeInterval) -> Bool {
    guard speed.isFinite, speed > 0.025, time.isFinite else { return false }
    return hit(at:time,amount:max(1,Int((min(speed,1.5)*68).rounded())))
  }

  mutating func hit(at time: TimeInterval, amount: Int = 17, cooldown: Double = 0.65) -> Bool {
    guard percent < 100, time - lastHit >= cooldown else { return false }
    lastHit = time
    percent = min(100, percent + amount)
    return true
  }
}

/// Horizontal collision slab in AR world metres. Distance is measured to the
/// rectangle, so a large floor remains resident even with its centre far away.
struct RallyFloorSlab {
  let center: SIMD3<Float>
  let extent: SIMD2<Float>
  let heading: Float

  init?(center: SIMD3<Float>, extent: SIMD2<Float>, heading: Float) {
    guard [center.x,center.y,center.z,extent.x,extent.y,heading].allSatisfy(\.isFinite),
          extent.x > 0, extent.y > 0 else { return nil }
    self.center = center
    self.extent = extent
    self.heading = heading
  }

  func distanceSquared(to point: SIMD3<Float>) -> Float {
    let d = point - center
    let x = max(0,abs(cos(heading)*d.x - sin(heading)*d.z) - extent.x/2)
    let z = max(0,abs(sin(heading)*d.x + cos(heading)*d.z) - extent.y/2)
    return x*x + d.y*d.y + z*z
  }

  func matches(_ other: Self) -> Bool {
    simd_distance(center,other.center) < 0.001 && simd_distance(extent,other.extent) < 0.003 &&
      abs(atan2(sin(heading-other.heading),cos(heading-other.heading))) < 0.005
  }
}

struct RallyCell: Hashable {
  let x, z: Int
  static let width: Float = 0.08
  init(_ x: Int, _ z: Int) { self.x = x; self.z = z }
  init(_ p: SIMD3<Float>) {
    x = Int(floor(p.x / Self.width))
    z = Int(floor(p.z / Self.width))
  }
  func point(_ y: Float) -> SIMD3<Float> {
    [(Float(x)+0.5)*Self.width,y,(Float(z)+0.5)*Self.width]
  }
  func offset(_ dx: Int,_ dz: Int) -> Self { Self(x+dx,z+dz) }
  var seed: UInt32 { UInt32(truncatingIfNeeded: x &* 73856093 ^ z &* 19349663) }
}

struct RallyFloorMap {
  private struct Sample { var y: Float; var hits: Int; var time: Double }
  private var samples: [RallyCell: Sample] = [:]
  var observedCount: Int { samples.count }
  var stableCount: Int { samples.values.filter { $0.hits >= 2 }.count }
  mutating func observe(_ cell: RallyCell, floor: Float?, time: Double) {
    guard let y = floor, y.isFinite else { samples[cell] = nil; return }
    if var old = samples[cell], abs(old.y-y) < 0.004 {
      guard time-old.time >= 0.25 else { return }
      old.hits = min(2,old.hits+1)
      old.time = time
      samples[cell] = old
    } else if samples[cell] != nil || samples.count < 16384 {
      samples[cell] = Sample(y:y,hits:1,time:time)
    }
  }
  func floor(_ cell: RallyCell) -> Float? {
    guard let sample = samples[cell], sample.hits >= 2 else { return nil }
    return sample.y
  }
  func covers(_ p: SIMD3<Float>, radius: Float) -> Bool {
    guard radius.isFinite, radius >= 0, radius < 2,
          [p.x,p.y,p.z].allSatisfy({ $0.isFinite && abs($0)<1000 }) else { return false }
    let lo = RallyCell(p - [radius,0,radius]), hi = RallyCell(p + [radius,0,radius])
    for z in lo.z...hi.z {
      for x in lo.x...hi.x {
        guard let y = floor(RallyCell(x,z)), abs(y-p.y) < 0.004 else { return false }
      }
    }
    return true
  }

  // Search supported cells, then check the space between their centers.
  func path(from start: SIMD3<Float>, to end: SIMD3<Float>, radius: Float = 0.047, clear: (SIMD3<Float>) -> Bool) -> [SIMD3<Float>]? {
    func valid(_ p: SIMD3<Float>) -> Bool { covers(p,radius: radius) && clear(p) }
    guard valid(start),valid(end) else { return nil }
    let first = RallyCell(start), last = RallyCell(end)
    if first == last { return Self.validStrip([start,end],clear:valid) ? [start,end] : nil }
    var parent = [first:first], queue = [first], head = 0
    while head < queue.count && parent[last] == nil && head < 4096 {
      let c = queue[head]
      head += 1
      let neighbors = [c.offset(1,0),c.offset(-1,0),c.offset(0,1),c.offset(0,-1)].sorted {
        abs($0.x-last.x)+abs($0.z-last.z) < abs($1.x-last.x)+abs($1.z-last.z)
      }
      for n in neighbors where parent[n] == nil {
        guard let y = floor(n),abs(y-start.y)<0.004,valid(n.point(y)) else { continue }
        parent[n] = c
        queue.append(n)
      }
    }
    guard parent[last] != nil else { return nil }
    var reverse = [end], cursor = last
    while let previous = parent[cursor], previous != cursor {
      if previous != first { reverse.append(previous.point(start.y)) }
      cursor = previous
    }
    let points = [start] + Array(reverse.reversed())
    return Self.validStrip(points,clear:valid) ? points : nil
  }

  static func validStrip(_ points: [SIMD3<Float>], clear: (SIMD3<Float>)->Bool) -> Bool {
    guard points.count >= 2, let last = points.last, clear(last) else { return false }
    for (a,b) in zip(points,points.dropFirst()) {
      let length = simd_distance(a,b)
      guard length.isFinite, length < 100 else { return false }
      let steps = max(1,Int(ceil(length/0.012)))
      for i in 0...steps where !clear(a+(b-a)*(Float(i)/Float(steps))) { return false }
    }
    return true
  }
}

struct RallyNeighborhood {
  let cell: RallyCell
  let center: SIMD3<Float>
  let kind: Int
  let lots: [SIMD3<Float>]
  let angles: [Float]
  static let names = ["Ocean District","Downtown","Palm Heights","Motor District","Shopping District","Entertainment District"]
  init(cell: RallyCell, floor: Float, ordinal: Int, compact: Bool = false) {
    self.cell = cell
    center = cell.point(floor)
    kind = ordinal < 3 ? ordinal : 3 + Int(cell.seed % 3)
    let base = Float(cell.seed % 628)/100
    let n = ordinal == 1 ? 3 : 2
    var positions: [SIMD3<Float>] = [], headings: [Float] = []
    for i in 0..<n {
      let a = base + Float(i)*2 * .pi/Float(n) + Float((cell.seed >> (i*4)) % 9)*0.025
      let r: Float = compact && i == 0 ? 0.094 : 0.19 + Float((cell.seed >> (i*3)) % 5)*0.012
      positions.append(cell.point(floor) + SIMD3(sin(a)*r,0,cos(a)*r))
      headings.append(a + .pi)
    }
    lots = positions
    angles = headings
  }
}
