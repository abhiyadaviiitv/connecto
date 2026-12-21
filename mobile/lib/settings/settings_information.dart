import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../auth/auth_client.dart';
import '../design/customer_activity.dart';

class SettingsInformation extends StatefulWidget {
  const SettingsInformation({super.key, required this.title, this.policy});
  final String title;
  final String? policy;

  @override
  State<SettingsInformation> createState() => _SettingsInformationState();
}

class _SettingsInformationState extends State<SettingsInformation> {
  final _http = http.Client();
  late Future<Uri> _policy = _loadPolicy();
  static const _support = String.fromEnvironment('CONNECTO_SUPPORT_EMAIL');

  Future<Uri> _loadPolicy() async {
    final policy = await AuthClient(_http).onboardingPolicy();
    return widget.policy == 'terms' ? policy.terms : policy.privacy;
  }

  Future<void> _open(Uri uri) async {
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Could not open the link.')));
    }
  }

  @override
  void dispose() {
    _http.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const navy = Color(0xFF101B3A);
    return Theme(
      data: ThemeData.dark(),
      child: Scaffold(
        backgroundColor: navy,
        appBar: AppBar(title: Text(widget.title), backgroundColor: navy),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  const Text(
                    'Connecto',
                    style: TextStyle(
                      fontStyle: FontStyle.italic,
                      fontWeight: FontWeight.w800,
                      fontSize: 25,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    widget.policy == null ? 'User FAQs' : widget.title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Color(0xFF8BADFF),
                      fontWeight: FontWeight.bold,
                      fontSize: 28,
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (widget.policy != null)
                    FutureBuilder(
                      future: _policy,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState != ConnectionState.done)
                          return const LinearProgressIndicator();
                        if (snapshot.data case final url?) {
                          return FilledButton.icon(
                            style: activityButtonStyle,
                            onPressed: () => _open(url),
                            icon: const Icon(Icons.open_in_new),
                            label: Text('Read ' + widget.title),
                          );
                        }
                        return Column(
                          children: [
                            const Text(
                              'The published document is currently unavailable.',
                            ),
                            TextButton(
                              onPressed: () =>
                                  setState(() => _policy = _loadPolicy()),
                              child: const Text('Retry'),
                            ),
                          ],
                        );
                      },
                    )
                  else ...[
                    for (final (question, answer) in _questions)
                      ExpansionTile(
                        title: Text(question),
                        childrenPadding: const EdgeInsets.fromLTRB(
                          16,
                          0,
                          16,
                          16,
                        ),
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(answer),
                          ),
                        ],
                      ),
                    if (_support.isNotEmpty)
                      TextButton.icon(
                        onPressed: () =>
                            _open(Uri(scheme: 'mailto', path: _support)),
                        icon: const Icon(Icons.mail_outline),
                        label: const Text('Contact support'),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static const _questions = [
    (
      'How do I change my language?',
      'Open My Profile and select Change language.',
    ),
    (
      'Money was deducted but did not reach my wallet. What should I do?',
      'Open Wallet and use Check payment on the pending recharge. If it stays pending, contact support with the transaction reference.',
    ),
    (
      'Why did I not receive a bonus?',
      'Open Wallet and check the recharge status. A package bonus is credited after payment is confirmed.',
    ),
    (
      'How do I update my nickname?',
      'Open My Profile, tap Edit Profile, and save your new display name.',
    ),
    (
      'How do I contact customer support?',
      'Use Contact support when available and include the transaction reference for payment questions.',
    ),
    (
      'How do I recharge my wallet?',
      'Select a package in Wallet, tap Add Balance, and continue to Razorpay checkout.',
    ),
    (
      'Where is my transaction history?',
      'Tap Transactions in Wallet or My Profile.',
    ),
    (
      'How do I cancel a payment?',
      'Go back from payment review or close checkout. Check Wallet for the final status if payment may already have been submitted.',
    ),
    (
      'How do I become a Connecto host?',
      'Open My Profile and tap Become an Expert. Submit your application for review.',
    ),
  ];
}
