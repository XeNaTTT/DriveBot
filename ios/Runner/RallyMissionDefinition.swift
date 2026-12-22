import Foundation

enum RallyMissionDifficulty: Int, Codable, Sendable, CaseIterable, Comparable {
  case easy = 1
  case medium = 2
  case hard = 3

  static func < (lhs: Self, rhs: Self) -> Bool {
    lhs.rawValue < rhs.rawValue
  }

  var starsText: String {
    switch self {
    case .easy: return "★☆☆"
    case .medium: return "★★☆"
    case .hard: return "★★★"
    }
  }

  var label: String {
    switch self {
    case .easy: return "LEICHT"
    case .medium: return "MITTEL"
    case .hard: return "SCHWER"
    }
  }
}

enum RallyMissionKind: String, Codable, Sendable, CaseIterable {
  case expressDelivery
  case taxiRide
  case vehicleAcquisition
  case cashTransport
  case getawayDriver
  case raceChallenge
  case stuntChallenge
  case treasureHunt
  case roadsideAssistance
  case precisionDriving

  var displayName: String {
    switch self {
    case .expressDelivery: return "Expresslieferung"
    case .taxiRide: return "Taxifahrt"
    case .vehicleAcquisition: return "Fahrzeugbeschaffung"
    case .cashTransport: return "Geldtransport"
    case .getawayDriver: return "Fluchtwagen"
    case .raceChallenge: return "Rennen"
    case .stuntChallenge: return "Stunt-Challenge"
    case .treasureHunt: return "Schatzsuche"
    case .roadsideAssistance: return "Pannenhilfe"
    case .precisionDriving: return "Präzisionsfahren"
    }
  }
}

enum RallyMissionRaceVariant: String, Codable, Sendable, CaseIterable {
  case npcRace
  case timeTrial
  case sprint
  case checkpointChallenge
}

enum RallyMissionStuntVariant: String, Codable, Sendable, CaseIterable {
  case jumpDistance
  case airtime
  case controlledDrift
  case stuntPoints
  case comboMultiplier
  case cleanLanding
  case beatJumpRecord
}

enum RallyMissionPrecisionVariant: String, Codable, Sendable, CaseIterable {
  case slalom
  case forwardPark
  case reversePark
  case narrowGates
  case controlledBrake
}

struct RallyMissionRequiredSystem: OptionSet, Sendable, Equatable {
  let rawValue: Int
  static let floorMap = Self(rawValue: 1 << 0)
  static let buildings = Self(rawValue: 1 << 1)
  static let traffic = Self(rawValue: 1 << 2)
  static let police = Self(rawValue: 1 << 3)
  static let race = Self(rawValue: 1 << 4)
  static let stunts = Self(rawValue: 1 << 5)
  static let ramp = Self(rawValue: 1 << 6)
  static let onFoot = Self(rawValue: 1 << 7)
}

/// Data-driven mission template. Additional missions can be added purely via new definitions.
struct RallyMissionDefinition: Sendable, Identifiable {
  let id: String
  let kind: RallyMissionKind
  let giverID: RallyMissionGiverID
  let title: String
  let summary: String
  let difficulty: RallyMissionDifficulty
  let requiredGiverLevel: Int
  let requiredSystems: RallyMissionRequiredSystem
  let baseReward: Int
  let bonusReward: Int
  let wantedStars: Int
  let raceVariant: RallyMissionRaceVariant?
  let stuntVariant: RallyMissionStuntVariant?
  let precisionVariant: RallyMissionPrecisionVariant?
  let cosmeticRewardID: String?
  let tags: [String]
}

enum RallyMissionCatalog {
  static let rampTipMessage =
    "Baue eine kleine Rampe aus einem Buch und einer stabilen Pappe und scanne sie mit der Kamera."

  static let all: [RallyMissionDefinition] = [
    // MARK: Maya (Expresslieferung, Taxifahrt, Schatzsuche)
    RallyMissionDefinition(
      id: "maya.express.easy",
      kind: .expressDelivery,
      giverID: .maya,
      title: "EXPRESSLIEFERUNG",
      summary: "Hole das Paket ab und bringe es rechtzeitig zum Zielgebäude.",
      difficulty: .easy,
      requiredGiverLevel: 1,
      requiredSystems: [.floorMap, .buildings],
      baseReward: 750,
      bonusReward: 250,
      wantedStars: 0,
      raceVariant: nil,
      stuntVariant: nil,
      precisionVariant: nil,
      cosmeticRewardID: nil,
      tags: ["delivery", "buildings", "timed"]
    ),
    RallyMissionDefinition(
      id: "maya.express.medium",
      kind: .expressDelivery,
      giverID: .maya,
      title: "EILKURIER",
      summary: "Liefere das dringende Paket durchs Viertel – jeder Umweg kostet den Zeitbonus.",
      difficulty: .medium,
      requiredGiverLevel: 2,
      requiredSystems: [.floorMap, .buildings],
      baseReward: 750,
      bonusReward: 250,
      wantedStars: 0,
      raceVariant: nil,
      stuntVariant: nil,
      precisionVariant: nil,
      cosmeticRewardID: nil,
      tags: ["delivery", "buildings", "timed"]
    ),
    RallyMissionDefinition(
      id: "maya.taxi.easy",
      kind: .taxiRide,
      giverID: .maya,
      title: "TAXIFAHRT",
      summary: "Nimm den wartenden Fahrgast auf und bringe ihn ruhig und sicher ans Ziel.",
      difficulty: .easy,
      requiredGiverLevel: 1,
      requiredSystems: [.floorMap, .buildings],
      baseReward: 500,
      bonusReward: 300,
      wantedStars: 0,
      raceVariant: nil,
      stuntVariant: nil,
      precisionVariant: nil,
      cosmeticRewardID: nil,
      tags: ["taxi", "passenger", "smooth"]
    ),
    RallyMissionDefinition(
      id: "maya.taxi.medium",
      kind: .taxiRide,
      giverID: .maya,
      title: "VIP-SHUTTLE",
      summary: "Ein anspruchsvoller Fahrgast – keine Kollisionen, keine Überschläge, volles Trinkgeld.",
      difficulty: .medium,
      requiredGiverLevel: 2,
      requiredSystems: [.floorMap, .buildings],
      baseReward: 500,
      bonusReward: 300,
      wantedStars: 0,
      raceVariant: nil,
      stuntVariant: nil,
      precisionVariant: nil,
      cosmeticRewardID: nil,
      tags: ["taxi", "passenger", "smooth"]
    ),
    RallyMissionDefinition(
      id: "maya.treasure.toolbox",
      kind: .treasureHunt,
      giverID: .maya,
      title: "SCHATZSUCHE",
      summary: "Folge dem Signal im Suchbereich, steige aus und sichere den goldenen Werkzeugkoffer.",
      difficulty: .medium,
      requiredGiverLevel: 1,
      requiredSystems: [.floorMap, .onFoot],
      baseReward: 1250,
      bonusReward: 0,
      wantedStars: 0,
      raceVariant: nil,
      stuntVariant: nil,
      precisionVariant: nil,
      cosmeticRewardID: nil,
      tags: ["treasure", "secluded", "onFoot"]
    ),
    RallyMissionDefinition(
      id: "maya.treasure.rim",
      kind: .treasureHunt,
      giverID: .maya,
      title: "SELTENE FELGE",
      summary: "Irgendwo in der Nähe liegt eine seltene Felge versteckt. Achte auf das Leuchten.",
      difficulty: .hard,
      requiredGiverLevel: 3,
      requiredSystems: [.floorMap, .onFoot],
      baseReward: 1250,
      bonusReward: 0,
      wantedStars: 0,
      raceVariant: nil,
      stuntVariant: nil,
      precisionVariant: nil,
      cosmeticRewardID: "wheel.gold_spoke",
      tags: ["treasure", "secluded", "onFoot"]
    ),

    // MARK: Rico (Pannenhilfe, Fahrzeugbeschaffung)
    RallyMissionDefinition(
      id: "rico.roadside.easy",
      kind: .roadsideAssistance,
      giverID: .rico,
      title: "PANNENHILFE",
      summary: "Fahre zum liegengebliebenen Wagen, steige aus und repariere ihn vor Ort.",
      difficulty: .easy,
      requiredGiverLevel: 1,
      requiredSystems: [.floorMap, .onFoot],
      baseReward: 600,
      bonusReward: 0,
      wantedStars: 0,
      raceVariant: nil,
      stuntVariant: nil,
      precisionVariant: nil,
      cosmeticRewardID: nil,
      tags: ["roadside", "repair", "onFoot"]
    ),
    RallyMissionDefinition(
      id: "rico.acquisition.medium",
      kind: .vehicleAcquisition,
      giverID: .rico,
      title: "FAHRZEUGBESCHAFFUNG",
      summary: "Finde den gesuchten Wagen im Viertel und bringe ihn in einem Stück zur Garage.",
      difficulty: .medium,
      requiredGiverLevel: 1,
      requiredSystems: [.floorMap, .traffic],
      baseReward: 1800,
      bonusReward: 0,
      wantedStars: 0,
      raceVariant: nil,
      stuntVariant: nil,
      precisionVariant: nil,
      cosmeticRewardID: nil,
      tags: ["vehicle", "traffic", "garage"]
    ),
    RallyMissionDefinition(
      id: "rico.acquisition.hard",
      kind: .vehicleAcquisition,
      giverID: .rico,
      title: "SONDERTRANSPORT",
      summary: "Übernimm den seltenen Wagen und liefere ihn schadensfrei – die Polizei schaut hin.",
      difficulty: .hard,
      requiredGiverLevel: 3,
      requiredSystems: [.floorMap, .traffic, .police],
      baseReward: 3000,
      bonusReward: 0,
      wantedStars: 1,
      raceVariant: nil,
      stuntVariant: nil,
      precisionVariant: nil,
      cosmeticRewardID: nil,
      tags: ["vehicle", "traffic", "police"]
    ),

    // MARK: Frankie (Geldtransport, Fluchtwagen, riskante Fahrzeugbeschaffung)
    RallyMissionDefinition(
      id: "frankie.cash.medium",
      kind: .cashTransport,
      giverID: .frankie,
      title: "GELDTRANSPORT",
      summary: "Betritt das Gebäude, hol den Koffer und bringe ihn sicher zum Ziel.",
      difficulty: .medium,
      requiredGiverLevel: 1,
      requiredSystems: [.floorMap, .buildings, .onFoot],
      baseReward: 2500,
      bonusReward: 500,
      wantedStars: 1,
      raceVariant: nil,
      stuntVariant: nil,
      precisionVariant: nil,
      cosmeticRewardID: nil,
      tags: ["cash", "buildings", "onFoot", "escape"]
    ),
    RallyMissionDefinition(
      id: "frankie.cash.hard",
      kind: .cashTransport,
      giverID: .frankie,
      title: "HOCHRISIKO-KOFFER",
      summary: "Koffer holen, Verfolger abschütteln und ohne Kratzer abliefern.",
      difficulty: .hard,
      requiredGiverLevel: 2,
      requiredSystems: [.floorMap, .buildings, .onFoot, .police],
      baseReward: 2500,
      bonusReward: 500,
      wantedStars: 2,
      raceVariant: nil,
      stuntVariant: nil,
      precisionVariant: nil,
      cosmeticRewardID: nil,
      tags: ["cash", "buildings", "police", "escape"]
    ),
    RallyMissionDefinition(
      id: "frankie.getaway.medium",
      kind: .getawayDriver,
      giverID: .frankie,
      title: "FLUCHTWAGEN",
      summary: "Nimm den Kontakt auf, entkomme 2 Sternen und erreiche den sicheren Punkt.",
      difficulty: .medium,
      requiredGiverLevel: 1,
      requiredSystems: [.floorMap, .police],
      baseReward: 2000,
      bonusReward: 0,
      wantedStars: 2,
      raceVariant: nil,
      stuntVariant: nil,
      precisionVariant: nil,
      cosmeticRewardID: nil,
      tags: ["getaway", "police", "escape"]
    ),
    RallyMissionDefinition(
      id: "frankie.getaway.hard",
      kind: .getawayDriver,
      giverID: .frankie,
      title: "HEISSE FLUCHT",
      summary: "Fahre als Fluchtwagen gegen 3 Fahndungssterne und liefere die Person sicher ab.",
      difficulty: .hard,
      requiredGiverLevel: 3,
      requiredSystems: [.floorMap, .police],
      baseReward: 2000,
      bonusReward: 0,
      wantedStars: 3,
      raceVariant: nil,
      stuntVariant: nil,
      precisionVariant: nil,
      cosmeticRewardID: nil,
      tags: ["getaway", "police", "escape"]
    ),
    RallyMissionDefinition(
      id: "frankie.acquisition.risky",
      kind: .vehicleAcquisition,
      giverID: .frankie,
      title: "RISKANTE BESCHAFFUNG",
      summary: "Übernimm das markierte Fahrzeug, schüttle die Polizei ab und bring es ins Ziel.",
      difficulty: .hard,
      requiredGiverLevel: 2,
      requiredSystems: [.floorMap, .traffic, .police],
      baseReward: 2400,
      bonusReward: 0,
      wantedStars: 2,
      raceVariant: nil,
      stuntVariant: nil,
      precisionVariant: nil,
      cosmeticRewardID: nil,
      tags: ["vehicle", "traffic", "police"]
    ),

    // MARK: Valentina (Rennen, Zeitfahren, Stunts, Präzisionsfahren)
    RallyMissionDefinition(
      id: "valentina.race.sprint",
      kind: .raceChallenge,
      giverID: .valentina,
      title: "SPRINT-DUELL",
      summary: "Durchfahre alle Tore auf der langen Geraden so schnell wie möglich.",
      difficulty: .easy,
      requiredGiverLevel: 1,
      requiredSystems: [.floorMap, .race],
      baseReward: 750,
      bonusReward: 250,
      wantedStars: 0,
      raceVariant: .sprint,
      stuntVariant: nil,
      precisionVariant: nil,
      cosmeticRewardID: nil,
      tags: ["race", "corridor", "sprint"]
    ),
    RallyMissionDefinition(
      id: "valentina.race.timetrial",
      kind: .raceChallenge,
      giverID: .valentina,
      title: "ZEITFAHREN",
      summary: "Meistere die Checkpoint-Tore innerhalb der Zielzeit.",
      difficulty: .medium,
      requiredGiverLevel: 1,
      requiredSystems: [.floorMap, .race],
      baseReward: 1200,
      bonusReward: 300,
      wantedStars: 0,
      raceVariant: .timeTrial,
      stuntVariant: nil,
      precisionVariant: nil,
      cosmeticRewardID: nil,
      tags: ["race", "corridor", "timetrial"]
    ),
    RallyMissionDefinition(
      id: "valentina.race.checkpoint",
      kind: .raceChallenge,
      giverID: .valentina,
      title: "CHECKPOINT-CHALLENGE",
      summary: "Nimm jedes leuchtende Tor sauber mit bis zur Ziellinie.",
      difficulty: .medium,
      requiredGiverLevel: 2,
      requiredSystems: [.floorMap, .race],
      baseReward: 1500,
      bonusReward: 400,
      wantedStars: 0,
      raceVariant: .checkpointChallenge,
      stuntVariant: nil,
      precisionVariant: nil,
      cosmeticRewardID: nil,
      tags: ["race", "checkpoint"]
    ),
    RallyMissionDefinition(
      id: "valentina.race.npc",
      kind: .raceChallenge,
      giverID: .valentina,
      title: "STADTRENNEN",
      summary: "Tritt gegen vier NPCs an und fahre als Erster durchs Zieltor.",
      difficulty: .hard,
      requiredGiverLevel: 2,
      requiredSystems: [.floorMap, .race],
      baseReward: 2200,
      bonusReward: 300,
      wantedStars: 0,
      raceVariant: .npcRace,
      stuntVariant: nil,
      precisionVariant: nil,
      cosmeticRewardID: nil,
      tags: ["race", "largeArea", "npc"]
    ),
    RallyMissionDefinition(
      id: "valentina.stunt.drift",
      kind: .stuntChallenge,
      giverID: .valentina,
      title: "DRIFT-KONTROLLE",
      summary: "Ziehe einen kontrollierten Drift über die freie Fläche.",
      difficulty: .easy,
      requiredGiverLevel: 1,
      requiredSystems: [.floorMap, .stunts],
      baseReward: 500,
      bonusReward: 200,
      wantedStars: 0,
      raceVariant: nil,
      stuntVariant: .controlledDrift,
      precisionVariant: nil,
      cosmeticRewardID: nil,
      tags: ["stunt", "drift"]
    ),
    RallyMissionDefinition(
      id: "valentina.stunt.points",
      kind: .stuntChallenge,
      giverID: .valentina,
      title: "STUNT-SERIE",
      summary: "Sammle 2.000 Stunt-Punkte durch echte Manöver.",
      difficulty: .medium,
      requiredGiverLevel: 1,
      requiredSystems: [.floorMap, .stunts],
      baseReward: 1200,
      bonusReward: 300,
      wantedStars: 0,
      raceVariant: nil,
      stuntVariant: .stuntPoints,
      precisionVariant: nil,
      cosmeticRewardID: nil,
      tags: ["stunt", "points"]
    ),
    RallyMissionDefinition(
      id: "valentina.stunt.combo",
      kind: .stuntChallenge,
      giverID: .valentina,
      title: "COMBO-JÄGER",
      summary: "Erreiche einen dreifachen Combo-Multiplikator ohne Crash.",
      difficulty: .medium,
      requiredGiverLevel: 2,
      requiredSystems: [.floorMap, .stunts],
      baseReward: 1400,
      bonusReward: 300,
      wantedStars: 0,
      raceVariant: nil,
      stuntVariant: .comboMultiplier,
      precisionVariant: nil,
      cosmeticRewardID: nil,
      tags: ["stunt", "combo"]
    ),
    RallyMissionDefinition(
      id: "valentina.stunt.jump",
      kind: .stuntChallenge,
      giverID: .valentina,
      title: "DER GROSSE SPRUNG",
      summary: "Nutze die erkannte Rampe für einen weiten Sprung und lande sauber.",
      difficulty: .medium,
      requiredGiverLevel: 1,
      requiredSystems: [.floorMap, .stunts, .ramp],
      baseReward: 1000,
      bonusReward: 500,
      wantedStars: 0,
      raceVariant: nil,
      stuntVariant: .jumpDistance,
      precisionVariant: nil,
      cosmeticRewardID: nil,
      tags: ["stunt", "ramp", "jump"]
    ),
    RallyMissionDefinition(
      id: "valentina.stunt.airtime",
      kind: .stuntChallenge,
      giverID: .valentina,
      title: "FLUGZEIT",
      summary: "Bleibe möglichst lange in der Luft und setze kontrolliert wieder auf.",
      difficulty: .medium,
      requiredGiverLevel: 2,
      requiredSystems: [.floorMap, .stunts, .ramp],
      baseReward: 1200,
      bonusReward: 400,
      wantedStars: 0,
      raceVariant: nil,
      stuntVariant: .airtime,
      precisionVariant: nil,
      cosmeticRewardID: nil,
      tags: ["stunt", "ramp", "airtime"]
    ),
    RallyMissionDefinition(
      id: "valentina.stunt.cleanLanding",
      kind: .stuntChallenge,
      giverID: .valentina,
      title: "SAUBERE LANDUNG",
      summary: "Springe ab und lande kontrolliert auf allen vier Rädern.",
      difficulty: .easy,
      requiredGiverLevel: 1,
      requiredSystems: [.floorMap, .stunts, .ramp],
      baseReward: 700,
      bonusReward: 200,
      wantedStars: 0,
      raceVariant: nil,
      stuntVariant: .cleanLanding,
      precisionVariant: nil,
      cosmeticRewardID: nil,
      tags: ["stunt", "ramp", "landing"]
    ),
    RallyMissionDefinition(
      id: "valentina.stunt.record",
      kind: .stuntChallenge,
      giverID: .valentina,
      title: "REKORDBRUCH",
      summary: "Überbiete deinen bisherigen persönlichen Sprungrekord.",
      difficulty: .hard,
      requiredGiverLevel: 3,
      requiredSystems: [.floorMap, .stunts, .ramp],
      baseReward: 2000,
      bonusReward: 0,
      wantedStars: 0,
      raceVariant: nil,
      stuntVariant: .beatJumpRecord,
      precisionVariant: nil,
      cosmeticRewardID: nil,
      tags: ["stunt", "ramp", "record"]
    ),
    RallyMissionDefinition(
      id: "valentina.precision.slalom",
      kind: .precisionDriving,
      giverID: .valentina,
      title: "SLALOM-PARCOURS",
      summary: "Fahre sauber zwischen den Kegeln durch – kein Kegel darf fallen.",
      difficulty: .medium,
      requiredGiverLevel: 1,
      requiredSystems: [.floorMap],
      baseReward: 900,
      bonusReward: 400,
      wantedStars: 0,
      raceVariant: nil,
      stuntVariant: nil,
      precisionVariant: .slalom,
      cosmeticRewardID: nil,
      tags: ["precision", "obstacles", "slalom"]
    ),
    RallyMissionDefinition(
      id: "valentina.precision.forwardPark",
      kind: .precisionDriving,
      giverID: .valentina,
      title: "VORWÄRTS EINPARKEN",
      summary: "Fahre sauber in die Zielzone ein und bringe das Auto zum Stillstand.",
      difficulty: .easy,
      requiredGiverLevel: 1,
      requiredSystems: [.floorMap],
      baseReward: 900,
      bonusReward: 400,
      wantedStars: 0,
      raceVariant: nil,
      stuntVariant: nil,
      precisionVariant: .forwardPark,
      cosmeticRewardID: nil,
      tags: ["precision", "parking"]
    ),
    RallyMissionDefinition(
      id: "valentina.precision.reversePark",
      kind: .precisionDriving,
      giverID: .valentina,
      title: "RÜCKWÄRTS EINPARKEN",
      summary: "Parke rückwärts kontrolliert in der markierten Parklücke ein.",
      difficulty: .medium,
      requiredGiverLevel: 2,
      requiredSystems: [.floorMap],
      baseReward: 900,
      bonusReward: 400,
      wantedStars: 0,
      raceVariant: nil,
      stuntVariant: nil,
      precisionVariant: .reversePark,
      cosmeticRewardID: nil,
      tags: ["precision", "parking"]
    ),
    RallyMissionDefinition(
      id: "valentina.precision.narrowGates",
      kind: .precisionDriving,
      giverID: .valentina,
      title: "ENGE TORE",
      summary: "Zirkle dein Fahrzeug fehlerfrei durch eine Folge enger Tore.",
      difficulty: .hard,
      requiredGiverLevel: 2,
      requiredSystems: [.floorMap],
      baseReward: 900,
      bonusReward: 400,
      wantedStars: 0,
      raceVariant: nil,
      stuntVariant: nil,
      precisionVariant: .narrowGates,
      cosmeticRewardID: nil,
      tags: ["precision", "obstacles", "gates"]
    ),
    RallyMissionDefinition(
      id: "valentina.precision.brake",
      kind: .precisionDriving,
      giverID: .valentina,
      title: "ZIELBREMSUNG",
      summary: "Beschleunige an und bremse kontrolliert exakt in der Zielzone ab.",
      difficulty: .easy,
      requiredGiverLevel: 1,
      requiredSystems: [.floorMap],
      baseReward: 900,
      bonusReward: 400,
      wantedStars: 0,
      raceVariant: nil,
      stuntVariant: nil,
      precisionVariant: .controlledBrake,
      cosmeticRewardID: nil,
      tags: ["precision", "brake"]
    ),
  ]

  static func template(id: String) -> RallyMissionDefinition? {
    all.first { $0.id == id }
  }
}
