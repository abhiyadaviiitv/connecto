import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../auth/auth_client.dart';
import '../auth/native_providers.dart';
import '../design/connecto_theme.dart';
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
    return Scaffold(
      appBar: AppBar(title: const Text('Wallet')),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          children: [
            const ScreenIntro(
              icon: Icons.account_balance_wallet_outlined,
              title: 'Your balance',
            ),
            FutureBuilder(
              future: _balance,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const LinearProgressIndicator(
                    semanticsLabel: 'Loading wallet',
                  );
                }
                if (snapshot.data case final balance?) {
                  return Card(
                    child: Column(
                      children: [
                        ListTile(
                          title: const Text('Total balance'),
                          subtitle: Text(
                            formatPaise(balance.total),
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                        ),
                        ListTile(
                          title: const Text('Paid balance'),
                          trailing: Text(formatPaise(balance.paid)),
                        ),
                        ListTile(
                          title: const Text('Promotional balance'),
                          trailing: Text(formatPaise(balance.promotional)),
                        ),
                      ],
                    ),
                  );
                }
                final error = snapshot.error;
                return Card(
                  child: ListTile(
                    leading: const Icon(Icons.info_outline),
                    title: Text(
                      error is SignInFailure
                          ? error.message
                          : 'Could not load your wallet balance.',
                    ),
                    trailing: TextButton(
                      onPressed: _refresh,
                      child: const Text('Retry'),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}
