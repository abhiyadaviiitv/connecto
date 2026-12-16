import 'package:flutter/material.dart';

import '../design/connecto_theme.dart';

enum OnboardingAccountType { customer, host }

const _developmentConsentVersion = 'connecto-consent-dev-v1';

class OnboardingSubmission {
  const OnboardingSubmission({
    required this.birthDate,
    required this.accountType,
    required this.consentVersion,
  });

  final String birthDate;
  final OnboardingAccountType accountType;
  final String consentVersion;

  Map<String, Object> toJson() => {
    'birthDate': birthDate,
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
    super.key,
  });

  final String consentVersion;
  final VoidCallback openTerms;
  final VoidCallback openPrivacyPolicy;
  final Future<String?> Function(OnboardingSubmission) submit;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _form = GlobalKey<FormState>();
  final _birthDate = TextEditingController();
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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final development = widget.consentVersion == _developmentConsentVersion;
    final editable = !_submitting && !_submitted;
    return Scaffold(
      appBar: AppBar(title: const Text('Set up your account')),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const ScreenIntro(
                icon: Icons.verified_user_outlined,
                title: 'Age and consent',
                description: 'You must be 18 or older to use Connecto.',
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
              if (_accountType == OnboardingAccountType.host)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text(
                    'Host applications require administrator approval.',
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: Wrap(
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
              CheckboxListTile(
                title: Text(
                  development
                      ? 'I agree to the Terms of Service'
                      : 'I accept the Terms of Service',
                ),
                value: _termsAccepted,
                onChanged: editable
                    ? (value) => setState(() => _termsAccepted = value == true)
                    : null,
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
              if (!development)
                CheckboxListTile(
                  title: const Text(
                    'I consent to the personal information processing described in the Privacy Policy',
                  ),
                  value: _processingAccepted,
                  onChanged: editable
                      ? (value) =>
                            setState(() => _processingAccepted = value == true)
                      : null,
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
