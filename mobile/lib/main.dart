import 'dart:convert';

import 'package:http/http.dart' as http;

import 'calls/incoming_calls.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'auth/auth_client.dart';
import 'auth/native_providers.dart';
import 'auth/sign_in_screen.dart';
import 'availability/host_dashboard.dart';
import 'brand.dart';
import 'calls/calls_screen.dart';
import 'calls/recent_calls.dart';
import 'chat/chat_screen.dart';
import 'design/connecto_theme.dart';
import 'design/activity_confirmation.dart';
import 'design/customer_activity.dart';
import 'design/host_portrait.dart';
import 'design/guftagu_host_theme.dart';
import 'design/money.dart';
import 'discovery/customer_home.dart';
import 'earnings/host_earnings.dart';
import 'notifications/notification_inbox.dart';
import 'profile/profile_screen.dart';
import 'privacy/privacy_screen.dart';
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
      builder: (context, child) =>
          DecoratedBox(decoration: guftaguBackdrop, child: child!),
      home: SignInScreen(onSignedIn: _signedInHome),
    );
  }
}

Widget _signedInHome(SignedInAccount account) =>
    PopScope(canPop: false, child: _accountPage(account));

Widget _accountPage(SignedInAccount account) {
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
    null => 'Your identity is verified. Guftagu onboarding is the next step.',
    'admin' => 'Use the staff dashboard for admin access.',
    _ => 'Your Guftagu account is pending approval.',
  };
  return Scaffold(
    appBar: AppBar(
      backgroundColor: guftaguCream,
      title: const Row(
        children: [
          GuftaguMark(),
          SizedBox(width: 8),
          Flexible(child: Text('Guftagu account')),
        ],
      ),
      actions: [
        if (account.role == 'host' &&
            account.status == 'pending' &&
            profileToken != null)
          const NotificationInboxButton(),
        if (account.role == 'host' && profileToken != null)
          _ProfileButton(token: profileToken, host: true),
        if (profileToken == null || account.role != 'host')
          Builder(
            builder: (context) => IconButton(
              tooltip: 'Log out',
              icon: const Icon(Icons.logout),
              onPressed: () async {
                final accepted = await confirmActivity(
                  context,
                  icon: Icons.logout,
                  title: 'Log out?',
                  description: 'Use your registered sign-in method to return to Guftagu.',
                  confirm: 'Log out',
                );
                if (context.mounted && accepted)
                  Navigator.of(context).popUntil((route) => route.isFirst);
              },
            ),
          ),
        if (account.role == 'host' && profileToken != null)
          Builder(
            builder: (context) => IconButton(
              tooltip: 'Privacy',
              icon: const Icon(Icons.privacy_tip_outlined),
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => const PrivacyScreen(host: true),
                ),
              ),
            ),
          ),
      ],
    ),
    body: DecoratedBox(
      decoration: guftaguBackdrop,
      child: ListView(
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
    ),
  );
}

class _ProfileButton extends StatelessWidget {
  const _ProfileButton({
    required this.token,
    required this.host,
    this.onHostApproved,
    this.account,
    this.onDiscover,
    this.avatarUrl,
    this.onReturn,
  });

  final String token;
  final bool host;
  final SignedInAccount? account;
  final VoidCallback? onDiscover;
  final VoidCallback? onReturn;
  final String? avatarUrl;
  final ValueChanged<SignedInAccount>? onHostApproved;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'My profile',
    icon: avatarUrl == null
        ? const Icon(Icons.person_outline)
        : HostPortrait(name: 'My profile', avatarUrl: avatarUrl, size: 32),
    onPressed: () async {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ProfileScreen(
            token: token,
            host: host,
            account: account,
            onDiscover: onDiscover,
            onHostApproved: onHostApproved,
          ),
        ),
      );
      onReturn?.call();
    },
  );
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

  final _profileHttp = http.Client();
  String? _avatar;
  int? _balance;

  @override
  void initState() {
    super.initState();
    _refreshHeader();
  }

  Future<void> _refreshHeader() async {
    if (!mounted || widget.isPreview || widget.role != PreviewRole.customer)
      return;
    try {
      final token = await (await NativeProviders.auth()).currentUser
          ?.getIdToken();
      if (!mounted || token == null) return;
      await Future.wait([
        AuthClient(_profileHttp).profile(token).then((profile) {
          if (mounted)
            setState(() => _avatar = profile['avatarUrl'] as String?);
        }),
        _profileHttp
            .get(
              AuthClient.endpoint('/api/wallet/balance'),
              headers: {'Authorization': 'Bearer $token'},
            )
            .timeout(const Duration(seconds: 10))
            .then((response) {
              if (mounted && response.statusCode == 200) {
                final amount = (jsonDecode(
                  response.body,
                ) as Map<String, dynamic>)['totalPaise'];
                if (amount is int) setState(() => _balance = amount);
              }
            }),
      ]);
    } catch (_) {
      // Profile and Wallet remain accessible if header data is unavailable.
    }
  }

  @override
  void dispose() {
    _profileHttp.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final customer = widget.role == PreviewRole.customer;
    final secondary = customer ? 'Recent' : 'Earnings';
    final title = customer ? 'Customer' : 'Host';
    final token = widget.profileToken;
    final account = widget.account;
    final android = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    final live = !widget.isPreview && token != null && account != null;
    final roleRoute = ModalRoute.of(context);
    void discover() {
      Navigator.of(context)
          .popUntil((route) => route == roleRoute || route.isFirst);
      setState(() => selected = 0);
      _refreshHeader();
    }

    final tabs =
        <({String label, IconData icon, Widget body, bool ownsAppBar})>[
          (
            label: 'Home',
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
              body: CallsScreen(
                account: account,
                onDiscover: customer ? discover : null,
                active: selected == 1,
              ),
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
                body: RechargeScreen(showBack: false, onDiscover: discover),
                ownsAppBar: true,
              ),
              (
                label: 'Recents',
                icon: Icons.history,
                body: RecentCalls(
                  token: token,
                  account: account,
                  onDiscover: discover,
                  onBack: discover,
                ),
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
                body: const PrivacyScreen(host: true),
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
    final brandedHostHeader = live && !customer && !current.ownsAppBar;
    return Scaffold(
      appBar: current.ownsAppBar
          ? null
          : AppBar(
              backgroundColor: live && customer
                  ? guftaguCream
                  : brandedHostHeader
                  ? guftaguCream
                  : null,
              title: brandedHostHeader
                  ? Row(
                      children: [
                        const GuftaguMark(),
                        const SizedBox(width: 9),
                        Flexible(
                          child: Text(
                            selected == 0 ? 'Guftagu' : current.label,
                            style: const TextStyle(color: guftaguInk),
                          ),
                        ),
                      ],
                    )
                  : live && customer && selected == 0
                  ? Row(
                      children: [
                        const GuftaguMark(),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            Brand.current.title,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: activityInk,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    )
                  : Text(
                      live
                          ? (selected == 0
                                ? (customer
                                      ? 'Discover Hosts'
                                      : 'Host Dashboard')
                                : current.label)
                          : '$title preview',
                    ),
              actions: [
                if (live) const NotificationInboxButton(),
                if (live && customer)
                  FilledButton.icon(
                    style: activityButtonStyle.copyWith(
                      minimumSize: const WidgetStatePropertyAll(Size(0, 36)),
                    ),
                    icon: const Icon(Icons.add_circle_outline, size: 16),
                    iconAlignment: IconAlignment.end,
                    label: Text(
                      _balance == null ? 'Wallet' : formatPaise(_balance!),
                    ),
                    onPressed: () => setState(() {
                      final index = tabs.indexWhere(
                        (tab) => tab.label == 'Wallet',
                      );
                      _visitedTabs.add(index);
                      selected = index;
                    }),
                  ),
                if (widget.profileToken case final token?)
                  _ProfileButton(
                    token: token,
                    host: !customer,
                    account: account,
                    onDiscover: customer ? discover : null,
                    avatarUrl: customer ? _avatar : null,
                    onReturn: customer ? _refreshHeader : null,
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
        onDestinationSelected: (index) {
          setState(() {
            _visitedTabs.add(index);
            selected = index;
          });
          if (index == 0) _refreshHeader();
        },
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
