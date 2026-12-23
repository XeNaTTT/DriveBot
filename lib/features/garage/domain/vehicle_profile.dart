class RallyVehicleProfile {
  const RallyVehicleProfile({
    required this.id,
    required this.name,
    required this.category,
    required this.price,
    required this.topSpeed,
    required this.acceleration,
    required this.braking,
    required this.handling,
    required this.offroad,
    required this.stability,
    this.isDefaultStarter = false,
  });

  final String id;
  final String name;
  final String category;
  final int price;
  final int topSpeed;
  final int acceleration;
  final int braking;
  final int handling;
  final int offroad;
  final int stability;
  final bool isDefaultStarter;
}

const rallyVehicleCatalog = <RallyVehicleProfile>[
  RallyVehicleProfile(
    id: 'sport',
    name: 'Family Cruiser',
    category: 'Alkoven-Camper',
    price: 0,
    topSpeed: 92,
    acceleration: 86,
    braking: 80,
    handling: 88,
    offroad: 42,
    stability: 58,
    isDefaultStarter: true,
  ),
  RallyVehicleProfile(
    id: 'compact',
    name: 'Urban Camper',
    category: 'Stadtcamper',
    price: 0,
    topSpeed: 84,
    acceleration: 82,
    braking: 78,
    handling: 95,
    offroad: 48,
    stability: 78,
    isDefaultStarter: true,
  ),
  RallyVehicleProfile(
    id: 'offroad',
    name: 'Expedition Beast',
    category: 'Expeditionscamper',
    price: 0,
    topSpeed: 74,
    acceleration: 72,
    braking: 70,
    handling: 72,
    offroad: 96,
    stability: 94,
    isDefaultStarter: true,
  ),
  RallyVehicleProfile(
    id: 'sedan',
    name: 'Ocean Sedan',
    category: 'Limousine',
    price: 8000,
    topSpeed: 88,
    acceleration: 86,
    braking: 82,
    handling: 84,
    offroad: 44,
    stability: 88,
  ),
  RallyVehicleProfile(
    id: 'pickup',
    name: 'Bay Pickup',
    category: 'Pickup',
    price: 12000,
    topSpeed: 82,
    acceleration: 78,
    braking: 76,
    handling: 76,
    offroad: 82,
    stability: 84,
  ),
  RallyVehicleProfile(
    id: 'convertible',
    name: 'Marina Cabrio',
    category: 'Sportwagen',
    price: 35000,
    topSpeed: 96,
    acceleration: 92,
    braking: 86,
    handling: 90,
    offroad: 35,
    stability: 82,
  ),
];

List<RallyVehicleProfile> get rallyStarterVehicleCatalog =>
    rallyVehicleCatalog.where((v) => v.isDefaultStarter).toList(growable: false);

List<RallyVehicleProfile> get rallyShopVehicleCatalog =>
    rallyVehicleCatalog.where((v) => !v.isDefaultStarter).toList(growable: false);
