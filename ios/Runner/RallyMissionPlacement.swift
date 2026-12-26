import Foundation
import simd

/// Lightweight UI-/RealityKit-agnostic AABB used for geometry-only reachability analysis.
struct RallyObstacleBox: Sendable, Equatable {
  let min: SIMD3<Float>
  let max: SIMD3<Float>

  func blocks(_ point: SIMD3<Float>, margin: Float = 0.018) -> Bool {
    guard [point.x, point.y, point.z, margin].allSatisfy(\.isFinite) else { return false }
    return point.x > min.x - margin && point.x < max.x + margin &&
           point.z > min.z - margin && point.z < max.z + margin &&
           point.y < max.y + 0.02 && point.y + 0.03 > min.y
  }
}

// Use the same clearance for an existing facade and a lot proposed after a scan.
extension RallyMissionOffer {
  func overlaps(_ box: RallyObstacleBox) -> Bool {
    if box.blocks(markerPosition,margin:0.026) { return true }
    for point in targetPoints {
      if box.blocks(point,margin:0.04) { return true }
      if definition.kind == .roadsideAssistance, box.blocks(point+[0.032,0,0],margin:0.012) { return true }
    }
    if let layout = precisionLayout {
      if box.blocks(layout.targetZone,margin:layout.zoneRadius+0.004) { return true }
      if layout.cones.contains(where:{ box.blocks($0,margin:0.009) }) { return true }
      if layout.gates.contains(where:{ box.blocks($0.center,margin:$0.halfWidth+0.006) }) { return true }
    }
    if let course = raceCourse {
      for i in course.gates.indices where box.blocks(course.gates[i],margin:course.halfWidth(at:i)+0.005) {
        return true
      }
    }
    return false
  }
}

struct RallySlopeSample: Sendable {
  let position: SIMD3<Float>
  let normal: SIMD3<Float>
  let area: Float
  let verifiedApproach: Bool
  let verifiedLanding: Bool
}

struct RallyRampCandidate: Sendable {
  let approachStart: SIMD3<Float>
  let rampApex: SIMD3<Float>
  let landingPoint: SIMD3<Float>
  let approachDirection: SIMD3<Float>
  let slopeDegrees: Float
  let launchSpeedNeeded: Float
}

struct RallyReachableBuilding: Sendable {
  let index: Int
  let entry: SIMD3<Float>
  let center: SIMD3<Float>
  let isShop: Bool
}

struct RallyPrecisionGate: Sendable {
  let center: SIMD3<Float>
  let normal: SIMD3<Float>
  let halfWidth: Float
}

struct RallyPrecisionLayout: Sendable {
  let variant: RallyMissionPrecisionVariant
  let cones: [SIMD3<Float>]
  let gates: [RallyPrecisionGate]
  let targetZone: SIMD3<Float>
  let targetHeading: Float
  let zoneRadius: Float
}

/// Compact geometric summary of the scanned room/apartment.
/// Built with a strict search budget without re-scanning all AR meshes.
struct RallyEnvironmentProfile: Sendable {
  let floorY: Float
  let confirmedCells: Int
  let areaSqM: Float
  let longestCorridorM: Float
  let corridorStart: SIMD3<Float>?
  let corridorEnd: SIMD3<Float>?
  let corridorDirection: SIMD3<Float>
  let corridorWidthM: Float
  let obstacleDensity: Float
  let buildings: [RallyReachableBuilding]
  let obstacles: [RallyObstacleBox]
  let garagePoint: SIMD3<Float>?
  let ramp: RallyRampCandidate?
  let secludedSpots: [SIMD3<Float>]
  let openSpots: [SIMD3<Float>]
  let availableSystems: RallyMissionRequiredSystem

  var hasLongCorridor: Bool { longestCorridorM >= 0.64 && corridorWidthM >= 0.14 }
  var hasMultipleBuildings: Bool { buildings.count >= 2 }
  var hasLargeArea: Bool { confirmedCells >= 48 && areaSqM >= 0.30 }
  var hasModerateObstacles: Bool { obstacleDensity >= 0.08 && obstacleDensity <= 0.55 }
  var hasRamp: Bool { ramp != nil }
  var hasSecludedSpot: Bool { !secludedSpots.isEmpty }
}

/// Pure geometric placement, reachability and time-budget calculations.
/// Uses the existing RallyFloorMap without full AR-mesh re-analysis.
enum RallyMissionPlacement {
  static func isClear(
    _ point: SIMD3<Float>,
    obstacles: [RallyObstacleBox],
    margin: Float = 0.02
  ) -> Bool {
    guard [point.x, point.y, point.z].allSatisfy({ $0.isFinite && abs($0) < 1000 }) else {
      return false
    }
    return !obstacles.contains { $0.blocks(point, margin: margin) }
  }

  static func isReachable(
    from start: SIMD3<Float>,
    to end: SIMD3<Float>,
    map: RallyFloorMap,
    obstacles: [RallyObstacleBox],
    radius: Float = 0.032
  ) -> Bool {
    pathLength(from: start, to: end, map: map, obstacles: obstacles, radius: radius) != nil
  }

  static func pathLength(
    from start: SIMD3<Float>,
    to end: SIMD3<Float>,
    map: RallyFloorMap,
    obstacles: [RallyObstacleBox],
    radius: Float = 0.032
  ) -> (length: Float, turns: Int)? {
    guard [start.x, start.y, start.z, end.x, end.y, end.z].allSatisfy(\.isFinite) else {
      return nil
    }
    let clear: (SIMD3<Float>) -> Bool = { p in isClear(p, obstacles: obstacles, margin: max(0.014, radius * 0.6)) }
    let valid: (SIMD3<Float>) -> Bool = { p in map.covers(p, radius: radius) && clear(p) }
    if RallyFloorMap.validStrip([start, end], clear: valid) {
      return (simd_distance(start, end), 0)
    }
    guard let points = map.path(from: start, to: end, radius: radius, clear: clear),
          points.count >= 2 else { return nil }
    var length: Float = 0
    var turns = 0
    var previousDir: SIMD3<Float>?
    for (a, b) in zip(points, points.dropFirst()) {
      let seg = b - a
      let segLen = simd_length(seg)
      guard segLen.isFinite, segLen > 0.0001 else { continue }
      length += segLen
      let dir = seg / segLen
      if let prev = previousDir, simd_dot(prev, dir) < 0.85 {
        turns += 1
      }
      previousDir = dir
    }
    return (length, turns)
  }

  static func computeTimeLimit(
    pathLength: Float,
    vehicleProfile: String,
    turnCount: Int,
    obstacleCount: Int,
    difficulty: RallyMissionDifficulty,
    config: RallyMissionConfiguration = .default
  ) -> TimeInterval {
    let topSpeed: Float
    switch vehicleProfile {
    case "sport": topSpeed = 0.28
    case "offroad": topSpeed = 0.20
    case "convertible": topSpeed = 0.26
    case "sedan": topSpeed = 0.22
    case "pickup": topSpeed = 0.18
    default: topSpeed = 0.22
    }
    let _ = config
    return rrMissionTimeLimit(pathLength, topSpeed, Int32(turnCount), Int32(obstacleCount), Int32(difficulty.rawValue))
  }

  /// Analyze confirmed floor cells inside a bounded budget around `origin`.
  static func analyzeEnvironment(
    origin: SIMD3<Float>,
    floorY: Float,
    map: RallyFloorMap,
    obstacles: [RallyObstacleBox],
    blockedCellCount: Int,
    buildings: [RallyReachableBuilding],
    slopeSamples: [RallySlopeSample],
    availableSystems: RallyMissionRequiredSystem,
    config: RallyMissionConfiguration = .default
  ) -> RallyEnvironmentProfile {
    let safeFloorY = floorY.isFinite ? floorY : origin.y
    let center = RallyCell(SIMD3(origin.x, safeFloorY, origin.z))
    let maxBudget = max(32, config.maxPlacementCells)
    let searchRadius = 8
    let connected = map.localFloor(near: center, height: safeFloorY, radius: searchRadius)

    var confirmedCells = 0
    var openSpots: [SIMD3<Float>] = []
    var secludedSpots: [SIMD3<Float>] = []
    var inspected = 0

    // Concentric rings keep the analysis fast and deterministic.
    outer: for ring in 0...searchRadius {
      for dz in -ring...ring {
        for dx in -ring...ring {
          if max(abs(dx), abs(dz)) != ring { continue }
          if inspected >= maxBudget { break outer }
          inspected += 1
          let cell = center.offset(dx, dz)
          guard connected.contains(cell), let y = map.floor(cell), abs(y - safeFloorY) < 0.04 else { continue }
          let p = cell.point(y)
          guard isClear(p, obstacles: obstacles, margin: 0.025) else { continue }
          confirmedCells += 1
          if openSpots.count < 16 && (dx * dx + dz * dz >= 9) &&
              openSpots.allSatisfy({ simd_distance($0, p) >= 0.14 }) {
            openSpots.append(p)
          }
          // Geometrically secluded: near an obstacle/wall edge, but reachable and clear.
          if secludedSpots.count < 8 && ring >= 2 &&
              obstacles.contains(where: { $0.blocks(p, margin: 0.11) && !$0.blocks(p, margin: 0.035) }) &&
              secludedSpots.allSatisfy({ simd_distance($0, p) >= 0.14 }) {
            secludedSpots.append(p)
          }
        }
      }
    }

    // Also probe longest clear straight corridor along the four cardinal axes and diagonals.
    let directions: [SIMD3<Float>] = [
      [1, 0, 0], [-1, 0, 0], [0, 0, 1], [0, 0, -1],
      simd_normalize(SIMD3<Float>(1, 0, 1)), simd_normalize(SIMD3<Float>(-1, 0, 1)),
    ]
    var bestLen: Float = 0
    var bestStart: SIMD3<Float>?
    var bestEnd: SIMD3<Float>?
    var bestDir: SIMD3<Float> = [0, 0, 1]
    var bestWidth: Float = 0.08

    let seedPoints = [SIMD3(origin.x, safeFloorY, origin.z)] + Array(openSpots.prefix(3))
    for seed in seedPoints {
      for dir in directions {
        var forward: Float = 0
        var step: Float = RallyCell.width
        while step <= 1.6 {
          let p = seed + dir * step
          guard map.covers(p, radius: 0.03), isClear(p, obstacles: obstacles, margin: 0.02) else { break }
          forward = step
          step += RallyCell.width
        }
        var backward: Float = 0
        step = RallyCell.width
        while step <= 1.6 {
          let p = seed - dir * step
          guard map.covers(p, radius: 0.03), isClear(p, obstacles: obstacles, margin: 0.02) else { break }
          backward = step
          step += RallyCell.width
        }
        let total = forward + backward
        if total > bestLen {
          bestLen = total
          bestStart = seed - dir * backward
          bestEnd = seed + dir * forward
          bestDir = dir
          // Estimate minimum corridor width around midpoint
          let side = SIMD3<Float>(dir.z, 0, -dir.x)
          let mid = (bestStart! + bestEnd!) * 0.5
          var halfW: Float = 0.04
          for probe: Float in [0.06, 0.10, 0.14, 0.18] {
            if map.covers(mid + side * probe, radius: 0.02) &&
               map.covers(mid - side * probe, radius: 0.02) &&
               isClear(mid + side * probe, obstacles: obstacles, margin: 0.015) &&
               isClear(mid - side * probe, obstacles: obstacles, margin: 0.015) {
              halfW = probe
            } else { break }
          }
          bestWidth = halfW * 2
        }
      }
    }

    let totalObserved = max(1, confirmedCells + max(0, blockedCellCount))
    let density = Float(max(0, blockedCellCount)) / Float(totalObserved)
    let areaSqM = Float(confirmedCells) * RallyCell.width * RallyCell.width
    let garagePoint = buildings.first(where: { $0.isShop })?.entry ?? buildings.first?.entry
    let ramp = analyzeRamp(samples: slopeSamples, map: map, obstacles: obstacles)

    var systems = availableSystems
    if confirmedCells >= 6 { systems.insert(.floorMap) }
    if !buildings.isEmpty { systems.insert(.buildings) }
    if ramp != nil { systems.insert(.ramp) }

    return RallyEnvironmentProfile(
      floorY: safeFloorY,
      confirmedCells: confirmedCells,
      areaSqM: areaSqM,
      longestCorridorM: bestLen,
      corridorStart: bestStart,
      corridorEnd: bestEnd,
      corridorDirection: bestDir,
      corridorWidthM: bestWidth,
      obstacleDensity: min(1, max(0, density)),
      buildings: buildings,
      obstacles: obstacles,
      garagePoint: garagePoint,
      ramp: ramp,
      secludedSpots: secludedSpots,
      openSpots: openSpots,
      availableSystems: systems
    )
  }

  /// Validate a detected real-world slope/ramp purely by geometry (approach, direction, landing).
  static func analyzeRamp(
    samples: [RallySlopeSample],
    map: RallyFloorMap,
    obstacles: [RallyObstacleBox]
  ) -> RallyRampCandidate? {
    for sample in samples {
      guard sample.verifiedApproach, sample.verifiedLanding, sample.area >= 0.008 else { continue }
      guard [sample.position.x, sample.position.y, sample.position.z,
             sample.normal.x, sample.normal.y, sample.normal.z].allSatisfy(\.isFinite) else { continue }
      let n = simd_length(sample.normal) > 0.001 ? simd_normalize(sample.normal) : SIMD3<Float>(0, 1, 0)
      let slopeCos = max(-1, min(1, n.y))
      let slopeDeg = acos(slopeCos) * 180 / .pi
      // Suitable miniature driveable ramp: between 8 and 38 degrees.
      guard slopeDeg >= 8 && slopeDeg <= 38 else { continue }
      let horiz = SIMD3<Float>(-n.x, 0, -n.z)
      guard simd_length(horiz) > 0.01 else { continue }
      let dir = simd_normalize(horiz)
      let approach = sample.position - dir * 0.22
      let landing = sample.position + dir * 0.24
      guard isClear(approach, obstacles: obstacles, margin: 0.02),
            isClear(landing, obstacles: obstacles, margin: 0.02) else { continue }
      let landingSupported = map.covers(SIMD3(landing.x, sample.position.y, landing.z), radius: 0.025) ||
                             map.floor(RallyCell(landing)) != nil
      guard landingSupported else { continue }
      let neededSpeed = max(0.24, min(0.55, 0.22 + slopeDeg * 0.006))
      return RallyRampCandidate(
        approachStart: approach,
        rampApex: sample.position,
        landingPoint: landing,
        approachDirection: dir,
        slopeDegrees: slopeDeg,
        launchSpeedNeeded: neededSpeed
      )
    }
    return nil
  }

  /// Build a compact cone/gate/parking layout sized to the actual vehicle width and turn radius.
  static func buildPrecisionLayout(
    profile: RallyEnvironmentProfile,
    vehicleWidth: Float,
    turnRadius: Float,
    brakingDistance: Float,
    variant: RallyMissionPrecisionVariant,
    map: RallyFloorMap
  ) -> RallyPrecisionLayout? {
    guard let start = profile.corridorStart, let end = profile.corridorEnd,
          profile.longestCorridorM >= 0.42 else { return nil }
    let dir = profile.corridorDirection
    let side = SIMD3<Float>(dir.z, 0, -dir.x)
    let safeWidth = max(0.022, vehicleWidth)
    let clearance = max(safeWidth * 1.9, min(0.095, turnRadius * 0.55))
    let mid = (start + end) * 0.5
    let usable = min(profile.longestCorridorM - 0.12, 0.85)
    guard usable >= 0.26 else { return nil }

    switch variant {
    case .slalom:
      let count = min(5, max(3, Int(usable / 0.14)))
      let spacing = usable / Float(count + 1)
      let origin = mid - dir * (usable * 0.5)
      let cones = (1...count).map { i -> SIMD3<Float> in
        let sign: Float = i.isMultiple(of: 2) ? 1 : -1
        return origin + dir * (spacing * Float(i)) + side * (sign * clearance * 0.55)
      }
      let finish = origin + dir * usable
      guard map.covers(finish, radius: 0.025) else { return nil }
      return RallyPrecisionLayout(
        variant: variant,
        cones: cones,
        gates: [],
        targetZone: finish,
        targetHeading: atan2(dir.x, dir.z),
        zoneRadius: 0.06
      )

    case .narrowGates:
      let count = min(4, max(2, Int(usable / 0.18)))
      let spacing = usable / Float(count)
      let origin = mid - dir * (usable * 0.5)
      let gateHalf = max(safeWidth * 1.25, 0.036)
      var gates: [RallyPrecisionGate] = []
      var cones: [SIMD3<Float>] = []
      for i in 1...count {
        let shift: Float = i.isMultiple(of: 2) ? 0.03 : -0.03
        let center = origin + dir * (spacing * Float(i)) + side * shift
        gates.append(RallyPrecisionGate(center: center, normal: dir, halfWidth: gateHalf))
        cones.append(center + side * gateHalf)
        cones.append(center - side * gateHalf)
      }
      let finish = gates.last!.center
      return RallyPrecisionLayout(
        variant: variant,
        cones: cones,
        gates: gates,
        targetZone: finish,
        targetHeading: atan2(dir.x, dir.z),
        zoneRadius: 0.055
      )

    case .forwardPark, .reversePark:
      let target = mid + dir * (usable * 0.30)
      guard map.covers(target, radius: 0.03) else { return nil }
      let boxHalfW = max(safeWidth * 0.9, 0.032)
      let boxHalfL: Float = 0.042
      let cones = [
        target + dir * boxHalfL + side * boxHalfW,
        target + dir * boxHalfL - side * boxHalfW,
        target - dir * boxHalfL + side * boxHalfW,
        target - dir * boxHalfL - side * boxHalfW,
      ]
      return RallyPrecisionLayout(
        variant: variant,
        cones: cones,
        gates: [],
        targetZone: target,
        targetHeading: atan2(dir.x, dir.z) + (variant == .reversePark ? .pi : 0),
        zoneRadius: 0.045
      )

    case .controlledBrake:
      let brakeOffset = max(0.20, min(usable * 0.65, brakingDistance * 2.5 + 0.24))
      let target = start + dir * brakeOffset
      let boxHalfW = max(safeWidth * 1.4, 0.042)
      let cones = [
        target + side * boxHalfW,
        target - side * boxHalfW,
      ]
      return RallyPrecisionLayout(
        variant: variant,
        cones: cones,
        gates: [],
        targetZone: target,
        targetHeading: atan2(dir.x, dir.z),
        zoneRadius: 0.055
      )
    }
  }

  /// Attempt to relocate an objective point after AR anchor/map changes within a bounded budget.
  static func relocateObjective(
    from lost: SIMD3<Float>,
    playerPosition: SIMD3<Float>,
    map: RallyFloorMap,
    obstacles: [RallyObstacleBox],
    buildings: [RallyReachableBuilding],
    config: RallyMissionConfiguration = .default
  ) -> SIMD3<Float>? {
    guard [lost.x, lost.y, lost.z, playerPosition.x, playerPosition.y, playerPosition.z].allSatisfy(\.isFinite) else {
      return nil
    }
    let origin = RallyCell(lost)
    var checked = 0
    for ring in 1...4 {
      for dz in -ring...ring {
        for dx in -ring...ring {
          if max(abs(dx), abs(dz)) != ring { continue }
          guard checked < config.maxRelocationAttempts else { return nil }
          checked += 1
          let cell = origin.offset(dx, dz)
          guard let y = map.floor(cell) else { continue }
          let candidate = cell.point(y)
          guard isClear(candidate, obstacles: obstacles, margin: 0.045),
                isReachable(from: playerPosition, to: candidate, map: map, obstacles: obstacles, radius: 0.025) else {
            continue
          }
          return candidate
        }
      }
    }
    // Fallback to nearest reachable building entry if open floor shifted away.
    for building in buildings.sorted(by: {
      simd_distance_squared($0.entry, lost) < simd_distance_squared($1.entry, lost)
    }) {
      if isClear(building.entry, obstacles: obstacles, margin: 0.045),
         isReachable(from: playerPosition, to: building.entry, map: map, obstacles: obstacles, radius: 0.025) {
        return building.entry
      }
    }
    return nil
  }

  static func selectOfferLocations(
    profile: RallyEnvironmentProfile,
    existing: [SIMD3<Float>],
    playerPosition: SIMD3<Float>,
    maxCount: Int,
    minSpacing: Float = 0.24
  ) -> [(position: SIMD3<Float>, buildingIndex: Int?)] {
    var results: [(SIMD3<Float>, Int?)] = []
    func fits(_ p: SIMD3<Float>) -> Bool {
      isClear(p, obstacles:profile.obstacles, margin:0.026) &&
        simd_distance(p, playerPosition) >= 0.14 &&
        existing.allSatisfy({ simd_distance($0, p) >= minSpacing }) &&
        results.allSatisfy({ simd_distance($0.0, p) >= minSpacing })
    }
    for building in profile.buildings where results.count < maxCount {
      if fits(building.entry) {
        results.append((building.entry, building.index))
      }
    }
    for spot in profile.openSpots where results.count < maxCount {
      if fits(spot) {
        results.append((spot, nil))
      }
    }
    return results
  }
}
