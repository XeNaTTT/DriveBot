import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/rally_economy.dart';
import '../domain/rally_garage.dart';
import '../domain/owned_vehicle.dart';

abstract class RallyGarageRepository {
  Future<RallyGarageSnapshot> load();
  Future<void> save(RallyGarageSnapshot snapshot);
}

class RallyGarageSnapshot {
  const RallyGarageSnapshot({
    required this.wallet,
    required this.garage,
    required this.paidRewards,
  });

  final RallyWallet wallet;
  final RallyGarageState garage;
  final Set<String> paidRewards;

  Map<String, Object?> toJson() => {
    'schemaVersion': 4,
    'wallet': {
      'balance': wallet.balance,
      'history': wallet.history
          .map((transaction) => transaction.toJson())
          .toList(),
    },
    'garage': garage.toJson(),
    'paidRewards': paidRewards.toList(),
  };
}

class SharedPreferencesRallyGarageRepository implements RallyGarageRepository {
  SharedPreferencesRallyGarageRepository({SharedPreferences? preferences})
    : _preferences = preferences;

  static const storageKey = 'room_rallye.garage.economy.v4';
  final SharedPreferences? _preferences;

  @override
  Future<RallyGarageSnapshot> load() async {
    try {
      final preferences = _preferences ?? await SharedPreferences.getInstance();
      final raw = preferences.getString(storageKey);
      if (raw == null) return createInitial();
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final walletJson = Map<String, Object?>.from(json['wallet'] as Map);
      final historyRaw = walletJson['history'] as List? ?? const [];
      final history = historyRaw
          .whereType<Map>()
          .map(
            (rawTransaction) => RallyTransaction.fromJson(
              Map<String, Object?>.from(rawTransaction),
            ),
          )
          .toList(growable: false);
      final wallet = RallyWallet(
        balance: walletJson['balance'] as int? ?? 1500,
        history: history,
      );
      final garage = RallyGarageState.fromJson(
        Map<String, Object?>.from(json['garage'] as Map),
      );
      final paidRewards = (json['paidRewards'] as List? ?? const [])
          .cast<String>()
          .toSet();
      return RallyGarageSnapshot(
        wallet: wallet,
        garage: garage,
        paidRewards: paidRewards,
      );
    } on FormatException {
      return createInitial();
    } catch (_) {
      return createInitial();
    }
  }

  @override
  Future<void> save(RallyGarageSnapshot snapshot) async {
    final preferences = _preferences ?? await SharedPreferences.getInstance();
    final saved = await preferences.setString(
      storageKey,
      jsonEncode(snapshot.toJson()),
    );
    if (!saved) {
      throw StateError('Garage economy persistence failed');
    }
  }

  RallyGarageSnapshot createInitial() {
    final starter = OwnedVehicle(
      ownershipId: 'starter-compact',
      profileId: 'compact',
      purchasePrice: 5000,
      purchasedAt: DateTime.now(),
    );
    return RallyGarageSnapshot(
      wallet: RallyWallet(balance: 1500),
      garage: RallyGarageState(
        vehicles: [starter],
        capacity: 3,
        activeOwnershipId: starter.ownershipId,
      ),
      paidRewards: <String>{},
    );
  }
}
