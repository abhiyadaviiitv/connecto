import 'package:flutter/material.dart';

import '../design/connecto_theme.dart';
import '../design/guftagu_host_theme.dart';

enum OnboardingAccountType { customer, host }

const _developmentConsentVersion = 'connecto-consent-dev-v1';

class OnboardingSubmission {
  const OnboardingSubmission({
    required this.birthDate,
    this.contactPhone,
    required this.accountType,
    required this.consentVersion,
  });

  final String birthDate;
  final String? contactPhone;
  final OnboardingAccountType accountType;
  final String consentVersion;

  Map<String, Object> toJson() => {
    'birthDate': birthDate,
    if (contactPhone != null) 'contactPhone': contactPhone!,
    'accountType': accountType.name,
    'consent': {
      'version': consentVersion,
      'termsAccepted': true,
      'privacyAccepted': true,
      if (consentVersion != _developmentConsentVersion)
        'processingAccepted': true,
    },
  };
}

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({
    required this.consentVersion,
    required this.openTerms,
    required this.openPrivacyPolicy,
    required this.submit,
    this.initialContactPhone,
    this.showContactPhone = false,
    super.key,
  });

  final String consentVersion;
  final String? initialContactPhone;
  final bool showContactPhone;
  final VoidCallback openTerms;
  final VoidCallback openPrivacyPolicy;
  final Future<String?> Function(OnboardingSubmission) submit;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _form = GlobalKey<FormState>();
  final _birthDate = TextEditingController();
  late final _contactPhone = TextEditingController(
    text: widget.initialContactPhone,
  );
  static final _dateFormat = RegExp(r'^\d{4}-\d{2}-\d{2}$');
  OnboardingAccountType _accountType = OnboardingAccountType.customer;
  bool _termsAccepted = false;
  bool _privacyAccepted = false;
  bool _processingAccepted = false;
  bool _submitting = false;
  bool _submitted = false;
  String? _error;

  String? _validateBirthDate(String? value) {
    final text = value?.trim() ?? '';
    if (!_dateFormat.hasMatch(text))
      return 'Enter your birth date as YYYY-MM-DD.';
    final date = DateTime.tryParse('${text}T00:00:00Z');
    if (date == null ||
        date.year < 1 ||
        !date.toIso8601String().startsWith('${text}T')) {
      return 'Enter a valid birth date.';
    }
    return null;
  }

  Future<void> _submit() async {
    if (_submitting || _submitted || !_form.currentState!.validate()) return;
    final development = widget.consentVersion == _developmentConsentVersion;
    if (!_termsAccepted ||
        !_privacyAccepted ||
        (!development && !_processingAccepted)) {
      setState(
        () => _error = development
            ? 'Agree to the Terms of Service and acknowledge the Privacy Notice to continue.'
            : 'Accept all three required items to continue.',
      );
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });
    String? error;
    try {
      error = await widget.submit(
        OnboardingSubmission(
          birthDate: _birthDate.text.trim(),
          contactPhone:
              widget.showContactPhone && _contactPhone.text.trim().isNotEmpty
              ? _contactPhone.text.trim()
              : null,
          accountType: _accountType,
          consentVersion: widget.consentVersion,
        ),
      );
    } catch (_) {
      error = 'Could not submit onboarding. Try again.';
    }
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _submitted = error == null;
      _error = error;
    });
  }

  @override
  void dispose() {
    _birthDate.dispose();
    _contactPhone.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final development = widget.consentVersion == _developmentConsentVersion;
    final editable = !_submitting && !_submitted;
    return Scaffold(
      backgroundColor: guftaguCream,
      appBar: AppBar(
        backgroundColor: guftaguCream,
        title: const Row(
          children: [
            GuftaguMark(),
            SizedBox(width: 8),
            Flexible(child: Text('Set up your account')),
          ],
        ),
      ),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const ScreenIntro(
                icon: Icons.verified_user_outlined,
                title: 'Age and consent',
                description: 'You must be 18 or older to use Guftagu.',
              ),
              TextFormField(
                controller: _birthDate,
                enabled: editable,
                keyboardType: TextInputType.datetime,
                decoration: const InputDecoration(
                  labelText: 'Date of birth',
                  hintText: 'YYYY-MM-DD',
                ),
                validator: _validateBirthDate,
              ),
              const SizedBox(height: 16),
              if (widget.showContactPhone) ...[
                TextFormField(
                  controller: _contactPhone,
                  enabled: editable,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Contact mobile number',
                    hintText: '+919876543210',
                  ),
                  validator: (value) {
                    final phone = value?.trim() ?? '';
                    return phone.isEmpty ||
                            RegExp(r'^\+[1-9]\d{6,14}$').hasMatch(phone)
                        ? null
                        : 'Enter a mobile number with its country code.';
                  },
                ),
                const SizedBox(height: 12),
              ],
              SegmentedButton<OnboardingAccountType>(
                segments: const [
                  ButtonSegment(
                    value: OnboardingAccountType.customer,
                    label: Text('Customer'),
                  ),
                  ButtonSegment(
                    value: OnboardingAccountType.host,
                    label: Text('Host applicant'),
                  ),
                ],
                selected: {_accountType},
                onSelectionChanged: editable
                    ? (selection) =>
                          setState(() => _accountType = selection.single)
                    : null,
              ),
              if (_accountType == OnboardingAccountType.host) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.info_outline,
                        size: 18,
                        color: Theme.of(context).colorScheme.onPrimaryContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Host applications require administrator approval.',
                          style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onPrimaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
                  spacing: 4,
                  children: [
                    TextButton(
                      onPressed: widget.openTerms,
                      child: const Text('Read Terms of Service'),
                    ),
                    TextButton(
                      onPressed: widget.openPrivacyPolicy,
                      child: Text(
                        development
                            ? 'Read Privacy Notice'
                            : 'Read Privacy Policy',
                      ),
                    ),
                  ],
                ),
              ),
              Material(
                color: Theme.of(context).colorScheme.surfaceContainerLowest,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: BorderSide(
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    CheckboxListTile(
                      title: Text(
                        development
                            ? 'I agree to the Terms of Service'
                            : 'I accept the Terms of Service',
                      ),
                      value: _termsAccepted,
                      onChanged: editable
                          ? (value) =>
                                setState(() => _termsAccepted = value == true)
                          : null,
                    ),
                    Divider(
                      height: 1,
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                    CheckboxListTile(
                      title: Text(
                        development
                            ? 'I acknowledge the Privacy Notice'
                            : 'I acknowledge and accept the Privacy Policy',
                      ),
                      value: _privacyAccepted,
                      onChanged: editable
                          ? (value) =>
                                setState(() => _privacyAccepted = value == true)
                          : null,
                    ),
                    if (!development) ...[
                      Divider(
                        height: 1,
                        color: Theme.of(context).colorScheme.outlineVariant,
                      ),
                      CheckboxListTile(
                        title: const Text(
                          'I consent to the personal information processing described in the Privacy Policy',
                        ),
                        value: _processingAccepted,
                        onChanged: editable
                            ? (value) => setState(
                                () => _processingAccepted = value == true,
                              )
                            : null,
                      ),
                    ],
                  ],
                ),
              ),
              if (_error case final error?) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      error,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton(
                onPressed: editable ? _submit : null,
                child: Text(
                  _submitted
                      ? 'Submitted'
                      : _submitting
                      ? 'Submitting…'
                      : 'Continue',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
