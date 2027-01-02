import Foundation
import DriveBotJolt

struct RallyTrick: Sendable {
  let kind: String
  let value: Float
  let points: Int

  static func title(_ key: String, _ amount: Float = 0) -> String {
    switch key {
    case "air": return "AIRTIME"
    case "big": return "BIG AIR"
    case "mega": return "MEGA AIR"
    case "long": return "WEITSPRUNG"
    case "high": return "HOCHSPRUNG"
    case "drift": return "DRIFT"
    case "two": return "ZWEIRADFAHRT"
    case "near": return "HAARSCHARF"
    case "perfect": return "PERFEKTE LANDUNG"
    case "fast": return "VOLLGAS"
    case "donut": return "DONUT"
    case "spin": return "\(Int(amount))°"
    case "front","back","roll":
      let multiple = amount >= 3 ? "\(Int(amount))× " : amount == 2 ? "DOUBLE " : ""
      return multiple + (key == "front" ? "FRONTFLIP" : key == "back" ? "BACKFLIP" : "BARREL ROLL")
    case "speed": return "HÖCHSTGESCHWINDIGKEIT"
    case "distance": return "STRECKE"
    case "flips": return "ÜBERSCHLÄGE"
    case "single": return "EINZELWERTUNG"
    case "chain": return "GRÖSSTE COMBO"
    case "factor": return "MULTIPLIKATOR"
    case "bank": return "COMBO-PUNKTE"
    default: return "GESAMTPUNKTE"
    }
  }

  static func format(_ key: String, _ x: Double) -> String {
    func decimal(_ n: Double, _ digits: Int = 2) -> String {
      String(format:"%.*f",digits,n).replacingOccurrences(of:".",with:",")
    }
    switch key {
    case "air","big","mega": return decimal(x)+" s"
    case "long","high","two","drift","distance":
      return x < 1 ? decimal(x*100,x < 0.1 ? 1 : 0)+" cm" : decimal(x)+" m"
    case "speed","fast": return decimal(x*3.6)+" km/h"
    case "flips","chain": return "\(Int(x))"
    case "factor": return "×"+decimal(x,1)
    default: return "\(Int(x).formatted(.number.locale(Locale(identifier:"de_DE")))) PTS"
    }
  }
}

struct RallyStuntFrame: Sendable {
  let events: [RallyTrick]
  let active: String?
  let progress, distance, peak, factor, bankedFactor, remaining: Float
  let total, chain: Int
  let interrupted: Bool
  init(_ s: DBJoltVehicleState) {
    events = s.stuntEvents?.map { RallyTrick(kind:$0.kind,value:$0.value,points:$0.points) } ?? []
    active = s.stuntActive
    progress = s.stuntProgress
    distance = s.stuntDistance
    peak = s.stuntPeak
    factor = s.stuntFactor
    bankedFactor = s.bankedFactor
    remaining = s.stuntRemaining
    total = s.stuntTotal
    chain = s.stuntChain
    interrupted = s.stuntInterrupted
  }
}

struct RallyBest: Codable, Sendable {
  var chapter: RallyStoryProgress? = nil
  let value: Double
  let vehicle: String
  let upgrades: [String]
  let date: Date
}
struct RallyRecordNotice {
  let key: String
  let value: Double
  let previous: Double?
  var count = 1
}

/// Main-thread ownership. At most one entry per metric, no run or position history.
@MainActor final class RallyRecords {
  private(set) static var shared = RallyRecords()
  static func reloadSlot() { shared = RallyRecords() }
  private let key: String
  private let defaults: UserDefaults
  private(set) var best: [String:RallyBest]
  private var dirty = false
  private var meters = 0.0
  private var peak = 0.0
  private var checkpoint = 0.0
  private var lastNotice = -Double.infinity
  private var context = ("",[String]())

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    key = RRSlots.key("rally.personal.v1")
    best = defaults.data(forKey:key).flatMap {
      try? JSONDecoder().decode([String:RallyBest].self,from:$0)
    } ?? [:]
  }

  @discardableResult func improve(_ key: String, value: Double, vehicle: String,
                                  upgrades: [String]) -> RallyRecordNotice? {
    let old = best[key]?.value
    guard value.isFinite, value > (old ?? 0) else { return nil }
    best[key] = RallyBest(chapter:best[key]?.chapter,value:value,vehicle:vehicle,upgrades:upgrades,date:Date())
    dirty = true
    return RallyRecordNotice(key:key,value:value,previous:old)
  }

  var chapter: RallyStoryProgress { best["total"]?.chapter ?? RallyStoryProgress() }

  // One encoded record commits checkpoint and credit together.
  func advanceStory(_ step: RallyStoryProgress.Step) {
    var p = chapter
    let reward = p.apply(step)
    guard p != chapter else { return }
    let old = best["total"]
    best["total"] = RallyBest(chapter:p,value:(old?.value ?? 0)+Double(reward),
      vehicle:old?.vehicle ?? "",upgrades:old?.upgrades ?? [],date:Date())
    dirty = true
    flush()
  }

  func flush() {
    if meters > 0 {
      improve("distance",value:(best["distance"]?.value ?? 0)+meters,vehicle:"",upgrades:[])
      meters = 0
    }
    if peak > 0 {
      improve("speed",value:peak,vehicle:context.0,upgrades:context.1)
      peak = 0
    }
    guard dirty, let bytes = try? JSONEncoder().encode(best) else { return }
    defaults.set(bytes,forKey:key)
    dirty = false
  }

  @discardableResult func deductArrestPenalty() -> Int {
    guard let total = best["total"] else { return 0 }
    if total.value >= 10000 { defaults.set(true,forKey:RRSlots.key("rally.portal")) }
    let loss = min(500,max(0,Int(total.value)))
    best["total"] = RallyBest(chapter:total.chapter,value:total.value-Double(loss),
      vehicle:total.vehicle,upgrades:total.upgrades,date:total.date)
    dirty = true
    flush()
    return loss
  }

  func awardPursuit(_ points:Int) {
    guard points>0 else { return }
    improve("total",value:(best["total"]?.value ?? 0)+Double(points),vehicle:"",upgrades:[])
    flush()
  }

  func receive(_ frame: RallyStuntFrame, car: String, inventory: RallyInventory,
               time: Double) -> RallyRecordNotice? {
    meters += Double(frame.distance)
    func gear() -> [String] {
      var items: [String] = []
      if inventory.boosting { items.append("NOS") }
      if inventory.wings { items.append("Flügel") }
      if inventory.sirenActive { items.append("Sirene") }
      return items
    }
    if Double(frame.peak) > max(peak,best["speed"]?.value ?? 0) {
      peak = Double(frame.peak)
      context = (car,gear())
    }
    guard !frame.events.isEmpty || time >= checkpoint else { return nil }
    var notice: RallyRecordNotice?
    let equipment = gear()
    func mark(_ key: String, _ value: Double) {
      guard let result = improve(key,value:value,vehicle:car,upgrades:equipment) else { return }
      if notice == nil { notice = result } else { notice?.count += 1 }
    }
    var flips = 0, single = 0
    for event in frame.events {
      switch event.kind {
      case "front","back","roll": flips += Int(event.value)
      case "bank":
        mark("bank",Double(event.points))
        mark("chain",Double(event.value))
        mark("factor",Double(frame.bankedFactor))
        improve("total",value:(best["total"]?.value ?? 0)+Double(event.points),vehicle:"",upgrades:[])
      case "crash": break
      default: break
      }
      if event.kind != "bank" { single = max(single,event.points) }
    }
    if flips > 0 { mark("flips",Double(flips)) }
    for event in frame.events {
      switch event.kind {
      case "long","high","drift","two": mark(event.kind,Double(event.value))
      default: break
      }
    }
    for event in frame.events where ["air","big","mega"].contains(event.kind) {
      mark("air",Double(event.value))
    }
    if single > 0 { mark("single",Double(single)) }
    if peak > 0, let record = improve("speed",value:peak,vehicle:context.0,upgrades:context.1),
       notice == nil, peak > 0.15, peak-(record.previous ?? 0) > 0.01 { notice = record }
    flush()
    checkpoint = time+5
    guard notice != nil, time-lastNotice >= 4, !frame.events.contains(where:{$0.kind=="crash"}) else { return nil }
    lastNotice = time
    return notice
  }
}


// Existing installations retain their original unprefixed keys and files.
enum RRSlots {
  static var ids: [String] {
    ["original"] + (UserDefaults.standard.stringArray(forKey:"rr.games.v1") ?? [])
      .filter { UUID(uuidString:$0) != nil }
  }
  static var current: String {
    let saved = UserDefaults.standard.string(forKey:"rr.active.v1") ?? "original"
    return ids.contains(saved) ? saved : "original"
  }
  static func key(_ name:String, slot:String = RRSlots.current) -> String {
    slot == "original" ? name : "rr.slot.\(slot).\(name)"
  }
  static func score(_ id:String, defaults:UserDefaults = .standard) -> Int {
    guard let bytes = defaults.data(forKey:key("rally.personal.v1",slot:id)),
          let best = try? JSONDecoder().decode([String:RallyBest].self,from:bytes)
    else { return 0 }
    return Int(best["total"]?.value ?? 0)
  }
  @MainActor static func activate(_ requested:String?) -> Bool {
    let id = requested ?? UUID().uuidString
    let known = ids
    guard requested == nil || known.contains(id) else { return false }
    RallyRecords.shared.flush()
    if requested == nil {
      UserDefaults.standard.set(Array(known.dropFirst()) + [id],forKey:"rr.games.v1")
    }
    UserDefaults.standard.set(id,forKey:"rr.active.v1")
    RallyRecords.reloadSlot()
    return true
  }
}
