import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:razorpay_flutter/razorpay_flutter.dart';

import '../auth/auth_client.dart';
import '../auth/native_providers.dart';

import '../design/customer_activity.dart';
import '../design/money.dart';
import '../profile/profile_transactions.dart';
import 'payment_review.dart';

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
  const RechargeScreen({
    super.key,
    this.client,
    this.tokenProvider,
    this.onDiscover,
    this.showBack = true,
  });

  final VoidCallback? onDiscover;
  final bool showBack;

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
  String? _paymentProgress;
  bool get _busy => _paymentProgress != null;
  String? _selectedPackage;
  Razorpay? _checkout;
  String? _checkoutOrder;
  bool get _checkoutSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
  final _keys = <String, String>{};
  final _shownBonuses = <String>{};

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

  Future<void> _refresh() async {
    if (_busy || _checkoutOrder != null) return;
    final next = _load();
    setState(() {
      _orderResult = null;
      _error = null;
      _data = next;
    });
    await next.then<void>((_) {}, onError: (Object _) {});
  }

  Future<void> _pay(
    _RechargePackage package,
    List<Map<String, dynamic>> pending, {
    required bool razorpay,
  }) async {
    final existing = pending
        .where(
          (item) =>
              item['customAmount'] != true && item['packageId'] == package.id,
        )
        .firstOrNull;
    await _order(
      package,
      razorpay: razorpay,
      pendingId: existing?['id'] as String?,
    );
  }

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
    await _order(
      _RechargePackage.custom(amount),
      razorpay: true,
      pendingId: existing?['id'] as String?,
    );
  }

  Future<void> _order(
    _RechargePackage package, {
    required bool razorpay,
    String? pendingId,
  }) async {
    if (_busy) return;
    setState(() {
      _paymentProgress = 'Creating order…';
      _error = null;
    });
    try {
      final method = razorpay
          ? await Navigator.of(context).push<RechargeMethod>(
              MaterialPageRoute(
                builder: (_) => PaymentReview(
                  price: package.price,
                  credit: package.credit,
                  bonus: package.bonus,
                ),
              ),
            )
          : null;
      if (!mounted || (razorpay && method == null)) return;
      final confirmed =
          razorpay ||
          (await showDialog<bool>(
                context: context,
                builder: (dialog) => AlertDialog(
                  title: const Text('Create sandbox order?'),
                  content: Text(
                    'Price ${formatPaise(package.price)}\nWallet credit ${formatPaise(package.credit + package.bonus)}\nBonus ${formatPaise(package.bonus)}',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialog, false),
                      child: const Text('Cancel'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(dialog, true),
                      child: const Text('Create test order'),
                    ),
                  ],
                ),
              ) ??
              false);
      if (!confirmed || !mounted) return;
      if (razorpay && pendingId != null) {
        await _verify(pendingId, resume: true, method: method);
        return;
      }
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
      if (razorpay && order['status'] == 'pending')
        _openCheckout(order, method: method);
    } catch (error) {
      if (mounted)
        setState(
          () => _error = error is SignInFailure
              ? error.message
              : 'Could not create the recharge. Try the same package again.',
        );
    } finally {
      if (mounted) setState(() => _paymentProgress = null);
    }
  }

  void _openCheckout(Map<String, dynamic> order, {RechargeMethod? method}) {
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
          'name': 'Guftagu',
          'description': 'Wallet recharge',
          'theme': {'color': '#087A70'},
          if (method != null)
            'config': {
              'display': {
                'blocks': {
                  'selected': {
                    'name': method.label,
                    'instruments': [
                      {
                        'method': method.method,
                        if (method.flow != null) 'flows': [method.flow],
                      },
                    ],
                  },
                },
                'sequence': ['block.selected'],
                'preferences': {'show_default_blocks': false},
              },
            },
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

  void _paymentFailed(PaymentFailureResponse? result) {
    if (!mounted || _checkoutOrder == null) return;
    setState(() {
      _checkoutOrder = null;
      _error = result?.code == Razorpay.PAYMENT_CANCELLED
          ? 'Checkout cancelled. Check payment status before trying again.'
          : 'Checkout failed. Check payment status before trying again.';
      _data = _load();
    });
  }

  Future<void> _verify(
    String id, {
    Map<String, Object> proof = const {},
    bool resume = false,
    RechargeMethod? method,
  }) async {
    setState(() {
      _paymentProgress = 'Verifying payment…';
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
      if (resume && result['status'] == 'pending')
        _openCheckout(result, method: method);
      final bonus = result['bonusPaise'];
      if (result['status'] == 'paid' && bonus is int && bonus > 0) {
        if (_shownBonuses.add(id) && ModalRoute.isCurrentOf(context) == true) {
          await showDialog<void>(
            context: context,
            builder: (dialog) => AlertDialog(
              title: const Text('Bonus credited', textAlign: TextAlign.center),
              content: Text(
                formatPaise(bonus),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Color(0xFF1A673D),
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                ),
              ),
              actionsAlignment: MainAxisAlignment.center,
              actions: [
                FilledButton(
                  style: activityButtonStyle,
                  onPressed: () => Navigator.pop(dialog),
                  child: const Text('Okay'),
                ),
              ],
            ),
          );
        }
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is SignInFailure
              ? error.message
              : 'Could not verify payment. Use Check payment to retry.',
        );
      }
    } finally {
      if (mounted) setState(() => _paymentProgress = null);
    }
  }

  Future<void> _simulate(String outcome, String id) async {
    if (_busy) return;
    setState(() {
      _paymentProgress = 'Updating test payment…';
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
      if (mounted) setState(() => _paymentProgress = null);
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
    appBar: activityAppBar(
      'Wallet',
      onBack: widget.showBack ? null : widget.onDiscover,
      actions: [
        TextButton.icon(
          onPressed: () => Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (_) =>
                  ProfileTransactions(onDiscover: widget.onDiscover),
            ),
          ),
          icon: const Icon(Icons.swap_vert, size: 18),
          label: const Text('Transactions'),
        ),
      ],
    ),
    body: FutureBuilder(
      future: _data,
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (data == null) {
          return ActivityFeed(
            refresh: _refresh,
            empty: snapshot.connectionState == ConnectionState.waiting
                ? const CircularProgressIndicator()
                : Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          snapshot.error is SignInFailure
                              ? (snapshot.error as SignInFailure).message
                              : 'Could not load the wallet.',
                        ),
                        TextButton(
                          onPressed: _refresh,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
            children: const [],
          );
        }
        final order = _orderResult ?? data.order;
        final pending = order?['status'] == 'pending';
        final updating = snapshot.connectionState == ConnectionState.waiting;
        final locked = updating || _busy || _checkoutOrder != null;
        final canPay = data.razorpay && _checkoutSupported;
        final available = canPay || (data.sandbox && !pending);
        final selected = data.packages
            .where((item) => item.id == _selectedPackage)
            .firstOrNull;
        return Column(
          children: [
            Expanded(
              child: ActivityFeed(
                refresh: _refresh,
                children: [
                  Card(
                    color: Colors.white,
                    child: ListTile(
                      title: const Text('My Balance'),
                      subtitle: Text(
                        'Paid ${formatPaise(data.paid)} · Bonus ${formatPaise(data.promo)}',
                      ),
                      trailing: Text(
                        formatPaise(data.total),
                        style: const TextStyle(
                          color: activityBlue,
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                        ),
                      ),
                    ),
                  ),
                  if (updating || _busy) const LinearProgressIndicator(),
                  if (_checkoutOrder != null)
                    const Text('Payment checkout is open.'),
                  if (order != null)
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        order['provider'] == 'razorpay'
                            ? 'Recharge ${order['status']}'
                            : 'Test order ${order['status']}\n${order['id']}',
                      ),
                    ),
                  for (final item in data.pendingOrders)
                    Card(
                      color: Colors.white,
                      child: ListTile(
                        title: Text(
                          'Pending recharge · ${formatPaise(item['amountPaise'] as int)}',
                        ),
                        subtitle: Wrap(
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
                                    : () => _verify(
                                        item['id'] as String,
                                        resume: true,
                                      ),
                                child: const Text('Continue payment'),
                              ),
                          ],
                        ),
                      ),
                    ),
                  if (pending && data.sandbox)
                    Wrap(
                      spacing: 8,
                      children: [
                        FilledButton(
                          onPressed: locked
                              ? null
                              : () => _simulate('paid', order!['id'] as String),
                          child: const Text('Simulate success'),
                        ),
                        OutlinedButton(
                          onPressed: locked
                              ? null
                              : () =>
                                    _simulate('failed', order!['id'] as String),
                          child: const Text('Simulate failure'),
                        ),
                      ],
                    ),
                  if (_error case final error?)
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        error,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
                    child: Text(
                      'Add Balance to Wallet',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  if (!data.sandbox && !canPay)
                    Text(
                      data.razorpay
                          ? 'Open Guftagu on Android or iOS to use checkout.'
                          : 'Recharge is currently unavailable.',
                    ),
                  if (data.packages.isEmpty)
                    const Text('No recharge packages are available.'),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final width = (constraints.maxWidth - 10) / 2;
                      return Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          for (final package in data.packages)
                            SizedBox(
                              width: width,
                              child: _packageCard(package, locked),
                            ),
                        ],
                      );
                    },
                  ),
                  if (canPay)
                    TextButton.icon(
                      onPressed: locked
                          ? null
                          : () => _customAmount(data.pendingOrders),
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('Custom amount'),
                    ),
                  if (canPay)
                    const Padding(
                      padding: EdgeInsets.all(14),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.lock_outline, size: 18),
                          SizedBox(width: 8),
                          Flexible(child: Text('Checkout by Razorpay')),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            Material(
              color: Colors.white,
              child: SafeArea(
                top: false,
                minimum: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 568),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (selected != null)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              'Total credit ${formatPaise(selected.credit + selected.bonus)}'
                              '${selected.bonus > 0 ? ' · ${formatPaise(selected.bonus)} bonus' : ''}',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        FilledButton(
                          style: activityButtonStyle,
                          onPressed: locked || !available || selected == null
                              ? null
                              : () => _pay(
                                  selected,
                                  data.pendingOrders,
                                  razorpay: canPay,
                                ),
                          child: Text(
                            _checkoutOrder != null
                                ? 'Checkout open'
                                : _paymentProgress ?? 'Add Balance',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    ),
  );

  Widget _packageCard(_RechargePackage package, bool locked) {
    final selected = _selectedPackage == package.id;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(15),
      side: BorderSide(
        color: selected ? activityBlue : Colors.transparent,
        width: 1.5,
      ),
    );
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: Colors.white,
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: locked
              ? null
              : () => setState(() => _selectedPackage = package.id),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  formatPaise(package.price),
                  style: const TextStyle(
                    color: activityBlue,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  package.label,
                  style: const TextStyle(color: activityMuted),
                ),
                if (package.bonus > 0)
                  Text(
                    '+${(100 * package.bonus / package.price).toStringAsFixed(package.bonus * 100 % package.price == 0 ? 0 : 1)}% extra',
                    style: const TextStyle(color: Color(0xFF1A673D)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
