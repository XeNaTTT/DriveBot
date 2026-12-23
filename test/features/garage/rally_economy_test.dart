import 'package:driveassistant_ar/features/garage/domain/rally_economy.dart';
import 'package:driveassistant_ar/features/garage/domain/rally_garage.dart';
import 'package:driveassistant_ar/features/garage/domain/owned_vehicle.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Rally economy', () {
    test('new player starts with 1500 dollars', () {
      final economy = RallyEconomy(wallet: RallyWallet(balance: 1500));
      expect(economy.balance, 1500);
    });

    test('race and stunt rewards are paid once', () {
      final economy = RallyEconomy(wallet: RallyWallet(balance: 1500));
      expect(
        economy.awardOnce(
          rewardId: 'race-1',
          amount: economy.config.raceReward(1),
          reason: RallyRewardReason.race,
        ),
        isTrue,
      );
      expect(
        economy.awardOnce(
          rewardId: 'race-1',
          amount: economy.config.raceReward(1),
          reason: RallyRewardReason.race,
        ),
        isFalse,
      );
      expect(economy.balance, 3000);
      expect(economy.config.stuntReward(4321), 432);
      expect(economy.config.stuntReward(14321), economy.config.stuntComboCap);
    });

    test('purchases cannot create negative balances', () {
      final economy = RallyEconomy(wallet: RallyWallet(balance: 100));
      expect(
        economy.spend(
          transactionId: 'too-expensive',
          amount: 101,
          reason: RallyRewardReason.manual,
        ),
        isNull,
      );
      expect(economy.balance, 100);
    });

    test('last vehicle cannot be sold and garage capacity can grow', () {
      final vehicle = OwnedVehicle(
        ownershipId: 'starter',
        profileId: 'compact',
        purchasePrice: 5000,
        purchasedAt: DateTime(2026),
      );
      final garage = RallyGarageState(
        vehicles: [vehicle],
        capacity: 3,
        activeOwnershipId: 'starter',
      );
      expect(garage.canSell('starter'), isFalse);
      expect(RallyGarageState.garageCapacityExtensions[6], 10000);
    });

    test('garage repair reduces damage and never creates negative cost', () {
      final vehicle = OwnedVehicle(
        ownershipId: 'starter',
        profileId: 'compact',
        purchasePrice: 10000,
        purchasedAt: DateTime(2026),
        damagePercent: 40,
      );
      final garage = RallyGarageState(
        vehicles: [vehicle],
        capacity: 3,
        activeOwnershipId: 'starter',
      );
      expect(garage.repairCost(vehicle), 600);
      expect(
        garage.emergencyRepair('starter').vehicles.first.damagePercent,
        30,
      );
    });

    test('mission and world event rewards pay once and serialize cleanly', () {
      final economy = RallyEconomy(wallet: RallyWallet(balance: 1500));
      expect(
        economy.awardOnce(
          rewardId: 'mission-maya-1',
          amount: 1000,
          reason: RallyRewardReason.mission,
        ),
        isTrue,
      );
      expect(
        economy.awardOnce(
          rewardId: 'mission-maya-1',
          amount: 1000,
          reason: RallyRewardReason.mission,
        ),
        isFalse,
      );
      expect(
        economy.awardOnce(
          rewardId: 'event-cargo-1',
          amount: 350,
          reason: RallyRewardReason.worldEvent,
        ),
        isTrue,
      );
      expect(economy.balance, 2850);
      final encoded = economy.history.first.toJson();
      final decoded = RallyTransaction.fromJson(encoded);
      expect(decoded.reason, RallyRewardReason.worldEvent);
      expect(decoded.amount, 350);
    });
  });
}
