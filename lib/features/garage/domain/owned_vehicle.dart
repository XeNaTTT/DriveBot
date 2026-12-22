class OwnedVehicle {
  const OwnedVehicle({
    required this.ownershipId,
    required this.profileId,
    required this.purchasePrice,
    required this.purchasedAt,
    this.paint = 'Graphit',
    this.paintFinish = 'Standardlack',
    this.wheels = 'klassische Felgen',
    this.suspension = 'Serienfahrwerk',
    this.tires = 'Straßenreifen',
    this.engineStage = 0,
    this.turbo = false,
    this.damagePercent = 0,
    this.kilometers = 0,
    this.bodyParts = const <String, bool>{},
  });

  final String ownershipId;
  final String profileId;
  final int purchasePrice;
  final DateTime purchasedAt;
  final String paint;
  final String paintFinish;
  final String wheels;
  final String suspension;
  final String tires;
  final int engineStage;
  final bool turbo;
  final int damagePercent;
  final double kilometers;
  final Map<String, bool> bodyParts;

  OwnedVehicle copyWith({
    String? paint,
    String? paintFinish,
    String? wheels,
    String? suspension,
    String? tires,
    int? engineStage,
    bool? turbo,
    int? damagePercent,
    double? kilometers,
    Map<String, bool>? bodyParts,
  }) => OwnedVehicle(
    ownershipId: ownershipId,
    profileId: profileId,
    purchasePrice: purchasePrice,
    purchasedAt: purchasedAt,
    paint: paint ?? this.paint,
    paintFinish: paintFinish ?? this.paintFinish,
    wheels: wheels ?? this.wheels,
    suspension: suspension ?? this.suspension,
    tires: tires ?? this.tires,
    engineStage: engineStage ?? this.engineStage,
    turbo: turbo ?? this.turbo,
    damagePercent: damagePercent ?? this.damagePercent,
    kilometers: kilometers ?? this.kilometers,
    bodyParts: bodyParts ?? this.bodyParts,
  );

  Map<String, Object?> toJson() => {
    'ownershipId': ownershipId,
    'profileId': profileId,
    'purchasePrice': purchasePrice,
    'purchasedAt': purchasedAt.toIso8601String(),
    'paint': paint,
    'paintFinish': paintFinish,
    'wheels': wheels,
    'suspension': suspension,
    'tires': tires,
    'engineStage': engineStage,
    'turbo': turbo,
    'damagePercent': damagePercent,
    'kilometers': kilometers,
    'bodyParts': bodyParts,
  };

  factory OwnedVehicle.fromJson(Map<String, Object?> json) => OwnedVehicle(
    ownershipId: json['ownershipId']! as String,
    profileId: json['profileId']! as String,
    purchasePrice: json['purchasePrice']! as int,
    purchasedAt: DateTime.parse(json['purchasedAt']! as String),
    paint: json['paint'] as String? ?? 'Graphit',
    paintFinish: json['paintFinish'] as String? ?? 'Standardlack',
    wheels: json['wheels'] as String? ?? 'klassische Felgen',
    suspension: json['suspension'] as String? ?? 'Serienfahrwerk',
    tires: json['tires'] as String? ?? 'Straßenreifen',
    engineStage: json['engineStage'] as int? ?? 0,
    turbo: json['turbo'] as bool? ?? false,
    damagePercent: json['damagePercent'] as int? ?? 0,
    kilometers: (json['kilometers'] as num?)?.toDouble() ?? 0,
    bodyParts: Map<String, bool>.from(json['bodyParts'] as Map? ?? const {}),
  );
}
