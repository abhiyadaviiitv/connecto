import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../design/customer_activity.dart';
import '../design/guftagu_host_theme.dart';
import '../design/activity_confirmation.dart';
import 'settings_information.dart';
import '../privacy/privacy_client.dart';
import '../privacy/privacy_copy.dart';
import '../privacy/privacy_screen.dart';

import 'package:http/http.dart' as http;
import 'package:permission_handler/permission_handler.dart';

import '../auth/auth_client.dart';
import '../profile/profile_screen.dart';

class CustomerSettings extends StatefulWidget {
  const CustomerSettings({
    required this.token,
    this.showProfile = true,
    this.onBack,
    super.key,
  });

  final String token;
  final bool showProfile;
  final VoidCallback? onBack;

  @override
  State<CustomerSettings> createState() => _CustomerSettingsState();
}

class _CustomerSettingsState extends State<CustomerSettings>
    with WidgetsBindingObserver {
  final _http = http.Client();
  NotificationPreferences? _preferences;
  PermissionStatus? _permission;
  String? _error;
  String? _permissionError;
  bool _saving = false;
  bool _accountBusy = false;
  String? _deletionStatus;
  static const _version = String.fromEnvironment('FLUTTER_BUILD_NAME');
  static const _build = String.fromEnvironment('FLUTTER_BUILD_NUMBER');

  void _information(String title, {String? policy}) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => SettingsInformation(title: title, policy: policy),
      ),
    );
  }

  Future<void> _accountAction({required bool delete}) async {
    if (_accountBusy) return;
    setState(() => _accountBusy = true);
    try {
      final accepted = await confirmActivity(
        context,
        icon: delete ? Icons.delete_outline : Icons.logout,
        title: delete ? 'Delete Account?' : 'Log out?',
        description: delete
            ? 'Submit a request for review. You can check its status in Settings.'
            : 'Sign in again using your registered phone, email, or Google account.',
        confirm: delete ? 'Delete' : 'Log out',
      );
      if (!mounted || !accepted) return;
      if (delete) {
        final result = await PrivacyClient(_http).load(deletion: true);
        if (mounted) setState(() => _deletionStatus = result.deletionStatus);
      } else {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not submit the request. Try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _accountBusy = false);
    }
  }

  Widget _menu(
    IconData icon,
    String title,
    VoidCallback? action, {
    bool destructive = false,
  }) => Card(
    color: Colors.white,
    child: ListTile(
      leading: Icon(
        icon,
        color: destructive ? Theme.of(context).colorScheme.error : activityBlue,
      ),
      title: Text(title, style: const TextStyle(color: activityInk)),
      trailing: const Icon(Icons.chevron_right),
      onTap: action,
    ),
  );
  bool _checkingPermission = false;
  String _locale = 'en';
  String _text(PrivacyText text) => privacyText(_locale, text);
  bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _checkPermission();
    _loadLocale();
  }

  Future<void> _loadLocale() async {
    try {
      final data = await PrivacyClient(_http).load();
      if (mounted)
        setState(() {
          _locale = data.locale;
          _deletionStatus = data.deletionStatus;
        });
    } catch (_) {
      // The current language remains usable while preferences are unreachable.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkPermission();
  }

  Future<void> _load({Map<String, bool>? changes}) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await AuthClient(_http)
          .notificationPreferences(widget.token, changes: changes);
      if (mounted) setState(() => _preferences = saved);
    } catch (error) {
      if (mounted)
        setState(
          () => _error = error is SignInFailure
              ? error.message
              : 'Connection failed. Try again.',
        );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _checkPermission({bool request = false}) async {
    if (!_android || _checkingPermission) return;
    setState(() {
      _checkingPermission = true;
      _permissionError = null;
    });
    try {
      final permission = request
          ? await Permission.notification.request()
          : await Permission.notification.status;
      if (mounted) setState(() => _permission = permission);
    } catch (_) {
      if (mounted)
        setState(
          () => _permissionError =
              'Could not check Android notification permission.',
        );
    } finally {
      if (mounted) setState(() => _checkingPermission = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _http.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final preferences = _preferences;
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: activityAppBar(
        _text(PrivacyText.settings),
        onBack: widget.onBack,
      ),
      body: DecoratedBox(
        decoration: guftaguBackdrop,
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            children: [
              _menu(
                Icons.description_outlined,
                'Terms & Conditions',
                () => _information('Terms & Conditions', policy: 'terms'),
              ),
              _menu(
                Icons.shield_outlined,
                'Privacy Policy',
                () => _information('Privacy Policy', policy: 'privacy'),
              ),
              _menu(Icons.info_outline, 'FAQs', () => _information('FAQs')),
              _menu(
                Icons.logout,
                'Log out',
                _accountBusy ? null : () => _accountAction(delete: false),
              ),
              _menu(
                Icons.delete_outline,
                'Delete Account',
                _accountBusy ||
                        (_deletionStatus != null &&
                            _deletionStatus != 'rejected')
                    ? null
                    : () => _accountAction(delete: true),
                destructive: true,
              ),
              if (_deletionStatus case final status?)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text('Deletion request: $status'),
                ),
              const SizedBox(height: 16),
              Text(
                _text(PrivacyText.preferences),
                style: text.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                color: Colors.white,
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    if (widget.showProfile) ...[
                      ListTile(
                        leading: Icon(
                          Icons.person_outline,
                          color: colors.primary,
                        ),
                        title: Text(_text(PrivacyText.editProfile)),
                        trailing: Icon(
                          Icons.chevron_right,
                          color: colors.onSurfaceVariant,
                        ),
                        onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                ProfileScreen(token: widget.token, host: false),
                          ),
                        ),
                      ),
                      Divider(height: 1, color: colors.outlineVariant),
                    ],
                    ListTile(
                      leading: Icon(
                        Icons.privacy_tip_outlined,
                        color: colors.primary,
                      ),
                      title: Text(_text(PrivacyText.title)),
                      trailing: Icon(
                        Icons.chevron_right,
                        color: colors.onSurfaceVariant,
                      ),
                      onTap: () async {
                        await Navigator.of(context).push<void>(
                          MaterialPageRoute(
                            builder: (_) => const PrivacyScreen(),
                          ),
                        );
                        if (mounted) await _loadLocale();
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              Text(
                _text(PrivacyText.notifications),
                style: text.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Card(
                color: Colors.white,
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    if (_android) ...[
                      ListTile(
                        title: const Text('Android notification permission'),
                        subtitle: Text(
                          _permission?.isGranted == true
                              ? 'Allowed'
                              : _permission == null
                              ? 'Permission status unavailable'
                              : 'Not allowed',
                        ),
                        trailing: _permission?.isGranted == true
                            ? null
                            : TextButton(
                                onPressed: _checkingPermission
                                    ? null
                                    : _permission?.isPermanentlyDenied == true
                                    ? openAppSettings
                                    : () => _checkPermission(request: true),
                                child: Text(
                                  _permission?.isPermanentlyDenied == true
                                      ? 'Open settings'
                                      : 'Allow',
                                ),
                              ),
                      ),
                      if (_permissionError case final error?)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                          child: Text(
                            error,
                            style: text.bodySmall?.copyWith(
                              color: colors.error,
                            ),
                          ),
                        ),
                      if (preferences != null)
                        Divider(height: 1, color: colors.outlineVariant),
                    ],
                    if (preferences != null)
                      for (final (i, label, key, value) in [
                        (0, PrivacyText.calls, 'calls', preferences.calls),
                        (
                          1,
                          PrivacyText.messages,
                          'messages',
                          preferences.messages,
                        ),
                        (
                          2,
                          PrivacyText.promotions,
                          'promotions',
                          preferences.promotions,
                        ),
                      ]) ...[
                        if (i > 0)
                          Divider(height: 1, color: colors.outlineVariant),
                        SwitchListTile(
                          title: Text(_text(label)),
                          value: value,
                          onChanged: _saving
                              ? null
                              : (enabled) => _load(changes: {key: enabled}),
                        ),
                      ],
                  ],
                ),
              ),
              if (_saving) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(),
              ],
              if (_error case final error?) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colors.errorContainer,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            error,
                            style: text.bodyMedium?.copyWith(
                              color: colors.onErrorContainer,
                            ),
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _saving ? null : _load,
                        child: const Text('Reload preferences'),
                      ),
                    ],
                  ),
                ),
              ],
              if (_version.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 20),
                  child: Text(
                    'Version: $_version ($_build)',
                    textAlign: TextAlign.center,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
