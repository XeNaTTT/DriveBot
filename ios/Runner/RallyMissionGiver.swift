import UIKit

enum RallyMissionGiverID: String, Codable, Sendable, CaseIterable {
  case rico
  case valentina
  case frankie
  case maya
}

/// Recurring open-world mission giver with German dialogue and distinct visual identity.
struct RallyMissionGiver: Sendable {
  let id: RallyMissionGiverID
  let name: String
  let roleTitle: String
  let colorHex: UInt32
  let initial: String
  let symbolName: String
  let personality: String
  let greetings: [String]
  let successLines: [String]
  let failureLines: [String]

  var uiColor: UIColor {
    let r = CGFloat((colorHex >> 16) & 0xFF) / 255
    let g = CGFloat((colorHex >> 8) & 0xFF) / 255
    let b = CGFloat(colorHex & 0xFF) / 255
    return UIColor(red: r, green: g, blue: b, alpha: 1)
  }

  func greeting(seed: Int) -> String {
    greetings[abs(seed) % max(1, greetings.count)]
  }

  func successLine(seed: Int) -> String {
    successLines[abs(seed) % max(1, successLines.count)]
  }

  func failureLine(seed: Int) -> String {
    failureLines[abs(seed) % max(1, failureLines.count)]
  }

  static let rico = RallyMissionGiver(
    id: .rico,
    name: "RICO",
    roleTitle: "Automechaniker",
    colorHex: 0xFF8C1A, // Orange
    initial: "R",
    symbolName: "wrench.and.screwdriver.fill",
    personality: "Entspannter Automechaniker mit trockenem Humor und Öl an den Fingern.",
    greetings: [
      "Mein Kunde wartet schon. Bring mir den Wagen möglichst in einem Stück.",
      "Der Schlüssel klemmt, die Hupe klemmt – genau dein Ding.",
      "Kleine Schraubarbeit draußen. Dafür gibt's ehrliches Geld."
    ],
    successLines: [
      "Sauber! Nicht mal ein neuer Kratzer. Fast verdächtig.",
      "Der schnurrt wieder wie ein Kätzchen.",
      "Top Arbeit. Die nächste Hebebühne geht auf mich."
    ],
    failureLines: [
      "Tja, dann brauche ich wohl doch den großen Hammer.",
      "Passiert den Besten. Nächstes Mal weniger Bordstein.",
      "Kein Stress, der Kunde denkt eh, es dauert länger."
    ]
  )

  static let valentina = RallyMissionGiver(
    id: .valentina,
    name: "VALENTINA",
    roleTitle: "Rennfahrerin",
    colorHex: 0xFF3385, // Pink
    initial: "V",
    symbolName: "flag.checkered",
    personality: "Selbstbewusste Rennfahrerin, die Tempo und saubere Linien respektiert.",
    greetings: [
      "Mal sehen, ob du wirklich so schnell bist.",
      "Reden kann jeder. Zeig mir deine Zeit auf dem Asphalt.",
      "Die Strecke steht. Nur du, dein Gasfuß und die Stoppuhr."
    ],
    successLines: [
      "Okay, ich gebe es zu – das war richtig stark.",
      "Saubere Linie! Du hast dir jede Münze verdient.",
      "Nicht schlecht. Nächstes Mal wird's schwerer."
    ],
    failureLines: [
      "Zu langsam oder zu wild. Nochmal von vorn.",
      "Die Stoppuhr kennt keine Ausreden.",
      "War knapp – hol dir beim nächsten Versuch die Linie."
    ]
  )

  static let frankie = RallyMissionGiver(
    id: .frankie,
    name: "FRANKIE",
    roleTitle: "Geschäftsmann",
    colorHex: 0xFFD033, // Gold
    initial: "F",
    symbolName: "briefcase.fill",
    personality: "Geheimnisvoller Geschäftsmann, der Diskretion und schnelle Fahrer bezahlt.",
    greetings: [
      "Der Koffer muss hier weg. Und zwar schnell.",
      "Keine Fragen, keine Umwege. Einfach pünktlich ankommen.",
      "Ich brauche jemanden, der ruhig bleibt, wenn es laut wird."
    ],
    successLines: [
      "Diskret und pünktlich. So mag ich Geschäfte.",
      "Exzellent. Deine Bezahlung ist unterwegs.",
      "Die Sirenen sind verstummt – perfekt erledigt."
    ],
    failureLines: [
      "So macht man keine Geschäfte. Versuch es sauberer.",
      "Das hat Aufmerksamkeit gezogen. Beim nächsten Mal schneller.",
      "Abgebrochen ist besser als erwischt."
    ]
  )

  static let maya = RallyMissionGiver(
    id: .maya,
    name: "MAYA",
    roleTitle: "Kurierfahrerin",
    colorHex: 0x1AD9D9, // Türkis
    initial: "M",
    symbolName: "shippingbox.fill",
    personality: "Sportliche Kurierfahrerin mit dem besten Überblick über jede Abkürzung.",
    greetings: [
      "Die Lieferung ist dringend. Such dir den besten Weg.",
      "Jede Sekunde zählt – Abkürzungen ausdrücklich erlaubt.",
      "Ich habe da einen kleinen Geheimtipp für Entdecker."
    ],
    successLines: [
      "Pünktlich wie eine Schweizer Uhr!",
      "Schneller als gedacht. Das Trinkgeld hast du dir verdient.",
      "Gefunden! Du hast echte Adleraugen."
    ],
    failureLines: [
      "Knapp daneben! Beim nächsten Mal nimmst du die Innenkurve.",
      "Der Empfänger war schon weg – wir versuchen es später nochmal.",
      "Kein Problem, die Route läuft nicht weg."
    ]
  )

  static func giver(for id: RallyMissionGiverID) -> RallyMissionGiver {
    switch id {
    case .rico: return .rico
    case .valentina: return .valentina
    case .frankie: return .frankie
    case .maya: return .maya
    }
  }
}
