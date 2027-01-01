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

enum RallyPanel: Int, CaseIterable {
  case front, rear, left, right, roof
  static func nearest(_ point:SIMD3<Float>,half:SIMD3<Float>) -> Self {
    let v = point / simd_max(half,SIMD3<Float>(repeating:0.0001))
    if v.y > max(abs(v.x),abs(v.z)) { return .roof }
    if abs(v.x) > abs(v.z) { return v.x < 0 ? .left : .right }
    return v.z >= 0 ? .front : .rear
  }
}

struct RallyCarDamage {
  static let thresholds = [20,40,70,90,100]
  private(set) var panels: [RallyPanel:Int] = [:]
  var stage: Int { Self.thresholds.firstIndex { percent < $0 } ?? Self.thresholds.count }
  private static let output: [Float] = [1,1,0.84,0.60,0.32,0]
  var power: Float { Self.output[stage] }
  var exhaust: Int { max(smokeLevel,stage >= 3 ? 2 : stage >= 2 ? 1 : 0) }

  private(set) var percent = 0
  private var lastHit: TimeInterval = -.infinity
  var health: Int { 100 - percent }
  var bodyState: String { health < 30 ? "wreck" : health < 70 ? "dented" : "intact" }
  var smokeLevel: Int { health < 20 ? 2 : health < 40 ? 1 : 0 }
  static let detachmentSpeed: Float = 0.48
  static let demolitionSpeed: Float = 0.70

  mutating func impact(speed: Float, at time: TimeInterval, panel:RallyPanel = .front) -> Bool {
    guard speed.isFinite, speed > 0.045, time.isFinite else { return false }
    let amount = max(1,Int((min(speed,1.5)*68).rounded()))
    guard hit(at:time,amount:amount,cooldown:0.25) else { return false }
    panels[panel] = min(100,(panels[panel] ?? 0)+amount)
    return true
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

/// A held movement request must fail continuously. Clock gaps and free motion disarm it.
final class RallyStuckMonitor {
  private var reference: SIMD3<Float>?
  private var since = 0.0
  private var last = 0.0
  private var nextAttempt = 0.0

  func cancel() { reference = nil }

  func sample(_ p:SIMD3<Float>, time:Double, requesting:Bool, delay:Double) -> Bool {
    guard requesting, time.isFinite, time >= nextAttempt, simd_length(p).isFinite else {
      cancel()
      return false
    }
    defer { last = time }
    guard let start = reference, time > last, time-last < 0.32,
          simd_distance(start,p) < 0.009 else {
      reference = p
      since = time
      return false
    }
    guard time-since >= delay else { return false }
    cancel()
    nextAttempt = time+4
    return true
  }
}

struct RallyCell: Hashable, Codable, Sendable {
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

struct RallyRoomDensity: Equatable, Sendable {
  enum Tier: String, Equatable, Sendable {
    case compact, small, medium, large
  }

  let tier: Tier
  let stableCells: Int
  let areaSqM: Float
  let localLotCap: Int
  let totalLotCap: Int
  let minBlockLots: Int
  let maxBlockLots: Int
  let streetCarCap: Int
  let pedestrianCap: Int
  let maxMissionOffers: Int
  let minOfferSpacing: Float

  static func forCells(_ stableCells: Int) -> RallyRoomDensity {
    let cells = max(0, stableCells)
    let area = Float(cells) * 0.0064
    if cells < 65 {
      let local = min(5, max(2, cells / 12))
      return RallyRoomDensity(
        tier: .compact,
        stableCells: cells,
        areaSqM: area,
        localLotCap: local,
        totalLotCap: min(10, local * 2),
        minBlockLots: 2,
        maxBlockLots: 3,
        streetCarCap: 2,
        pedestrianCap: 1,
        maxMissionOffers: cells >= 12 ? 1 : 0,
        minOfferSpacing: 0.18
      )
    }
    if cells < 140 {
      let local = min(10, max(5, cells / 12))
      return RallyRoomDensity(
        tier: .small,
        stableCells: cells,
        areaSqM: area,
        localLotCap: local,
        totalLotCap: min(18, local * 2),
        minBlockLots: 2,
        maxBlockLots: 4,
        streetCarCap: 4,
        pedestrianCap: 2,
        maxMissionOffers: 1,
        minOfferSpacing: 0.22
      )
    }
    if cells < 240 {
      let local = min(16, max(10, cells / 13))
      return RallyRoomDensity(
        tier: .medium,
        stableCells: cells,
        areaSqM: area,
        localLotCap: local,
        totalLotCap: min(26, local * 2),
        minBlockLots: 3,
        maxBlockLots: 5,
        streetCarCap: 7,
        pedestrianCap: 4,
        maxMissionOffers: 2,
        minOfferSpacing: 0.26
      )
    }
    let local = min(22, max(16, cells / 15))
    return RallyRoomDensity(
      tier: .large,
      stableCells: cells,
      areaSqM: area,
      localLotCap: local,
      totalLotCap: min(36, max(26, cells / 10)),
      minBlockLots: 3,
      maxBlockLots: 7,
      streetCarCap: min(12, max(9, cells / 30)),
      pedestrianCap: 6,
      maxMissionOffers: 3,
      minOfferSpacing: 0.30
    )
  }
}

/// Footprint-based memory guardrail with hysteresis so the city never regrows into Jetsam OOM
/// after an OS memory warning or sustained high resident footprint.
struct RallyMemoryGuard: Equatable, Sendable {
  enum Action: Equatable, Sendable {
    case none, softThrottle, hardReduce
  }

  let softThresholdMB: UInt64
  let hardThresholdMB: UInt64
  let releaseThresholdMB: UInt64
  let hardCooldown: TimeInterval

  private(set) var warningsReceived = 0
  private(set) var softActive = false
  private(set) var hardActive = false
  private(set) var lastHardReduce: TimeInterval = -.infinity

  init(
    softThresholdMB: UInt64 = 1200,
    hardThresholdMB: UInt64 = 1500,
    releaseThresholdMB: UInt64 = 1000,
    hardCooldown: TimeInterval = 15
  ) {
    self.softThresholdMB = softThresholdMB
    self.hardThresholdMB = hardThresholdMB
    self.releaseThresholdMB = releaseThresholdMB
    self.hardCooldown = hardCooldown
  }

  var allowCityGrowth: Bool { warningsReceived == 0 && !softActive && !hardActive }
  var allowOcclusion: Bool { warningsReceived == 0 && !hardActive }

  mutating func recordMemoryWarning(now: TimeInterval) {
    warningsReceived += 1
    softActive = true
    hardActive = true
    lastHardReduce = now
  }

  mutating func observe(memoryMB: UInt64, now: TimeInterval) -> Action {
    if memoryMB >= hardThresholdMB {
      softActive = true
      hardActive = true
      if now - lastHardReduce >= hardCooldown {
        lastHardReduce = now
        return .hardReduce
      }
      return .softThrottle
    }
    if memoryMB >= softThresholdMB {
      softActive = true
      return .softThrottle
    }
    if memoryMB < releaseThresholdMB {
      softActive = false
      if warningsReceived == 0 { hardActive = false }
      return .none
    }
    return (softActive || hardActive) ? .softThrottle : .none
  }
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

  // Only count the connected patch around the current room, never the whole session.
  func localFloor(near center: RallyCell, height: Float, radius: Int = 10,
                  passable: (SIMD3<Float>) -> Bool = { _ in true }) -> Set<RallyCell> {
    guard height.isFinite else { return [] }
    let seeds = [center, center.offset(1,0), center.offset(-1,0), center.offset(0,1), center.offset(0,-1)]
    guard let seed = seeds.first(where: { cell in
      floor(cell).map { abs($0 - height) < 0.055 } ?? false
    }) else { return [] }
    var seen: Set<RallyCell> = [seed]
    var queue = [seed], head = 0
    while head < queue.count {
      let a = queue[head]
      head += 1
      guard let y = floor(a) else { continue }
      for b in [a.offset(1,0), a.offset(-1,0), a.offset(0,1), a.offset(0,-1)] {
        guard abs(b.x-center.x) <= radius, abs(b.z-center.z) <= radius,
              !seen.contains(b), let h = floor(b), abs(h-y) < 0.022,
              abs(h-height) < 0.055, passable(b.point(h)) else { continue }
        seen.insert(b)
        queue.append(b)
      }
    }
    return seen
  }

  func isEdgeCell(_ cell: RallyCell) -> Bool {
    guard floor(cell) != nil else { return false }
    let neighbors = [cell.offset(1,0), cell.offset(-1,0), cell.offset(0,1), cell.offset(0,-1)]
    let mappedCount = neighbors.reduce(0) { $0 + (floor($1) != nil ? 1 : 0) }
    return mappedCount > 0 && mappedCount < 4
  }

  func edgeCells(floorY: Float, maxDeltaY: Float = 0.055) -> [(cell: RallyCell, point: SIMD3<Float>)] {
    guard floorY.isFinite, maxDeltaY.isFinite, maxDeltaY >= 0 else { return [] }
    return samples.compactMap { cell, sample in
      guard sample.hits >= 2, abs(sample.y - floorY) < maxDeltaY, isEdgeCell(cell) else { return nil }
      return (cell, cell.point(sample.y))
    }.sorted { lhs, rhs in
      if lhs.cell.x != rhs.cell.x { return lhs.cell.x < rhs.cell.x }
      return lhs.cell.z < rhs.cell.z
    }
  }

  func scanEdgePosition(
    near origin: SIMD3<Float>,
    floorY: Float,
    minDistance: Float = 0.16,
    maxDistance: Float = 1.15,
    permits: (SIMD3<Float>) -> Bool = { _ in true }
  ) -> (cell: RallyCell, point: SIMD3<Float>)? {
    guard [origin.x, origin.y, origin.z, floorY].allSatisfy(\.isFinite) else { return nil }
    guard abs(origin.x) < 1000, abs(origin.z) < 1000 else { return nil }
    let nearby = localFloor(near: RallyCell(origin), height: floorY, radius: 15, passable: permits)
    let candidates = nearby.compactMap { cell -> (cell: RallyCell, point: SIMD3<Float>)? in
      guard isEdgeCell(cell), let y = floor(cell) else { return nil }
      let p = cell.point(y)
      guard permits(p) else { return nil }
      return (cell, p)
    }
    guard !candidates.isEmpty else { return nil }
    func distance(_ p: SIMD3<Float>) -> Float { hypot(p.x - origin.x, p.z - origin.z) }
    func farthest(in list: [(cell: RallyCell, point: SIMD3<Float>)]) -> (cell: RallyCell, point: SIMD3<Float>)? {
      list.max { lhs, rhs in
        let ld = distance(lhs.point)
        let rd = distance(rhs.point)
        if abs(ld - rd) > 0.0001 { return ld < rd }
        if lhs.cell.x != rhs.cell.x { return lhs.cell.x > rhs.cell.x }
        return lhs.cell.z > rhs.cell.z
      }
    }
    let outer = candidates.filter {
      let d = distance($0.point)
      return d >= minDistance && d <= maxDistance
    }
    if let best = farthest(in: outer) { return best }
    let fallback = candidates.filter {
      let d = distance($0.point)
      return d >= 0.09 && d <= maxDistance
    }
    if let best = farthest(in: fallback) { return best }
    return nil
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

struct RallyNeighborhood: Codable, Sendable {
  let cell: RallyCell
  let center: SIMD3<Float>
  let kind: Int
  let lots: [SIMD3<Float>]
  let angles: [Float]
  static let names = ["Ocean District","Downtown","Palm Heights","Motor District","Shopping District","Entertainment District"]
  var built = Set<Int>()
  static let spacing: Float = 0.085

  // Sample an arc at equal frontage intervals. +Z points from the door to the street.
  init(cell: RallyCell, floor: Float, ordinal: Int, count: Int = 3, heading: Float = 0) {
    self.cell = cell
    let origin = cell.point(floor)
    center = origin
    kind = ordinal % Self.names.count
    let n = min(7,max(2,count))
    let bend: Float = ordinal % 3 == 1 ? (cell.seed & 1 == 0 ? 0.11 : -0.11) : 0
    var positions: [SIMD3<Float>] = [], headings: [Float] = []
    for i in 0..<n {
      let u = Float(i) - Float(n-1)/2
      let angle = heading + u*bend
      let tangent = SIMD3<Float>(cos(heading+u*bend/2),0,-sin(heading+u*bend/2))
      let distance = bend == 0 ? u : 2*sin(u*bend/2)/bend
      let setback = Float(Int((cell.seed >> (i*3)) % 5)-2)*0.0015
      let forward = SIMD3<Float>(sin(angle),0,cos(angle))
      positions.append(origin + tangent*(distance*Self.spacing) + forward*setback)
      headings.append(angle)
    }
    lots = positions
    angles = headings
  }

  func sidewalk(_ i: Int) -> SIMD3<Float> {
    lots[i] + SIMD3<Float>(sin(angles[i]),0,cos(angles[i]))*0.078
  }

  // Adjacent lots share the same seam, including on the inside of a bend.
  func paving(_ i: Int) -> [SIMD3<Float>] {
    func seam(_ boundary:Int, _ depth:Float) -> SIMD3<Float> {
      let left = max(0,boundary-1), right = min(lots.count-1,boundary)
      let yaw = (angles[left]+angles[right])/2
      let mid = (lots[left]+lots[right])/2
      let bias: Float = boundary == 0 ? -0.5 : boundary == lots.count ? 0.5 : 0
      let tangent = SIMD3<Float>(cos(yaw),0,-sin(yaw))
      return mid + tangent*(bias*Self.spacing) + SIMD3<Float>(sin(yaw)*depth,-0.00025,cos(yaw)*depth)
    }
    let inverse = simd_quatf(angle:-angles[i],axis:[0,1,0])
    let corners = [seam(i,0.013),seam(i,0.048),seam(i+1,0.013),seam(i+1,0.048)]
    return corners.map { inverse.act($0-lots[i]) }
  }

  func supported(_ i: Int, on map: RallyFloorMap) -> Bool {
    map.covers(lots[i],radius:0.048) && map.covers(sidewalk(i),radius:0.035)
  }

  func isShop(_ i: Int) -> Bool {
    let first = Int((cell.seed >> 4) % 2)
    return i == first || (lots.count >= 5 && i == first+3)
  }

  func style(_ i: Int) -> (kind:Int,floors:Int) {
    // A repeating local style interspersed with other uses and variable heights.
    let offset = i.isMultiple(of:2) ? 0 : 1 + (Int(cell.seed % 5) + i/2) % 5
    let family = (kind + offset) % Self.names.count
    let variation = Int(cell.seed >> 8) + i/2
    let height = family == 1 ? 5 + variation%3 : family == 2 ? 1 + variation%2 : 2 + variation%3
    return (family,height)
  }

  func fits(map: RallyFloorMap, existing: [RallyNeighborhood],
            available: (SIMD3<Float>) -> Bool) -> Bool {
    for i in lots.indices {
      let p = lots[i]
      guard supported(i,on:map), available(p) else { return false }
      let walk = sidewalk(i)
      for street in existing where simd_distance_squared(street.center,p) < 0.55*0.55 {
        for j in street.lots.indices {
          let q = street.lots[j]
          if simd_distance_squared(p,q) < 0.19*0.19 ||
             simd_distance_squared(walk,q) < 0.145*0.145 ||
             simd_distance_squared(street.sidewalk(j),p) < 0.145*0.145 { return false }
        }
      }
    }
    return true
  }
}
