import 'dart:async';
import 'dart:math';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../auth/native_providers.dart';
import '../design/guftagu_host_theme.dart';
import '../design/money.dart';

import 'earnings_api.dart';
import 'mock_earnings_api.dart';
import 'payout_method_form.dart';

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
        (
          id: MockEarningsApi.demoPayoutId,
          label: 'Demo bank account',
          status: 'approved',
          selectable: true,
        ),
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

  Future<void> _withdraw(EarningsData data) async {
    final submitted = await Navigator.of(context).push<WithdrawalRequest>(
      MaterialPageRoute(
        builder: (_) => _WithdrawalScreen(
          api: _api,
          liveApi: widget.live ? _liveApi : null,
          payoutAccounts: data.payoutAccounts,
          availablePaise: data.availablePaise,
        ),
      ),
    );
    if (!mounted) return;
    if (widget.live || submitted != null) _refresh();
    if (submitted == null) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${formatPaise(submitted.amountPaise)} withdrawal pending review.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: const BoxDecoration(gradient: guftaguBackdrop),
      child: FutureBuilder(
        future: _snapshot,
        builder: (context, snapshot) {
          final data = snapshot.data;
          if (snapshot.hasError) {
            return Center(
              child: TextButton.icon(
                onPressed: _refresh,
                icon: const Icon(Icons.refresh, color: guftaguTeal),
                label: const Text(
                  'Could not load earnings. Retry',
                  style: TextStyle(color: guftaguTeal),
                ),
              ),
            );
          }
          if (data == null) {
            return const Center(
              child: CircularProgressIndicator(color: guftaguTeal),
            );
          }
          final refreshing =
              snapshot.connectionState == ConnectionState.waiting;
          final canWithdraw =
              !refreshing &&
              (widget.live ||
                  data.availablePaise >= MockEarningsApi.minimumPaise);
          return RefreshIndicator(
            color: guftaguTeal,
            onRefresh: () async {
              _refresh();
              try {
                await _snapshot;
              } catch (_) {
                // FutureBuilder displays the request error.
              }
            },
            child: _FinanceScroll(
              children: [
                if (refreshing) ...[
                  const LinearProgressIndicator(
                    color: guftaguTeal,
                    semanticsLabel: 'Updating earnings',
                  ),
                  const SizedBox(height: 12),
                ],
                _BalancePanel(
                  label: 'Available to withdraw',
                  amountPaise: data.availablePaise,
                  leading: Icons.account_balance_wallet_outlined,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Divider(color: Color(0x667DADA2), height: 24),
                      _AmountRow(
                        label: 'Held for withdrawals',
                        amountPaise: data.heldPaise,
                        color: guftaguMint,
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: guftaguMint,
                          foregroundColor: guftaguInk,
                          minimumSize: const Size(0, 48),
                          disabledForegroundColor: guftaguMint,
                          disabledBackgroundColor: const Color(0xFF315953),
                        ),
                        onPressed: canWithdraw ? () => _withdraw(data) : null,
                        icon: const Icon(Icons.arrow_outward_rounded, size: 19),
                        label: Text(
                          widget.live && data.availablePaise == 0
                              ? 'Manage payout methods'
                              : 'Request withdrawal',
                        ),
                      ),
                    ],
                  ),
                ),
                if (!widget.live)
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text(
                      'Demo earnings. Balances reset when you leave.',
                    ),
                  ),
                if (widget.live &&
                    !data.payoutAccounts.any(
                      (method) => method.selectable,
                    )) ...[
                  const SizedBox(height: 12),
                  const _FinanceNotice(
                    icon: Icons.account_balance_outlined,
                    message: 'Add a UPI ID or bank account when requesting a withdrawal.',
                  ),
                ],
                if (widget.live) ...[
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Earnings statement',
                          style: text.titleMedium,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Refresh earnings',
                        color: guftaguTeal,
                        onPressed: refreshing ? null : _refresh,
                        icon: const Icon(Icons.refresh),
                      ),
                    ],
                  ),
                  _FinanceCard(
                    child: data.entries.isEmpty
                        ? const ListTile(
                            leading: Icon(
                              Icons.receipt_long_outlined,
                              color: guftaguTeal,
                            ),
                            title: Text('No session earnings yet'),
                          )
                        : Column(
                            children: [
                              for (final (index, entry)
                                  in data.entries.indexed) ...[
                                if (index > 0)
                                  const Divider(
                                    height: 1,
                                    color: guftaguBorder,
                                  ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 14,
                                  ),
                                  child: _AmountRow(
                                    label: entry.reason,
                                    amountPaise: entry.amountPaise,
                                  ),
                                ),
                              ],
                            ],
                          ),
                  ),
                ],
                const SizedBox(height: 22),
                Text('Withdrawal history', style: text.titleMedium),
                const SizedBox(height: 10),
                _FinanceCard(
                  child: data.requests.isEmpty
                      ? const ListTile(
                          leading: Icon(Icons.history, color: guftaguTeal),
                          title: Text('No withdrawal requests yet'),
                        )
                      : Column(
                          children: [
                            for (final (index, request)
                                in data.requests.indexed) ...[
                              if (index > 0)
                                const Divider(height: 1, color: guftaguBorder),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 12,
                                ),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Expanded(
                                          child: Text(
                                            formatPaise(request.amountPaise),
                                            style: text.titleMedium?.copyWith(
                                              fontFeatures: const [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Flexible(
                                          child: _WithdrawalStatus(
                                            status: request.status,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      MaterialLocalizations.of(context)
                                          .formatShortDate(request.requestedAt),
                                      style: text.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _FinanceScroll extends StatelessWidget {
  const _FinanceScroll({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
    padding: const EdgeInsets.fromLTRB(18, 16, 18, 26),
    children: [
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    ],
  );
}

class _BalancePanel extends StatelessWidget {
  const _BalancePanel({
    required this.label,
    required this.amountPaise,
    required this.leading,
    this.child,
  });

  final String label;
  final int amountPaise;
  final IconData leading;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: guftaguPanel,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(leading, color: guftaguMint, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  style: text.labelLarge?.copyWith(color: guftaguMint),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            formatPaise(amountPaise),
            style: text.headlineLarge?.copyWith(
              fontWeight: FontWeight.w800,
              color: guftaguCream,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (child != null) child!,
        ],
      ),
    );
  }
}

class _AmountRow extends StatelessWidget {
  const _AmountRow({
    required this.label,
    required this.amountPaise,
    this.color = guftaguInk,
  });

  final String label;
  final int amountPaise;
  final Color color;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 10,
    runSpacing: 4,
    children: [
      Text(label, style: TextStyle(color: color)),
      Text(
        formatPaise(amountPaise),
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ],
  );
}

class _FinanceCard extends StatelessWidget {
  const _FinanceCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      side: const BorderSide(color: guftaguBorder),
      borderRadius: BorderRadius.circular(20),
    ),
    clipBehavior: Clip.antiAlias,
    child: child,
  );
}

class _FinanceNotice extends StatelessWidget {
  const _FinanceNotice({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: guftaguCoral,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: guftaguInk, size: 19),
        const SizedBox(width: 10),
        Expanded(
          child: Text(message, style: const TextStyle(color: guftaguInk)),
        ),
      ],
    ),
  );
}

class _WithdrawalStatus extends StatelessWidget {
  const _WithdrawalStatus({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final (label, icon, background, foreground) = switch (status) {
      'pending' => ('Pending', Icons.schedule, guftaguCoral, guftaguInk),
      'approved' => (
        'Approved',
        Icons.verified_outlined,
        guftaguMint,
        guftaguTeal,
      ),
      'processing' => (
        'Processing',
        Icons.sync,
        const Color(0xFFDDEAE9),
        guftaguInk,
      ),
      'paid' => ('Paid', Icons.check_circle_outline, guftaguMint, guftaguTeal),
      'rejected' => (
        'Rejected',
        Icons.info_outline,
        const Color(0xFFFFE0E0),
        const Color(0xFF831E2D),
      ),
      'failed' => (
        'Failed',
        Icons.error_outline,
        const Color(0xFFFFE0E0),
        const Color(0xFF831E2D),
      ),
      _ => ('Status unavailable', Icons.help_outline, guftaguCream, guftaguInk),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: foreground),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                style: TextStyle(
                  color: foreground,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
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
  final List<PayoutMethod> payoutAccounts;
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
  late final _payoutAccounts = widget.payoutAccounts.toList();
  String? _payoutId;

  Future<void> _addPayoutMethod() async {
    final api = widget.liveApi;
    if (api == null) return;
    final saved = await Navigator.of(context).push<PayoutMethod>(
      MaterialPageRoute(builder: (_) => PayoutMethodForm(api: api)),
    );
    if (!mounted || saved == null) return;
    setState(() {
      _payoutAccounts.removeWhere((method) => method.id == saved.id);
      _payoutAccounts.insert(0, saved);
      _payoutId = saved.id;
    });
  }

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
    final text = Theme.of(context).textTheme;
    final primaryAction = FilledButton.styleFrom(
      backgroundColor: guftaguTeal,
      foregroundColor: Colors.white,
      minimumSize: const Size(0, 48),
    );
    return Scaffold(
      appBar: AppBar(
        backgroundColor: guftaguCream,
        title: Row(
          children: [
            const GuftaguMark(),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                reviewAmount == null
                    ? 'Request withdrawal'
                    : 'Review withdrawal',
              ),
            ),
          ],
        ),
      ),
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: guftaguBackdrop),
        child: SafeArea(
          child: Form(
            key: _form,
            child: _FinanceScroll(
              children: [
                if (reviewAmount != null) ...[
                  _BalancePanel(
                    label: 'Withdrawal amount',
                    amountPaise: reviewAmount,
                    leading: Icons.arrow_outward_rounded,
                  ),
                  const SizedBox(height: 14),
                  _FinanceCard(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('Payout destination', style: text.labelLarge),
                          const SizedBox(height: 6),
                          Text(
                            _payoutAccounts
                                .firstWhere(
                                  (account) => account.id == _payoutId,
                                )
                                .label,
                            style: text.titleMedium,
                          ),
                          const Divider(height: 24, color: guftaguBorder),
                          _AmountRow(
                            label: 'Available after request',
                            amountPaise: widget.availablePaise - reviewAmount,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  _FinanceNotice(
                    icon: Icons.info_outline,
                    message: widget.liveApi == null
                        ? 'The request will be pending review and uses test funds.'
                        : 'The amount will be held pending review.',
                  ),
                  if (_error case final error?) ...[
                    const SizedBox(height: 10),
                    Semantics(
                      liveRegion: true,
                      child: _FinanceNotice(
                        icon: Icons.error_outline,
                        message: error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(
                    style: primaryAction,
                    onPressed: _submitting ? null : _submit,
                    child: Text(
                      _submitting
                          ? 'Submitting withdrawal'
                          : widget.liveApi == null
                          ? 'Confirm demo withdrawal'
                          : 'Confirm withdrawal',
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: guftaguTeal),
                    onPressed: _submitting
                        ? null
                        : () => setState(() {
                            _reviewAmount = null;
                            _error = null;
                          }),
                    child: const Text('Edit request'),
                  ),
                ] else ...[
                  _BalancePanel(
                    label: 'Available balance',
                    amountPaise: widget.availablePaise,
                    leading: Icons.account_balance_wallet_outlined,
                  ),
                  const SizedBox(height: 14),
                  _FinanceCard(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          DropdownButtonFormField<String>(
                            key: ValueKey(_payoutId),
                            initialValue: _payoutId,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Payout method',
                              prefixIcon: Icon(Icons.account_balance_outlined),
                            ),
                            items: [
                              for (final account in _payoutAccounts)
                                DropdownMenuItem(
                                  value: account.id,
                                  enabled: account.selectable,
                                  child: Text(
                                    account.status == 'approved'
                                        ? account.label
                                        : '${account.label} (${account.status})',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: (value) => _payoutId = value,
                            validator: (value) => value == null
                                ? (widget.liveApi == null
                                      ? 'Select a demo payout method.'
                                      : 'Select a payout method.')
                                : null,
                          ),
                          if (widget.liveApi != null)
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                foregroundColor: guftaguTeal,
                              ),
                              onPressed: _addPayoutMethod,
                              icon: const Icon(Icons.add),
                              label: Text(
                                _payoutAccounts.isEmpty
                                    ? 'Add your first payout method'
                                    : 'Add payout method',
                              ),
                            ),
                          const SizedBox(height: 16),
                          if (widget.availablePaise > 0)
                            TextFormField(
                              controller: _amount,
                              enabled: !_submitting,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: const InputDecoration(
                                labelText: 'Withdrawal amount',
                                prefixText: '\u20B9',
                              ),
                              validator: _validate,
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (widget.availablePaise > 0)
                    FilledButton(
                      style: primaryAction,
                      onPressed: () {
                        if (!_form.currentState!.validate()) return;
                        FocusScope.of(context).unfocus();
                        setState(
                          () => _reviewAmount = _parsePaise(_amount.text),
                        );
                      },
                      child: const Text('Review request'),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
