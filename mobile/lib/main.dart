import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'auth/auth_client.dart';
import 'auth/sign_in_screen.dart';
import 'availability/host_dashboard.dart';
import 'brand.dart';
import 'calls/calls_screen.dart';
import 'calls/recent_calls.dart';
import 'chat/chat_screen.dart';
import 'discovery/customer_home.dart';
import 'notifications/device_notifications.dart';
import 'profile/profile_screen.dart';
import 'rtc/video_track_probe.dart';
import 'settings/customer_settings.dart';

void main() => runApp(ConnectoApp(brand: Brand.current));

enum PreviewRole { customer, host }

class ConnectoApp extends StatelessWidget {
  const ConnectoApp({
    required this.brand,
    this.showVideoTest = rtcProbeEnabled,
    super.key,
  });

  final Brand brand;
  final bool showVideoTest;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: brand.title,
      theme: ThemeData(colorSchemeSeed: brand.seedColor, useMaterial3: true),
      home: Scaffold(
        appBar: AppBar(title: Text(brand.title)),
        body: SafeArea(
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Builder(
                  builder: (context) => FilledButton.tonal(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            const SignInScreen(onSignedIn: _signedInHome),
                      ),
                    ),
                    child: const Text('Sign in or create an account'),
                  ),
                ),
                if (showVideoTest)
                  Builder(
                    builder: (context) => OutlinedButton(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const VideoTrackProbe(),
                        ),
                      ),
                      child: const Text('Video track test'),
                    ),
                  ),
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

Widget _signedInHome(SignedInAccount account) {
  final profileToken = account.profileToken;
  if (account.status == 'active') {
    if (account.role == 'customer') {
      return _RoleHome(
        role: PreviewRole.customer,
        isPreview: false,
        profileToken: profileToken,
        account: account,
      );
    }
    if (account.role == 'host') {
      return _RoleHome(
        role: PreviewRole.host,
        isPreview: false,
        profileToken: profileToken,
        account: account,
      );
    }
  }
  final message = switch (account.role) {
    null => 'Your identity is verified. Connecto onboarding is the next step.',
    'admin' => 'Use the Connecto Admin website for staff access.',
    _ => 'Your Connecto account is pending approval.',
  };
  return Scaffold(
    appBar: AppBar(
      title: const Text('Connecto account'),
      actions: [
        if (!kIsWeb &&
            defaultTargetPlatform == TargetPlatform.android &&
            account.role == 'host' &&
            account.status == 'pending')
          DeviceNotificationsButton(brandIds: account.brandIds),
        if (account.role == 'host' && profileToken != null)
          _ProfileButton(token: profileToken, host: true),
      ],
    ),
    body: Padding(padding: const EdgeInsets.all(24), child: Text(message)),
  );
}

class _ProfileButton extends StatelessWidget {
  const _ProfileButton({required this.token, required this.host});

  final String token;
  final bool host;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Edit profile',
    icon: const Icon(Icons.person_outline),
    onPressed: () => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProfileScreen(token: token, host: host),
      ),
    ),
  );
}

class _RolePreviewButton extends StatelessWidget {
  const _RolePreviewButton({required this.role});

  final PreviewRole role;

  @override
  Widget build(BuildContext context) {
    final label = role == PreviewRole.customer ? 'Customer' : 'Host';
    return FilledButton(
      onPressed: () => Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => _RoleHome(role: role))),
      child: Text('$label preview'),
    );
  }
}

class _RoleHome extends StatefulWidget {
  const _RoleHome({
    required this.role,
    this.isPreview = true,
    this.profileToken,
    this.account,
  });

  final PreviewRole role;
  final bool isPreview;
  final String? profileToken;
  final SignedInAccount? account;

  @override
  State<_RoleHome> createState() => _RoleHomeState();
}

class _RoleHomeState extends State<_RoleHome> {
  int selected = 0;

  @override
  Widget build(BuildContext context) {
    final customer = widget.role == PreviewRole.customer;
    final secondary = customer ? 'Recent' : 'Earnings';
    final title = customer ? 'Customer' : 'Host';
    final token = widget.profileToken;
    final Widget body;
    if (customer && selected == 1 && widget.account != null) {
      body = const RecentCalls();
    } else if (!widget.isPreview && token != null && !customer) {
      body = IndexedStack(
        index: selected,
        children: [
          HostDashboard(token: token),
          const Center(
            child: ListTile(
              leading: Icon(Icons.account_balance_wallet_outlined),
              title: Text('Earnings'),
              subtitle: Text('Earnings details are coming in a future update.'),
            ),
          ),
        ],
      );
    } else if (!widget.isPreview &&
        token != null &&
        selected == 0 &&
        widget.account != null) {
      body = CustomerHome(token: token, account: widget.account!);
    } else if (customer && selected == 1 && widget.account != null) {
      body = const RecentCalls();
    } else {
      body = Center(child: Text(selected == 0 ? 'Home' : secondary));
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isPreview ? '$title preview' : title),
        actions: [
          if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
            if (widget.account case final account?)
              DeviceNotificationsButton(brandIds: account.brandIds),
          if (widget.account case final account?)
            IconButton(
              tooltip: 'Calls',
              icon: const Icon(Icons.call_outlined),
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => CallsScreen(account: account),
                ),
              ),
            ),
          if (kDebugMode &&
              !kIsWeb &&
              defaultTargetPlatform == TargetPlatform.android &&
              widget.account != null)
            IconButton(
              tooltip: 'Chats',
              icon: const Icon(Icons.chat_bubble_outline),
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => ChatInbox(account: widget.account!),
                ),
              ),
            ),
          if (widget.profileToken case final token?)
            if (customer)
              IconButton(
                tooltip: 'Settings',
                icon: const Icon(Icons.settings_outlined),
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => CustomerSettings(token: token),
                  ),
                ),
              )
            else
              _ProfileButton(token: token, host: true),
        ],
      ),
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: selected,
        onDestinationSelected: (index) => setState(() => selected = index),
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.home_outlined),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(
              customer ? Icons.history : Icons.account_balance_wallet_outlined,
            ),
            label: secondary,
          ),
        ],
      ),
    );
  }
}
