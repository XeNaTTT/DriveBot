import 'dart:math' as math;

enum RallyRewardReason {
  race,
  stuntCombo,
  personalRecord,
  policeEscape,
  buildingDiscovery,
  mission,
  worldEvent,
  vehicleSale,
  stolenVehicleClaim,
  garageUpgrade,
  repair,
  manual,
}

class RallyEconomyConfiguration {
  const RallyEconomyConfiguration({
    this.startingCash = 1500,
    this.raceRewards = const [1500, 750, 400, 200, 100],
    this.stuntDollarPerPoints = 10,
    this.stuntComboCap = 1000,
    this.personalRecordBonus = 500,
    this.policeEscapeRewards = const [0, 250, 500, 1000, 1750, 2500],
    this.buildingDiscoveryReward = 100,
  });

  final int startingCash;
  final List<int> raceRewards;
  final int stuntDollarPerPoints;
  final int stuntComboCap;
  final int personalRecordBonus;
  final List<int> policeEscapeRewards;
  final int buildingDiscoveryReward;

  int raceReward(int place) {
    if (place < 1 || place > raceRewards.length) return 0;
    return raceRewards[place - 1];
  }

  int stuntReward(int securedPoints) => math.min(
    stuntComboCap,
    math.max(0, securedPoints ~/ stuntDollarPerPoints),
  );

  int policeEscapeReward(int stars) {
    if (stars < 1 || stars >= policeEscapeRewards.length) return 0;
    return policeEscapeRewards[stars];
  }
}

class RallyTransaction {
  const RallyTransaction({
    required this.id,
    required this.amount,
    required this.reason,
    required this.createdAt,
    required this.resultingBalance,
  });

  final String id;
  final int amount;
  final RallyRewardReason reason;
  final DateTime createdAt;
  final int resultingBalance;

  Map<String, Object?> toJson() => {
    'id': id,
    'amount': amount,
    'reason': reason.name,
    'createdAt': createdAt.toIso8601String(),
    'resultingBalance': resultingBalance,
  };

  factory RallyTransaction.fromJson(Map<String, Object?> json) =>
      RallyTransaction(
        id: json['id']! as String,
        amount: json['amount']! as int,
        reason: RallyRewardReason.values.byName(json['reason']! as String),
        createdAt: DateTime.parse(json['createdAt']! as String),
        resultingBalance: json['resultingBalance']! as int,
      );
}

class RallyWallet {
  RallyWallet({required int balance, List<RallyTransaction>? history})
    : _balance = math.max(0, balance),
      _history = List<RallyTransaction>.from(history ?? const []);

  int _balance;
  final List<RallyTransaction> _history;

  int get balance => _balance;
  List<RallyTransaction> get history => List.unmodifiable(_history);

  bool canSpend(int amount) => amount >= 0 && amount <= _balance;

  RallyTransaction? debit({
    required String id,
    required int amount,
    required RallyRewardReason reason,
  }) {
    if (amount <= 0 || !canSpend(amount)) return null;
    _balance -= amount;
    final transaction = RallyTransaction(
      id: id,
      amount: -amount,
      reason: reason,
      createdAt: DateTime.now(),
      resultingBalance: _balance,
    );
    _record(transaction);
    return transaction;
  }

  RallyTransaction credit({
    required String id,
    required int amount,
    required RallyRewardReason reason,
  }) {
    if (amount <= 0) {
      throw ArgumentError.value(amount, 'amount', 'Amount must be positive');
    }
    _balance += amount;
    final transaction = RallyTransaction(
      id: id,
      amount: amount,
      reason: reason,
      createdAt: DateTime.now(),
      resultingBalance: _balance,
    );
    _record(transaction);
    return transaction;
  }

  void _record(RallyTransaction transaction) {
    _history.insert(0, transaction);
    if (_history.length > 100) _history.removeRange(100, _history.length);
  }
}

class RallyEconomy {
  RallyEconomy({
    RallyEconomyConfiguration configuration = const RallyEconomyConfiguration(),
    required RallyWallet wallet,
  }) : config = configuration,
       _wallet = wallet,
       _paidRewards = <String>{};

  final RallyEconomyConfiguration config;
  final RallyWallet _wallet;
  final Set<String> _paidRewards;

  int get balance => _wallet.balance;
  List<RallyTransaction> get history => _wallet.history;

  bool awardOnce({
    required String rewardId,
    required int amount,
    required RallyRewardReason reason,
  }) {
    if (amount <= 0 || !_paidRewards.add(rewardId)) return false;
    _wallet.credit(id: rewardId, amount: amount, reason: reason);
    return true;
  }

  RallyTransaction? spend({
    required String transactionId,
    required int amount,
    required RallyRewardReason reason,
  }) => _wallet.debit(id: transactionId, amount: amount, reason: reason);

  bool wasPaid(String rewardId) => _paidRewards.contains(rewardId);
  void restorePaidRewards(Iterable<String> ids) => _paidRewards.addAll(ids);
}
