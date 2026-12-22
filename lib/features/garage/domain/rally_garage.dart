import 'owned_vehicle.dart';

class RallyGarageState {
  RallyGarageState({
    required this.vehicles,
    required this.capacity,
    required this.activeOwnershipId,
  });

  final List<OwnedVehicle> vehicles;
  final int capacity;
  final String activeOwnershipId;

  static const garageCapacityExtensions = <int, int>{
    6: 10000,
    10: 25000,
    15: 50000,
  };

  bool get isFull => vehicles.length >= capacity;

  bool canSell(String ownershipId) =>
      vehicles.length > 1 &&
      vehicles.any((vehicle) => vehicle.ownershipId == ownershipId);

  int repairCost(OwnedVehicle vehicle) =>
      (vehicle.purchasePrice * (vehicle.damagePercent / 100) * 0.15).round();

  RallyGarageState emergencyRepair(String ownershipId) {
    final repaired = vehicles
        .map((vehicle) {
          if (vehicle.ownershipId != ownershipId) return vehicle;
          return vehicle.copyWith(damagePercent: 30);
        })
        .toList(growable: false);
    return RallyGarageState(
      vehicles: repaired,
      capacity: capacity,
      activeOwnershipId: activeOwnershipId,
    );
  }

  Map<String, Object?> toJson() => {
    'vehicles': vehicles.map((vehicle) => vehicle.toJson()).toList(),
    'capacity': capacity,
    'activeOwnershipId': activeOwnershipId,
  };

  factory RallyGarageState.fromJson(Map<String, Object?> json) {
    final rawVehicles = json['vehicles'] as List? ?? const [];
    final vehicles = rawVehicles
        .whereType<Map>()
        .map((raw) => OwnedVehicle.fromJson(Map<String, Object?>.from(raw)))
        .toList(growable: false);
    final capacity = ((json['capacity'] as int? ?? 3).clamp(
      vehicles.length,
      15,
    )).toInt();
    final active = json['activeOwnershipId'] as String?;
    return RallyGarageState(
      vehicles: vehicles,
      capacity: capacity,
      activeOwnershipId:
          active ?? (vehicles.isEmpty ? '' : vehicles.first.ownershipId),
    );
  }
}
