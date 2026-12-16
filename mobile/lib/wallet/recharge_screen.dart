import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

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
      bonus = json['bonusPaise'] as int;

  final String id, label;
  final int price, credit, bonus;

  Map<String, Object> get request => {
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
  final _keys = <String, String>{};

  Future<
    ({
      int paid,
      int promo,
      int total,
      List<_RechargePackage> packages,
      bool sandbox,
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
      sandbox: data[1]['sandboxEnabled'] as bool,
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

  Future<void> _order(_RechargePackage package) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Create sandbox order?'),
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
              child: const Text('Create test order'),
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
      setState(() => _orderResult = order);
    } catch (error) {
      if (mounted)
        setState(
          () => _error = error is SignInFailure
              ? error.message
              : 'Could not confirm the test order. Try the same package again.',
        );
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
    if (widget.client == null) _http.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Wallet'),
      actions: [
        IconButton(
          onPressed: _busy ? null : _refresh,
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
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                _inr(data.total),
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              Text('Paid ${_inr(data.paid)} · Bonus ${_inr(data.promo)}'),
              const SizedBox(height: 24),
              Text(
                'Recharge packages',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (!data.sandbox)
                const Text('Sandbox order creation is unavailable.'),
              if (data.packages.isEmpty)
                const Text('No recharge packages are available.'),
              if (_busy) const LinearProgressIndicator(),

              if (order != null)
                Text('Test order ${order['status']}\n${order['id']}'),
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
              for (final package in data.packages)
                Card(
                  child: ListTile(
                    title: Text(package.label),
                    subtitle: Text(
                      'Wallet credit ${_inr(package.credit)}'
                      '${package.bonus > 0 ? ' + ${_inr(package.bonus)} bonus' : ''}',
                    ),
                    trailing: Text(_inr(package.price)),
                    onTap: _busy || pending || !data.sandbox
                        ? null
                        : () => _order(package),
                  ),
                ),
            ],
          );
        },
      ),
    ),
  );
}
