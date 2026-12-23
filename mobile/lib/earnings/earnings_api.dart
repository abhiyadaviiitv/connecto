import 'dart:convert';

import 'package:http/http.dart' as http;

import '../auth/auth_client.dart';
import '../auth/native_providers.dart';
import 'mock_earnings_api.dart';

typedef PayoutMethod = ({
  String id,
  String label,
  String status,
  bool selectable,
});

typedef EarningsData = ({
  int availablePaise,
  int heldPaise,
  List<WithdrawalRequest> requests,
  List<PayoutMethod> payoutAccounts,
  List<({String reason, int amountPaise})> entries,
});

class EarningsApi {
  EarningsApi(this._http);
  final http.Client _http;

  Future<Map<String, dynamic>> _send({
    Map<String, Object>? body,
    String? key,
    String path = '/api/host/earnings',
  }) async {
    final auth = await NativeProviders.auth();
    final token = await auth.currentUser?.getIdToken();
    if (token == null) throw StateError('Sign in to manage host earnings.');
    final uri = AuthClient.endpoint(path);
    final headers = {
      'Authorization': 'Bearer $token',
      if (body != null) 'Content-Type': 'application/json',
      if (key != null) 'Idempotency-Key': key,
    };
    try {
      final response =
          await (body == null
                  ? _http.get(uri, headers: headers)
                  : _http.post(uri, headers: headers, body: jsonEncode(body)))
              .timeout(const Duration(seconds: 12));
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final error = data['error'] as Map<String, dynamic>?;
        throw StateError(
          error?['message'] as String? ??
              'Could not complete the earnings request.',
        );
      }
      return data;
    } on StateError {
      rethrow;
    } catch (_) {
      throw StateError('Could not reach the earnings service. Try again.');
    }
  }

  WithdrawalRequest _request(Map<String, dynamic> row) => (
    amountPaise: row['amountPaise'] as int,
    requestedAt: DateTime.parse(row['createdAt'] as String).toLocal(),
    paid: row['status'] == 'paid',
    status: row['status'] as String,
  );

  Future<EarningsData> load() async {
    final data = await _send();
    return (
      availablePaise: data['availablePaise'] as int,
      heldPaise: data['heldPaise'] as int,
      requests: (data['withdrawals'] as List)
          .cast<Map<String, dynamic>>()
          .map(_request)
          .toList(),
      payoutAccounts: (data['payoutAccounts'] as List)
          .cast<Map<String, dynamic>>()
          .map(_payout)
          .toList(),
      entries: (data['entries'] as List)
          .cast<Map<String, dynamic>>()
          .where((row) => row['reason'] == 'session_credit')
          .map(
            (row) => (
              reason: 'Session earnings',
              amountPaise: row['availableDeltaPaise'] as int,
            ),
          )
          .toList(),
    );
  }

  PayoutMethod _payout(Map<String, dynamic> row, {bool manual = false}) {
    final status = (row['status'] as String?) ?? 'approved';
    return (
      id: row['id'] as String,
      label: row['maskedLabel'] as String,
      status: status,
      selectable:
          status == 'approved' ||
          (status == 'pending' && (manual || row['provider'] == 'manual')),
    );
  }

  Future<PayoutMethod> savePayoutMethod(Map<String, Object> details) async =>
      _payout(
        await _send(path: '/api/host/payout-methods', body: details),
        manual: true,
      );

  Future<WithdrawalRequest> requestWithdrawal({
    required String operation,
    required int amountPaise,
    required String payoutId,
  }) async => _request(
    await _send(
      key: operation,
      body: {'amountPaise': amountPaise, 'payoutAccountId': payoutId},
    ),
  );
}
