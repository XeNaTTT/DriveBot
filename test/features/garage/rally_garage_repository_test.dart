import 'dart:convert';

import 'package:driveassistant_ar/features/garage/data/rally_garage_repository.dart';
import 'package:driveassistant_ar/features/garage/domain/rally_economy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'garage economy survives a reload and starts a new player at 1500 with 3 starters',
    () async {
      SharedPreferences.setMockInitialValues({});
      final repository = SharedPreferencesRallyGarageRepository();
      final initial = await repository.load();
      expect(initial.wallet.balance, 1500);
      expect(initial.garage.vehicles, hasLength(3));
      expect(
        initial.garage.vehicles.map((v) => v.profileId).toSet(),
        equals({'sport', 'compact', 'offroad'}),
      );

      final changed = RallyGarageSnapshot(
        wallet: RallyWallet(balance: 4321),
        garage: initial.garage,
        paidRewards: {'race-42'},
      );
      await repository.save(changed);

      final reloaded = await repository.load();
      expect(reloaded.wallet.balance, 4321);
      expect(reloaded.paidRewards, contains('race-42'));
      expect(reloaded.garage.vehicles, hasLength(3));
    },
  );

  test('legacy single-vehicle save gains missing default starters', () async {
    SharedPreferences.setMockInitialValues({
      SharedPreferencesRallyGarageRepository.storageKey: jsonEncode({
        'schemaVersion': 4,
        'wallet': {'balance': 2200, 'history': []},
        'garage': {
          'capacity': 3,
          'activeOwnershipId': 'starter-compact',
          'vehicles': [
            {
              'ownershipId': 'starter-compact',
              'profileId': 'compact',
              'purchasePrice': 5000,
              'purchasedAt': DateTime(2026).toIso8601String(),
            },
          ],
        },
        'paidRewards': [],
      }),
    });
    final repository = SharedPreferencesRallyGarageRepository();
    final loaded = await repository.load();
    expect(loaded.wallet.balance, 2200);
    expect(loaded.garage.vehicles, hasLength(3));
    expect(
      loaded.garage.vehicles.map((v) => v.profileId).toSet(),
      equals({'sport', 'compact', 'offroad'}),
    );
    expect(loaded.garage.capacity, greaterThanOrEqualTo(6));
  });
}
