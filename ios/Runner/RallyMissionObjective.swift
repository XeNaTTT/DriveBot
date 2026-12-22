import Foundation
import simd

/// Combinable, reusable mission objective types.
enum RallyMissionObjectiveKind: String, Codable, Sendable, CaseIterable {
  case driveToLocation
  case walkToLocation
  case enterBuilding
  case exitVehicle
  case enterVehicle
  case collectItem
  case deliverItem
  case pickUpPassenger
  case dropOffPassenger
  case reachSpeed
  case performJump
  case performDrift
  case earnStuntPoints
  case passCheckpoint
  case finishRace
  case acquireVehicle
  case deliverVehicle
  case escapePolice
  case avoidDamage
  case parkVehicle
  case surviveDuration
}

enum RallyMissionObjectiveStatus: String, Codable, Sendable {
  case pending
  case active
  case completed
  case failed
  case cancelled
}

struct RallyMissionObjective: Sendable, Identifiable {
  let id: String
  let kind: RallyMissionObjectiveKind
  var instruction: String
  var targetPoint: SIMD3<Float>?
  var buildingIndex: Int?
  var targetVehicleID: UUID?
  var requiredVehicleType: String?
  var requiredVehicleColor: String?
  var requiredRadius: Float
  var targetValue: Double
  var progress: Double = 0
  var status: RallyMissionObjectiveStatus = .pending
  var failureReason: RallyMissionFailureReason?
  var requireStop: Bool
  var requireReverse: Bool
  var requiredWantedStars: Int
  var itemName: String?

  init(
    id: String = UUID().uuidString,
    kind: RallyMissionObjectiveKind,
    instruction: String,
    targetPoint: SIMD3<Float>? = nil,
    buildingIndex: Int? = nil,
    targetVehicleID: UUID? = nil,
    requiredVehicleType: String? = nil,
    requiredVehicleColor: String? = nil,
    requiredRadius: Float = 0.065,
    targetValue: Double = 1,
    requireStop: Bool = false,
    requireReverse: Bool = false,
    requiredWantedStars: Int = 0,
    itemName: String? = nil
  ) {
    self.id = id
    self.kind = kind
    self.instruction = instruction
    self.targetPoint = targetPoint
    self.buildingIndex = buildingIndex
    self.targetVehicleID = targetVehicleID
    self.requiredVehicleType = requiredVehicleType
    self.requiredVehicleColor = requiredVehicleColor
    self.requiredRadius = requiredRadius
    self.targetValue = targetValue
    self.requireStop = requireStop
    self.requireReverse = requireReverse
    self.requiredWantedStars = requiredWantedStars
    self.itemName = itemName
  }

  var normalizedProgress: Double {
    guard targetValue > 0 else { return status == .completed ? 1 : 0 }
    return min(1, max(0, progress / targetValue))
  }
}

enum RallyMissionBonusKind: Equatable, Codable, Sendable {
  case withinTimeLimit(Double)
  case noVehicleDamage
  case noVehicleSwitch
  case atLeastOneJump
  case flawlessPrecision
  case smoothTaxiRide

  var title: String {
    switch self {
    case .withinTimeLimit(let seconds): return "Unter \(Int(seconds.rounded())) s"
    case .noVehicleDamage: return "Ohne Schaden"
    case .noVehicleSwitch: return "Ohne Fahrzeugwechsel"
    case .atLeastOneJump: return "Mind. 1 Sprung"
    case .flawlessPrecision: return "Fehlerfrei"
    case .smoothTaxiRide: return "Sanfte Fahrt"
    }
  }
}

struct RallyMissionBonusObjective: Sendable, Identifiable {
  let id: String
  let kind: RallyMissionBonusKind
  let reward: Int
  var status: RallyMissionObjectiveStatus = .active

  init(id: String = UUID().uuidString, kind: RallyMissionBonusKind, reward: Int) {
    self.id = id
    self.kind = kind
    self.reward = reward
  }
}
