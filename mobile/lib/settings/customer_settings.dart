import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../design/connecto_theme.dart';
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
    super.key,
  });

  final String token;
  final bool showProfile;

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
      if (mounted) setState(() => _locale = data.locale);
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
    return Scaffold(
      appBar: AppBar(title: Text(_text(PrivacyText.settings))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            ScreenIntro(
              icon: Icons.manage_accounts_outlined,
              title: _text(PrivacyText.preferences),
            ),
            if (widget.showProfile)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.person_outline),
                title: Text(_text(PrivacyText.editProfile)),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        ProfileScreen(token: widget.token, host: false),
                  ),
                ),
              ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.privacy_tip_outlined),
              title: Text(_text(PrivacyText.title)),
              onTap: () async {
                await Navigator.of(context).push<void>(
                  MaterialPageRoute(builder: (_) => const PrivacyScreen()),
                );
                if (mounted) await _loadLocale();
              },
            ),
            const Divider(),
            Text(
              _text(PrivacyText.notifications),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            if (_android) ...[
              ListTile(
                contentPadding: EdgeInsets.zero,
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
              if (_permissionError case final error?) Text(error),
            ],
            if (preferences != null)
              for (final (label, key, value) in [
                (PrivacyText.calls, 'calls', preferences.calls),
                (PrivacyText.messages, 'messages', preferences.messages),
                (PrivacyText.promotions, 'promotions', preferences.promotions),
              ])
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(_text(label)),
                  value: value,
                  onChanged: _saving
                      ? null
                      : (enabled) => _load(changes: {key: enabled}),
                ),
            if (_saving) const LinearProgressIndicator(),
            if (_error case final error?) ...[
              Semantics(liveRegion: true, child: Text(error)),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _saving ? null : _load,
                  child: const Text('Reload preferences'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
