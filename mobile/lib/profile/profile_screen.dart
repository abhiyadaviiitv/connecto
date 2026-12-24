import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../privacy/language_picker.dart';
import '../design/activity_confirmation.dart';
import '../design/connecto_theme.dart';
import '../design/guftagu_host_theme.dart';
import 'host_application_screen.dart';
import 'profile_transactions.dart';
import '../design/money.dart';
import '../privacy/privacy_client.dart';
import '../privacy/privacy_copy.dart';

import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

import '../calls/recent_calls.dart';
import '../privacy/privacy_screen.dart';
import '../settings/customer_settings.dart';
import '../wallet/recharge_screen.dart';
import '../support/support_screen.dart';

import '../auth/auth_client.dart';
import '../auth/native_providers.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    required this.token,
    required this.host,
    this.onHostApproved,
    this.account,
    this.onDiscover,
    this.client,
    super.key,
  });

  final String token;
  final bool host;
  final SignedInAccount? account;
  final VoidCallback? onDiscover;
  final http.Client? client;
  final ValueChanged<SignedInAccount>? onHostApproved;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen>
    with WidgetsBindingObserver {
  late final _http = widget.client ?? http.Client();
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _bio = TextEditingController();
  final _state = TextEditingController();
  final _district = TextEditingController();
  final _selected = <String>{};
  final _interests = <String>{};
  Map<String, String> _interestOptions = {};
  bool _interestsEdited = false;
  Map<String, String>? _languages;
  String? _error;
  bool _loading = true;
  bool _saving = false;
  bool _editing = false;
  bool _uploading = false;
  String? _avatarUrl;
  DateTime? _memberSince;
  String? _approvalStatus;
  String? _locale;
  bool _savingLanguage = false;
  late Future<int> _balance;
  static final _storeUrl = Uri.tryParse(
    const String.fromEnvironment('CONNECTO_STORE_URL'),
  );
  static const _supportEmail = String.fromEnvironment('CONNECTO_SUPPORT_EMAIL');

  Future<int> _loadBalance() async {
    var token = widget.token;
    if (widget.client == null) {
      final auth = await NativeProviders.auth();
      final fresh = await auth.currentUser?.getIdToken();
      if (fresh == null)
        throw const SignInFailure('Sign in again to view your balance.');
      token = fresh;
    }
    final response = await _http
        .get(
          AuthClient.endpoint('/api/wallet/balance'),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) throw const FormatException();
    return (jsonDecode(response.body) as Map<String, dynamic>)['totalPaise']
        as int;
  }

  Future<void> _loadLanguage() async {
    try {
      final result = await PrivacyClient(_http).load();
      if (mounted) setState(() => _locale = result.locale);
    } catch (_) {
      // Profile details and wallet remain useful while privacy is unavailable.
    }
  }

  Future<void> _changeLanguage() async {
    if (_savingLanguage) return;
    final locale = await pickLanguage(context, _locale ?? 'en');
    if (!mounted || locale == null || locale == _locale) return;
    setState(() => _savingLanguage = true);
    try {
      final updated = await PrivacyClient(_http).load(locale: locale);
      if (mounted) setState(() => _locale = updated.locale);
    } catch (_) {
      if (mounted) _notice('Could not save your language. Try again.');
    } finally {
      if (mounted) setState(() => _savingLanguage = false);
    }
  }

  void _notice(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  Future<void> _launch(Uri uri) async {
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // An external app may be unavailable.
    }
    if (mounted) _notice('Could not open the link.');
  }

  Future<void> _openWallet() async {
    await _open(RechargeScreen(onDiscover: widget.onDiscover));
    if (mounted) await _refreshBalance();
  }

  Future<void> _refreshBalance() async {
    final next = _loadBalance();
    setState(() {
      _balance = next;
    });
    try {
      await next;
    } catch (_) {
      // The balance button reflects the failed request.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !widget.host &&
        ModalRoute.isCurrentOf(context) == true) {
      _refreshBalance();
    }
  }

  @override
  void initState() {
    super.initState();
    if (!widget.host) {
      WidgetsBinding.instance.addObserver(this);
      _balance = _loadBalance();
    }
    _loadLanguage();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await AuthClient(_http)
          .profile(widget.token, includeInterests: true);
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
        _interestOptions = {
          for (final item in (data['categories'] as List? ?? const []))
            item['id'] as String: item['label'] as String,
        };
        _interests
          ..clear()
          ..addAll(
            (data['categoryIds'] as List? ?? const [])
                .whereType<String>()
                .where(_interestOptions.containsKey),
          );
        _interestsEdited = false;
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
    if (_saving || _uploading || !(_form.currentState?.validate() ?? false))
      return;
    if (_state.text.trim().isEmpty != _district.text.trim().isEmpty) {
      setState(() => _error = 'Choose your city or district.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    final state = _state.text.trim();
    try {
      final saved = await AuthClient(_http).profile(
        widget.token,
        changes: {
          'displayName': _name.text.trim(),
          'bio': _bio.text.trim(),
          'location': state.isEmpty
              ? null
              : {'state': state, 'district': _district.text.trim()},
          'languageIds': _selected.toList(),
          if (_interestsEdited) 'categoryIds': _interests.toList(),
        },
      );
      if (!mounted) return;
      setState(() {
        _name.text = saved['displayName'] as String;
        _bio.text = saved['bio'] as String;
        _editing = false;
        _interestsEdited = false;
      });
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

  Widget _avatar({double size = 76}) {
    final uri = Uri.tryParse(_avatarUrl ?? '');
    return ClipOval(
      child: SizedBox.square(
        dimension: size,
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
    backgroundColor: widget.host ? guftaguMint : null,
    foregroundColor: widget.host ? guftaguTeal : null,
    child: Text(
      _name.text.trim().isEmpty
          ? '?'
          : _name.text.trim().characters.first.toUpperCase(),
    ),
  );

  Future<void> _open(Widget screen) =>
      Navigator.of(context)
          .push<void>(MaterialPageRoute(builder: (_) => screen));

  Widget _summary() {
    final theme = Theme.of(context);
    final date = _memberSince;
    final summary = ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        Card(
          shape: widget.host
              ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(24))
              : null,
          clipBehavior: widget.host ? Clip.antiAlias : null,
          child: Ink(
            decoration: widget.host
                ? const BoxDecoration(gradient: guftaguPanel)
                : null,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: DefaultTextStyle.merge(
                style: TextStyle(color: widget.host ? guftaguCream : null),
                child: Column(
                  children: [
                    if (widget.host)
                      DecoratedBox(
                        decoration: const BoxDecoration(
                          color: guftaguCoral,
                          shape: BoxShape.circle,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(3),
                          child: _avatar(size: 84),
                        ),
                      )
                    else
                      _avatar(),
                    const SizedBox(height: 10),
                    Text(
                      _name.text,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        color: widget.host ? guftaguCream : null,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    if (date != null)
                      Text(
                        'Member since ${MaterialLocalizations.of(context).formatMonthYear(date.toLocal())}',
                      ),
                    if (_approvalStatus case final status?)
                      Chip(
                        backgroundColor: widget.host ? guftaguMint : null,
                        label: Text('Application: $status'),
                      ),
                    if (widget.host && _bio.text.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(_bio.text, textAlign: TextAlign.center),
                    ],
                    if (widget.host && _selected.isNotEmpty)
                      Text(
                        _selected.map((id) => _languages?[id] ?? id).join(', '),
                        textAlign: TextAlign.center,
                      ),
                    if (_interests.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 6,
                        children: [
                          for (final id in _interests)
                            Chip(label: Text(_interestOptions[id]!)),
                        ],
                      ),
                    ],
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: widget.host ? guftaguMint : null,
                              side: widget.host
                                  ? const BorderSide(color: guftaguMint)
                                  : null,
                              shape: const StadiumBorder(),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                            ),
                            onPressed: () => setState(() => _editing = true),
                            child: const Text(
                              'Edit Profile',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                        if (!widget.host) ...[
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton(
                              style: FilledButton.styleFrom(
                                shape: const StadiumBorder(),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                              ),
                              onPressed: _openWallet,
                              child: const Text(
                                'Add Balance',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (!widget.host) ...[
          const SizedBox(height: 12),
          Material(
            color: theme.colorScheme.primaryContainer,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(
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
        const SizedBox(height: 12),
        if (!widget.host) ...[
          _shortcut(
            Icons.history,
            'Recents',
            () => _open(
              RecentCalls(
                token: widget.token,
                account: widget.account,
                onDiscover: widget.onDiscover,
              ),
            ),
          ),
          _shortcut(
            Icons.swap_horiz,
            'Transactions',
            () => _open(ProfileTransactions(onDiscover: widget.onDiscover)),
          ),
        ],
        _shortcut(
          Icons.translate,
          'Change language',
          _changeLanguage,
          detail: _savingLanguage ? 'Saving' : privacyLanguages[_locale],
        ),
        if (_storeUrl case final url?
            when url.scheme == 'https' && url.host.isNotEmpty) ...[
          _shortcut(Icons.star_outline, 'Rate Guftagu', () => _launch(url)),
          _shortcut(Icons.share_outlined, 'Copy app link', () async {
            await Clipboard.setData(ClipboardData(text: url.toString()));
            if (mounted) _notice('App link copied.');
          }),
        ],
        if (!widget.host || _supportEmail.contains('@'))
          _shortcut(
            Icons.mail_outline,
            'Contact us',
            () => widget.host
                ? _launch(Uri(scheme: 'mailto', path: _supportEmail))
                : _open(const SupportScreen()),
          ),
        if (widget.host)
          _shortcut(
            Icons.privacy_tip_outlined,
            'Privacy',
            () => _open(const PrivacyScreen(host: true)),
          ),
        if (widget.host)
          _shortcut(Icons.logout, 'Log out', () async {
            final accepted = await confirmActivity(
              context,
              icon: Icons.logout,
              title: 'Log out?',
              description:
                  'Use your registered sign-in method to return to Guftagu.',
              confirm: 'Log out',
            );
            if (mounted && accepted) {
              Navigator.of(context).popUntil((route) => route.isFirst);
            }
          }),
        const SizedBox(height: 10),
        Text.rich(
          TextSpan(
            children: [
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                child: Icon(
                  Icons.verified_user_outlined,
                  size: 16,
                  color: theme.colorScheme.secondary,
                ),
              ),
              const TextSpan(text: '  Safe and secure sign-in'),
            ],
          ),
          textAlign: TextAlign.center,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.secondary,
          ),
        ),
      ],
    );
    return widget.host
        ? summary
        : RefreshIndicator(onRefresh: _refreshBalance, child: summary);
  }

  Widget _shortcut(
    IconData icon,
    String label,
    VoidCallback onTap, {
    String? detail,
  }) => Card(
    child: ListTile(
      leading: widget.host
          ? Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: guftaguMint,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: guftaguTeal, size: 20),
            )
          : Icon(icon, color: Theme.of(context).colorScheme.primary),
      title: Text(label),
      trailing: detail == null ? const Icon(Icons.chevron_right) : Text(detail),
      onTap: onTap,
    ),
  );

  Map<String, List<String>>? _districtCatalog;

  Future<void> _pickLocation({required bool state}) async {
    try {
      if (_districtCatalog == null) {
        final json = await rootBundle.loadString(
          'assets/profile/india-districts.json',
        );
        _districtCatalog = (jsonDecode(json) as Map<String, dynamic>).map(
          (name, districts) =>
              MapEntry(name, List<String>.from(districts as List)),
        );
      }
    } catch (_) {
      if (mounted) _notice('Could not load locations. Try again.');
      return;
    }
    if (!mounted || !_editing) return;
    final catalog = _districtCatalog!;
    final currentState = _state.text;
    final stateKey = catalog.keys
        .where(
          (name) => name.toLowerCase() == currentState.trim().toLowerCase(),
        )
        .firstOrNull;
    final saved = state ? currentState : _district.text;
    final values = <String>{
      ...state ? catalog.keys : (catalog[stateKey] ?? const <String>[]),
      if (saved.isNotEmpty) saved,
    }.toList()..sort();
    var query = '';
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) {
          final matches = values
              .where((value) => value.toLowerCase().contains(query))
              .toList();
          return AlertDialog(
            title: Text(
              state ? 'Select state or UT' : 'Select city or district',
            ),
            content: SizedBox(
              width: 360,
              height: 320,
              child: Column(
                children: [
                  TextField(
                    decoration: const InputDecoration(
                      labelText: 'Search locations',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (value) =>
                        update(() => query = value.trim().toLowerCase()),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: matches.isEmpty
                        ? const Center(child: Text('No matching locations.'))
                        : ListView.builder(
                            itemCount: matches.length,
                            itemBuilder: (context, index) => ListTile(
                              title: Text(matches[index]),
                              selected: matches[index] == saved,
                              onTap: () =>
                                  Navigator.pop(context, matches[index]),
                            ),
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              if (state && currentState.isNotEmpty)
                TextButton(
                  onPressed: () => Navigator.pop(context, ''),
                  child: const Text('Clear location'),
                ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
            ],
          );
        },
      ),
    );
    if (!mounted || !_editing || choice == null || choice == saved) return;
    setState(() {
      if (state) {
        _state.text = choice;
        _district.clear();
      } else {
        _district.text = choice;
      }
      _error = null;
    });
  }

  InputDecoration _editDecoration(IconData icon, {bool dropdown = false}) =>
      InputDecoration(
        filled: true,
        fillColor: Colors.white,
        prefixIcon: Icon(icon, color: widget.host ? guftaguTeal : null),
        suffixIcon: dropdown ? const Icon(Icons.keyboard_arrow_down) : null,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
      );

  Widget _editField(String label, Widget child) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 3, bottom: 4),
          child: Text(label, style: Theme.of(context).textTheme.titleSmall),
        ),
        child,
      ],
    ),
  );

  Widget _editSelector(String value, IconData icon, VoidCallback? open) =>
      Semantics(
        button: true,
        enabled: open != null,
        child: ExcludeFocus(
          excluding: open == null,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: open,
            child: InputDecorator(
              decoration: _editDecoration(
                icon,
                dropdown: true,
              ).copyWith(enabled: open != null),
              child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
        ),
      );

  Widget _editor(Map<String, String> languages) {
    final busy = _saving || _uploading;
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.only(top: 8, bottom: 24),
        child: Center(
          child: SizedBox(
            width: (constraints.maxWidth * .90).clamp(0.0, 480.0),
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Stack(
                      children: [
                        DecoratedBox(
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(3),
                            child: _avatar(size: 112),
                          ),
                        ),
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: widget.host ? guftaguTeal : colors.primary,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 2),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: Icon(
                                Icons.camera_alt_outlined,
                                color: colors.onPrimary,
                                size: 18,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Center(
                    child: TextButton.icon(
                      onPressed: busy ? null : _uploadPhoto,
                      icon: const Icon(Icons.photo_library_outlined),
                      label: Text(
                        _uploading ? 'Uploading photo' : 'Change photo',
                      ),
                    ),
                  ),
                  _editField(
                    'Display name',
                    TextFormField(
                      controller: _name,
                      enabled: !busy,
                      maxLength: 80,
                      buildCounter: (
                        _, {
                        required currentLength,
                        required isFocused,
                        maxLength,
                      }) => null,
                      decoration: _editDecoration(Icons.person_outline),
                      validator: (value) => (value ?? '').trim().isEmpty
                          ? 'Enter a display name.'
                          : null,
                    ),
                  ),
                  _editField(
                    'Bio',
                    TextFormField(
                      controller: _bio,
                      enabled: !busy,
                      maxLength: 500,
                      minLines: 1,
                      maxLines: 2,
                      buildCounter: (
                        _, {
                        required currentLength,
                        required isFocused,
                        maxLength,
                      }) => null,
                      decoration: _editDecoration(Icons.edit_outlined),
                      validator: (value) =>
                          widget.host && (value ?? '').trim().isEmpty
                          ? 'Enter a bio for your host profile.'
                          : null,
                    ),
                  ),
                  _editField(
                    'State',
                    _editSelector(
                      _state.text.isEmpty ? 'Select state or UT' : _state.text,
                      Icons.location_on_outlined,
                      busy ? null : () => _pickLocation(state: true),
                    ),
                  ),
                  _editField(
                    'City or district',
                    _editSelector(
                      _state.text.isEmpty
                          ? 'Select state first'
                          : _district.text.isEmpty
                          ? 'Select city or district'
                          : _district.text,
                      Icons.location_city_outlined,
                      busy || _state.text.isEmpty
                          ? null
                          : () => _pickLocation(state: false),
                    ),
                  ),
                  _editField(
                    'Language',
                    _editSelector(
                      _selected.isEmpty
                          ? 'Select languages'
                          : _selected
                                .map((id) => languages[id] ?? id)
                                .join(', '),
                      Icons.translate,
                      busy || languages.isEmpty
                          ? null
                          : () => _pickProfileLanguages(languages),
                    ),
                  ),
                  if (_interestOptions.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Interests',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final option in _interestOptions.entries)
                          FilterChip(
                            label: Text(option.value),
                            selected: _interests.contains(option.key),
                            onSelected:
                                busy ||
                                    (_interests.length >= 10 &&
                                        !_interests.contains(option.key))
                                ? null
                                : (selected) => setState(() {
                                    if (selected) {
                                      _interests.add(option.key);
                                    } else {
                                      _interests.remove(option.key);
                                    }
                                    _interestsEdited = true;
                                  }),
                          ),
                      ],
                    ),
                  ],
                  if (_error case final error?)
                    Semantics(
                      liveRegion: true,
                      child: Text(error, style: TextStyle(color: colors.error)),
                    ),
                  const SizedBox(height: 8),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: widget.host ? guftaguTeal : null,
                      shape: const StadiumBorder(),
                    ),
                    onPressed: busy ? null : _save,
                    child: Text(_saving ? 'Saving' : 'Save Profile'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pickProfileLanguages(Map<String, String> languages) async {
    final draft = Set<String>.of(_selected);
    final result = await showDialog<Set<String>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Select languages'),
          content: SizedBox(
            width: 320,
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final language in languages.entries)
                  CheckboxListTile(
                    title: Text(language.value),
                    value: draft.contains(language.key),
                    onChanged:
                        draft.length >= 10 && !draft.contains(language.key)
                        ? null
                        : (selected) => update(() {
                            if (selected == true) {
                              draft.add(language.key);
                            } else {
                              draft.remove(language.key);
                            }
                          }),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, draft),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
    if (mounted && result != null) {
      setState(
        () => _selected
          ..clear()
          ..addAll(result),
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (widget.client == null) _http.close();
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
        backgroundColor: widget.host ? guftaguCream : null,
        title: widget.host
            ? Row(
                children: [
                  const GuftaguMark(),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(_editing ? 'Edit Profile' : 'My Profile'),
                  ),
                ],
              )
            : Text(_editing ? 'Edit Profile' : 'My Profile'),
        actions: [
          if (_editing)
            TextButton(
              onPressed: _saving || _uploading ? null : _save,
              child: const Text('Done'),
            ),
          if (!_editing && !widget.host) ...[
            FutureBuilder<int>(
              future: _balance,
              builder: (context, snapshot) => FilledButton.icon(
                onPressed: snapshot.hasError ? _refreshBalance : _openWallet,
                style: FilledButton.styleFrom(
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                iconAlignment: IconAlignment.end,
                icon: const Icon(Icons.add_circle, size: 18),
                label: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 105),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      snapshot.hasData
                          ? formatPaise(snapshot.data!)
                          : snapshot.hasError
                          ? 'Retry balance'
                          : 'Wallet',
                    ),
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Settings',
              icon: const Icon(Icons.settings_outlined),
              onPressed: () async {
                await _open(
                  CustomerSettings(token: widget.token, showProfile: false),
                );
                if (mounted) await _loadLanguage();
              },
            ),
          ],
        ],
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
        decoration: guftaguBackdrop,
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
              : _editor(languages),
        ),
      ),
    );
  }
}
