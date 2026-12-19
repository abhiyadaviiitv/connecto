import 'calls/incoming_calls.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'auth/auth_client.dart';
import 'auth/sign_in_screen.dart';
import 'availability/host_dashboard.dart';
import 'brand.dart';
import 'calls/calls_screen.dart';
import 'calls/recent_calls.dart';
import 'chat/chat_screen.dart';
import 'design/connecto_theme.dart';
import 'discovery/customer_home.dart';
import 'earnings/host_earnings.dart';
import 'notifications/device_notifications.dart';
import 'profile/profile_screen.dart';
import 'privacy/privacy_screen.dart';
import 'settings/customer_settings.dart';
import 'wallet/recharge_screen.dart';

void main() => runApp(ConnectoApp(brand: Brand.current));

enum PreviewRole { customer, host }

class ConnectoApp extends StatelessWidget {
  const ConnectoApp({required this.brand, super.key});

  final Brand brand;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: brand.title,
      theme: connectoTheme(brand.seedColor),
      home: SignInScreen(
        onSignedIn: _signedInHome,
        header: _BrandWelcome(brand: brand),
        footer: const Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          children: [
            _RolePreviewButton(role: PreviewRole.customer),
            _RolePreviewButton(role: PreviewRole.host),
          ],
        ),
      ),
    );
  }
}

class _BrandWelcome extends StatelessWidget {
  const _BrandWelcome({required this.brand});

  final Brand brand;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: brand == Brand.connecto
                  ? Image.asset(
                      'assets/stitch/connecto-mark.png',
                      width: 54,
                      height: 54,
                    )
                  : ColoredBox(
                      color: colors.primary,
                      child: SizedBox.square(
                        dimension: 54,
                        child: Icon(brand.mark, color: colors.onPrimary),
                      ),
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(brand.title, style: theme.textTheme.titleLarge),
            ),
          ],
        ),
        const SizedBox(height: 24),
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: colors.outlineVariant),
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.forum_outlined, color: colors.primary, size: 30),
                const SizedBox(height: 14),
                Text(
                  'Real conversations with verified hosts',
                  style: theme.textTheme.displaySmall,
                ),
                const SizedBox(height: 10),
                Text(
                  'Chat, call, or join a masked video session. See the rate before you connect.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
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
      return IncomingCalls(
        account: account,
        child: _RoleHome(
          role: PreviewRole.host,
          isPreview: false,
          profileToken: profileToken,
          account: account,
        ),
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
        if (account.role == 'host' && profileToken != null)
          Builder(
            builder: (context) => IconButton(
              tooltip: 'Privacy',
              icon: const Icon(Icons.privacy_tip_outlined),
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(builder: (_) => const PrivacyScreen()),
              ),
            ),
          ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        ScreenIntro(
          icon: Icons.account_circle_outlined,
          title: account.status == 'pending'
              ? 'Approval pending'
              : 'Your account',
          description: message,
        ),
      ],
    ),
  );
}

class _ProfileButton extends StatelessWidget {
  const _ProfileButton({
    required this.token,
    required this.host,
    this.onHostApproved,
  });

  final String token;
  final bool host;
  final ValueChanged<SignedInAccount>? onHostApproved;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'My profile',
    icon: const Icon(Icons.person_outline),
    onPressed: () => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ProfileScreen(
          token: token,
          host: host,
          onHostApproved: onHostApproved,
        ),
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
    return TextButton(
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
  final _visitedTabs = <int>{0};

  @override
  Widget build(BuildContext context) {
    final customer = widget.role == PreviewRole.customer;
    final secondary = customer ? 'Recent' : 'Earnings';
    final title = customer ? 'Customer' : 'Host';
    final token = widget.profileToken;
    final account = widget.account;
    final android = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final live = !widget.isPreview && token != null && account != null;
    final tabs =
        <({String label, IconData icon, Widget body, bool ownsAppBar})>[
          (
            label: live && customer ? 'Discover' : 'Home',
            icon: customer ? Icons.explore_outlined : Icons.dashboard_outlined,
            body: live
                ? customer
                      ? CustomerHome(token: token, account: account)
                      : HostDashboard(token: token)
                : const _RolePreviewPage(
                    label: 'Home preview',
                    icon: Icons.home_outlined,
                  ),
            ownsAppBar: false,
          ),
          if (live) ...[
            (
              label: 'Calls',
              icon: Icons.call_outlined,
              body: CallsScreen(account: account),
              ownsAppBar: true,
            ),
            if (android && kDebugMode)
              (
                label: 'Chats',
                icon: Icons.chat_bubble_outline,
                body: ChatInbox(account: account),
                ownsAppBar: true,
              ),
            if (customer) ...[
              (
                label: 'Wallet',
                icon: Icons.account_balance_wallet_outlined,
                body: const RechargeScreen(),
                ownsAppBar: true,
              ),
              (
                label: 'Settings',
                icon: Icons.settings_outlined,
                body: CustomerSettings(token: token),
                ownsAppBar: true,
              ),
            ] else ...[
              (
                label: 'Earnings',
                icon: Icons.payments_outlined,
                body: const HostEarnings(live: true),
                ownsAppBar: false,
              ),
              (
                label: 'Privacy',
                icon: Icons.privacy_tip_outlined,
                body: const PrivacyScreen(),
                ownsAppBar: true,
              ),
            ],
          ] else
            (
              label: secondary,
              icon: customer ? Icons.history : Icons.payments_outlined,
              body: _RolePreviewPage(
                label: '$secondary preview',
                icon: Icons.history,
              ),
              ownsAppBar: false,
            ),
        ];
    final current = tabs[selected];
    return Scaffold(
      appBar: current.ownsAppBar
          ? null
          : AppBar(
              title: Text(
                live
                    ? (selected == 0
                          ? (customer ? 'Discover Hosts' : 'Host Dashboard')
                          : current.label)
                    : '$title preview',
              ),
              actions: [
                if (android && account != null)
                  DeviceNotificationsButton(brandIds: account.brandIds),
                if (widget.profileToken case final token?)
                  _ProfileButton(
                    token: token,
                    host: !customer,
                    onHostApproved: (account) {
                      if (!context.mounted) return;
                      final roleRoute = ModalRoute.of(context);
                      final navigator = Navigator.of(context);
                      navigator.popUntil(
                        (route) => route == roleRoute || route.isFirst,
                      );
                      navigator.pushReplacement<void, void>(
                        MaterialPageRoute(
                          builder: (_) => _signedInHome(account),
                        ),
                      );
                    },
                  ),
                if (live && customer)
                  IconButton(
                    tooltip: 'Recent calls',
                    icon: const Icon(Icons.history),
                    onPressed: () => Navigator.of(context).push<void>(
                      MaterialPageRoute(
                        builder: (_) => Scaffold(
                          appBar: AppBar(title: const Text('Recent calls')),
                          body: const RecentCalls(),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
      body: IndexedStack(
        index: selected,
        children: [
          for (final (index, tab) in tabs.indexed)
            if (_visitedTabs.contains(index))
              tab.body
            else
              const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selected,
        onDestinationSelected: (index) => setState(() {
          _visitedTabs.add(index);
          selected = index;
        }),
        destinations: [
          for (final tab in tabs)
            NavigationDestination(icon: Icon(tab.icon), label: tab.label),
        ],
      ),
    );
  }
}

class _RolePreviewPage extends StatelessWidget {
  const _RolePreviewPage({required this.label, required this.icon});

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      ScreenIntro(
        icon: icon,
        title: label,
        description: 'Sign in to see your account data.',
      ),
    ],
  );
}
