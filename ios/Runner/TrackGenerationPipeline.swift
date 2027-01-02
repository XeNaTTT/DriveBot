import Foundation

struct FloorSample: Sendable {
  let x, z: Int
  let height: Double
}

struct TrackDescriptor: Codable, Sendable {
  let version: Int
  let track: UUID
  let round: Int
  let width, scale: Double
  let origin: [Double]
  let line: [[Double]]
  let length: Double
  let bridges: [Int]
  var room: UUID?
  var scenery: [RoomLandmark]?
}

struct RoomLandmark: Codable, Sendable {
  let kind: String
  let x, z, width, depth, height, yaw: Double
  let tint: Int?
  let tiles: [Int]?
}

enum TrackValidator {
  static func distance(_ a: [Double], _ b: [Double]) -> Double {
    hypot(hypot(a[0]-b[0],a[2]-b[2]),a[1]-b[1])
  }
  static func valid(_ track: TrackDescriptor) -> Bool {
    let line = track.line, count = line.count
    guard track.version == 1, (0..<4).contains(track.round), count == 128,
          (18...28).contains(track.width), (300...1600).contains(track.length),
          track.origin.count == 2, track.origin.allSatisfy(\.isFinite),
          (0.01...130).contains(track.scale), track.bridges.allSatisfy(line.indices.contains),
          line.allSatisfy({ $0.count == 3 && $0.allSatisfy { abs($0)<1000 } }) else { return false }
    var length = 0.0
    for i in line.indices {
      let a = line[i], b = line[(i+1)%count], c = line[(i+2)%count]
      let d = distance(a,b), e = distance(b,c)
      guard (1...18).contains(d), e>0, abs(a[1]-b[1])<d*0.22 else { return false }
      length += d
      let chord = distance(a,c)
      let cosine = (chord*chord-d*d-e*e)/(2*d*e)
      guard cosine > 0.94, 2*(1-cosine)*pow(track.width*0.85,2)<d*e else { return false }
      var arc = d
      for j in 2...count/2 {
        let q = line[(i+j)%count]
        arc += distance(line[(i+j-1)%count],q)
        if arc>track.width*1.6 && hypot(a[0]-q[0],a[2]-q[2])<track.width*1.1 { return false }
      }
    }
    return abs(length-track.length)<0.001
  }
}

enum TrackGenerationPipeline {
  typealias Cell = SIMD2<Int>
  enum Failure: Error { case insufficientFloor, noCourse }

  // Four-neighbour graph, with steps that exceed the AR chassis clearance removed.
  static func component(_ samples: [FloorSample]) throws -> [Cell:Double] {
    var map = [Cell:Double]()
    for p in samples.prefix(16384) where (-4096...4096).contains(p.x) &&
      (-4096...4096).contains(p.z) && abs(p.height)<100 {
      map[Cell(p.x,p.z)] = p.height
    }
    var seen = Set<Cell>(), best = [Cell]()
    for seed in map.keys.sorted(by:{ ($0.x,$0.y)<($1.x,$1.y) }) where seen.insert(seed).inserted {
      var queue = [seed], head = 0
      while head < queue.count {
        let p = queue[head]
        head += 1
        for delta in [Cell(1,0),Cell(-1,0),Cell(0,1),Cell(0,-1)] {
          let q = p &+ delta
          if let y = map[q], abs(y-map[p]!)<0.09, seen.insert(q).inserted { queue.append(q) }
        }
      }
      if queue.count > best.count { best = queue }
    }
    guard best.count >= 4 else { throw Failure.insufficientFloor }
    return Dictionary(uniqueKeysWithValues:best.map { ($0,map[$0]!) })
  }

  static func generate(_ samples: [FloorSample], round: Int, track: UUID,
                       cancelled: () -> Bool = { false }, progress: (Int) -> Void = { _ in }) throws -> TrackDescriptor {
    guard (0..<4).contains(round) else { throw Failure.noCourse }
    let map = try component(samples)
    progress(15)
    let xs = map.keys.map(\.x), zs = map.keys.map(\.y)
    let cx = Double(xs.min()!+xs.max()!)/2, cz = Double(zs.min()!+zs.max()!)/2
    let rx = max(1,Double(xs.max()!-xs.min()!)*0.4)
    let rz = max(1,Double(zs.max()!-zs.min()!)*0.4)
    let scale = (100+Double(round)*9)/max(rx,rz)
    let width = [26.0,21,23,20][round]
    var best: TrackDescriptor?, score = -Double.infinity
    let n = 128
    // Estimate the observed room envelope in normalised polar coordinates.
    // Smooth across bin zero so the last segment has the same continuity as the rest.
    var envelope = Array(repeating:0.0,count:n)
    for cell in map.keys {
      let x = (Double(cell.x)-cx)/rx, z = (Double(cell.y)-cz)/rz
      let bin = (Int((atan2(z,x)*Double(n)/(2*Double.pi)).rounded())+n)%n
      envelope[bin] = max(envelope[bin],hypot(x,z))
    }
    let contour = (0..<n).map { i -> Double in
      var weighted = 0.0, sum = 0.0
      for j in -24...24 {
        let value = envelope[(i+j+n)%n]
        if value == 0 { continue }
        let weight = exp(-Double(j*j)/98)
        weighted += weight*value
        sum += weight
      }
      return sum>0 ? max(-0.26,min(0.26,weighted/sum-1.25)) : 0
    }
    for attempt in 0..<6 {
      if cancelled() { throw CancellationError() }
      var line = [[Double]](), bridges = [Int]()
      let phase = Double(attempt)*1.0472+Double(round)
      let amplitude = [0.07,0.15,0.12,0.18][round] * (1-Double(attempt)/5)
      let radius = 100+Double(round)*9
      let a = max(rx*scale,radius*(0.62+Double(attempt)*0.06))
      let b = max(rz*scale,radius*(0.62+Double(attempt)*0.06))
      var coverage = 0
      for i in 0..<n {
        let t = Double(i)*Double.pi*2/Double(n)*(round%2 == 0 ? 1 : -1)
        let shape = contour[round%2 == 0 ? i : (n-i)%n]*(1-Double(attempt)/5)
        let r = 1+shape+amplitude*sin(t*Double(round+2)+phase)
        let x = a*r*cos(t), z = b*r*sin(t)
        let cell = Cell(Int((cx+x/scale).rounded()),Int((cz+z/scale).rounded()))
        if map[cell] == nil { bridges.append(i) }
        for dx in -1...1 {
          if map[cell &+ Cell(dx,0)] != nil { coverage += 1 }
          if map[cell &+ Cell(0,dx)] != nil { coverage += 1 }
        }
        let y = [1.0,2,6,5][round]*(1-cos(2*t))
        line.append([x,y,z])
      }
      let length = line.indices.reduce(0.0) { $0+TrackValidator.distance(line[$1],line[($1+1)%n]) }
      let candidate = TrackDescriptor(version:1,track:track,round:round,width:width,scale:scale,
        origin:[cx,cz],line:line,length:length,bridges:bridges)
      let merit = Double(coverage)-Double(bridges.count)+amplitude*600-abs(length-700)*0.1
      if merit>score && TrackValidator.valid(candidate) { best = candidate; score = merit }
      progress(20+10*(attempt+1))
    }
    guard let best else { throw Failure.noCourse }
    return best
  }
}
