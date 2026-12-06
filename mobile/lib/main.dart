import 'package:flutter/material.dart';

import 'brand.dart';

void main() => runApp(ConnectoApp(brand: Brand.current));

enum PreviewRole { customer, host }

class ConnectoApp extends StatelessWidget {
  const ConnectoApp({required this.brand, super.key});

  final Brand brand;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: brand.title,
      theme: ThemeData(colorSchemeSeed: brand.seedColor, useMaterial3: true),
      home: Scaffold(
        appBar: AppBar(title: Text(brand.title)),
        body: SafeArea(
          child: Center(
            child: Wrap(
              spacing: 12,
              children: [
                for (final role in PreviewRole.values)
                  _RolePreviewButton(role: role),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RolePreviewButton extends StatelessWidget {
  const _RolePreviewButton({required this.role});

  final PreviewRole role;

  @override
  Widget build(BuildContext context) {
    final label = role == PreviewRole.customer ? 'Customer' : 'Host';
    return FilledButton(
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => _RoleHome(role: role)),
      ),
      child: Text('$label preview'),
    );
  }
}

class _RoleHome extends StatefulWidget {
  const _RoleHome({required this.role});

  final PreviewRole role;

  @override
  State<_RoleHome> createState() => _RoleHomeState();
}

class _RoleHomeState extends State<_RoleHome> {
  int selected = 0;

  @override
  Widget build(BuildContext context) {
    final customer = widget.role == PreviewRole.customer;
    final secondary = customer ? 'Recent' : 'Earnings';
    return Scaffold(
      appBar: AppBar(title: Text(customer ? 'Customer preview' : 'Host preview')),
      body: Center(child: Text(selected == 0 ? 'Home' : secondary)),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selected,
        onDestinationSelected: (index) => setState(() => selected = index),
        destinations: [
          const NavigationDestination(icon: Icon(Icons.home_outlined), label: 'Home'),
          NavigationDestination(
            icon: Icon(customer ? Icons.history : Icons.account_balance_wallet_outlined),
            label: secondary,
          ),
        ],
      ),
    );
  }
}
