import ARKit
import RealityKit

struct RallyDrivingStyle {
  let cruise, corner, braking, headway, passing, line: Float
  static let opponents = [
    RallyDrivingStyle(cruise:0.18, corner:0.07, braking:0.40, headway:0.21, passing:0.90, line:-0.65), // aggressive
    RallyDrivingStyle(cruise:0.165, corner:0.08, braking:0.55, headway:0.26, passing:0.65, line:0.34), // technical
    RallyDrivingStyle(cruise:0.155, corner:0.065, braking:0.42, headway:0.32, passing:0.55, line:-0.30), // balanced
    RallyDrivingStyle(cruise:0.135, corner:0.05, braking:0.34, headway:0.42, passing:0.35, line:0.65)  // cautious
  ]

  func targetSpeed(bend: Float, distance: Float, headingError: Float) -> Float {
    let apex = cruise - (cruise-corner)*min(1,max(0,bend))
    let beforeBend = sqrt(apex*apex + 2*braking*max(0,distance-0.045))
    return min(cruise,beforeBend,cruise/(1+1.9*abs(headingError)))
  }
}

struct RallyRaceNeighbor {
  typealias Point = SIMD3<Float>
  let position, forward: Point
  let speed, radius: Float
  let priority: Int

  // A car ahead sets following speed. For crossing lines, the grid order
  // breaks a tie before both drivers enter the same small opening.
  func followingLimit(from p: Point, direction: Point, speed ownSpeed: Float,
                      style: RallyDrivingStyle, priority ownPriority: Int) -> Float {
    let gap = position-p
    guard abs(gap.y) < 0.04 else { return style.cruise }
    let along = simd_dot(gap,direction)
    let across = abs(gap.x*direction.z-gap.z*direction.x)
    let spacing = radius+0.024
    if along > 0 && across < spacing*0.73 {
      let leaderSpeed = max(0,simd_dot(forward,direction)*speed)
      return max(0,leaderSpeed+(along-spacing)/style.headway)
    }
    if priority < ownPriority, along > -0.01, abs(simd_dot(forward,direction)) < 0.85 {
      let relative = forward*max(speed,0.06)-direction*max(ownSpeed,0.06)
      let closing = -simd_dot(gap,relative)
      guard closing > 0 else { return style.cruise }
      let closestTime = min(0.35,closing/max(simd_length_squared(relative),0.000001))
      let futureGap = gap + relative*closestTime
      if hypot(futureGap.x,futureGap.z) < spacing {
        return 0
      }
    }
    return style.cruise
  }
}

struct RallyRaceDriver {
  typealias Point = SIMD3<Float>
  let style: RallyDrivingStyle
  var velocity = Point.zero
  var lane: Float
  var nextPlan = 0.0
  var stalled = 0.0
  var recovered = false
  var reverseUntil = 0.0
  var reverseSteer: Float = 0
  var clear = false
  var avoidance: Point?
  var waypoint: Point?
  var route: [Point] = []
  var previousGate = -1
  var realigning = false
  private var leftGrid = false
  private(set) var localOnly = false

  // The short launch corridor was validated with the grid. A missing map cell
  // near a distant gate must not indefinitely hold a car on its starting mark.
  mutating func updateLaunch(position:Point,gate:Int,lane:Int,track:RallyCourse) -> Bool {
    guard !leftGrid else { return false }
    let along = simd_dot(position-track.start,track.normals[0])
    guard gate == 0, along < 0.075 else {
      leftGrid = true
      nextPlan = 0
      return false
    }
    let target = track.launchTarget(lane:lane)
    if route.first != target { route = [target] }
    waypoint = target
    return true
  }

  init(_ style: RallyDrivingStyle) { self.style = style; lane = style.line }

  // Choose a free part of the opening and a short approach line. A slower
  // leader makes a clear passing side attractive. A small change penalty keeps
  // the choice stable while neighboring vehicles move.
  mutating func plan(from p: Point, gate: Int, track: RallyCourse, half: Point,
                     neighbors: [RallyRaceNeighbor], map: RallyFloorMap, boxes: [BoundingBox]) {
    let center = track.gates[gate], n = track.normals[gate], across = Point(n.z,0,-n.x)
    let usable = max(0,track.halfWidth(at:gate)-half.x-0.008)
    let corner = gate+1 < track.gates.count ? simd_dot(track.normals[gate+1],across) : 0
    let preference = min(0.82,max(-0.82,style.line+0.18*corner))
    let signedDistance = simd_dot(p-center,n)
    if gate != previousGate { realigning = false; previousGate = gate }
    if signedDistance > 0.006 { realigning = true }
    if signedDistance < -0.03 { realigning = false }
    let clearance = half.x+0.005
    func supported(_ q: Point) -> Bool {
      track.supports(q,radius:clearance,map:map) && !boxes.contains {
        q.x > $0.min.x-clearance && q.x < $0.max.x+clearance &&
        q.z > $0.min.z-clearance && q.z < $0.max.z+clearance
      }
    }
    var best = -Float.infinity
    var fallback: Point?
    route.removeAll(keepingCapacity:true)
    localOnly = false
    let previousLane = lane
    for candidate in [previousLane,preference,-0.88,0,0.88] {
      let opening = center + across*(candidate*usable)
      let aim = opening+n*(realigning ? -0.055 : 0.035)
      guard supported(opening), supported(aim) else { continue }
      if fallback == nil { fallback = aim }
      let length = simd_distance(aim,p)
      guard length > 0.001, RallyFloorMap.validStrip([p,aim],clear:supported) else { continue }
      let dir = (aim-p)/length
      var score = 1-abs(candidate-preference)*0.18-abs(candidate-previousLane)*0.16
      for peer in neighbors where abs(peer.position.y-p.y)<0.04 {
        let future = peer.position+peer.forward*peer.speed*0.22
        let along = simd_dot(future-p,dir)
        if along > 0 && along < length {
          let separation = simd_distance(future,p+dir*along)
          let margin = peer.radius+clearance
          score -= max(0,1-separation/(margin+0.018))*(0.9+style.passing)
        }
      }
      if score > best { best = score; lane = candidate; route = [aim] }
    }
    if route.isEmpty, let fallback {
      let detour = StreetRoute.plan(from:p,to:fallback,clearance:clearance,
        buildings:boxes,obstacles:neighbors.map { $0.position })
      if !detour.isEmpty, RallyFloorMap.validStrip([p]+detour,clear:supported) { route = detour }
    }
    // Continue only as far as the verified local strip while the rest of the
    // route is being remapped. Never blindly drive through an unknown cell.
    if route.isEmpty && !realigning {
      let gap = center-p
      let length = simd_length(gap)
      if length > 0.10 {
        let local = p + gap*(0.09/length)
        if RallyFloorMap.validStrip([p,local],clear:supported) {
          route = [local]
          localOnly = true
        }
      }
    }
    waypoint = route.first
  }

  static func approach(_ current: Float, _ target: Float, rate: Float, dt: Float) -> Float {
    current + max(-rate*dt,min(rate*dt,target-current))
  }
}

