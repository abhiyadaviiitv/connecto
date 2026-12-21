import 'package:flutter/material.dart';
import 'package:country_picker/country_picker.dart';
import 'package:phone_numbers_parser/phone_numbers_parser.dart';
import 'package:http/http.dart' as http;

import '../auth/auth_client.dart';
import '../auth/native_providers.dart';
import '../design/customer_activity.dart';

class HostApplicationScreen extends StatefulWidget {
  const HostApplicationScreen({
    required this.initialName,
    required this.languages,
    required this.initialLanguageIds,
    required this.onApproved,
    this.client,
    this.tokenProvider,
    super.key,
  });

  final String initialName;
  final Map<String, String> languages;
  final Set<String> initialLanguageIds;
  final ValueChanged<SignedInAccount>? onApproved;
  final http.Client? client;
  final Future<String?> Function()? tokenProvider;

  @override
  State<HostApplicationScreen> createState() => _HostApplicationScreenState();
}

class _HostApplicationScreenState extends State<HostApplicationScreen> {
  late final _client = widget.client ?? http.Client();
  final _form = GlobalKey<FormState>();
  final _languageField = GlobalKey();
  static const _hero = 'assets/profile/become-a-connecto-expert.png';
  static const _genderOptions = {
    'woman': 'Woman',
    'man': 'Man',
    'non_binary': 'Non-binary',
    'self_describe': 'Another identity',
    'prefer_not_to_say': 'Prefer not to say',
  };
  static const _slotOptions = {
    'morning': 'Morning (06:00 - 12:00 IST)',
    'afternoon': 'Afternoon (12:00 - 17:00 IST)',
    'evening': 'Evening (17:00 - 22:00 IST)',
    'late_night': 'Late night (22:00 - 06:00 IST)',
  };
  late final _name = TextEditingController(text: widget.initialName);
  final _mobile = TextEditingController();
  final _bio = TextEditingController();
  String? _gender;
  String? _timeSlot;

  Country _country = Country.parse('IN');
  String get _mobileNumber {
    final value = _mobile.text.replaceAll(RegExp(r'[\s()-]'), '');
    if (value.isEmpty || value.startsWith('+')) return value;
    return '+${_country.phoneCode}$value';
  }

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
    if (_busy) return;
    if (submit) {
      final invalid = _form.currentState?.validateGranularly();
      if (invalid == null) return;
      if (invalid.isNotEmpty) {
        await Scrollable.ensureVisible(
          invalid.first.context,
          duration: const Duration(milliseconds: 220),
        );
        return;
      }
      if (_languages.isEmpty) {
        setState(() => _error = 'Select at least one language.');
        if (_languageField.currentContext case final field?) {
          await Scrollable.ensureVisible(
            field,
            duration: const Duration(milliseconds: 220),
          );
        }
        return;
      }
      FocusScope.of(context).unfocus();
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final token = await (widget.tokenProvider ?? _firebaseToken)();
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

  Future<String?> _firebaseToken() async {
    final user = (await NativeProviders.auth()).currentUser;
    final verifiedPhone = user?.phoneNumber;
    if (mounted && _mobile.text.isEmpty && verifiedPhone != null) {
      try {
        final number = PhoneNumber.parse(verifiedPhone);
        setState(() {
          _country = Country.parse(number.isoCode.name);
          _mobile.text = number.nsn;
        });
      } on PhoneNumberException {
        _mobile.text = verifiedPhone;
      }
    }
    return user?.getIdToken();
  }

  @override
  void dispose() {
    if (widget.client == null) _client.close();
    _name.dispose();
    _mobile.dispose();
    _bio.dispose();
    super.dispose();
  }

  InputDecoration _decoration(String label, IconData icon) => InputDecoration(
    labelText: label,
    prefixIcon: Icon(icon, size: 20),
    filled: true,
    fillColor: Colors.white,
    isDense: true,
    counterText: '',
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: Color(0xFFCCC8DF)),
    ),
  );

  Widget _dropdown(
    String label,
    IconData icon,
    String? selected,
    Map<String, String> options,
    ValueChanged<String?> change,
  ) => DropdownButtonFormField<String>(
    initialValue: selected,
    isExpanded: true,
    decoration: _decoration(label, icon),
    borderRadius: BorderRadius.circular(14),
    items: [
      for (final option in options.entries)
        DropdownMenuItem(
          value: option.key,
          child: Text(option.value, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: _busy ? null : (value) => setState(() => change(value)),
    validator: (value) => value == null ? 'Choose an option.' : null,
  );

  Future<void> _pickLanguages() async {
    final selected = Set<String>.of(_languages);
    var query = '';
    final result = await showDialog<Set<String>>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Languages'),
          content: SizedBox(
            width: 400,
            height: MediaQuery.sizeOf(context).height * 0.38,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  decoration: const InputDecoration(
                    labelText: 'Search languages',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (value) =>
                      update(() => query = value.trim().toLowerCase()),
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final language in widget.languages.entries)
                        if (language.value.toLowerCase().contains(query))
                          CheckboxListTile(
                            title: Text(language.value),
                            value: selected.contains(language.key),
                            onChanged:
                                selected.length >= 10 &&
                                    !selected.contains(language.key)
                                ? null
                                : (enabled) => update(() {
                                    if (enabled == true) {
                                      selected.add(language.key);
                                    } else {
                                      selected.remove(language.key);
                                    }
                                  }),
                          ),
                      if (!widget.languages.values.any(
                        (value) => value.toLowerCase().contains(query),
                      ))
                        const Padding(
                          padding: EdgeInsets.all(12),
                          child: Text('No matching languages.'),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: activityButtonStyle,
              onPressed: () => Navigator.pop(dialog, selected),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
    if (result != null && mounted) {
      setState(() {
        _languages
          ..clear()
          ..addAll(result);
        if (_error == 'Select at least one language.') _error = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final applying = _status == 'not_applied';
    return Scaffold(
      appBar: activityAppBar('Become an Expert'),
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: activityGradient),
        child: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Form(
                key: _form,
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (applying) ...[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(20),
                          child: AspectRatio(
                            aspectRatio: 2,
                            child: Image.asset(
                              _hero,
                              fit: BoxFit.contain,
                              semanticLabel: 'Become an Expert on Connecto. Share your knowledge, help users and earn with your expertise. Reach more users, earn for your sessions, and get a verified badge.',
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Card(
                          color: Colors.white,
                          margin: EdgeInsets.zero,
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.info_outline,
                                  size: 18,
                                  color: activityBlue,
                                ),
                                SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'An administrator reviews each application before approval.',
                                    style: TextStyle(color: activityMuted),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Card(
                          color: Colors.white,
                          margin: EdgeInsets.zero,
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                TextFormField(
                                  controller: _name,
                                  enabled: !_busy,
                                  maxLength: 80,
                                  textCapitalization: TextCapitalization.words,
                                  textInputAction: TextInputAction.next,
                                  decoration: _decoration(
                                    'Full name',
                                    Icons.person_outline,
                                  ),
                                  validator: (value) =>
                                      (value ?? '').trim().length < 2
                                      ? 'Enter your full name.'
                                      : null,
                                ),
                                const SizedBox(height: 8),
                                TextFormField(
                                  controller: _mobile,
                                  enabled: !_busy,
                                  keyboardType: TextInputType.phone,
                                  textInputAction: TextInputAction.next,
                                  decoration:
                                      _decoration(
                                        'Mobile number',
                                        Icons.phone_outlined,
                                      ).copyWith(
                                        prefixIcon: TextButton(
                                          onPressed: _busy
                                              ? null
                                              : () => showCountryPicker(
                                                  context: context,
                                                  showPhoneCode: true,
                                                  onSelect: (country) =>
                                                      setState(
                                                        () =>
                                                            _country = country,
                                                      ),
                                                ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text('+${_country.phoneCode}'),
                                              const Icon(
                                                Icons.arrow_drop_down,
                                                size: 18,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                  validator: (_) =>
                                      RegExp(r'^\+[1-9]\d{7,14}$')
                                          .hasMatch(_mobileNumber)
                                      ? null
                                      : 'Enter a valid mobile number.',
                                ),
                                const SizedBox(height: 8),
                                LayoutBuilder(
                                  builder: (context, constraints) {
                                    final gender = _dropdown(
                                      'Gender',
                                      Icons.person_outline,
                                      _gender,
                                      _genderOptions,
                                      (value) => _gender = value,
                                    );
                                    final slot = _dropdown(
                                      'Preferred time slot',
                                      Icons.schedule,
                                      _timeSlot,
                                      _slotOptions,
                                      (value) => _timeSlot = value,
                                    );
                                    return constraints.maxWidth >= 300 &&
                                            MediaQuery.textScalerOf(context)
                                                    .scale(14) <=
                                                16
                                        ? Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Expanded(child: gender),
                                              const SizedBox(width: 8),
                                              Expanded(child: slot),
                                            ],
                                          )
                                        : Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              gender,
                                              const SizedBox(height: 8),
                                              slot,
                                            ],
                                          );
                                  },
                                ),
                                const SizedBox(height: 8),
                                InkWell(
                                  key: _languageField,
                                  borderRadius: BorderRadius.circular(14),
                                  onTap: _busy || widget.languages.isEmpty
                                      ? null
                                      : _pickLanguages,
                                  child: InputDecorator(
                                    decoration:
                                        _decoration(
                                          'Languages',
                                          Icons.translate,
                                        ).copyWith(
                                          errorText: _error == 'Select at least one language.'
                                              ? _error
                                              : null,
                                          suffixIcon: const Icon(
                                            Icons.arrow_drop_down,
                                          ),
                                        ),
                                    child: Text(
                                      widget.languages.isEmpty
                                          ? 'No languages available'
                                          : _languages.isEmpty
                                          ? 'Choose languages'
                                          : _languages
                                                .map(
                                                  (id) => widget.languages[id]!,
                                                )
                                                .join(', '),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                TextFormField(
                                  controller: _bio,
                                  decoration:
                                      _decoration(
                                        'Host bio',
                                        Icons.edit_outlined,
                                      ).copyWith(
                                        hintText: 'Tell us about your expertise and experience.',
                                      ),
                                  minLines: 2,
                                  maxLines: 3,
                                  maxLength: 500,
                                  enabled: !_busy,
                                  textCapitalization:
                                      TextCapitalization.sentences,
                                  validator: (value) =>
                                      (value ?? '').trim().isEmpty
                                      ? 'Enter a short bio.'
                                      : null,
                                ),
                              ],
                            ),
                          ),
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
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(
                                            color: switch (_status) {
                                              'approved' => const Color(
                                                0xFF00210F,
                                              ),
                                              'rejected' =>
                                                colors.onErrorContainer,
                                              'pending' => const Color(
                                                0xFF331200,
                                              ),
                                              _ => colors.onSurface,
                                            },
                                          ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      switch (_status) {
                                        'pending' => 'You can keep using your customer account while we review your application.',
                                        'approved' =>
                                          'Your host account is ready.',
                                        'rejected' => _reason ?? 'The review team declined your application.',
                                        _ =>
                                          'Refresh to check your application.',
                                      },
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            color: switch (_status) {
                                              'approved' => const Color(
                                                0xFF00210F,
                                              ),
                                              'rejected' =>
                                                colors.onErrorContainer,
                                              'pending' => const Color(
                                                0xFF331200,
                                              ),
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
                            onPressed: _busy
                                ? null
                                : () => _request(openHost: true),
                            child: const Text('Open Host Dashboard'),
                          ),
                      ],
                      if (_busy)
                        const Center(child: CircularProgressIndicator()),
                      if (_error case final error?
                          when error != 'Select at least one language.') ...[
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
                      if (!_busy &&
                          (_status != 'not_applied' || _error != null))
                        TextButton(
                          onPressed: _request,
                          child: const Text('Refresh status'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: applying
          ? Material(
              color: Colors.white,
              child: SafeArea(
                top: false,
                minimum: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 448),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        icon: const Icon(Icons.send_outlined),
                        style: activityButtonStyle,
                        onPressed: _busy || widget.languages.isEmpty
                            ? null
                            : () => _request(submit: true),
                        label: Text(
                          _busy ? 'Submitting...' : 'Submit application',
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            )
          : null,
    );
  }
}
