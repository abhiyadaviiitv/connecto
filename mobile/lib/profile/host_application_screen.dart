import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../auth/auth_client.dart';
import '../auth/native_providers.dart';
import '../design/connecto_theme.dart';

class HostApplicationScreen extends StatefulWidget {
  const HostApplicationScreen({
    required this.initialName,
    required this.languages,
    required this.initialLanguageIds,
    required this.onApproved,
    super.key,
  });

  final String initialName;
  final Map<String, String> languages;
  final Set<String> initialLanguageIds;
  final ValueChanged<SignedInAccount>? onApproved;

  @override
  State<HostApplicationScreen> createState() => _HostApplicationScreenState();
}

class _HostApplicationScreenState extends State<HostApplicationScreen> {
  final _client = http.Client();
  final _form = GlobalKey<FormState>();
  static const _genderOptions = {
    'woman': 'Woman',
    'man': 'Man',
    'non_binary': 'Non-binary',
    'self_describe': 'Another identity',
    'prefer_not_to_say': 'Prefer not to say',
  };
  static const _slotOptions = {
    'morning': 'Morning (06:00?12:00 IST)',
    'afternoon': 'Afternoon (12:00?17:00 IST)',
    'evening': 'Evening (17:00?22:00 IST)',
    'late_night': 'Late night (22:00?06:00 IST)',
  };
  late final _name = TextEditingController(text: widget.initialName);
  final _mobile = TextEditingController();
  final _bio = TextEditingController();
  String? _gender;
  String? _timeSlot;

  String get _mobileNumber => _mobile.text.replaceAll(RegExp(r'[\s()-]'), '');
  late final Set<String> _languages;
  String? _status;
  String? _reason;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _languages = widget.initialLanguageIds.intersection(
      widget.languages.keys.toSet(),
    );
    _request();
  }

  Future<void> _request({bool submit = false, bool openHost = false}) async {
    if (_busy || (submit && !(_form.currentState?.validate() ?? false))) return;
    if (submit && _languages.isEmpty) {
      setState(() => _error = 'Select at least one language.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final auth = await NativeProviders.auth();
      final token = await auth.currentUser?.getIdToken();
      if (token == null)
        throw const SignInFailure('Sign in again to continue.');
      final api = AuthClient(_client);
      if (openHost) {
        final account = await api.resolveIdentity(token);
        if (account.role != 'host' || account.status != 'active') {
          throw const SignInFailure('Your Host Dashboard is not available.');
        }
        if (mounted) widget.onApproved?.call(account);
        return;
      }
      final result = await api.hostApplication(
        token,
        application: submit
            ? {
                'name': _name.text.trim(),
                'mobileNumber': _mobileNumber,
                'gender': _gender,
                'timeSlot': _timeSlot,
                'bio': _bio.text.trim(),
                'languageIds': _languages.toList(),
              }
            : null,
      );
      if (mounted)
        setState(() {
          _status = result.status;
          _reason = result.reason;
        });
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is SignInFailure
              ? error.message
              : 'Could not connect. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _client.close();
    _name.dispose();
    _mobile.dispose();
    _bio.dispose();
    super.dispose();
  }

  Widget _dropdown(
    String label,
    String? selected,
    Map<String, String> options,
    ValueChanged<String?> change,
  ) => DropdownButtonFormField<String>(
    initialValue: selected,
    isExpanded: true,
    decoration: InputDecoration(labelText: label),
    items: [
      for (final option in options.entries)
        DropdownMenuItem(value: option.key, child: Text(option.value)),
    ],
    onChanged: _busy ? null : (value) => setState(() => change(value)),
    validator: (value) => value == null ? 'Choose an option.' : null,
  );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Become an Expert')),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const ScreenIntro(
                icon: Icons.workspace_premium_outlined,
                title: 'Apply to host',
                description: 'Tell us about yourself and the languages you speak. An administrator reviews each application.',
              ),
              if (_status == 'not_applied') ...[
                TextFormField(
                  controller: _name,
                  enabled: !_busy,
                  maxLength: 80,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Full name'),
                  validator: (value) => (value ?? '').trim().length < 2
                      ? 'Enter your full name.'
                      : null,
                ),
                TextFormField(
                  controller: _mobile,
                  enabled: !_busy,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Mobile number',
                    hintText: '+91?',
                    helperText: 'Include your country code.',
                  ),
                  validator: (_) =>
                      RegExp(r'^\+[1-9]\d{7,14}$').hasMatch(_mobileNumber)
                      ? null
                      : 'Enter a valid mobile number with country code.',
                ),
                const SizedBox(height: 12),
                _dropdown(
                  'Gender',
                  _gender,
                  _genderOptions,
                  (value) => _gender = value,
                ),
                const SizedBox(height: 12),
                _dropdown(
                  'Preferred time slot',
                  _timeSlot,
                  _slotOptions,
                  (value) => _timeSlot = value,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _bio,
                  decoration: const InputDecoration(labelText: 'Host bio'),
                  maxLines: 4,
                  maxLength: 500,
                  enabled: !_busy,
                  validator: (value) => (value ?? '').trim().isEmpty
                      ? 'Enter a short bio.'
                      : null,
                ),
                Text(
                  'Languages',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final language in widget.languages.entries)
                      FilterChip(
                        label: Text(language.value),
                        selected: _languages.contains(language.key),
                        onSelected:
                            _busy ||
                                (_languages.length >= 10 &&
                                    !_languages.contains(language.key))
                            ? null
                            : (selected) => setState(() {
                                if (selected) {
                                  _languages.add(language.key);
                                } else {
                                  _languages.remove(language.key);
                                }
                              }),
                      ),
                  ],
                ),
                if (widget.languages.isEmpty)
                  const Text('No application languages are available.'),
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: _busy || widget.languages.isEmpty
                      ? null
                      : () => _request(submit: true),
                  child: const Text('Submit application'),
                ),
              ] else if (_status != null) ...[
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: switch (_status) {
                      'approved' => const Color(0xFFC2FFD2),
                      'rejected' => colors.errorContainer,
                      'pending' => const Color(0xFFFFDBCA),
                      _ => colors.surfaceContainerLow,
                    },
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        switch (_status) {
                          'approved' => Icons.verified_outlined,
                          'rejected' => Icons.error_outline,
                          'pending' => Icons.schedule,
                          _ => Icons.fact_check_outlined,
                        },
                        color: switch (_status) {
                          'approved' => const Color(0xFF00210F),
                          'rejected' => colors.onErrorContainer,
                          'pending' => const Color(0xFF331200),
                          _ => colors.onSurfaceVariant,
                        },
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              switch (_status) {
                                'pending' => 'Pending admin review',
                                'approved' => 'Application approved',
                                'rejected' => 'Application declined',
                                _ => 'Application status unavailable',
                              },
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(
                                    color: switch (_status) {
                                      'approved' => const Color(0xFF00210F),
                                      'rejected' => colors.onErrorContainer,
                                      'pending' => const Color(0xFF331200),
                                      _ => colors.onSurface,
                                    },
                                  ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              switch (_status) {
                                'pending' => 'You can keep using your customer account while we review your application.',
                                'approved' => 'Your host account is ready.',
                                'rejected' =>
                                  _reason ??
                                      'The review team declined your application.',
                                _ => 'Refresh to check your application.',
                              },
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(
                                    color: switch (_status) {
                                      'approved' => const Color(0xFF00210F),
                                      'rejected' => colors.onErrorContainer,
                                      'pending' => const Color(0xFF331200),
                                      _ => colors.onSurfaceVariant,
                                    },
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (_status == 'approved' && widget.onApproved != null)
                  FilledButton(
                    onPressed: _busy ? null : () => _request(openHost: true),
                    child: const Text('Open Host Dashboard'),
                  ),
              ],
              if (_busy) const Center(child: CircularProgressIndicator()),
              if (_error case final error?) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colors.errorContainer,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      error,
                      style: TextStyle(color: colors.onErrorContainer),
                    ),
                  ),
                ),
              ],
              if (!_busy && (_status != 'not_applied' || _error != null))
                TextButton(
                  onPressed: _request,
                  child: const Text('Refresh status'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
