import 'package:flutter/material.dart';

import '../design/connecto_theme.dart';
import 'host_application_screen.dart';

import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import '../calls/recent_calls.dart';
import '../privacy/privacy_screen.dart';
import '../settings/customer_settings.dart';
import '../wallet/recharge_screen.dart';

import '../auth/auth_client.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    required this.token,
    required this.host,
    this.onHostApproved,
    super.key,
  });

  final String token;
  final bool host;
  final ValueChanged<SignedInAccount>? onHostApproved;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _http = http.Client();
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _bio = TextEditingController();
  final _state = TextEditingController();
  final _district = TextEditingController();
  final _selected = <String>{};
  Map<String, String>? _languages;
  String? _error;
  bool _loading = true;
  bool _saving = false;
  bool _editing = false;
  bool _uploading = false;
  String? _avatarUrl;
  DateTime? _memberSince;
  String? _approvalStatus;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await AuthClient(_http).profile(widget.token);
      final location = data['location'] as Map?;
      final languages = <String, String>{
        for (final item in data['languages'] as List)
          item['id'] as String: item['label'] as String,
      };
      if (!mounted) return;
      _name.text = data['displayName'] as String;
      _bio.text = data['bio'] as String;
      _state.text = location?['state'] as String? ?? '';
      _district.text = location?['district'] as String? ?? '';
      _selected
        ..clear()
        ..addAll((data['languageIds'] as List).whereType<String>());
      for (final id in _selected) {
        languages.putIfAbsent(id, () => '$id (unavailable)');
      }
      setState(() {
        _languages = languages;
        _avatarUrl = data['avatarUrl'] as String?;
        _approvalStatus = data['approvalStatus'] as String?;
        _memberSince = DateTime.tryParse(data['memberSince'] as String? ?? '');
      });
    } catch (error) {
      if (mounted)
        setState(
          () => _error = error is SignInFailure
              ? error.message
              : 'Could not load your profile. Try again.',
        );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    final state = _state.text.trim();
    try {
      await AuthClient(_http).profile(
        widget.token,
        changes: {
          'displayName': _name.text.trim(),
          'bio': _bio.text.trim(),
          'location': state.isEmpty
              ? null
              : {'state': state, 'district': _district.text.trim()},
          'languageIds': _selected.toList(),
        },
      );
      if (!mounted) return;
      setState(() => _editing = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Profile saved.')));
    } catch (error) {
      if (mounted)
        setState(
          () => _error = error is SignInFailure
              ? error.message
              : 'Could not save your profile. Try again.',
        );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _uploadPhoto() async {
    if (_uploading || _saving) return;
    setState(() {
      _uploading = true;
      _error = null;
    });
    try {
      final photo = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1024,
        maxHeight: 1024,
        imageQuality: 88,
      );
      if (photo == null || !mounted) return;
      if (await photo.length() > 5 * 1024 * 1024) {
        throw const SignInFailure('Choose a photo smaller than 5 MB.');
      }
      final url = await AuthClient(_http)
          .uploadProfilePhoto(widget.token, await photo.readAsBytes());
      if (mounted) setState(() => _avatarUrl = url);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is SignInFailure
              ? error.message
              : 'Could not upload your photo. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Widget _avatar() {
    final uri = Uri.tryParse(_avatarUrl ?? '');
    return ClipOval(
      child: SizedBox.square(
        dimension: 76,
        child: uri?.scheme == 'https'
            ? Image.network(
                uri.toString(),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => _avatarFallback(),
              )
            : _avatarFallback(),
      ),
    );
  }

  Widget _avatarFallback() => CircleAvatar(
    child: Text(
      _name.text.trim().isEmpty
          ? '?'
          : _name.text.trim().characters.first.toUpperCase(),
    ),
  );

  void _open(Widget screen) =>
      Navigator.of(context)
          .push<void>(MaterialPageRoute(builder: (_) => screen));

  Widget _summary() {
    final theme = Theme.of(context);
    final date = _memberSince;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                _avatar(),
                const SizedBox(height: 10),
                Text(
                  _name.text,
                  style: theme.textTheme.headlineSmall,
                  textAlign: TextAlign.center,
                ),
                if (date != null)
                  Text(
                    'Member since ${MaterialLocalizations.of(context).formatMonthYear(date.toLocal())}',
                  ),
                if (_approvalStatus case final status?)
                  Chip(label: Text('Application: $status')),
                if (widget.host && _bio.text.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(_bio.text, textAlign: TextAlign.center),
                ],
                if (widget.host && _selected.isNotEmpty)
                  Text(
                    _selected.map((id) => _languages?[id] ?? id).join(' ? '),
                    textAlign: TextAlign.center,
                  ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: () => setState(() => _editing = true),
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('Edit profile'),
                    ),
                    if (!widget.host)
                      OutlinedButton.icon(
                        onPressed: () => _open(const RechargeScreen()),
                        icon: const Icon(Icons.add),
                        label: const Text('Add balance'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (!widget.host) ...[
          const SizedBox(height: 12),
          Container(
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: theme.colorScheme.primary.withValues(alpha: 0.25),
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              leading: Icon(
                Icons.workspace_premium_outlined,
                color: theme.colorScheme.onPrimaryContainer,
              ),
              title: Text(
                'Become an Expert',
                style: TextStyle(
                  color: theme.colorScheme.onPrimaryContainer,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                'Apply to host or check your application.',
                style: TextStyle(
                  color: theme.colorScheme.onPrimaryContainer.withValues(
                    alpha: 0.85,
                  ),
                ),
              ),
              trailing: Icon(
                Icons.chevron_right,
                color: theme.colorScheme.onPrimaryContainer,
              ),
              onTap: () => _open(
                HostApplicationScreen(
                  initialName: _name.text,
                  languages: Map.of(_languages!)
                    ..removeWhere((id, label) => label == '$id (unavailable)'),
                  initialLanguageIds: Set.of(_selected),
                  onApproved: widget.onHostApproved,
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Container(
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: theme.colorScheme.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              if (!widget.host) ...[
                _shortcutTile(Icons.history, 'Recent calls', const RecentCalls()),
                Divider(height: 1, color: theme.colorScheme.outlineVariant),
                _shortcutTile(
                  Icons.account_balance_wallet_outlined,
                  'Wallet and transactions',
                  const RechargeScreen(),
                ),
                Divider(height: 1, color: theme.colorScheme.outlineVariant),
                _shortcutTile(
                  Icons.settings_outlined,
                  'Settings',
                  CustomerSettings(token: widget.token, showProfile: false),
                ),
                Divider(height: 1, color: theme.colorScheme.outlineVariant),
              ],
              _shortcutTile(
                Icons.privacy_tip_outlined,
                'Language and privacy',
                const PrivacyScreen(),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _shortcutTile(IconData icon, String label, Widget screen) => ListTile(
    leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
    title: Text(label),
    trailing: Icon(
      Icons.chevron_right,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
    onTap: () => _open(screen),
  );

  String? _validateLocation(String? value, TextEditingController other) {
    return (value ?? '').trim().isEmpty && other.text.trim().isNotEmpty
        ? 'Enter both state and district.'
        : null;
  }

  @override
  void dispose() {
    _http.close();
    for (final controller in [_name, _bio, _state, _district]) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final languages = _languages;
    return Scaffold(
      appBar: AppBar(
        title: Text(_editing ? 'Edit profile' : 'My profile'),
        leading: _editing
            ? IconButton(
                icon: const BackButtonIcon(),
                tooltip: 'Back',
                onPressed: _saving || _uploading
                    ? null
                    : () {
                        setState(() => _editing = false);
                        _load();
                      },
              )
            : null,
      ),
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: profileBackdrop(Theme.of(context).colorScheme),
        ),
        child: SafeArea(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : languages == null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_error ?? 'Could not load your profile.'),
                      TextButton(onPressed: _load, child: const Text('Retry')),
                    ],
                  ),
                )
              : !_editing
              ? _summary()
              : Form(
                  key: _form,
                  child: ListView(
                    padding: const EdgeInsets.all(24),
                    children: [
                      const ScreenIntro(
                        icon: Icons.person_outline,
                        title: 'Profile details',
                      ),
                      Center(child: _avatar()),
                      TextButton.icon(
                        onPressed: _uploading || _saving ? null : _uploadPhoto,
                        icon: const Icon(Icons.photo_library_outlined),
                        label: Text(_uploading ? 'Uploading?' : 'Change photo'),
                      ),
                      TextFormField(
                        controller: _name,
                        enabled: !_saving,
                        maxLength: 80,
                        decoration: const InputDecoration(
                          labelText: 'Display name',
                        ),
                        validator: (value) => (value ?? '').trim().isEmpty
                            ? 'Enter a display name.'
                            : null,
                      ),
                      TextFormField(
                        controller: _bio,
                        enabled: !_saving,
                        maxLength: 500,
                        maxLines: 3,
                        decoration: const InputDecoration(labelText: 'Bio'),
                        validator: (value) =>
                            widget.host && (value ?? '').trim().isEmpty
                            ? 'Enter a bio for your host profile.'
                            : null,
                      ),
                      TextFormField(
                        controller: _state,
                        enabled: !_saving,
                        maxLength: 100,
                        decoration: const InputDecoration(labelText: 'State'),
                        validator: (value) =>
                            _validateLocation(value, _district),
                      ),
                      TextFormField(
                        controller: _district,
                        enabled: !_saving,
                        maxLength: 100,
                        decoration: const InputDecoration(
                          labelText: 'District',
                        ),
                        validator: (value) => _validateLocation(value, _state),
                      ),
                      Text(
                        'Languages',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (languages.isEmpty)
                        const Text('No languages are currently available.'),
                      for (final language in languages.entries)
                        CheckboxListTile(
                          title: Text(language.value),
                          value: _selected.contains(language.key),
                          onChanged:
                              _saving ||
                                  (_selected.length >= 10 &&
                                      !_selected.contains(language.key))
                              ? null
                              : (selected) {
                                  setState(() {
                                    if (selected == true) {
                                      _selected.add(language.key);
                                    } else {
                                      _selected.remove(language.key);
                                    }
                                  });
                                },
                        ),
                      if (_error case final error?)
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            error,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: _saving || _uploading ? null : _save,
                        child: Text(
                          _saving
                              ? 'SavingÃƒÆ’Ã‚Â¢ÃƒÂ¢Ã¢â‚¬Å¡Ã‚Â¬Ãƒâ€šÃ‚Â¦'
                              : 'Save profile',
                        ),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}
