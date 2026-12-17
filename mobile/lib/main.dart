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
import 'rtc/video_track_probe.dart';
import 'settings/customer_settings.dart';
import 'wallet/recharge_screen.dart';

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
      theme: connectoTheme(brand.seedColor),
      home: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _BrandWelcome(brand: brand),
                    const SizedBox(height: 24),
                    Builder(
                      builder: (context) => FilledButton(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                const SignInScreen(onSignedIn: _signedInHome),
                          ),
                        ),
                        child: const Text('Sign in or create an account'),
                      ),
                    ),
                    if (showVideoTest) ...[
                      const SizedBox(height: 8),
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
                    ],
                    const SizedBox(height: 16),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      children: [
                        for (final role in PreviewRole.values)
                          _RolePreviewButton(role: role),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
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
    final centered = brand == Brand.demoB;
    final foreground = brand == Brand.connecto
        ? colors.onPrimary
        : centered
        ? colors.onSecondaryContainer
        : colors.onSurface;
    final mark = Icon(brand.mark, size: 36, color: foreground);
    final title = Text(
      brand.title,
      style: theme.textTheme.headlineLarge?.copyWith(color: foreground),
    );

    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(centered ? 36 : 24),
        color: centered ? colors.secondaryContainer : colors.surface,
        border: brand == Brand.demoC
            ? Border.all(color: colors.outlineVariant)
            : null,
        gradient: brand == Brand.connecto
            ? LinearGradient(
                colors: [colors.primary, colors.tertiary],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              )
            : null,
      ),
      child: Column(
        crossAxisAlignment: centered
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          if (brand == Brand.demoC)
            Row(
              children: [
                mark,
                const SizedBox(width: 12),
                Expanded(child: title),
              ],
            )
          else ...[
            mark,
            const SizedBox(height: 24),
            title,
          ],
          const SizedBox(height: 8),
          Text(
            'Discover hosts for chat, audio, and video conversations.',
            textAlign: centered ? TextAlign.center : TextAlign.start,
            style: theme.textTheme.bodyLarge?.copyWith(color: foreground),
          ),
        ],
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

  @override
  Widget build(BuildContext context) {
    final customer = widget.role == PreviewRole.customer;
    final secondary = customer ? 'Recent' : 'Earnings';
    final title = customer ? 'Customer' : 'Host';
    final token = widget.profileToken;
    final account = widget.account;
    final android = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final destinations =
        <({String label, IconData icon, WidgetBuilder builder})>[
          if (account != null)
            (
              label: 'Calls',
              icon: Icons.call_outlined,
              builder: (_) => CallsScreen(account: account),
            ),
          if (account != null && android && kDebugMode)
            (
              label: 'Chats',
              icon: Icons.chat_bubble_outline,
              builder: (_) => ChatInbox(account: account),
            ),
          if (customer && token != null && !widget.isPreview)
            (
              label: 'Wallet',
              icon: Icons.account_balance_wallet_outlined,
              builder: (_) => const RechargeScreen(),
            ),
          if (!customer && token != null && !widget.isPreview)
            (
              label: 'Privacy',
              icon: Icons.privacy_tip_outlined,
              builder: (_) => const PrivacyScreen(),
            ),
        ];
    final Widget body;
    if (customer && selected == 1 && widget.account != null) {
      body = const RecentCalls();
    } else if (!widget.isPreview && token != null && !customer) {
      body = IndexedStack(
        index: selected,
        children: [
          HostDashboard(token: token),
          HostEarnings(live: !widget.isPreview),
        ],
      );
    } else if (!widget.isPreview &&
        token != null &&
        selected == 0 &&
        widget.account != null) {
      body = CustomerHome(token: token, account: widget.account!);
    } else {
      body = ListView(
        padding: const EdgeInsets.all(24),
        children: [
          ScreenIntro(
            icon: selected == 0 ? Icons.home_outlined : Icons.history,
            title: selected == 0 ? 'Home preview' : '$secondary preview',
            description: 'Sign in to see your account data.',
          ),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isPreview ? '$title preview' : title),
        actions: [
          if (android && account != null)
            DeviceNotificationsButton(brandIds: account.brandIds),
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
          if (destinations.isNotEmpty)
            PopupMenuButton<int>(
              tooltip: 'More options',
              onSelected: (index) => Navigator.of(context).push<void>(
                MaterialPageRoute(builder: destinations[index].builder),
              ),
              itemBuilder: (_) => [
                for (final (index, destination) in destinations.indexed)
                  PopupMenuItem(
                    value: index,
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(destination.icon),
                      title: Text(destination.label),
                    ),
                  ),
              ],
            ),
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
