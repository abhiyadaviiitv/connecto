import 'dart:async';
import 'dart:math';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../auth/native_providers.dart';
import '../design/money.dart';

import 'earnings_api.dart';
import 'mock_earnings_api.dart';

class HostEarnings extends StatefulWidget {
  const HostEarnings({super.key, this.live = false});
  final bool live;

  @override
  State<HostEarnings> createState() => _HostEarningsState();
}

class _HostEarningsState extends State<HostEarnings>
    with WidgetsBindingObserver {
  final _api = MockEarningsApi();
  final _http = http.Client();
  late final _liveApi = EarningsApi(_http);
  late var _snapshot = _load();
  StreamSubscription<RemoteMessage>? _withdrawalUpdates;

  @override
  void initState() {
    super.initState();
    if (!widget.live) return;
    WidgetsBinding.instance.addObserver(this);
    if (NativeProviders.available) {
      _withdrawalUpdates = FirebaseMessaging.onMessage.listen((message) {
        if (mounted && message.data['event'] == 'withdrawal_status') _refresh();
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  void _refresh() {
    final next = _load();
    setState(() {
      _snapshot = next;
    });
  }

  Future<EarningsData> _load() async {
    if (widget.live) return _liveApi.load();
    final data = await _api.load();
    return (
      availablePaise: data.availablePaise,
      heldPaise: data.requests
          .where((row) => !row.paid)
          .fold(0, (sum, row) => sum + row.amountPaise),
      requests: data.requests,
      payoutAccounts: [
        (id: MockEarningsApi.demoPayoutId, label: 'Demo bank account'),
      ],
      entries: <({String reason, int amountPaise})>[],
    );
  }

  @override
  void dispose() {
    if (widget.live) WidgetsBinding.instance.removeObserver(this);
    unawaited(_withdrawalUpdates?.cancel());
    _http.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: _snapshot,
      builder: (context, snapshot) {
        final data = snapshot.data;
        if (snapshot.hasError) {
          return Center(
            child: TextButton(
              onPressed: _refresh,
              child: const Text('Could not load earnings. Retry'),
            ),
          );
        }
        if (data == null) {
          return const Center(child: CircularProgressIndicator());
        }
        final refreshing = snapshot.connectionState == ConnectionState.waiting;
        final colors = Theme.of(context).colorScheme;
        final text = Theme.of(context).textTheme;
        final canWithdraw =
            !refreshing &&
            data.payoutAccounts.isNotEmpty &&
            data.availablePaise >=
                (widget.live ? 1 : MockEarningsApi.minimumPaise);
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Earnings', style: text.titleLarge),
                      const SizedBox(height: 2),
                      Text(
                        widget.live
                            ? 'Available balance, statement, and payouts.'
                            : 'Demo earnings. Balances reset when you leave.',
                        style: text.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.live)
                  IconButton(
                    tooltip: 'Refresh earnings',
                    onPressed: refreshing ? null : _refresh,
                    icon: const Icon(Icons.refresh),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            if (refreshing) ...[
              const LinearProgressIndicator(
                semanticsLabel: 'Updating earnings',
              ),
              const SizedBox(height: 12),
            ],
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: colors.outlineVariant),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Available to withdraw',
                              style: text.labelMedium?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              formatPaise(data.availablePaise),
                              style: text.headlineLarge?.copyWith(
                                color: colors.onSurface,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      FilledButton(
                        onPressed: !canWithdraw
                            ? null
                            : () async {
                                final submitted = await Navigator.of(context)
                                    .push<WithdrawalRequest>(
                                      MaterialPageRoute(
                                        builder: (_) => _WithdrawalScreen(
                                          api: _api,
                                          liveApi: widget.live
                                              ? _liveApi
                                              : null,
                                          payoutAccounts: data.payoutAccounts,
                                          availablePaise: data.availablePaise,
                                        ),
                                      ),
                                    );
                                if (mounted && submitted != null) {
                                  _refresh();
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        '${formatPaise(submitted.amountPaise)} withdrawal pending review.',
                                      ),
                                    ),
                                  );
                                }
                              },
                        child: const Text('Withdraw'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Divider(height: 1, color: colors.outlineVariant),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Held / Pending clearance',
                        style: text.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      Text(
                        formatPaise(data.heldPaise),
                        style: text.labelLarge?.copyWith(
                          color: colors.onSurface,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (widget.live && data.payoutAccounts.isEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFDBCA),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.info_outline,
                      color: Color(0xFF9B4500),
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'An approved payout method is required to withdraw.',
                        style: text.bodySmall?.copyWith(
                          color: const Color(0xFF331200),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (widget.live) ...[
              const SizedBox(height: 24),
              Text(
                'Earnings statement',
                style: text.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Container(
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLowest,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: colors.outlineVariant),
                ),
                clipBehavior: Clip.antiAlias,
                child: data.entries.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          'No session earnings yet',
                          style: text.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      )
                    : Column(
                        children: [
                          for (final (i, entry) in data.entries.indexed) ...[
                            if (i > 0)
                              Divider(height: 1, color: colors.outlineVariant),
                            ListTile(
                              title: Text(entry.reason, style: text.bodyMedium),
                              trailing: Text(
                                formatPaise(entry.amountPaise),
                                style: text.labelLarge?.copyWith(
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
              ),
            ],
            const SizedBox(height: 24),
            Text(
              'Withdrawals',
              style: text.labelMedium?.copyWith(
                color: colors.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Container(
              decoration: BoxDecoration(
                color: colors.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: colors.outlineVariant),
              ),
              clipBehavior: Clip.antiAlias,
              child: data.requests.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        'No withdrawal requests yet',
                        style: text.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    )
                  : Column(
                      children: [
                        for (final (i, request) in data.requests.indexed) ...[
                          if (i > 0)
                            Divider(height: 1, color: colors.outlineVariant),
                          ListTile(
                            title: Text(
                              formatPaise(request.amountPaise),
                              style: text.titleMedium?.copyWith(
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            subtitle: Text(
                              MaterialLocalizations.of(context)
                                  .formatShortDate(request.requestedAt),
                              style: text.bodySmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                            trailing: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: switch (request.status) {
                                  'paid' => const Color(0xFFC2FFD2),
                                  'rejected' => colors.errorContainer,
                                  _ => const Color(0xFFFFDBCA),
                                },
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                request.status[0].toUpperCase() +
                                    request.status.substring(1),
                                style: text.labelSmall?.copyWith(
                                  color: switch (request.status) {
                                    'paid' => const Color(0xFF00210F),
                                    'rejected' => colors.onErrorContainer,
                                    _ => const Color(0xFF331200),
                                  },
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _WithdrawalScreen extends StatefulWidget {
  const _WithdrawalScreen({
    required this.api,
    required this.liveApi,
    required this.payoutAccounts,
    required this.availablePaise,
  });

  final MockEarningsApi api;
  final EarningsApi? liveApi;
  final List<({String id, String label})> payoutAccounts;
  final int availablePaise;

  @override
  State<_WithdrawalScreen> createState() => _WithdrawalScreenState();
}

class _WithdrawalScreenState extends State<_WithdrawalScreen> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  late final _operation = List.generate(
    24,
    (_) => Random.secure().nextInt(16).toRadixString(16),
  ).join();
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
    if (widget.liveApi == null) return widget.api.amountError(paise);
    return paise <= 0 || paise > widget.availablePaise
        ? 'Enter a positive amount within your available balance.'
        : null;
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
      final request = widget.liveApi == null
          ? await widget.api.requestWithdrawal(
              operation: _operation,
              amountPaise: amount,
              payoutId: payoutId,
            )
          : await widget.liveApi!.requestWithdrawal(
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
                  subtitle: Text(
                    widget.payoutAccounts
                        .firstWhere((account) => account.id == _payoutId)
                        .label,
                  ),
                ),
                Text(
                  'Available after request ${formatPaise(widget.availablePaise - reviewAmount)}',
                ),
                Text(
                  widget.liveApi == null
                      ? 'The request will be pending review and uses test funds.'
                      : 'The amount will be held pending review.',
                ),
                if (_error case final error?)
                  Semantics(liveRegion: true, child: Text(error)),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _submitting ? null : _submit,
                  child: Text(
                    widget.liveApi == null
                        ? 'Confirm demo withdrawal'
                        : 'Confirm withdrawal',
                  ),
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
                  items: [
                    for (final account in widget.payoutAccounts)
                      DropdownMenuItem(
                        value: account.id,
                        child: Text(account.label),
                      ),
                  ],
                  onChanged: (value) => _payoutId = value,
                  validator: (value) => value == null
                      ? (widget.liveApi == null
                            ? 'Select a demo payout method.'
                            : 'Select a payout method.')
                      : null,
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
