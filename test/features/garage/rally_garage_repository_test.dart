import 'package:driveassistant_ar/features/garage/data/rally_garage_repository.dart';
import 'package:driveassistant_ar/features/garage/domain/rally_economy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'garage economy survives a reload and starts a new player at 1500',
    () async {
      SharedPreferences.setMockInitialValues({});
      final repository = SharedPreferencesRallyGarageRepository();
      final initial = await repository.load();
      expect(initial.wallet.balance, 1500);
      expect(initial.garage.vehicles, hasLength(1));

      final changed = RallyGarageSnapshot(
        wallet: RallyWallet(balance: 4321),
        garage: initial.garage,
        paidRewards: {'race-42'},
      );
      await repository.save(changed);

      final reloaded = await repository.load();
      expect(reloaded.wallet.balance, 4321);
      expect(reloaded.paidRewards, contains('race-42'));
    },
  );
}
