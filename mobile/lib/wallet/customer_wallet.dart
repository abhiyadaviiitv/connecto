import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../auth/auth_client.dart';
import '../auth/native_providers.dart';
import '../design/connecto_theme.dart';
import '../design/guftagu_host_theme.dart';
import '../design/money.dart';

class CustomerWallet extends StatefulWidget {
  const CustomerWallet({super.key});

  @override
  State<CustomerWallet> createState() => _CustomerWalletState();
}

class _CustomerWalletState extends State<CustomerWallet> {
  final _http = http.Client();
  late var _balance = _load();

  Future<({int total, int paid, int promotional})> _load() async {
    final auth = await NativeProviders.auth();
    final token = await auth.currentUser?.getIdToken();
    if (token == null)
      throw const SignInFailure('Sign in to view your wallet.');
    final response = await _http
        .get(
          AuthClient.endpoint('/api/wallet/balance'),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 10));
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const SignInFailure('Sign in again to view your wallet.');
    }
    if (response.statusCode != 200) {
      throw const SignInFailure('Could not load your wallet balance.');
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    if (data['currency'] != 'INR') throw const FormatException();
    return (
      total: data['totalPaise'] as int,
      paid: data['paidPaise'] as int,
      promotional: data['promoPaise'] as int,
    );
  }

  Future<void> _refresh() async {
    final next = _load();
    setState(() {
      _balance = next;
    });
    await next.then<void>((_) {}, onError: (Object _) {});
  }

  @override
  void dispose() {
    _http.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Wallet')),
      body: DecoratedBox(
        decoration: guftaguBackdrop,
        child: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            FutureBuilder(
              future: _balance,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: LinearProgressIndicator(
                      semanticsLabel: 'Loading wallet',
                    ),
                  );
                }
                if (snapshot.data case final balance?) {
                  return Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: colors.primaryContainer,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(
                        color: colors.primary.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.account_balance_wallet_outlined,
                              color: colors.onPrimaryContainer,
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Total balance',
                              style: text.labelLarge?.copyWith(
                                color: colors.onPrimaryContainer,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          formatPaise(balance.total),
                          style: text.displaySmall?.copyWith(
                            color: colors.onPrimaryContainer,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 16),
                        Divider(
                          height: 1,
                          color: colors.onPrimaryContainer.withValues(
                            alpha: 0.2,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Paid balance',
                                    style: text.bodySmall?.copyWith(
                                      color: colors.onPrimaryContainer
                                          .withValues(alpha: 0.8),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    formatPaise(balance.paid),
                                    style: text.titleMedium?.copyWith(
                                      color: colors.onPrimaryContainer,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Promotional',
                                    style: text.bodySmall?.copyWith(
                                      color: colors.onPrimaryContainer
                                          .withValues(alpha: 0.8),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    formatPaise(balance.promotional),
                                    style: text.titleMedium?.copyWith(
                                      color: colors.onPrimaryContainer,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                }
                final error = snapshot.error;
                return Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colors.errorContainer,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.info_outline,
                        color: colors.onErrorContainer,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          error is SignInFailure
                              ? error.message
                              : 'Could not load your wallet balance.',
                          style: text.bodyMedium?.copyWith(
                            color: colors.onErrorContainer,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _refresh,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
      ),
      ),
    );
  }
}
