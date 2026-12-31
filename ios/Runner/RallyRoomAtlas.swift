import Foundation
import ARKit
import simd

/// One coordinate epoch. Only confirmed floor edges may connect two destinations.
@MainActor final class RallyRoomAtlas {
  typealias Cell = RallyCell
  private var previous = [Cell:Cell]()
  private var floor = [Cell:Float]()
  private var doors = Set<Cell>()
  private var walked = Set<Cell>()
  private var pickup: Cell?
  private var preferLongTripUntil = 0.0
  var pickupPosition:SIMD3<Float>? { pickup.flatMap(point) }
  var phone: SIMD3<Float>?
  private var goal: Cell?
  private var nextScan = 0.0, nextSave = 0.0
  private let epoch = UUID().uuidString
  private(set) var waypoint: SIMD3<Float>?
  var target: SIMD3<Float>? { goal.flatMap(point) }
  func point(_ c:Cell) -> SIMD3<Float>? { floor[c].map { c.point($0) } }
  private let directions = [(1,0),(-1,0),(0,1),(0,-1)]

  func update(_ district:RallyDistrict, player:SIMD3<Float>, camera:SIMD3<Float>, taxi:Bool, now:Double) {
    let eye=Cell(camera)
    if walked.count < 4096 { walked.insert(eye) }
    guard now >= nextScan || taxi != (pickup != nil) else { return }
    nextScan = now + (taxi ? 0.45 : 1)
    let map = district.map, start = Cell(player)
    if !taxi { pickup = nil; goal = nil }
    if taxi && pickup == nil {
      pickup = start
      preferLongTripUntil = now + 8
    }
    waypoint = nil
    previous.removeAll(keepingCapacity:true)
    let obstacles = district.missionObstacles
    func clear(_ c:Cell) -> Bool {
      guard let y = map.floor(c), !district.wallCell(c) else { return false }
      return !obstacles.contains { $0.blocks(c.point(y),margin:0.038) }
    }
    for c in Array(floor.keys) where district.wallCell(c) { floor.removeValue(forKey:c); doors.remove(c) }
    guard clear(start), let base = map.floor(start), abs(base-player.y)<0.09 else { goal=nil; return }
    var queue = [start], i = 0
    previous[start] = start
    var through = Set<Cell>()
    while i < queue.count && queue.count < 3000 {
      let c = queue[i]; i += 1
      guard let y = map.floor(c) else { continue }
      if floor.count < 8192 || floor[c] != nil { floor[c] = y }
      // A doorway is a walked opening between two observed obstructions.
      if walked.contains(c) && doors.count<256 {
        for (u,v) in [(1,0),(0,1)] {
          func jamb(_ sign:Int) -> Int? {
            (2...10).first { step in district.wallCell(c.offset(u*step*sign,v*step*sign)) }
          }
          if let a=jamb(-1), let b=jamb(1), a+b<=15,
             clear(c.offset(v*2,u*2)), clear(c.offset(-v*2,-u*2)) { doors.insert(c) }
        }
      }
      for (u,v) in directions {
        let n=c.offset(u,v)
        guard previous[n]==nil, let h=map.floor(n), abs(h-y)<0.012, clear(n) else { continue }
        previous[n]=c; queue.append(n)
        if through.contains(c) || doors.contains(c) { through.insert(n) }
      }
    }
    if taxi {
      if let g=goal, previous[g]==nil || !clear(g) { goal=nil }
      if goal==nil, !doors.isEmpty, let origin=pickup {
        // Also allow discovering the far side after driving through an opening.
        let minimum: Float = now < preferLongTripUntil ? 1.6 : 0.88
        let originPoint=origin.point(0)
        let candidates=queue.sorted { simd_distance_squared(originPoint,$0.point(0)) > simd_distance_squared(originPoint,$1.point(0)) }
        goal = candidates.first { c in
          guard let p=point(c), map.covers(p,radius:0.066),
                simd_distance(origin.point(p.y),p)>minimum, district.permits(p) else { return false }
          return doors.contains { d in
            let a=origin.point(0)-d.point(0), b=c.point(0)-d.point(0)
            return (through.contains(c) || through.contains(origin) || simd_distance(start.point(0),d.point(0))<0.35)
              && simd_dot(a,b)<0 && simd_length(b)>0.36 && simd_length(a)>0.24
          }
        }
      }
      var cursor = goal ?? queue.last!
      for _ in 0..<queue.count {
        guard let parent=previous[cursor], parent != cursor else { break }
        if simd_distance(cursor.point(0),start.point(0))<0.23 { break }
        cursor=parent
      }
      waypoint=point(cursor)
    }
    if now>=nextSave { save(); nextSave=now+5 }
  }

  func gate(_ district:RallyDistrict, near p:SIMD3<Float>, story:Bool=false) -> SIMD3<Float>? {
    if story {
      return storyPoint(district,from:p,excluding:[],passenger:false,gate:true)
    }
    return previous.keys.compactMap(point).filter { q in
      let d=simd_distance(q,p)
      return d>0.22 && d<0.85 && (phone.map { simd_distance(q,$0)>0.21 } ?? true) && district.map.covers(q,radius:0.085)
        && district.permits(q) && !district.fleet.cars.contains { simd_distance($0.position,q)<0.14 }
    }.min { simd_distance($0,p)<simd_distance($1,p) }
  }
  func connected(_ p:SIMD3<Float>) -> Bool { previous[Cell(p)] != nil }
  private func coords(_ c:Cell)->[Int] { [c.x,c.z] }
  func save() {
    guard !floor.isEmpty else { return }
    let snapshot:[String:Any]=["epoch":epoch,"floors":floor.map { coords($0.key)+[Int($0.value*1000)] },
      "doors":doors.map(coords),"target":goal.map(coords) ?? [],"pickup":pickup.map(coords) ?? []]
    UserDefaults.standard.set(snapshot,forKey:"rally.rooms.v1")
  }
  func export(at p:SIMD3<Float>, points:Int, anchors:[ARAnchor]) -> String? {
    save()
    let origin=Cell(p)
    var cells = [[0,0]]
    // A previous session has no known transform in this apartment.
    for cell in floor.keys where cell != origin && cells.count < 8192 {
      cells.append([cell.x-origin.x,cell.z-origin.z])
    }
    let center = origin.point(p.y)
    let room = anchors.compactMap { $0 as? ARPlaneAnchor }
      .sorted { simd_distance_squared($0.transform.columns.3,SIMD4<Float>(center,1)) <
                simd_distance_squared($1.transform.columns.3,SIMD4<Float>(center,1)) }
      .prefix(128).compactMap { RallySurface($0,origin:center) }
    guard let data=try? JSONEncoder().encode(RallyWorldStore.MapData(cells:cells,points:points,surfaces:room)) else { return nil }
    return String(data:data,encoding:.utf8)
  }
}

extension RallyRoomAtlas {
  func storyPoint(_ district:RallyDistrict, from car:SIMD3<Float>, excluding:[SIMD3<Float>],
                  passenger:Bool, gate:Bool, taxi:Bool=false) -> SIMD3<Float>? {
    func valid(_ p:SIMD3<Float>) -> Bool {
      guard connected(p), district.map.covers(p,radius:0.055), district.permits(p) else { return false }
      if gate {
        let n=simd_normalize(SIMD3<Float>(p.x-car.x,0,p.z-car.z))
        return RallyCourse.fitsGate(at:p,normal:n,halfWidth:0.092,map:district.map,clear:district.permits)
      }
      return true
    }
    if passenger, let entry=RallyStoryProgress.destination(district.missionBuildings.map({$0.entry}),
      from:car,excluding:excluding,valid:valid) { return entry }
    let cells=previous.keys.compactMap(point)
    if taxi, let pickup=pickupPosition,
       let far=RallyStoryProgress.destination(cells,from:pickup,excluding:excluding,valid:valid) {
      return far
    }
    return RallyStoryProgress.destination(cells,from:car,excluding:excluding,valid:valid)
  }

  func guide(to target:SIMD3<Float>, from car:SIMD3<Float>) -> SIMD3<Float> {
    var cursor=Cell(target)
    for _ in 0..<previous.count {
      guard let p=point(cursor),let parent=previous[cursor],parent != cursor else { break }
      if simd_distance(car,p)<0.24 { return cursor == Cell(target) ? target : p }
      cursor=parent
    }
    return target
  }
}

extension RallyRoomAtlas {
  func booth(_ district:RallyDistrict, from car:SIMD3<Float>, portal:SIMD3<Float>?) -> SIMD3<Float>? {
    previous.keys.compactMap(point).filter { p in
      let d=simd_distance(car,p)
      return d>0.18 && d<0.85 && district.map.covers(p,radius:0.055) &&
        (portal.map { simd_distance($0,p)>0.22 } ?? true) && district.permits(p)
    }.min { abs(simd_distance($0,car)-0.45)<abs(simd_distance($1,car)-0.45) }
  }
}

// Metres relative to the portal cell. No camera frames or AR identifiers leave ARKit.
struct RallySurface: Codable {
  let kind: String
  let x, z, width, depth, height, yaw: Float

  init?(_ plane: ARPlaneAnchor, origin: SIMD3<Float>) {
    let pose = plane.transform
    let world = pose * SIMD4<Float>(plane.center,1)
    let y = world.y-origin.y
    let vertical = plane.alignment == .vertical
    if vertical {
      switch plane.classification {
      case .door: return nil
      case .window: kind = "window"
      default: kind = "wall"
      }
    } else {
      guard y>0.18, y<1.6 else { return nil }
      switch plane.classification {
      case .table: kind = "table"
      case .seat: kind = "seat"
      case .none(_): kind = y<0.54 ? "seat" : (y<0.94 ? "table" : "cabinet")
      default: return nil
      }
    }
    // Project the measured boundary onto the plane axes. Vertical planes
    // use a horizontal tangent to the normal, independent of ARKit roll.
    let normal = pose.columns.1
    let axis = vertical ? SIMD2<Float>(normal.z,-normal.x) : SIMD2<Float>(pose.columns.0.x,pose.columns.0.z)
    guard simd_length(axis)>0.5 else { return nil }
    let right = simd_normalize(axis)
    let forward = SIMD2<Float>(-right.y,right.x)
    var lo = SIMD2<Float>(repeating:Float.infinity), hi = -lo
    for vertex in plane.geometry.boundaryVertices {
      let q = pose * SIMD4<Float>(vertex,1)
      let delta = SIMD2<Float>(q.x-world.x,q.z-world.z)
      let v = SIMD2<Float>(simd_dot(delta,right),vertical ? q.y-origin.y : simd_dot(delta,forward))
      lo = simd_min(lo,v)
      hi = simd_max(hi,v)
    }
    let size = hi-lo
    guard size.x>0.14, size.y>0.14, size.x<16, size.y<12 else { return nil }
    let mid = (lo+hi)*0.5
    let offset = right*mid.x + forward*(vertical ? 0 : mid.y)
    x = world.x-origin.x+offset.x
    z = world.z-origin.z+offset.y
    width = size.x
    depth = vertical ? 0.035 : size.y
    height = vertical ? hi.y : y
    yaw = atan2(-right.y,right.x)
    guard abs(x)<15, abs(z)<15, height>0.12, height<6 else { return nil }
  }
}
