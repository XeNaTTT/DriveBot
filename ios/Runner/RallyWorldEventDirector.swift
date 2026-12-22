import Foundation
import simd

enum RallyWorldEventKind: String, Codable, Sendable, CaseIterable {
  case roadsideBreakdown
  case droppedCargo
  case streetRivalChallenge
  case rareVehicleSpotted
  case quickLift
  case timedTreasure

  var title: String {
    switch self {
    case .roadsideBreakdown: return "Pannenhilfe vor Ort"
    case .droppedCargo: return "Verlorene Lieferung"
    case .streetRivalChallenge: return "Spontanes Duell"
    case .rareVehicleSpotted: return "Seltenes Fahrzeug"
    case .quickLift: return "Kurze Mitfahrgelegenheit"
    case .timedTreasure: return "Entdeckter Schatz"
    }
  }

  var reward: Int {
    switch self {
    case .roadsideBreakdown: return 300
    case .droppedCargo: return 350
    case .streetRivalChallenge: return 500
    case .rareVehicleSpotted: return 600
    case .quickLift: return 400
    case .timedTreasure: return 450
    }
  }

  var symbolName: String {
    switch self {
    case .roadsideBreakdown: return "wrench.fill"
    case .droppedCargo: return "shippingbox.fill"
    case .streetRivalChallenge: return "bolt.car.fill"
    case .rareVehicleSpotted: return "sparkles"
    case .quickLift: return "person.wave.2.fill"
    case .timedTreasure: return "gift.fill"
    }
  }
}

struct RallyWorldEvent: Sendable, Identifiable {
  let id: UUID
  let rewardID: String
  let kind: RallyWorldEventKind
  let position: SIMD3<Float>
  let reward: Int
  let expiresAtActiveTime: TimeInterval
  let interactionRadius: Float
  var completed = false

  var bannerTitle: String { "SPONTANES EREIGNIS" }
  var bannerDetail: String { "\(kind.title)  +\(reward) $" }
}

/// Manages optional spontaneous open-world events during free roaming.
/// Strictly limited to at most 1 active event, 90-180s active cooldown, and suppressed during busy gameplay.
final class RallyWorldEventDirector {
  private let config: RallyMissionConfiguration
  private(set) var activeEvent: RallyWorldEvent?
  private(set) var activePlayTime: TimeInterval = 0
  private(set) var nextAllowedEventTime: TimeInterval
  private(set) var spawnedCount = 0
  private var kindCursor = 0

  var onEventSpawned: ((RallyWorldEvent) -> Void)?
  var onEventCompleted: ((RallyWorldEvent) -> Void)?
  var onEventExpired: ((RallyWorldEvent) -> Void)?

  init(config: RallyMissionConfiguration = .default) {
    self.config = config
    self.nextAllowedEventTime = config.worldEventMinCooldown
  }

  private func scheduleNextCooldown(seed: Int) {
    let minC = max(1, config.worldEventMinCooldown)
    let maxC = max(minC, config.worldEventMaxCooldown)
    let fraction = Double(abs(seed * 37 + 13) % 100) / 99.0
    nextAllowedEventTime = activePlayTime + minC + (maxC - minC) * fraction
  }

  func tick(
    dt: TimeInterval,
    playerPosition: SIMD3<Float>,
    profile: RallyEnvironmentProfile,
    hasActiveMission: Bool,
    raceActive: Bool,
    wantedStars: Int,
    visitingBuilding: Bool,
    trackingNormal: Bool
  ) {
    guard trackingNormal, dt.isFinite, dt > 0 else { return }
    let step = min(0.25, dt)
    activePlayTime += step

    if let event = activeEvent {
      if activePlayTime >= event.expiresAtActiveTime {
        activeEvent = nil
        scheduleNextCooldown(seed: spawnedCount)
        onEventExpired?(event)
        return
      }
      // Simple proximity completion for dropped cargo / timed treasure if player reaches spot.
      if simd_distance(playerPosition, event.position) <= event.interactionRadius &&
         (event.kind == .droppedCargo || event.kind == .timedTreasure) {
        completeActiveEvent()
      }
      return
    }

    let allowed = rrWorldEventAllowed(
      activePlayTime,
      nextAllowedEventTime,
      hasActiveMission,
      raceActive,
      Int32(wantedStars),
      visitingBuilding,
      activeEvent != nil
    )
    guard allowed else { return }

    // Choose a reachable open spot away from the player.
    let spot = profile.openSpots.first { simd_distance($0, playerPosition) >= 0.22 }
      ?? profile.secludedSpots.first { simd_distance($0, playerPosition) >= 0.20 }
    guard let position = spot else {
      nextAllowedEventTime = activePlayTime + 15
      return
    }

    let kind = RallyWorldEventKind.allCases[kindCursor % RallyWorldEventKind.allCases.count]
    kindCursor += 1
    spawnedCount += 1

    let event = RallyWorldEvent(
      id: UUID(),
      rewardID: "event.\(kind.rawValue).\(spawnedCount).\(Int(activePlayTime))",
      kind: kind,
      position: position,
      reward: kind.reward,
      expiresAtActiveTime: activePlayTime + config.worldEventLifetime,
      interactionRadius: 0.065
    )
    activeEvent = event
    onEventSpawned?(event)
  }

  @discardableResult
  func completeActiveEvent() -> RallyWorldEvent? {
    guard var event = activeEvent, !event.completed else { return nil }
    event.completed = true
    activeEvent = nil
    scheduleNextCooldown(seed: spawnedCount + kindCursor)
    onEventCompleted?(event)
    return event
  }

  func dismissActiveEvent() {
    guard let event = activeEvent else { return }
    activeEvent = nil
    scheduleNextCooldown(seed: spawnedCount + 1)
    onEventExpired?(event)
  }

  func reset() {
    activeEvent = nil
    activePlayTime = 0
    nextAllowedEventTime = config.worldEventMinCooldown
  }
}
