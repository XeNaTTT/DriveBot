import RealityKit
import UIKit

enum RallyItem: Int, CaseIterable {
  case nos, sword, blaster, wings, rocket
  var price: Int {
    switch self {
    case .rocket: return 300
    case .nos: return 50
    case .wings: return 150
    case .sword, .blaster: return 0
    }
  }
  var symbol: String { ["bolt.fill","sparkles","scope","wind","flame.fill"][rawValue] }
  var title: String { ["NOS-Booster", "Laserschwert", "Virtuelles Gewehr", "Cessna-Tragflächen","Raketenwerfer"][rawValue] }
  @MainActor func model() -> Entity? {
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
  var boosting = false
  private var previous: SIMD2<Float>?

  static func starter() -> Self {
    var bag = Self()
    _ = bag.pick(.sword)
    _ = bag.pick(.blaster)
    return bag
  }

  private(set) var cash = 0
  static let victoryPrize = 250
  private var lastPaidRace: UUID?

  mutating func awardVictory(_ race: UUID) {
    guard lastPaidRace != race else { return }
    lastPaidRace = race
    cash += Self.victoryPrize
  }

  mutating func collectBill() { cash += 50 }

  mutating func purchase(_ item: RallyItem) -> Bool {
    guard cash >= item.price, pick(item) else { return false }
    cash -= item.price
    return true
  }

  mutating func pick(_ item: RallyItem) -> Bool {
    guard collected.insert(item).inserted else { return false }
    held = item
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
