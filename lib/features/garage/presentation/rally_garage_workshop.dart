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
  static const turquoise = Color(0xff18c8c5);
  static const pink = Color(0xffff4ca6);

  late final RallyGarageRepository _repository =
      widget.repository ?? SharedPreferencesRallyGarageRepository();
  RallyGarageSnapshot? _snapshot;
  String _category = 'MEINE AUTOS';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final snapshot = await _repository.load();
      if (!mounted) return;
      setState(() => _snapshot = snapshot);
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _snapshot = SharedPreferencesRallyGarageRepository()
            .createInitial(),
      );
    }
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

  void _openCategory(String category) => setState(() => _category = category);

  @override
  Widget build(BuildContext context) {
    if (_snapshot == null) {
      return const Scaffold(
        backgroundColor: Color(0xff10171e),
        body: Center(child: CircularProgressIndicator()),
      );
    }
    final vehicle = _vehicle;
    final profile = _profile;
    return Scaffold(
      key: const Key('rally-garage-workshop'),
      backgroundColor: const Color(0xff10171e),
      body: SafeArea(
        child: Column(
          children: [
            _header(profile.name),
            Expanded(
              child: Row(
                children: [
                  SizedBox(width: 132, child: _navigation()),
                  Expanded(
                    flex: 4,
                    child: Container(
                      margin: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xff1b252d),
                        border: Border.all(color: Colors.white12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            profile.name.toUpperCase(),
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.2,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Icon(
                            Icons.directions_car_filled,
                            size: 150,
                            color: vehicle.paint == 'Pink'
                                ? pink
                                : vehicle.paint == 'Türkis'
                                ? turquoise
                                : Colors.white,
                          ),
                          Text(
                            '${vehicle.damagePercent}% SCHADEN  •  '
                            '${vehicle.engineStage == 0 ? 'SERIE' : 'MOTOR S${vehicle.engineStage}'}',
                            style: const TextStyle(color: Colors.white70),
                          ),
                        ],
                      ),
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
            icon: const Icon(Icons.arrow_back, color: Colors.white),
          ),
          const Text(
            'RALLY CUSTOMS',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(width: 8),
          Text(vehicleName, style: const TextStyle(color: Colors.white54)),
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.black38,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: turquoise),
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
                    : Colors.transparent,
                side: BorderSide(
                  color: _category == entry ? turquoise : Colors.white24,
                ),
                minimumSize: const Size(0, 38),
                shape: const RoundedRectangleBorder(),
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
      return ListView(
        key: const Key('garage-vehicle-shop'),
        children: [
          for (final offer in rallyVehicleCatalog)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              title: Text(
                offer.name,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
              subtitle: Text(
                '${offer.category}  •  \$ ${offer.price}',
                style: const TextStyle(color: Colors.white60),
              ),
              trailing: Text(
                '${offer.topSpeed} TEMPO',
                style: const TextStyle(color: turquoise),
              ),
            ),
        ],
      );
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
    return _vehicleSummary(profile, vehicle);
  }

  Widget _vehicleSummary(RallyVehicleProfile profile, OwnedVehicle vehicle) {
    return ListView(
      padding: const EdgeInsets.all(8),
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
