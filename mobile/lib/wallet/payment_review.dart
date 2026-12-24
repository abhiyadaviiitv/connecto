import 'package:flutter/material.dart';

import '../design/activity_confirmation.dart';
import '../design/customer_activity.dart';
import '../design/money.dart';

enum RechargeMethod {
  upi('UPI apps', Icons.phone_android, 'upi', 'intent'),
  qr('Scan a UPI QR code', Icons.qr_code_2, 'upi', 'qr'),
  card('Credit or debit card', Icons.credit_card, 'card', null);

  const RechargeMethod(this.label, this.icon, this.method, this.flow);
  final String label;
  final IconData icon;
  final String method;
  final String? flow;
}

class PaymentReview extends StatefulWidget {
  const PaymentReview({
    super.key,
    required this.price,
    required this.credit,
    required this.bonus,
  });

  final int price;
  final int credit;
  final int bonus;

  @override
  State<PaymentReview> createState() => _PaymentReviewState();
}

class _PaymentReviewState extends State<PaymentReview> {
  bool _asking = false;
  RechargeMethod _method = RechargeMethod.upi;

  Future<void> _coupons() async {
    var code = '';
    var checked = false;
    await showDialog<void>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Recharge coupon'),
          content: TextField(
            textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(
              labelText: 'Coupon code',
              errorText: checked
                  ? 'No coupons are active for this recharge.'
                  : null,
            ),
            onChanged: (value) => update(() {
              code = value.trim();
              checked = false;
            }),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Close'),
            ),
            FilledButton(
              onPressed: code.isEmpty || checked
                  ? null
                  : () => update(() => checked = true),
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _cancel() async {
    if (_asking) return;
    _asking = true;
    try {
      final confirmed = await confirmActivity(
        context,
        icon: Icons.warning_amber_rounded,
        title: 'Cancel Payment?',
        description: 'Are you sure you want to cancel the payment?',
        confirm: 'Yes, Cancel',
        cancel: 'No',
      );
      if (confirmed && mounted) Navigator.pop(context);
    } finally {
      _asking = false;
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<RechargeMethod>(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _cancel();
    },
    child: Scaffold(
      appBar: activityAppBar('Select Payment Method', onBack: _cancel),
      body: ActivityFeed(
        refresh: () async {},
        children: [
          Card(
            color: Colors.white,
            child: Column(
              children: [
                ListTile(
                  title: const Text('Recharge Amount'),
                  trailing: Text(formatPaise(widget.price)),
                ),
                const Divider(indent: 16, endIndent: 16, height: 1),
                ListTile(
                  title: const Text('Payable Amount'),
                  trailing: Text(
                    formatPaise(widget.price),
                    style: const TextStyle(
                      color: activityBlue,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.local_offer_outlined),
              title: const Text('Coupon code'),
              trailing: const Icon(Icons.chevron_right),
              onTap: _coupons,
            ),
          ),
          Card(
            color: Colors.white,
            child: ListTile(
              leading: const Icon(
                Icons.account_balance_wallet_outlined,
                color: activityBlue,
              ),
              title: Text(
                'Expected wallet credit: ' +
                    formatPaise(widget.credit + widget.bonus),
              ),
              subtitle: widget.bonus == 0
                  ? null
                  : Text(
                      'Includes ' +
                          formatPaise(widget.bonus) +
                          ' promotional credit',
                    ),
            ),
          ),
          for (final option in RechargeMethod.values)
            Card(
              color: option == _method ? const Color(0xFFE1F3EF) : Colors.white,
              child: ListTile(
                selected: option == _method,
                leading: Icon(option.icon),
                title: Text(option.label),
                trailing: Icon(
                  option == _method
                      ? Icons.check_circle
                      : Icons.radio_button_unchecked,
                ),
                onTap: () => setState(() => _method = option),
              ),
            ),
          const ListTile(
            leading: Icon(Icons.lock_outline),
            title: Text('Secure checkout by Razorpay'),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton(
          style: activityButtonStyle,
          onPressed: () => Navigator.pop(context, _method),
          child: Text('Pay ' + formatPaise(widget.price) + ' with Razorpay'),
        ),
      ),
    ),
  );
}
