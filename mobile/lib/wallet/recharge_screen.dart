import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:razorpay_flutter/razorpay_flutter.dart';

import '../auth/auth_client.dart';
import '../auth/native_providers.dart';

String _inr(int paise) =>
    '₹${paise ~/ 100}.${(paise % 100).toString().padLeft(2, '0')}';

class _RechargePackage {
  _RechargePackage.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      label = json['label'] as String,
      price = json['pricePaise'] as int,
      credit = json['creditPaise'] as int,
      bonus = json['bonusPaise'] as int,
      custom = false;

  _RechargePackage.custom(this.price)
    : id = 'custom',
      label = 'Custom amount',
      credit = price,
      bonus = 0,
      custom = true;

  final String id, label;
  final int price, credit, bonus;
  final bool custom;

  Map<String, Object> get request => custom
      ? {'amountPaise': price}
      : {
          'packageId': id,
          'pricePaise': price,
          'creditPaise': credit,
          'bonusPaise': bonus,
        };
}

class _WalletApi {
  _WalletApi(this.client, this.tokenProvider);
  final http.Client client;
  final Future<String?> Function() tokenProvider;

  Future<Map<String, dynamic>> request(
    String endpoint, {
    Map<String, Object>? payload,
    String? key,
  }) async {
    final token = await tokenProvider();
    if (token == null)
      throw const SignInFailure('Sign in again to use the wallet.');
    final headers = {'Authorization': 'Bearer $token'};
    final uri = AuthClient.endpoint('/api/wallet/$endpoint');
    final response =
        await (payload == null
                ? client.get(uri, headers: headers)
                : client.post(
                    uri,
                    headers: {
                      ...headers,
                      'Content-Type': 'application/json',
                      if (key != null) 'Idempotency-Key': key,
                    },
                    body: jsonEncode(payload),
                  ))
            .timeout(const Duration(seconds: 35));
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode >= 200 && response.statusCode < 300) return data;
    final error = data['error'];
    throw SignInFailure(
      error is Map && error['message'] is String
          ? error['message'] as String
          : 'Could not complete the wallet request.',
    );
  }
}

class RechargeScreen extends StatefulWidget {
  const RechargeScreen({super.key, this.client, this.tokenProvider});

  final http.Client? client;
  final Future<String?> Function()? tokenProvider;

  @override
  State<RechargeScreen> createState() => _RechargeScreenState();
}

class _RechargeScreenState extends State<RechargeScreen> {
  late final _http = widget.client ?? http.Client();
  late final _api = _WalletApi(_http, widget.tokenProvider ?? _firebaseToken);

  Future<String?> _firebaseToken() async {
    final firebase = await NativeProviders.auth();
    return firebase.currentUser?.getIdToken();
  }

  late var _data = _load();
  String? _error;
  Map<String, dynamic>? _orderResult;
  bool _busy = false;
  Razorpay? _checkout;
  String? _checkoutOrder;
  bool get _checkoutSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
  final _keys = <String, String>{};

  Future<
    ({
      int paid,
      int promo,
      int total,
      List<_RechargePackage> packages,
      bool sandbox,
      bool razorpay,
      List<Map<String, dynamic>> pendingOrders,
      Map<String, dynamic>? order,
    })
  >
  _load() async {
    final data = await Future.wait([
      _api.request('balance'),
      _api.request('recharge-packages'),
      _api.request('recharge-orders'),
    ]);
    return (
      paid: data[0]['paidPaise'] as int,
      promo: data[0]['promoPaise'] as int,
      total: data[0]['totalPaise'] as int,
      packages: (data[1]['packages'] as List)
          .cast<Map<String, dynamic>>()
          .map(_RechargePackage.fromJson)
          .toList(),
      sandbox: data[1]['sandboxEnabled'] == true,
      razorpay: data[1]['razorpayEnabled'] == true,
      pendingOrders: ((data[2]['pendingOrders'] as List?) ?? const [])
          .cast<Map<String, dynamic>>(),
      order: data[2]['order'] as Map<String, dynamic>?,
    );
  }

  String _requestKey() {
    final random = Random.secure();
    return List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  void _refresh() => setState(() {
    _orderResult = null;
    _error = null;
    _data = _load();
  });

  Future<void> _customAmount(List<Map<String, dynamic>> pending) async {
    final form = GlobalKey<FormState>();
    int? paise;
    final amount = await showDialog<int>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Custom recharge'),
        content: Form(
          key: form,
          child: TextFormField(
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Amount in INR'),
            validator: (input) {
              final match = RegExp(r'^(\d{1,13})(?:\.(\d{1,2}))?$')
                  .firstMatch(input?.trim() ?? '');
              if (match == null)
                return 'Enter a valid amount with up to two decimal places.';
              final rupees = int.parse(match[1]!);
              paise =
                  rupees * 100 + int.parse((match[2] ?? '').padRight(2, '0'));
              if (paise! < 100) return 'Enter at least INR 1.00.';
              return null;
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) Navigator.pop(dialog, paise);
            },
            child: const Text('Review amount'),
          ),
        ],
      ),
    );
    if (!mounted || amount == null) return;
    final existing = pending
        .where(
          (item) =>
              item['customAmount'] == true && item['amountPaise'] == amount,
        )
        .firstOrNull;
    if (existing == null) {
      await _order(_RechargePackage.custom(amount), razorpay: true);
    } else {
      await _verify(existing['id'] as String, resume: true);
    }
  }

  Future<void> _order(
    _RechargePackage package, {
    required bool razorpay,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(
            razorpay ? 'Confirm wallet recharge' : 'Create sandbox order?',
          ),
          content: Text(
            'Price ${_inr(package.price)}\nWallet credit ${_inr(package.credit)}\nBonus ${_inr(package.bonus)}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(razorpay ? 'Pay with Razorpay' : 'Create test order'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      final quoteKey = jsonEncode(package.request);
      final key = _keys.putIfAbsent(quoteKey, _requestKey);
      final order = await _api.request(
        'recharge-orders',
        payload: package.request,
        key: key,
      );
      if (!mounted) return;
      _keys.remove(quoteKey);
      setState(() {
        _orderResult = order;
        if (razorpay) _data = _load();
      });
      if (razorpay && order['status'] == 'pending') _openCheckout(order);
    } catch (error) {
      if (mounted)
        setState(
          () => _error = error is SignInFailure
              ? error.message
              : 'Could not create the recharge. Try the same package again.',
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _openCheckout(Map<String, dynamic> order) {
    final info = order['checkout'] as Map<String, dynamic>?;
    if (info == null || !_checkoutSupported) return;
    final checkout = _checkout ??= Razorpay()
      ..on(Razorpay.EVENT_PAYMENT_SUCCESS, _paymentSuccess)
      ..on(Razorpay.EVENT_PAYMENT_ERROR, _paymentFailed)
      ..on(Razorpay.EVENT_EXTERNAL_WALLET, (_) => _paymentFailed(null));
    setState(() => _checkoutOrder = order['id'] as String);
    runZonedGuarded(
      () {
        checkout.open({
          'key': info['keyId'],
          'order_id': info['orderId'],
          'amount': order['amountPaise'],
          'currency': order['currency'],
          'name': 'Connecto',
          'description': 'Wallet recharge',
        });
      },
      (_, _) {
        if (!mounted || _checkoutOrder != order['id']) return;
        setState(() {
          _checkoutOrder = null;
          _error =
              'Could not open Razorpay. Check payment status and try again.';
        });
      },
    );
  }

  void _paymentSuccess(PaymentSuccessResponse result) {
    final id = _checkoutOrder;
    if (!mounted || id == null) return;
    setState(() => _checkoutOrder = null);
    final orderId = result.orderId;
    final paymentId = result.paymentId;
    final signature = result.signature;
    unawaited(
      _verify(
        id,
        proof: orderId != null && paymentId != null && signature != null
            ? {
                'razorpayOrderId': orderId,
                'razorpayPaymentId': paymentId,
                'razorpaySignature': signature,
              }
            : const {},
      ),
    );
  }

  void _paymentFailed(PaymentFailureResponse? _) {
    if (!mounted || _checkoutOrder == null) return;
    setState(() {
      _checkoutOrder = null;
      _error = 'Checkout closed. Check payment status before trying again.';
    });
  }

  Future<void> _verify(
    String id, {
    Map<String, Object> proof = const {},
    bool resume = false,
  }) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await _api.request(
        'recharge-orders/${Uri.encodeComponent(id)}/verify',
        payload: proof,
      );
      if (!mounted) return;
      setState(() {
        _orderResult = result;
        _data = _load();
        if (!resume && result['status'] == 'pending') {
          _error =
              'Payment is pending. Check again after Razorpay captures it.';
        }
      });
      if (resume && result['status'] == 'pending') _openCheckout(result);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is SignInFailure
              ? error.message
              : 'Could not verify payment. Use Check payment to retry.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _simulate(String outcome, String id) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await _api.request(
        'recharge-orders/${Uri.encodeComponent(id)}/simulate',
        payload: {'outcome': outcome},
      );
      if (!mounted) return;
      setState(() {
        _orderResult = result;
        _data = _load();
      });
    } catch (error) {
      if (mounted)
        setState(
          () => _error = error is SignInFailure
              ? error.message
              : 'Could not confirm the payment result. Try again.',
        );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _checkout?.clear();
    if (widget.client == null) _http.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Wallet'),
      actions: [
        IconButton(
          onPressed: _busy || _checkoutOrder != null ? null : _refresh,
          icon: const Icon(Icons.refresh),
          tooltip: 'Refresh wallet',
        ),
      ],
    ),
    body: SafeArea(
      child: FutureBuilder(
        future: _data,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = snapshot.data;
          if (data == null) {
            final error = snapshot.error;
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  error is SignInFailure
                      ? error.message
                      : 'Could not load the wallet. Tap Refresh to retry.',
                ),
              ),
            );
          }
          final order = _orderResult ?? data.order;
          final pending = order?['status'] == 'pending';
          final locked = _busy || _checkoutOrder != null;
          final canPay = data.razorpay && _checkoutSupported;
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Card(
                color: Theme.of(context).colorScheme.primaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Total available balance'),
                      const SizedBox(height: 4),
                      Text(
                        _inr(data.total),
                        style: Theme.of(context).textTheme.headlineMedium
                            ?.copyWith(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onPrimaryContainer,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 24,
                        runSpacing: 8,
                        children: [
                          Text('Paid balance: ${_inr(data.paid)}'),
                          Text('Bonus balance: ${_inr(data.promo)}'),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'Recharge packages',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (!data.sandbox && !canPay)
                const Text('Wallet recharge is unavailable on this device.'),
              if (data.packages.isEmpty)
                const Text('No recharge packages are available.'),
              if (_busy) const LinearProgressIndicator(),

              if (order != null)
                Text(
                  order['provider'] == 'razorpay'
                      ? 'Recharge ${order['status']}'
                      : 'Test order ${order['status']}\n${order['id']}',
                ),
              for (final item in data.pendingOrders)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    'Pending recharge · ${_inr(item['amountPaise'] as int)}',
                  ),
                  subtitle: Wrap(
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed: locked
                            ? null
                            : () => _verify(item['id'] as String),
                        child: const Text('Check payment'),
                      ),
                      if (canPay)
                        TextButton(
                          onPressed: locked
                              ? null
                              : () =>
                                    _verify(item['id'] as String, resume: true),
                          child: const Text('Continue payment'),
                        ),
                    ],
                  ),
                ),
              if (pending && data.sandbox)
                Wrap(
                  spacing: 8,
                  children: [
                    FilledButton(
                      onPressed: _busy
                          ? null
                          : () => _simulate('paid', order!['id'] as String),
                      child: const Text('Simulate success'),
                    ),
                    OutlinedButton(
                      onPressed: _busy
                          ? null
                          : () => _simulate('failed', order!['id'] as String),
                      child: const Text('Simulate failure'),
                    ),
                  ],
                ),
              if (_error case final error?) Text(error),
              if (canPay)
                OutlinedButton.icon(
                  onPressed: locked
                      ? null
                      : () => _customAmount(data.pendingOrders),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Custom amount'),
                ),
              for (final package in data.packages)
                Card(
                  child: ListTile(
                    title: Text(package.label),
                    subtitle: Text(
                      'Wallet credit ${_inr(package.credit)}'
                      '${package.bonus > 0 ? ' + ${_inr(package.bonus)} bonus' : ''}',
                    ),
                    trailing: Text(_inr(package.price)),
                    onTap: locked || (!canPay && (!data.sandbox || pending))
                        ? null
                        : () {
                            final existing = data.pendingOrders
                                .where(
                                  (item) =>
                                      item['customAmount'] != true &&
                                      item['packageId'] == package.id,
                                )
                                .firstOrNull;
                            if (canPay && existing != null) {
                              unawaited(
                                _verify(existing['id'] as String, resume: true),
                              );
                            } else {
                              unawaited(_order(package, razorpay: canPay));
                            }
                          },
                  ),
                ),
            ],
          );
        },
      ),
    ),
  );
}
