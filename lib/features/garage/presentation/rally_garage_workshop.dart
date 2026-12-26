import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/rally_garage_repository.dart';
import '../domain/owned_vehicle.dart';
import '../domain/rally_economy.dart';
import '../domain/rally_garage.dart';
import '../domain/vehicle_profile.dart';

class RallyGarageWorkshop extends StatefulWidget {
  const RallyGarageWorkshop({
    required this.initialVehicleId,
    this.repository,
    super.key,
  });

  final String initialVehicleId;
  final RallyGarageRepository? repository;

  @override
  State<RallyGarageWorkshop> createState() => _RallyGarageWorkshopState();
}

class _RallyGarageWorkshopState extends State<RallyGarageWorkshop> {
  static const turquoise = Color(0xff40ffca);
  static const pink = Color(0xffff4ca6);

  late final RallyGarageRepository _repository =
      widget.repository ?? SharedPreferencesRallyGarageRepository();
  RallyGarageSnapshot? _snapshot;
  String _category = 'MEINE AUTOS';
  String? _previewProfileId;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    RallyGarageSnapshot loaded;
    try {
      loaded = await _repository.load();
    } catch (_) {
      loaded = SharedPreferencesRallyGarageRepository().createInitial();
    }
    final matching = loaded.garage.vehicles.where(
      (vehicle) => vehicle.profileId == widget.initialVehicleId,
    );
    if (matching.isNotEmpty &&
        loaded.garage.activeOwnershipId != matching.first.ownershipId) {
      loaded = RallyGarageSnapshot(
        wallet: loaded.wallet,
        garage: RallyGarageState(
          vehicles: loaded.garage.vehicles,
          capacity: loaded.garage.capacity,
          activeOwnershipId: matching.first.ownershipId,
        ),
        paidRewards: loaded.paidRewards,
      );
    }
    if (!mounted) return;
    setState(() => _snapshot = loaded);
  }

  Future<void> _save() async {
    final snapshot = _snapshot;
    if (snapshot == null || _busy) return;
    setState(() => _busy = true);
    try {
      await _repository.save(snapshot);
      if (mounted) HapticFeedback.selectionClick();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Speicherung fehlgeschlagen')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  OwnedVehicle get _vehicle {
    final garage = _snapshot!.garage;
    return garage.vehicles.firstWhere(
      (vehicle) => vehicle.ownershipId == garage.activeOwnershipId,
      orElse: () => garage.vehicles.first,
    );
  }

  RallyVehicleProfile get _profile => rallyVehicleCatalog.firstWhere(
    (profile) => profile.id == _vehicle.profileId,
    orElse: () => rallyVehicleCatalog.first,
  );

  RallyVehicleProfile get _displayedProfile {
    if (_category == 'KAUFEN' && _previewProfileId != null) {
      return rallyVehicleCatalog.firstWhere(
        (profile) => profile.id == _previewProfileId,
        orElse: () => _profile,
      );
    }
    return _profile;
  }

  bool _ownsProfile(String profileId) => _snapshot!.garage.vehicles.any(
    (vehicle) => vehicle.profileId == profileId,
  );

  void _selectOwnedVehicle(OwnedVehicle owned) {
    final snapshot = _snapshot!;
    setState(() {
      _previewProfileId = null;
      _snapshot = RallyGarageSnapshot(
        wallet: snapshot.wallet,
        garage: RallyGarageState(
          vehicles: snapshot.garage.vehicles,
          capacity: snapshot.garage.capacity,
          activeOwnershipId: owned.ownershipId,
        ),
        paidRewards: snapshot.paidRewards,
      );
    });
    _save();
  }

  void _purchaseVehicle(RallyVehicleProfile offer) {
    final snapshot = _snapshot;
    if (snapshot == null || _ownsProfile(offer.id)) return;
    if (snapshot.garage.isFull) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Garage ist voll')));
      return;
    }
    final economy = RallyEconomy(wallet: snapshot.wallet);
    economy.restorePaidRewards(snapshot.paidRewards);
    final transaction = economy.spend(
      transactionId:
          'vehicle-${offer.id}-${DateTime.now().microsecondsSinceEpoch}',
      amount: offer.price,
      reason: RallyRewardReason.manual,
    );
    if (transaction == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Nicht genügend Guthaben')));
      return;
    }
    final owned = OwnedVehicle(
      ownershipId: 'owned-${offer.id}-${DateTime.now().millisecondsSinceEpoch}',
      profileId: offer.id,
      purchasePrice: offer.price,
      purchasedAt: DateTime.now(),
    );
    setState(() {
      _previewProfileId = null;
      _snapshot = RallyGarageSnapshot(
        wallet: snapshot.wallet,
        garage: RallyGarageState(
          vehicles: [...snapshot.garage.vehicles, owned],
          capacity: snapshot.garage.capacity,
          activeOwnershipId: owned.ownershipId,
        ),
        paidRewards: snapshot.paidRewards,
      );
    });
    _save();
  }

  void _replaceVehicle(OwnedVehicle replacement) {
    final snapshot = _snapshot!;
    final vehicles = snapshot.garage.vehicles
        .map(
          (vehicle) => vehicle.ownershipId == _vehicle.ownershipId
              ? replacement
              : vehicle,
        )
        .toList(growable: false);
    setState(() {
      _snapshot = RallyGarageSnapshot(
        wallet: snapshot.wallet,
        garage: RallyGarageState(
          vehicles: vehicles,
          capacity: snapshot.garage.capacity,
          activeOwnershipId: snapshot.garage.activeOwnershipId,
        ),
        paidRewards: snapshot.paidRewards,
      );
    });
  }

  void _spendUpgrade({required String name, required int price}) {
    final snapshot = _snapshot;
    if (snapshot == null) return;
    final economy = RallyEconomy(wallet: snapshot.wallet);
    economy.restorePaidRewards(snapshot.paidRewards);
    final transaction = economy.spend(
      transactionId:
          'upgrade-${_vehicle.ownershipId}-${DateTime.now().microsecondsSinceEpoch}',
      amount: price,
      reason: RallyRewardReason.manual,
    );
    if (transaction == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Nicht genügend Guthaben')));
      return;
    }
    final replacement = _vehicle;
    if (name == 'Motor Stufe 1') {
      _replaceVehicle(replacement.copyWith(engineStage: 1));
    } else if (name == 'Motor Stufe 2') {
      _replaceVehicle(replacement.copyWith(engineStage: 2));
    } else if (name == 'Motor Stufe 3') {
      _replaceVehicle(replacement.copyWith(engineStage: 3));
    } else if (name == 'Turbo') {
      _replaceVehicle(replacement.copyWith(turbo: true));
    }
    _save();
  }

  void _repair() {
    final snapshot = _snapshot;
    if (snapshot == null) return;
    final vehicle = _vehicle;
    final cost = snapshot.garage.repairCost(vehicle);
    final economy = RallyEconomy(wallet: snapshot.wallet);
    final transaction = economy.spend(
      transactionId:
          'repair-${vehicle.ownershipId}-${DateTime.now().microsecondsSinceEpoch}',
      amount: cost,
      reason: RallyRewardReason.repair,
    );
    if (transaction == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Für die Reparatur fehlt Guthaben')),
      );
      return;
    }
    _replaceVehicle(vehicle.copyWith(damagePercent: 0, bodyParts: const {}));
    _save();
  }

  void _openCategory(String category) => setState(() {
    _category = category;
    if (category != 'KAUFEN') _previewProfileId = null;
  });

  @override
  Widget build(BuildContext context) {
    if (_snapshot == null) {
      return const Scaffold(
        backgroundColor: Color(0xff171027),
        body: Center(child: CircularProgressIndicator()),
      );
    }
    final vehicle = _vehicle;
    final profile = _profile;
    final displayed = _displayedProfile;
    final previewingShopOffer =
        _category == 'KAUFEN' && _previewProfileId != null;
    final previewOwned = _ownsProfile(displayed.id);
    return Scaffold(
      key: const Key('rally-garage-workshop'),
      backgroundColor: const Color(0xff171027),
      body: CustomPaint(
        painter: const _WorkshopPrint(),
        child: SafeArea(
          child: Column(
            children: [
              _header(displayed.name),
              Expanded(
                child: Row(
                  children: [
                    SizedBox(width: 132, child: _navigation()),
                    Expanded(
                      flex: 4,
                      child: _VehicleShowroomPreview(
                        profile: displayed,
                        vehicle: previewingShopOffer && !previewOwned
                            ? null
                            : vehicle,
                        isPreviewUnowned: previewingShopOffer && !previewOwned,
                        onBuy: () => _purchaseVehicle(displayed),
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: _categoryPanel(profile, vehicle),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(String vehicleName) {
    return SizedBox(
      height: 54,
      child: Row(
        children: [
          IconButton(
            key: const Key('close-garage-workshop'),
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
            style: IconButton.styleFrom(
              backgroundColor: pink,
              side: const BorderSide(color: Colors.white, width: 2),
            ),
          ),
          const Text(
            'RALLY CUSTOMS',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.2,
              fontSize: 19,
              fontStyle: FontStyle.italic,
              shadows: [Shadow(color: pink, offset: Offset(2, 2))],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              vehicleName,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white70,
                fontWeight: FontWeight.w800,
                fontStyle: FontStyle.italic,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.black38,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: turquoise, width: 2),
              boxShadow: const [
                BoxShadow(color: Colors.black, offset: Offset(2, 3)),
              ],
            ),
            child: Text(
              '\$ ${_snapshot!.wallet.balance}',
              key: const Key('garage-cash'),
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _navigation() {
    final entries = const [
      'MEINE AUTOS',
      'KAUFEN',
      'MOTOR',
      'FAHRWERK',
      'REIFEN',
      'LACK',
      'FELGEN',
      'KAROSSERIE',
      'REPARATUR',
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 6),
      children: [
        for (final entry in entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: OutlinedButton(
              onPressed: _busy ? null : () => _openCategory(entry),
              style: OutlinedButton.styleFrom(
                foregroundColor: _category == entry
                    ? Colors.black
                    : Colors.white,
                backgroundColor: _category == entry
                    ? turquoise
                    : const Color(0xff281c39),
                textStyle: const TextStyle(
                  fontWeight: FontWeight.w900,
                  fontStyle: FontStyle.italic,
                  letterSpacing: 0.6,
                ),
                elevation: 3,
                shadowColor: Colors.black,
                side: BorderSide(
                  width: 2,
                  color: _category == entry ? Colors.white : Colors.white54,
                ),
                minimumSize: const Size(0, 38),
                shape: const BeveledRectangleBorder(
                  borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(9),
                    bottomRight: Radius.circular(9),
                  ),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 6),
              ),
              child: FittedBox(child: Text(entry)),
            ),
          ),
      ],
    );
  }

  Widget _categoryPanel(RallyVehicleProfile profile, OwnedVehicle vehicle) {
    if (_category == 'MOTOR') {
      return _optionList([
        ('Motor Stufe 1', 2000, '+10% Leistung'),
        ('Motor Stufe 2', 5000, '+20% Leistung'),
        ('Motor Stufe 3', 10000, '+35% Leistung'),
        ('Turbo', 3500, 'Stärkeres Drehmoment'),
      ]);
    }
    if (_category == 'REPARATUR') {
      final cost = _snapshot!.garage.repairCost(vehicle);
      return _optionList([
        ('VOLLREPARATUR', cost, '${vehicle.damagePercent}% Schaden'),
      ], onSelect: (_) => _repair());
    }
    if (_category == 'KAUFEN') {
      return _shopPanel();
    }
    if (_category == 'LACK') {
      return _paintPanel(vehicle);
    }
    if (_category == 'FAHRWERK') {
      return _optionList(
        const [
          ('Sportfahrwerk', 1500, 'Tiefer Schwerpunkt'),
          ('Rallyefahrwerk', 2500, 'Mehr Federweg'),
          ('Offroadfahrwerk', 3500, 'Mehr Bodenfreiheit'),
        ],
        onSelect: (name) => _replaceVehicle(vehicle.copyWith(suspension: name)),
      );
    }
    if (_category == 'REIFEN') {
      return _optionList(const [
        ('Straßenreifen', 0, 'Ausgewogen'),
        ('Sportreifen', 1500, 'Mehr Haftung'),
        ('Driftreifen', 1000, 'Leichteres Übersteuern'),
        ('Geländereifen', 2000, 'Unebene Oberflächen'),
      ], onSelect: (name) => _replaceVehicle(vehicle.copyWith(tires: name)));
    }
    if (_category == 'FELGEN') {
      return _optionList(const [
        ('Klassische Felgen', 0, ''),
        ('Schwarze Sportfelgen', 500, ''),
        ('Chromfelgen', 500, ''),
        ('Goldene Felgen', 750, ''),
        ('Offroad-Felgen', 750, ''),
      ], onSelect: (name) => _replaceVehicle(vehicle.copyWith(wheels: name)));
    }
    if (_category == 'KAROSSERIE') {
      return _optionList(const [
        ('Heckspoiler', 750, ''),
        ('Stoßfänger', 750, ''),
        ('Frontschutzbügel', 900, ''),
        ('Dachgepäckträger', 900, ''),
        ('Zusatzscheinwerfer', 800, ''),
        ('Seitenschweller', 1200, ''),
      ]);
    }
    return _myVehiclesPanel(profile, vehicle);
  }

  Widget _myVehiclesPanel(RallyVehicleProfile profile, OwnedVehicle vehicle) {
    final ownedList = _snapshot!.garage.vehicles;
    return ListView(
      padding: const EdgeInsets.all(8),
      children: [
        for (final owned in ownedList)
          Builder(
            builder: (context) {
              final itemProfile = rallyVehicleCatalog.firstWhere(
                (p) => p.id == owned.profileId,
                orElse: () => rallyVehicleCatalog.first,
              );
              final selected =
                  owned.ownershipId == _snapshot!.garage.activeOwnershipId;
              return Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: InkWell(
                  key: Key('owned-vehicle-${owned.profileId}'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _selectOwnedVehicle(owned),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? const Color(0xff492348)
                          : const Color(0xff281c39),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: selected ? pink : Colors.white12,
                        width: selected ? 2.5 : 1.5,
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                itemProfile.name,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                itemProfile.category,
                                style: const TextStyle(
                                  color: Colors.white60,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (selected)
                          const Text(
                            'AKTIV',
                            style: TextStyle(
                              color: pink,
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        const SizedBox(height: 8),
        _vehicleSummaryContent(profile, vehicle),
      ],
    );
  }

  Widget _shopPanel() {
    return ListView(
      key: const Key('garage-vehicle-shop'),
      children: [
        for (final offer in rallyShopVehicleCatalog)
          Builder(
            builder: (context) {
              final owned = _ownsProfile(offer.id);
              final selected = _previewProfileId == offer.id;
              return Container(
                margin: const EdgeInsets.only(bottom: 6),
                decoration: BoxDecoration(
                  color: selected
                      ? const Color(0xff154345)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: selected ? turquoise : Colors.white38,
                  ),
                ),
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                  onTap: () => setState(() => _previewProfileId = offer.id),
                  title: Text(
                    offer.name,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  subtitle: Text(
                    owned
                        ? '${offer.category}  •  IM BESITZ'
                        : '${offer.category}  •  \$ ${offer.price}',
                    style: TextStyle(color: owned ? turquoise : Colors.white60),
                  ),
                  trailing: owned
                      ? const Icon(Icons.check_circle, color: turquoise)
                      : Text(
                          '${offer.topSpeed} TEMPO',
                          style: const TextStyle(color: turquoise),
                        ),
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _vehicleSummaryContent(
    RallyVehicleProfile profile,
    OwnedVehicle vehicle,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          profile.category.toUpperState,
          style: const TextStyle(color: turquoise, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        for (final entry in {
          'TEMPO': profile.topSpeed,
          'BESCHLEUNIGUNG': profile.acceleration,
          'BREMSEN': profile.braking,
          'HANDLING': profile.handling,
          'GELÄNDE': profile.offroad,
          'STABILITÄT': profile.stability,
        }.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.key,
                  style: const TextStyle(color: Colors.white70, fontSize: 11),
                ),
                const SizedBox(height: 3),
                LinearProgressIndicator(
                  value: entry.value / 100,
                  color: entry.key == 'TEMPO' ? pink : turquoise,
                  backgroundColor: Colors.white12,
                  minHeight: 6,
                ),
              ],
            ),
          ),
        Text(
          'LACK: ${vehicle.paint} • ${vehicle.paintFinish}',
          style: const TextStyle(color: Colors.white70),
        ),
        Text(
          'FAHRWERK: ${vehicle.suspension}',
          style: const TextStyle(color: Colors.white70),
        ),
      ],
    );
  }

  Widget _paintPanel(OwnedVehicle vehicle) {
    const colors = [
      'Schwarz',
      'Weiß',
      'Silber',
      'Graphit',
      'Rot',
      'Orange',
      'Gelb',
      'Racing Green',
      'Türkis',
      'Blau',
      'Pink',
      'Violett',
    ];
    return ListView(
      children: [
        for (final color in colors)
          ListTile(
            dense: true,
            title: Text(
              color,
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
            trailing: const Text('\$ 250', style: TextStyle(color: turquoise)),
            onTap: () => _replaceVehicle(vehicle.copyWith(paint: color)),
          ),
      ],
    );
  }

  Widget _optionList(
    List<(String, int, String)> options, {
    ValueChanged<String>? onSelect,
  }) => ListView(
    children: [
      for (final option in options)
        ListTile(
          key: Key('garage-option-${option.$1}'),
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          title: Text(
            option.$1,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w800,
            ),
          ),
          subtitle: option.$3.isEmpty
              ? null
              : Text(option.$3, style: const TextStyle(color: Colors.white60)),
          trailing: Text(
            option.$2 == 0 ? 'SERIE' : '\$ ${option.$2}',
            style: const TextStyle(
              color: turquoise,
              fontWeight: FontWeight.w900,
            ),
          ),
          onTap: () {
            if (onSelect != null) {
              onSelect(option.$1);
              _save();
            } else {
              _spendUpgrade(name: option.$1, price: option.$2);
            }
          },
        ),
    ],
  );
}

extension on String {
  String get toUpperState => toUpperCase();
}

class _VehicleShowroomPreview extends StatelessWidget {
  const _VehicleShowroomPreview({
    required this.profile,
    required this.vehicle,
    required this.isPreviewUnowned,
    required this.onBuy,
  });

  final RallyVehicleProfile profile;
  final OwnedVehicle? vehicle;
  final bool isPreviewUnowned;
  final VoidCallback onBuy;

  static const _turquoise = Color(0xff40ffca);
  static const _pink = Color(0xffff4ca6);
  static const _cardCrops = {
    'compact': Rect.fromLTRB(148, 315, 523, 609),
    'sport': Rect.fromLTRB(502, 66, 1480, 707),
    'offroad': Rect.fromLTRB(1434, 278, 1961, 634),
  };

  @override
  Widget build(BuildContext context) {
    final showNative3D = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
    return Container(
      margin: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: const Color(0xff281c39),
        border: Border.all(color: Colors.white70, width: 2),
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    profile.name.toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white10,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    profile.category.toUpperCase(),
                    style: const TextStyle(
                      color: _turquoise,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: showNative3D
                ? UiKitView(
                    key: ValueKey('rally-showroom-${profile.id}'),
                    viewType: 'drivebot/rally_showroom',
                    creationParams: <String, Object>{'vehicleID': profile.id},
                    creationParamsCodec: const StandardMessageCodec(),
                  )
                : _fallbackPreview(),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: const BoxDecoration(
              color: Color(0x660b1014),
              border: Border(top: BorderSide(color: Colors.white12)),
            ),
            child: isPreviewUnowned
                ? Row(
                    children: [
                      Expanded(
                        child: Text(
                          '\$ ${profile.price}  •  ${profile.topSpeed} TEMPO',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      FilledButton(
                        key: Key('buy-vehicle-${profile.id}'),
                        onPressed: onBuy,
                        style: FilledButton.styleFrom(
                          backgroundColor: _pink,
                          foregroundColor: const Color(0xff251021),
                          minimumSize: const Size(0, 34),
                        ),
                        child: const Text(
                          'KAUFEN',
                          style: TextStyle(fontWeight: FontWeight.w900),
                        ),
                      ),
                    ],
                  )
                : Text(
                    vehicle == null
                        ? '${profile.topSpeed} TEMPO'
                        : '${vehicle!.damagePercent}% SCHADEN  •  '
                              '${vehicle!.engineStage == 0 ? 'SERIE' : 'MOTOR S${vehicle!.engineStage}'}  •  '
                              '${vehicle!.paint.toUpperCase()}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white70),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _fallbackPreview() {
    final crop = _cardCrops[profile.id];
    if (crop != null) {
      return Padding(
        key: ValueKey('rally-showroom-fallback-${profile.id}'),
        padding: const EdgeInsets.all(8),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: FittedBox(
            fit: BoxFit.contain,
            child: SizedBox(
              width: crop.width,
              height: crop.height,
              child: ClipRect(
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      left: -crop.left,
                      top: -crop.top,
                      width: 1961,
                      height: 802,
                      child: Image.asset(
                        'assets/showroom/sunset.jpg',
                        fit: BoxFit.fill,
                        excludeFromSemantics: true,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    return Container(
      key: ValueKey('rally-showroom-fallback-${profile.id}'),
      margin: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff233342), Color(0xff141c24)],
        ),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _turquoise.withValues(alpha: 0.4)),
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.threed_rotation, size: 44, color: _turquoise),
            const SizedBox(height: 8),
            Text(
              profile.name,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${profile.category}  •  ${profile.topSpeed} TEMPO',
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

/// Printed dots and diagonal stripes behind the controls, outside the 3D view.
class _WorkshopPrint extends CustomPainter {
  const _WorkshopPrint();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xff321b42);
    canvas.drawPath(
      Path()
        ..moveTo(0, 0)
        ..lineTo(size.width * 0.68, 0)
        ..lineTo(size.width * 0.35, size.height)
        ..lineTo(0, size.height)
        ..close(),
      paint,
    );
    paint.color = const Color(0x35ff87bf);
    for (double y = 4; y < size.height; y += 10) {
      for (double x = 4; x < size.width * 0.35; x += 10) {
        canvas.drawCircle(Offset(x, y), 1.6 * (1 - x / size.width), paint);
      }
    }
    paint.strokeWidth = 5;
    for (int i = 0; i < 3; i++) {
      final x = size.width * 0.68 + i * 10;
      paint.color = i == 2 ? const Color(0xff40ffca) : const Color(0xffff4ca6);
      canvas.drawLine(
        Offset(x, 0),
        Offset(x - size.width * 0.33, size.height),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_WorkshopPrint oldDelegate) => false;
}
