import RealityKit
import UIKit

enum RallyItem: Int, CaseIterable {
  case nos, sword, blaster, wings, rocket, siren, motorcycle
  var storefrontID: Int {
    switch self { case .siren: return 2; case .motorcycle: return 1; default: return rawValue }
  }
  var price: Int {
    switch self {
    case .rocket: return 300
    case .nos: return 50
    case .wings, .siren: return 150
    case .motorcycle: return 250
    case .sword, .blaster: return 0
    }
  }
  var symbol: String { ["bolt.fill","sparkles","scope","wind","flame.fill","light.beacon.max.fill","bicycle"][rawValue] }
  var title: String { ["NOS-Booster", "Laserschwert", "Virtuelles Gewehr", "Cessna-Tragflächen","Raketenwerfer","Polizeisirene","Motorrad"][rawValue] }
  @MainActor func model() -> Entity? {
    if self == .siren { return RallyVehicleVisual.lightBar() }
    if self == .motorcycle { return RallyVehicleVisual.motorcycle().root }
    guard let url = Bundle.main.url(forResource: "Item" + String(rawValue), withExtension: "usdz", subdirectory: "RallyAssets"),
          let model = try? Entity.load(contentsOf: url) else { return nil }
    if self == .sword {
      func illuminate(_ entity: Entity) {
        if let blade = entity as? ModelEntity, entity.name.lowercased().contains("blade") {
          var finish = PhysicallyBasedMaterial()
          finish.baseColor = .init(tint: .cyan)
          finish.emissiveColor = .init(color: .cyan)
          finish.emissiveIntensity = 2.4
          blade.model?.materials = [finish]
        }
        for child in entity.children { illuminate(child) }
      }
      illuminate(model)
    }
    model.scale = SIMD3(repeating: RallyScale.factor)
    return model
  }
}

struct RallyInstalledGear {
  var remaining: Float = 0
  var wings = false
}

struct RallyInventory {
  private(set) var collected: Set<RallyItem> = []
  private(set) var held: RallyItem?
  private var installed: Set<RallyItem> = []
  private(set) var wings = false
  private(set) var remaining: Float = 0
  private(set) var sirenActive = false
  mutating func toggleSiren() {
    if collected.contains(.siren) { sirenActive.toggle() }
  }
  mutating func select(_ item: RallyItem) {
    if weapons.contains(item) { held = item }
  }
  var boosting = false
  private var previous: SIMD2<Float>?

  private static let cashDefaultsKey = "room_rallye.native.cash.v1"
  private mutating func persistCash() {
    UserDefaults.standard.set(cash, forKey: Self.cashDefaultsKey)
  }
  static func starter() -> Self {
    var bag = Self()
    _ = bag.pick(.sword)
    _ = bag.pick(.blaster)
    bag.cash = max(0, UserDefaults.standard.object(forKey:cashDefaultsKey) as? Int ?? 1500)
    return bag
  }

  private(set) var cash = 1500
  static let victoryPrize = 250
  private var lastPaidRace: UUID?
  private var paidMissionRewards: [String] = []

  mutating func awardVictory(_ race: UUID) {
    guard lastPaidRace != race else { return }
    lastPaidRace = race
    cash += Self.victoryPrize
    persistCash()
  }

  /// Credits a mission or spontaneous event reward at most once per reward ID.
  mutating func awardMission(id: String, amount: Int) -> Bool {
    guard !id.isEmpty, amount > 0, !paidMissionRewards.contains(id) else { return false }
    paidMissionRewards.append(id)
    if paidMissionRewards.count > 256 {
      paidMissionRewards.removeFirst(paidMissionRewards.count - 256)
    }
    cash += amount
    persistCash()
    return true
  }

  mutating func collectBill() { cash += 50; persistCash() }

  mutating func purchase(_ item: RallyItem) -> Bool {
    guard cash >= item.price, pick(item) else { return false }
    cash -= item.price
    persistCash()
    return true
  }

  mutating func pick(_ item: RallyItem) -> Bool {
    guard collected.insert(item).inserted else { return false }
    if item == .siren { sirenActive = true }
    else if item != .motorcycle { held = item }
    return true
  }

  mutating func enterVehicle() {
    if collected.contains(.nos), installed.insert(.nos).inserted { remaining = 10 }
    if collected.contains(.wings), installed.insert(.wings).inserted { wings = true }
    if held == .nos || held == .wings {
      held = weapons.first
    }
    stopBoost()
  }

  mutating func switchGear(to gear: RallyInstalledGear) -> RallyInstalledGear {
    let old = RallyInstalledGear(remaining: remaining, wings: wings)
    stopBoost()
    remaining = gear.remaining
    wings = gear.wings
    return old
  }
  mutating func stopBoost() { boosting = false; previous = nil }
  mutating func sample(_ position: SIMD2<Float>, elapsed: Float, speed: Float) {
    guard boosting, remaining > 0 else { previous = nil; return }
    defer { previous = boosting ? position : nil }
    guard let previous, elapsed > 0 else { return }
    let distance = simd_distance(previous, position)
    guard distance.isFinite, distance <= max(0.005, speed * min(elapsed,0.1) * 2 + 0.002) else { return }
    remaining = max(0, remaining - distance)
    if remaining == 0 { stopBoost() }
  }

  func shouldGlide(groundedWheels: Int) -> Bool { wings && groundedWheels == 0 }

  var weapons: [RallyItem] {
    [RallyItem.sword,.blaster,.rocket].filter { collected.contains($0) }
  }

  mutating func cycle() {
    let available = weapons
    guard !available.isEmpty else { return }
    let previous = held.flatMap { available.firstIndex(of:$0) } ?? -1
    held = available[(previous+1) % available.count]
  }
}
