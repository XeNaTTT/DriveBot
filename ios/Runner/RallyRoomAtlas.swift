import Foundation
import ARKit
import RealityKit
import CoreVideo
import CoreImage
import ImageIO
import simd

/// One coordinate epoch. Only confirmed floor edges may connect two destinations.
@MainActor final class RallyRoomAtlas {
  typealias Cell = RallyCell
  private var previous = [Cell:Cell]()
  private var floor = [Cell:Float]()
  var meshFloors = [UUID:[RallyCell:Float]]()
  func planningFloor() -> [Cell:Float] {
    var map = floor
    for patch in meshFloors.values {
      for (cell,y) in patch where map.count<16384 && floor[cell] == nil {
        map[cell] = min(map[cell] ?? y,y)
      }
    }
    return map
  }
  private var doors = Set<Cell>()
  private var walked = Set<Cell>()
  private var pickup: Cell?
  private var preferLongTripUntil = 0.0
  var pickupPosition:SIMD3<Float>? { pickup.flatMap(point) }
  var phone: SIMD3<Float>?
  private var goal: Cell?
  private var nextScan = 0.0
  // A sparse colour palette, never camera pixels, leaves this sampling method.
  private var palette = [UUID:Int]()
  func sampleAppearance(_ frame: ARFrame, view: ARView) {
    guard !view.bounds.isEmpty, let plane = view.raycast(
      from:CGPoint(x:view.bounds.midX,y:view.bounds.midY),
      allowing:.existingPlaneGeometry,alignment:.any).first?.anchor as? ARPlaneAnchor,
      palette[plane.identifier] == nil, palette.count < 256 else { return }
    let image = frame.capturedImage
    let format = CVPixelBufferGetPixelFormatType(image)
    guard format == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
          CVPixelBufferGetPlaneCount(image) == 2,
          CVPixelBufferLockBaseAddress(image,.readOnly) == kCVReturnSuccess else { return }
    defer { CVPixelBufferUnlockBaseAddress(image,.readOnly) }
    guard let yPlane = CVPixelBufferGetBaseAddressOfPlane(image,0),
          let uvPlane = CVPixelBufferGetBaseAddressOfPlane(image,1) else { return }
    let w = CVPixelBufferGetWidthOfPlane(image,1), h = CVPixelBufferGetHeightOfPlane(image,1)
    guard w>16, h>16, CVPixelBufferGetWidthOfPlane(image,0)>=2*w,
          CVPixelBufferGetHeightOfPlane(image,0)>=2*h else { return }
    let yStride = CVPixelBufferGetBytesPerRowOfPlane(image,0)
    let uvStride = CVPixelBufferGetBytesPerRowOfPlane(image,1)
    var y = 0, u = 0, v = 0
    for j in -2...2 {
      for i in -2...2 {
        let x = w/2+i*3, row = h/2+j*3
        y += Int(yPlane.load(fromByteOffset:row*2*yStride+x*2,as:UInt8.self))
        u += Int(uvPlane.load(fromByteOffset:row*uvStride+x*2,as:UInt8.self))
        v += Int(uvPlane.load(fromByteOffset:row*uvStride+x*2+1,as:UInt8.self))
      }
    }
    y /= 25
    u = u/25-128
    v = v/25-128
    func channel(_ c:Int) -> Int { min(240,max(32,c))/16*16 }
    let red = channel(y + 140*v/100)
    let green = channel(y - (34*u+71*v)/100)
    let blue = channel(y + 177*u/100)
    palette[plane.identifier] = (red<<16) | (green<<8) | blue
  }
  var worldID = UUID()
  struct Survey: Codable, Sendable {
    var heights: [RallyCell:Float]
    var doors: Set<RallyCell>
    var surfaces: [RallySurface]
  }
  private var objects = [UUID:RallySurface]()
  var survey: Survey { Survey(heights:floor,doors:doors,surfaces:Array(objects.values)) }
  func observe(_ anchors:[ARAnchor], base:Float) {
    guard base.isFinite else { return }
    for case let plane as ARPlaneAnchor in anchors {
      let id = plane.identifier
      guard var surface = RallySurface(plane,origin:[0,base,0],tint:palette[id]) else {
        objects.removeValue(forKey:id)
        continue
      }
      surface.height += base
      if objects[id] == nil, let old = objects.first(where:{ entry in
        let v = entry.value
        return v.kind == surface.kind && abs(v.x-surface.x)<0.12 && abs(v.z-surface.z)<0.12 &&
          abs(v.height-surface.height)<0.24 && abs(cos(v.yaw-surface.yaw))>0.94
      }) {
        surface.tint = surface.tint ?? old.value.tint
        objects.removeValue(forKey:old.key)
      }
      if objects.count < 128 || objects[id] != nil { objects[id] = surface }
    }
  }
  func restore(_ stored:Survey) {
    floor = stored.heights
    doors = stored.doors
    objects.removeAll()
    for item in stored.surfaces.prefix(128) { objects[UUID()] = item }
  }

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
  // Only keep small rectified swatches. Never retain an ARFrame or a video.
  private var patches: [UUID:String] = [:]
  private var floorPatch: String?
  private var tiles = [UUID:[Int]]()
  func landmarks() -> [RoomLandmark] {
    objects.map { id,s in
      RoomLandmark(kind:s.kind,x:Double(s.x),z:Double(s.z),width:Double(s.width),
        depth:Double(s.depth),height:Double(s.height),yaw:Double(s.yaw),tint:s.tint,tiles:tiles[id])
    }
  }
  private var capture = RoomCaptureService()
  private var sampling = false
  private var nextSample = 0.0
  private lazy var context = CIContext(options:[.cacheIntermediates:false])

  func sample(_ frame: ARFrame, floorY: Float) {
    let strict = GrandPrixFeature.enabled
    if strict && !capture.steady(frame) { return }
    guard !sampling, frame.timestamp >= nextSample, patches.count < 16 else { return }
    nextSample = frame.timestamp + 0.8
    let view = frame.camera.transform.inverse
    let k = frame.camera.intrinsics
    let resolution = frame.camera.imageResolution
    let bounds = CGRect(origin:.zero,size:resolution).insetBy(dx:4,dy:4)
    for plane in frame.anchors.compactMap({ $0 as? ARPlaneAnchor }) {
      let id = plane.identifier
      guard patches[id] == nil else { continue }
      if strict && plane.alignment == .vertical { continue }
      let pose = plane.transform
      let center = pose * SIMD4<Float>(plane.center,1)
      let ground = plane.alignment == .horizontal && abs(center.y-floorY)<0.10
      if ground {
        if floorPatch != nil { continue }
      } else if RallySurface(plane,origin:SIMD3(center.x,floorY,center.z)) == nil { continue }
      let span = min(plane.extent.x,plane.extent.z)
      guard span > 0.15 else { continue }
      let half = min(0.16,span*0.32)
      let u = pose.columns.0 * half
      let v = pose.columns.2 * half
      // Raw sensor coordinates, independent of the landscape UI orientation.
      var expected = [Float]()
      var corners: [CGPoint] = []
      for world in [center-u-v,center+u-v,center+u+v,center-u+v] {
        let q = view * world
        guard q.z < -0.12 else { break }
        let x = k.columns.2.x-k.columns.0.x*q.x/q.z
        let y = k.columns.2.y+k.columns.1.y*q.y/q.z
        let p = CGPoint(x:CGFloat(x),y:resolution.height-CGFloat(y))
        guard bounds.contains(p) else { break }
        expected.append(-q.z)
        corners.append(p)
      }
      guard corners.count == 4 else { continue }
      let edges = (0..<4).map { i -> CGFloat in
        let a = corners[i], b = corners[(i+1)%4]
        return hypot(a.x-b.x,a.y-b.y)
      }
      guard let shortest=edges.min(), let longest=edges.max(),
            shortest>55, shortest>longest*0.35 else { continue }
      if strict && !RoomCaptureService.usable(frame,corners:corners,expected:expected) { continue }
      let source = CIImage(cvPixelBuffer:frame.capturedImage)
      let patch = source.applyingFilter("CIPerspectiveCorrection",parameters:[
        "inputTopLeft":CIVector(cgPoint:corners[0]), "inputTopRight":CIVector(cgPoint:corners[1]),
        "inputBottomRight":CIVector(cgPoint:corners[2]), "inputBottomLeft":CIVector(cgPoint:corners[3])])
      let rect = patch.extent
      guard rect.width>1, rect.height>1, !rect.isInfinite else { continue }
      let image = patch.transformed(by:CGAffineTransform(translationX:-rect.minX,y:-rect.minY))
        .transformed(by:CGAffineTransform(scaleX:256/rect.width,y:256/rect.height))
        .cropped(to:CGRect(x:0,y:0,width:256,height:256))
      sampling = true
      let renderer = context
      DispatchQueue.global(qos:.utility).async { [weak self] in
        let colors = strict ? RoomCaptureService.swatch(image,context:renderer) : nil
        let jpeg = renderer.jpegRepresentation(of:image,colorSpace:CGColorSpaceCreateDeviceRGB(),
          options:[CIImageRepresentationOption(rawValue:kCGImageDestinationLossyCompressionQuality as String):0.78])
        DispatchQueue.main.async { [weak self] in
          guard let self else { return }
          self.sampling = false
          guard let jpeg, jpeg.count<=49152 else { return }
          if let colors, !ground { self.tiles[id] = colors }
          if ground { self.floorPatch = jpeg.base64EncodedString() }
          else { self.patches[id] = jpeg.base64EncodedString() }
        }
      }
      return
    }
  }

  func export(at p:SIMD3<Float>, points:Int, anchors:[ARAnchor]) -> String? {
    let origin=Cell(p)
    var cells = [[0,0]]
    // The survey only contains observations in the matched coordinate space.
    for cell in floor.keys where cell != origin && cells.count < 8192 {
      cells.append([cell.x-origin.x,cell.z-origin.z])
    }
    let center = origin.point(p.y)
    observe(anchors,base:center.y)
    let room = objects.compactMap { id, surface -> RallySurface? in
      var s = surface
      s.photo = patches[id]
      s.x -= center.x
      s.z -= center.z
      s.height -= center.y
      guard abs(s.x)<15, abs(s.z)<15, s.height>0.12, s.height<6 else { return nil }
      return s
    }.sorted { ($0.x,$0.z,$0.kind) < ($1.x,$1.z,$1.kind) }
    guard let data=try? JSONEncoder().encode(RallyWorldStore.MapData(cells:cells,points:points,surfaces:room,worldID:worldID,floorPhoto:floorPatch)) else { return nil }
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
struct RallySurface: Codable, Sendable {
  var photo: String? = nil
  let kind: String
  var tint: Int? = nil
  var x, z, width, depth, height, yaw: Float

  init?(_ plane: ARPlaneAnchor, origin: SIMD3<Float>, tint:Int? = nil) {
    self.tint = tint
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
