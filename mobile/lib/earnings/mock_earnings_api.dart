typedef WithdrawalRequest = ({
  int amountPaise,
  DateTime requestedAt,
  bool paid,
});

class MockEarningsApi {
  static const minimumPaise = 50000;
  static const maximumPaise = 100000;

  int _availablePaise = 125075;
  final _requests = <WithdrawalRequest>[
    (
      amountPaise: 60000,
      requestedAt: DateTime.now().subtract(const Duration(days: 1)),
      paid: false,
    ),
    (
      amountPaise: 87550,
      requestedAt: DateTime.now().subtract(const Duration(days: 7)),
      paid: true,
    ),
  ];

  Future<({int availablePaise, List<WithdrawalRequest> requests})>
  load() async {
    return (
      availablePaise: _availablePaise,
      requests: List<WithdrawalRequest>.unmodifiable(_requests),
    );
  }

  Future<void> requestWithdrawal(int amountPaise) async {
    if (amountPaise < minimumPaise || amountPaise > maximumPaise) {
      throw ArgumentError.value(amountPaise, 'amountPaise');
    }
    if (amountPaise > _availablePaise) {
      throw StateError('The amount exceeds your available demo balance.');
    }
    _availablePaise -= amountPaise;
    _requests.insert(0, (
      amountPaise: amountPaise,
      requestedAt: DateTime.now(),
      paid: false,
    ));
  }
}
