import 'package:flutter/material.dart';

import '../design/activity_confirmation.dart';
import '../design/customer_activity.dart';
import '../design/money.dart';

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
      if (confirmed && mounted) Navigator.pop(context, false);
    } finally {
      _asking = false;
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<bool>(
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
          const Card(
            color: Colors.white,
            child: ListTile(
              leading: Icon(Icons.lock_outline, color: activityBlue),
              title: Text('Razorpay checkout'),
              subtitle: Text(
                'Choose a payment method from the options available at checkout.',
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton(
          style: activityButtonStyle,
          onPressed: () => Navigator.pop(context, true),
          child: Text('Pay ' + formatPaise(widget.price) + ' with Razorpay'),
        ),
      ),
    ),
  );
}
