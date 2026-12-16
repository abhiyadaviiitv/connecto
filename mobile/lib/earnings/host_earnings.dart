import 'package:flutter/material.dart';

import '../design/connecto_theme.dart';
import '../design/money.dart';

import 'mock_earnings_api.dart';

class HostEarnings extends StatefulWidget {
  const HostEarnings({super.key});

  @override
  State<HostEarnings> createState() => _HostEarningsState();
}

class _HostEarningsState extends State<HostEarnings> {
  final _api = MockEarningsApi();
  late var _snapshot = _api.load();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _snapshot,
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (data == null) {
          return const Center(child: CircularProgressIndicator());
        }
        final held = data.requests
            .where((request) => !request.paid)
            .fold<int>(0, (sum, request) => sum + request.amountPaise);
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const ScreenIntro(
              icon: Icons.account_balance_wallet_outlined,
              title: 'Host earnings',
            ),
            const Text(
              'Demo earnings. Balances reset when you leave the host account.',
            ),
            Card(
              child: Column(
                children: [
                  ListTile(
                    title: const Text('Available to withdraw'),
                    subtitle: Text(formatPaise(data.availablePaise)),
                  ),
                  ListTile(
                    title: const Text('Held for withdrawals'),
                    subtitle: Text(formatPaise(held)),
                  ),
                ],
              ),
            ),
            FilledButton(
              onPressed: data.availablePaise < MockEarningsApi.minimumPaise
                  ? null
                  : () async {
                      final submitted = await Navigator.of(context)
                          .push<WithdrawalRequest>(
                            MaterialPageRoute(
                              builder: (_) => _WithdrawalScreen(
                                api: _api,
                                availablePaise: data.availablePaise,
                              ),
                            ),
                          );
                      if (mounted && submitted != null) {
                        final snapshot = _api.load();
                        setState(() {
                          _snapshot = snapshot;
                        });
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              '${formatPaise(submitted.amountPaise)} withdrawal pending review.',
                            ),
                          ),
                        );
                      }
                    },
              child: const Text('Request withdrawal'),
            ),
            const SizedBox(height: 16),
            Text('Withdrawals', style: Theme.of(context).textTheme.titleLarge),
            if (data.requests.isEmpty)
              const ListTile(title: Text('No withdrawal requests yet')),
            for (final request in data.requests)
              ListTile(
                title: Text(formatPaise(request.amountPaise)),
                subtitle: Text(
                  MaterialLocalizations.of(context)
                      .formatShortDate(request.requestedAt),
                ),
                trailing: Chip(label: Text(request.paid ? 'Paid' : 'Pending')),
              ),
          ],
        );
      },
    );
  }
}

class _WithdrawalScreen extends StatefulWidget {
  const _WithdrawalScreen({required this.api, required this.availablePaise});

  final MockEarningsApi api;
  final int availablePaise;

  @override
  State<_WithdrawalScreen> createState() => _WithdrawalScreenState();
}

class _WithdrawalScreenState extends State<_WithdrawalScreen> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _operation = Object();
  String? _payoutId;
  int? _reviewAmount;
  bool _submitting = false;
  String? _error;

  int? _parsePaise(String input) {
    final match = RegExp(r'^([0-9]{1,8})(?:\.([0-9]{1,2}))?$')
        .firstMatch(input.trim());
    if (match == null) return null;
    final rupees = int.parse(match[1]!);
    final fraction = (match[2] ?? '').padRight(2, '0');
    return rupees * 100 + int.parse(fraction);
  }

  String? _validate(String? input) {
    final paise = _parsePaise(input ?? '');
    if (paise == null) return 'Enter an amount with up to two decimal places.';
    return widget.api.amountError(paise);
  }

  Future<void> _submit() async {
    final amount = _reviewAmount;
    final payoutId = _payoutId;
    if (_submitting || amount == null || payoutId == null) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final request = await widget.api.requestWithdrawal(
        operation: _operation,
        amountPaise: amount,
        payoutId: payoutId,
      );
      if (mounted) Navigator.of(context).pop(request);
    } on StateError catch (error) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = error.message;
      });
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reviewAmount = _reviewAmount;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          reviewAmount == null ? 'Request withdrawal' : 'Review withdrawal',
        ),
      ),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (reviewAmount != null) ...[
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(formatPaise(reviewAmount)),
                  subtitle: const Text('Demo bank account'),
                ),
                Text(
                  'Available after request ${formatPaise(widget.availablePaise - reviewAmount)}',
                ),
                const Text(
                  'The request will be pending review and uses test funds.',
                ),
                if (_error case final error?)
                  Semantics(liveRegion: true, child: Text(error)),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _submitting ? null : _submit,
                  child: const Text('Confirm demo withdrawal'),
                ),
                TextButton(
                  onPressed: _submitting
                      ? null
                      : () => setState(() {
                          _reviewAmount = null;
                          _error = null;
                        }),
                  child: const Text('Edit request'),
                ),
              ] else ...[
                Text('Available balance ${formatPaise(widget.availablePaise)}'),
                DropdownButtonFormField<String>(
                  initialValue: _payoutId,
                  decoration: const InputDecoration(labelText: 'Payout method'),
                  items: const [
                    DropdownMenuItem(
                      value: MockEarningsApi.demoPayoutId,
                      child: Text('Demo bank account'),
                    ),
                  ],
                  onChanged: (value) => _payoutId = value,
                  validator: (value) =>
                      value == null ? 'Select a demo payout method.' : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _amount,
                  enabled: !_submitting,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Withdrawal amount',
                    prefixText: '₹',
                    border: OutlineInputBorder(),
                  ),
                  validator: _validate,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () {
                    if (!_form.currentState!.validate()) return;
                    setState(() => _reviewAmount = _parsePaise(_amount.text));
                  },
                  child: const Text('Review request'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
