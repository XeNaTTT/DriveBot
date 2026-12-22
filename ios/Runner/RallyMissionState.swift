import Foundation
import simd

enum RallyMissionLifecycleState: Int, Codable, Sendable {
  case available = 0
  case offered = 1
  case accepted = 2
  case active = 3
  case paused = 4
  case completed = 5
  case failed = 6
  case cancelled = 7

  func canTransition(to next: Self) -> Bool {
    rrMissionTransitionAllowed(Int32(rawValue), Int32(next.rawValue))
  }
}

enum RallyMissionFailureReason: String, Codable, Sendable {
  case timeExpired
  case vehicleDestroyed
  case arrested
  case missionVehicleLost
  case raceLost
  case objectiveUnreachable
  case trackingLostTooLong
  case playerCancelled
  case invalidEnvironment
  case stuntCrashed

  var message: String {
    switch self {
    case .timeExpired: return "Zeit abgelaufen"
    case .vehicleDestroyed: return "Fahrzeug zerstört"
    case .arrested: return "Von der Polizei gestellt"
    case .missionVehicleLost: return "Zielfahrzeug verloren"
    case .raceLost: return "Rennen nicht gewonnen"
    case .objectiveUnreachable: return "Ziel nicht mehr erreichbar"
    case .trackingLostTooLong: return "AR-Tracking unterbrochen"
    case .playerCancelled: return "Auftrag abgebrochen"
    case .invalidEnvironment: return "Umgebung nicht mehr geeignet"
    case .stuntCrashed: return "Landung fehlgeschlagen"
    }
  }
}

enum RallyMissionPauseReason: String, Hashable, Sendable {
  case trackingLoss
  case arSessionInterrupted
  case appBackground
  case settingsMenu
  case offerPreview
  case relocatingObjective
}

enum RallyMissionActionKind: String, Equatable, Sendable {
  case viewOffer
  case pickUpPackage
  case deliverPackage
  case pickUpPassenger
  case dropOffPassenger
  case collectTreasure
  case repairVehicle
  case enterMissionBuilding
  case deliverVehicle
}

struct RallyMissionActionPrompt: Equatable, Sendable {
  let kind: RallyMissionActionKind
  let title: String
  let symbolName: String
  let targetID: UUID
}

/// Taxi ride quality tracker driving the optional tip (0..300 $).
struct RallyTaxiRating: Sendable {
  var hardCollisions = 0
  var rollovers = 0
  var damageTaken = 0
  var targetDuration: TimeInterval = 45
  var actualDuration: TimeInterval = 0

  func tip(maxTip: Int = 300) -> Int {
    guard maxTip > 0 else { return 0 }
    var score: Double = 1.0
    score -= Double(hardCollisions) * 0.22
    score -= Double(rollovers) * 0.35
    score -= Double(damageTaken) * 0.015
    if actualDuration > targetDuration {
      let overtimeRatio = (actualDuration - targetDuration) / max(15.0, targetDuration)
      score -= min(0.45, overtimeRatio * 0.5)
    }
    let clamped = min(1.0, max(0.0, score))
    return Int((clamped * Double(maxTip) / 10.0).rounded()) * 10
  }
}

struct RallyMissionOffer: Sendable, Identifiable {
  let id: UUID
  let definition: RallyMissionDefinition
  var state: RallyMissionLifecycleState
  var markerPosition: SIMD3<Float>
  var buildingIndex: Int?
  var estimatedDistance: Float
  var timeLimit: TimeInterval
  var targetPoints: [SIMD3<Float>]
  var targetBuildingIndex: Int?
  var targetVehicleID: UUID?
  var targetVehicleModel: String?
  var targetVehicleColor: String?
  var raceCourse: RallyCourse?
  var rampCandidate: RallyRampCandidate?
  var rampHint: String?
  var precisionLayout: RallyPrecisionLayout?
  var stuntTargetValue: Double
  var createdAtPlayTime: TimeInterval
}

struct RallyMissionInstance: Sendable, Identifiable {
  let id: UUID
  let offerID: UUID
  let rewardID: String
  let definition: RallyMissionDefinition
  var state: RallyMissionLifecycleState
  var objectives: [RallyMissionObjective]
  var bonuses: [RallyMissionBonusObjective]
  var currentObjectiveIndex: Int = 0
  var pauseReasons: Set<RallyMissionPauseReason> = []

  // Monotonic active mission clock (freezes when paused).
  var elapsedActiveTime: TimeInterval = 0
  var timeLimit: TimeInterval

  // Runtime mission state
  var carryingItemName: String?
  var passengerBoarded = false
  var taxiRating = RallyTaxiRating()
  var missionVehicleID: UUID?
  var initialVehicleID: UUID?
  var switchedVehicle = false
  var damageTaken = 0
  var coneHits = 0
  var hitConeIndices: Set<Int> = []
  var jumpsPerformed = 0
  var pursuitTriggered = false
  var raceStarted = false
  var repairElapsed: TimeInterval = 0
  var repairing = false
  var repairDone = false
  var relocationCount = 0

  // Anti-cheat motion tracking
  var lastSamplePosition: SIMD3<Float>?
  var lastSampleClock: TimeInterval?
  var cheatFlagged = false
  var baselineJumpRecord: Double = 0
  var baselineStuntTotal: Int = 0

  // World prop anchors
  var precisionLayout: RallyPrecisionLayout?
  var rampCandidate: RallyRampCandidate?
  var raceCourse: RallyCourse?
  var failureReason: RallyMissionFailureReason?

  var currentObjective: RallyMissionObjective? {
    guard objectives.indices.contains(currentObjectiveIndex) else { return nil }
    return objectives[currentObjectiveIndex]
  }

  var remainingTime: TimeInterval {
    max(0, timeLimit - elapsedActiveTime)
  }

  var stepCounterText: String {
    guard !objectives.isEmpty else { return "0/0" }
    let shown = min(currentObjectiveIndex + 1, objectives.count)
    return "\(shown)/\(objectives.count)"
  }
}

struct RallyMissionResult: Sendable {
  let missionID: UUID
  let definition: RallyMissionDefinition
  let giver: RallyMissionGiver
  let succeeded: Bool
  let message: String
  let failureReason: RallyMissionFailureReason?
  let baseReward: Int
  let bonusReward: Int
  let bonusLabel: String?
  let penaltyAmount: Int
  let totalReward: Int
  let cosmeticUnlockedID: String?
  let canRetry: Bool
  let isWorldEvent: Bool
}

struct RallyMissionHUDSnapshot: Sendable {
  let title: String
  let instruction: String
  let giverName: String
  let giverColorHex: UInt32
  let remainingSeconds: TimeInterval?
  let distanceMetres: Float?
  let stepText: String
  let progressFraction: Double
  let isPaused: Bool
  let bonusSummary: String?
}

/// Pure-value gameplay snapshot consumed by RallyMissionDirector.
/// Keeps mission logic 100% testable without ARView or ARSession.
struct RallyMissionTelemetry: Sendable {
  var playTime: TimeInterval
  var dt: TimeInterval
  var position: SIMD3<Float>
  var headingYaw: Float = 0
  var speed: Float = 0
  var isOnFoot: Bool = false
  var isVisitingBuilding: Bool = false
  var visitedBuildingIndex: Int?
  var vehicleID: UUID?
  var vehicleDamagePercent: Int = 0
  var hardImpactThisTick: Bool = false
  var rolloverThisTick: Bool = false
  var coneHitThisTick: Bool = false
  var wantedStars: Int = 0
  var policeEscapedThisTick: Bool = false
  var policeBustedThisTick: Bool = false
  var raceActive: Bool = false
  var raceFinished: Bool = false
  var raceRank: Int?
  var raceCheckpointsPassed: Int = 0
  var raceTotalCheckpoints: Int = 0
  var stuntJumpDistance: Float = 0
  var stuntAirtime: Float = 0
  var stuntDriftDistance: Float = 0
  var stuntPointsEarned: Int = 0
  var stuntComboMultiplier: Float = 1
  var stuntCleanLanding: Bool = false
  var stuntCrashThisTick: Bool = false
  var currentJumpRecord: Double = 0
  var trackingNormal: Bool = true
}
