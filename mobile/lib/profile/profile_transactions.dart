import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../auth/auth_client.dart';
import '../auth/native_providers.dart';
import '../design/money.dart';
import '../design/customer_activity.dart';

import 'package:url_launcher/url_launcher.dart';

class ProfileTransactions extends StatefulWidget {
  const ProfileTransactions({super.key, this.onDiscover});

  final VoidCallback? onDiscover;

  @override
  State<ProfileTransactions> createState() => _ProfileTransactionsState();
}

class _ProfileTransactionsState extends State<ProfileTransactions> {
  final _http = http.Client();
  List<Map<String, dynamic>> _entries = [];
  String? _cursor;
  bool _loading = false;
  String? _error;
  static const _support = String.fromEnvironment('CONNECTO_SUPPORT_EMAIL');

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool more = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final token = await (await NativeProviders.auth()).currentUser
          ?.getIdToken();
      if (token == null) throw const SignInFailure('Sign in again.');
      final response = await _http
          .get(
            AuthClient.endpoint(
              '/api/account/transactions',
              query: more ? {'after': _cursor!} : null,
            ),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 12));
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw const SignInFailure('Sign in again to view transactions.');
      }
      if (response.statusCode != 200) throw const FormatException();
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final entries = (data['transactions'] as List)
          .cast<Map<String, dynamic>>();
      if (!mounted) return;
      setState(() {
        _entries = more ? [..._entries, ...entries] : entries;
        _cursor = data['nextCursor'] as String?;
      });
    } catch (error) {
      if (mounted)
        setState(
          () => _error = error is SignInFailure
              ? error.message
              : 'Could not load transactions.',
        );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _http.close();
    super.dispose();
  }

  Future<void> _contactSupport() async {
    try {
      if (await launchUrl(Uri(scheme: 'mailto', path: _support))) return;
    } catch (_) {}
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open your email app.')),
      );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: activityAppBar(
      'Transactions',
      actions: [
        if (_support.isNotEmpty)
          IconButton(
            onPressed: _contactSupport,
            tooltip: 'Contact support',
            icon: const Icon(Icons.support_agent_outlined),
          ),
      ],
    ),
    body: ActivityFeed(
      refresh: _load,
      empty: _entries.isEmpty && _error == null && !_loading
          ? EmptyActivity(
              icon: Icons.swap_vert,
              title: 'No transactions found.',
              subtitle: 'Connect with experts to start your journey',
              onDiscover: widget.onDiscover,
            )
          : null,
      children: [
        if (_loading) const LinearProgressIndicator(),
        for (final entry in _entries) _tile(context, entry),
        if (_error case final error?)
          Card(
            child: ListTile(
              title: Text(error),
              trailing: TextButton(
                onPressed: _load,
                child: const Text('Retry'),
              ),
            ),
          ),
        if (_cursor != null && !_loading)
          TextButton(
            onPressed: () => _load(more: true),
            child: const Text('Load more'),
          ),
      ],
    ),
  );

  Widget _tile(BuildContext context, Map<String, dynamic> entry) {
    final date = MaterialLocalizations.of(context);
    final time = DateTime.parse(entry['createdAt'] as String).toLocal();
    final status = entry['status'];
    final isOrder = status != null;
    final amount = _amount(entry);
    final tone = switch (status) {
      'failed' => Theme.of(context).colorScheme.error,
      'pending' => const Color(0xFF8A5200),
      _ => amount.startsWith('+') ? const Color(0xFF1A673D) : activityInk,
    };
    return Card(
      color: Colors.white,
      child: ListTile(
        leading: Icon(
          isOrder
              ? Icons.payments_outlined
              : amount.startsWith('-')
              ? Icons.arrow_upward
              : Icons.arrow_downward,
          color: tone,
        ),
        title: Text(switch (entry['reason']) {
          'recharge' => 'Recharge',
          'session_charge' => 'Session charge',
          'refund' => 'Refund',
          'bonus' => 'Bonus',
          'expiry' => 'Bonus expiry',
          _ => 'Wallet adjustment',
        }),
        subtitle: Text(
          [
            '${date.formatMediumDate(time)} · ${date.formatTimeOfDay(TimeOfDay.fromDateTime(time))}',
            if (entry['provider'] == 'razorpay') 'Razorpay',
            if (entry['provider'] == 'sandbox') 'Development sandbox',
            'ID: ${entry['id']}',
          ].join('\n'),
        ),
        trailing: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              amount,
              style: TextStyle(color: tone, fontWeight: FontWeight.w700),
            ),
            Text(switch (status) {
              'pending' => 'Pending',
              'failed' => 'Failed',
              _ => 'Completed',
            }, style: TextStyle(color: tone)),
          ],
        ),
      ),
    );
  }

  String _amount(Map<String, dynamic> entry) {
    if (entry['amountPaise'] case final int amount) return formatPaise(amount);
    final amount =
        (entry['paidDeltaPaise'] as int) + (entry['promoDeltaPaise'] as int);
    return '${amount < 0
        ? '-'
        : amount > 0
        ? '+'
        : ''}${formatPaise(amount.abs())}';
  }
}
