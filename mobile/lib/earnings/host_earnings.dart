import 'package:flutter/material.dart';

import 'mock_earnings_api.dart';

String _inr(int paise) =>
    '₹${paise ~/ 100}.${(paise % 100).toString().padLeft(2, '0')}';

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
            const Text(
              'Demo earnings. Balances reset when you leave the host account.',
            ),
            Card(
              child: Column(
                children: [
                  ListTile(
                    title: const Text('Available to withdraw'),
                    subtitle: Text(_inr(data.availablePaise)),
                  ),
                  ListTile(
                    title: const Text('Held for withdrawals'),
                    subtitle: Text(_inr(held)),
                  ),
                ],
              ),
            ),
            FilledButton(
              onPressed: data.availablePaise < MockEarningsApi.minimumPaise
                  ? null
                  : () async {
                      final submitted = await Navigator.of(context).push<bool>(
                        MaterialPageRoute(
                          builder: (_) => _WithdrawalScreen(
                            api: _api,
                            availablePaise: data.availablePaise,
                          ),
                        ),
                      );
                      if (mounted && submitted == true) {
                        final snapshot = _api.load();
                        setState(() {
                          _snapshot = snapshot;
                        });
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
                title: Text(_inr(request.amountPaise)),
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
    if (paise < MockEarningsApi.minimumPaise) {
      return 'Minimum demo withdrawal is ${_inr(MockEarningsApi.minimumPaise)}.';
    }
    if (paise > MockEarningsApi.maximumPaise) {
      return 'Maximum demo withdrawal is ${_inr(MockEarningsApi.maximumPaise)}.';
    }
    if (paise > widget.availablePaise) {
      return 'Enter an amount within your available balance.';
    }
    return null;
  }

  Future<void> _submit() async {
    if (_submitting || !_form.currentState!.validate()) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await widget.api.requestWithdrawal(_parsePaise(_amount.text)!);
      if (mounted) Navigator.of(context).pop(true);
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
    return Scaffold(
      appBar: AppBar(title: const Text('Request withdrawal')),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('Available balance ${_inr(widget.availablePaise)}'),
              const ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.account_balance_outlined),
                title: Text('Demo payout method'),
                subtitle: Text('This request uses test funds.'),
              ),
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
              if (_error case final error?)
                Semantics(liveRegion: true, child: Text(error)),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _submitting ? null : _submit,
                child: const Text('Submit demo request'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
