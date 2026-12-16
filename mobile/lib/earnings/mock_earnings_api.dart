import '../design/money.dart';

typedef WithdrawalRequest = ({
  int amountPaise,
  DateTime requestedAt,
  bool paid,
  String status,
});

class MockEarningsApi {
  static const minimumPaise = 50000;
  static const maximumPaise = 100000;
  static const demoPayoutId = 'demo-bank';

  int _availablePaise = 125075;
  final _submitted = <Object, WithdrawalRequest>{};
  final _requests = <WithdrawalRequest>[
    (
      amountPaise: 60000,
      requestedAt: DateTime.now().subtract(const Duration(days: 1)),
      paid: false,
      status: 'pending',
    ),
    (
      amountPaise: 87550,
      requestedAt: DateTime.now().subtract(const Duration(days: 7)),
      paid: true,
      status: 'paid',
    ),
  ];

  Future<({int availablePaise, List<WithdrawalRequest> requests})>
  load() async {
    return (
      availablePaise: _availablePaise,
      requests: List<WithdrawalRequest>.unmodifiable(_requests),
    );
  }

  String? amountError(int amountPaise) {
    if (amountPaise < minimumPaise) {
      return 'Minimum demo withdrawal is ${formatPaise(minimumPaise)}.';
    }
    if (amountPaise > maximumPaise) {
      return 'Maximum demo withdrawal is ${formatPaise(maximumPaise)}.';
    }
    if (amountPaise > _availablePaise) {
      return 'Enter an amount within your available balance.';
    }
    return null;
  }

  Future<WithdrawalRequest> requestWithdrawal({
    required Object operation,
    required int amountPaise,
    required String payoutId,
  }) async {
    if (payoutId != demoPayoutId) {
      throw StateError('Select the demo payout method.');
    }
    final existing = _submitted[operation];
    if (existing != null) {
      if (existing.amountPaise != amountPaise) {
        throw StateError(
          'This request was already submitted with a different amount.',
        );
      }
      return existing;
    }
    final error = amountError(amountPaise);
    if (error != null) throw StateError(error);
    final request = (
      amountPaise: amountPaise,
      requestedAt: DateTime.now(),
      paid: false,
      status: 'pending',
    );
    _availablePaise -= amountPaise;
    _requests.insert(0, request);
    _submitted[operation] = request;
    return request;
  }
}
