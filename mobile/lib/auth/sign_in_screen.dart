import 'dart:async';

import 'package:country_picker/country_picker.dart';
import 'package:phone_numbers_parser/phone_numbers_parser.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../notifications/device_notifications.dart';
import '../onboarding/onboarding_screen.dart';
import 'auth_client.dart';
import 'native_providers.dart';
import 'phone_sign_in_screen.dart';

class SignInScreen extends StatefulWidget {
  const SignInScreen({
    required this.onSignedIn,
    required this.brandName,
    super.key,
  });

  final Widget Function(SignedInAccount) onSignedIn;
  final String brandName;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _name = TextEditingController();
  final _mobile = TextEditingController();
  Country _country = Country.parse('IN');
  ({String email, String phone})? _pendingContact;

  IsoCode get _region => IsoCode.values.byName(_country.countryCode);
  String get _dialCode => PhoneNumber(isoCode: _region, nsn: '').countryCode;

  String? _contactNumber() {
    try {
      final number = PhoneNumber.parse(
        _mobile.text.trim(),
        callerCountry: _region,
      );
      final full = '+${number.countryCode}${number.nsn}';
      return number.countryCode == _dialCode &&
              RegExp(r'^\+[1-9]\d{6,14}$').hasMatch(full)
          ? full
          : null;
    } on PhoneNumberException {
      return null;
    } on FormatException {
      return null;
    }
  }

  final _confirm = TextEditingController();
  bool _hidePassword = true;
  bool _hideConfirmation = true;
  final _form = GlobalKey<FormState>();
  final _http = http.Client();
  bool _busy = false;
  bool _creatingAccount = false;
  String? _message;

  Future<void> _openAccount(SignedInAccount account, {String? email}) async {
    try {
      await _presentAccount(account, email: email);
    } finally {
      try {
        await DeviceNotifications.instance.stop();
      } finally {
        final firebase = await NativeProviders.auth();
        await firebase.signOut();
      }
    }
  }

  Future<void> _presentAccount(SignedInAccount account, {String? email}) async {
    if (!mounted) return;
    _password.clear();
    final token = account.onboardingToken;
    if (token != null) {
      final client = AuthClient(_http);
      final policy = await client.onboardingPolicy();
      if (!mounted) return;
      final created = await Navigator.of(context).push<SignedInAccount>(
        MaterialPageRoute(
          builder: (routeContext) {
            Future<void> openPolicy(Uri uri) async {
              var opened = false;
              try {
                opened = await launchUrl(
                  uri,
                  mode: LaunchMode.externalApplication,
                );
              } catch (_) {
                // The platform may not have a browser available.
              }
              if (!opened && routeContext.mounted) {
                ScaffoldMessenger.of(routeContext).showSnackBar(
                  const SnackBar(content: Text('Could not open the policy.')),
                );
              }
            }

            return OnboardingScreen(
              consentVersion: policy.version,
              showContactPhone: email != null,
              initialContactPhone: _pendingContact?.email == email
                  ? _pendingContact?.phone
                  : null,
              openTerms: () => openPolicy(policy.terms),
              openPrivacyPolicy: () => openPolicy(policy.privacy),
              submit: (submission) async {
                try {
                  final linked = await client.submitOnboarding(
                    token,
                    submission,
                  );
                  if (routeContext.mounted &&
                      ModalRoute.of(routeContext)?.isCurrent == true) {
                    Navigator.of(routeContext).pop(linked);
                  }
                  return null;
                } on SignInFailure catch (error) {
                  return error.message;
                }
              },
            );
          },
        ),
      );
      if (!mounted || created == null) return;
      account = created;
      if (_pendingContact?.email == email) _pendingContact = null;
    }
    if (!kIsWeb &&
        defaultTargetPlatform == TargetPlatform.android &&
        account.brandIds.isNotEmpty &&
        ((account.role == 'customer' && account.status == 'active') ||
            (account.role == 'host' &&
                (account.status == 'active' || account.status == 'pending')))) {
      unawaited(
        DeviceNotifications.instance
            .restore(
              DeviceNotifications.brandFor(account.brandIds),
              ScaffoldMessenger.of(context),
            )
            .catchError((Object _) {
              // Keep account access available when push registration fails.
            }),
      );
    }
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => widget.onSignedIn(account)));
  }

  Future<void> _externalSignIn({required bool phone}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    final client = AuthClient(_http);
    try {
      final account = phone
          ? await Navigator.of(context).push<SignedInAccount>(
              MaterialPageRoute(
                builder: (_) => PhoneSignInScreen(client: client),
              ),
            )
          : await NativeProviders.google(client);
      if (account != null) await _openAccount(account);
    } on SignInFailure catch (error) {
      if (mounted) setState(() => _message = error.message);
    } catch (_) {
      if (mounted) setState(() => _message = 'Sign-in failed. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _message = null;
    });
    final client = AuthClient(_http);
    final email = _email.text.trim();
    final password = _password.text;
    final contact = _creatingAccount ? _contactNumber() : null;
    try {
      if (_creatingAccount) {
        await NativeProviders.signUp(
          email,
          password,
          displayName: _name.text.trim(),
        );
        if (!mounted) return;
        setState(() {
          if (contact != null) _pendingContact = (email: email, phone: contact);
          _creatingAccount = false;
          _message = 'Open the verification link in your email, then sign in.';
        });
      } else {
        final account = await NativeProviders.signIn(client, email, password);
        await _openAccount(account, email: email);
      }
    } on SignInFailure catch (error) {
      if (mounted) setState(() => _message = error.message);
    } catch (_) {
      if (mounted) setState(() => _message = 'Connection failed. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _http.close();
    _email.dispose();
    _password.dispose();
    _name.dispose();
    _mobile.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _resetPassword() async {
    final email = _email.text.trim();
    if (!email.contains('@')) {
      setState(() => _message = 'Enter your email before requesting a reset.');
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await NativeProviders.resetPassword(email);
      if (mounted)
        setState(
          () => _message = 'If an account exists for that email, you will receive a reset link.',
        );
    } catch (_) {
      if (mounted)
        setState(() => _message = 'Could not send a reset link. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final creating = _creatingAccount;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final compact = MediaQuery.sizeOf(context).height < 740;
    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFFCE0F1), Color(0xFFFCF6FF), Color(0xFFE3DEFF)],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 490),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  const padding = EdgeInsets.fromLTRB(16, 6, 16, 8);
                  return SingleChildScrollView(
                    padding: padding,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: (constraints.maxHeight - padding.vertical)
                            .clamp(0.0, double.infinity),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          ShaderMask(
                            blendMode: BlendMode.srcIn,
                            shaderCallback: (bounds) => const LinearGradient(
                              colors: [Color(0xFF6948D6), Color(0xFFDA2866)],
                            ).createShader(bounds),
                            child: Text(
                              widget.brandName,
                              textAlign: TextAlign.center,
                              style: theme.textTheme.displaySmall?.copyWith(
                                fontSize: creating ? 30 : (compact ? 32 : 36),
                                fontFamily: 'serif',
                                fontStyle: FontStyle.italic,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            creating ? 'Create your account' : 'Welcome back',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.headlineSmall,
                          ),
                          if (!creating) ...[
                            const SizedBox(height: 5),
                            Text(
                              'Connect with experts, anytime',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: colors.onSurfaceVariant),
                            ),
                          ],
                          const SizedBox(height: 5),
                          Image.asset(
                            creating
                                ? 'assets/auth/create-account.png'
                                : 'assets/auth/sign-in.png',
                            height: creating
                                ? (compact ? 42 : 72)
                                : compact
                                ? 68
                                : (MediaQuery.sizeOf(context).height - 565)
                                      .clamp(85.0, 195.0)
                                      .toDouble(),
                            fit: BoxFit.contain,
                            excludeFromSemantics: true,
                          ),
                          const SizedBox(height: 4),
                          Card(
                            color: Colors.white.withValues(alpha: .82),
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: creating ? 4 : 8,
                              ),
                              child: AutofillGroup(
                                child: Form(
                                  key: _form,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      if (creating) ...[
                                        TextFormField(
                                          controller: _name,
                                          enabled: !_busy,
                                          maxLength: 80,
                                          buildCounter: (
                                            _, {
                                            required currentLength,
                                            required isFocused,
                                            maxLength,
                                          }) => null,
                                          textCapitalization:
                                              TextCapitalization.words,
                                          autofillHints: const [
                                            AutofillHints.name,
                                          ],
                                          decoration: const InputDecoration(
                                            contentPadding:
                                                EdgeInsets.symmetric(
                                                  horizontal: 12,
                                                  vertical: 10,
                                                ),
                                            labelText: 'Full name',
                                            prefixIcon: Icon(
                                              Icons.person_outline,
                                            ),
                                          ),
                                          validator: (value) =>
                                              (value ?? '').trim().length < 2
                                              ? 'Enter your full name.'
                                              : null,
                                        ),
                                        const SizedBox(height: 5),
                                        TextFormField(
                                          controller: _mobile,
                                          enabled: !_busy,
                                          keyboardType: TextInputType.phone,
                                          autofillHints: const [
                                            AutofillHints
                                                .telephoneNumberNational,
                                          ],
                                          decoration: InputDecoration(
                                            contentPadding:
                                                const EdgeInsets.symmetric(
                                                  horizontal: 12,
                                                  vertical: 10,
                                                ),
                                            labelText: 'Mobile number',
                                            prefixIcon: TextButton(
                                              onPressed: _busy
                                                  ? null
                                                  : () => showCountryPicker(
                                                      context: context,
                                                      showPhoneCode: true,
                                                      countryFilter: IsoCode
                                                          .values
                                                          .map(
                                                            (region) =>
                                                                region.name,
                                                          )
                                                          .toList(),
                                                      onSelect: (country) =>
                                                          setState(
                                                            () => _country =
                                                                country,
                                                          ),
                                                    ),
                                              child: Text(
                                                '${_country.flagEmoji} +$_dialCode',
                                              ),
                                            ),
                                          ),
                                          validator: (_) =>
                                              _contactNumber() == null
                                              ? 'Enter a mobile number for the selected country.'
                                              : null,
                                        ),
                                        const SizedBox(height: 5),
                                      ],
                                      TextFormField(
                                        controller: _email,
                                        enabled: !_busy,
                                        keyboardType:
                                            TextInputType.emailAddress,
                                        autofillHints: const [
                                          AutofillHints.email,
                                        ],
                                        decoration: const InputDecoration(
                                          contentPadding: EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 10,
                                          ),
                                          labelText: 'Email',
                                          prefixIcon: Icon(Icons.mail_outline),
                                        ),
                                        validator: (value) =>
                                            (value ?? '').trim().contains('@')
                                            ? null
                                            : 'Enter your email.',
                                      ),
                                      const SizedBox(height: 5),
                                      _passwordField(confirmation: false),
                                      if (creating) ...[
                                        const SizedBox(height: 5),
                                        _passwordField(confirmation: true),
                                        const SizedBox(height: 5),
                                        Text(
                                          'Review Terms and Privacy during onboarding.',
                                          style: theme.textTheme.bodySmall,
                                        ),
                                      ] else
                                        Align(
                                          alignment: Alignment.centerRight,
                                          child: TextButton(
                                            onPressed: _busy
                                                ? null
                                                : _resetPassword,
                                            child: const Text(
                                              'Forgot password?',
                                            ),
                                          ),
                                        ),
                                      const SizedBox(height: 6),
                                      FilledButton(
                                        onPressed: _busy ? null : _submit,
                                        child: Text(
                                          _busy
                                              ? 'Please wait'
                                              : creating
                                              ? 'Create account'
                                              : 'Sign in',
                                        ),
                                      ),
                                      if (NativeProviders.available) ...[
                                        const Row(
                                          children: [
                                            Expanded(child: Divider()),
                                            Padding(
                                              padding: EdgeInsets.symmetric(
                                                horizontal: 10,
                                              ),
                                              child: Text('OR'),
                                            ),
                                            Expanded(child: Divider()),
                                          ],
                                        ),
                                        if (!creating)
                                          OutlinedButton.icon(
                                            onPressed: _busy
                                                ? null
                                                : () => _externalSignIn(
                                                    phone: true,
                                                  ),
                                            icon: const Icon(
                                              Icons.phone_outlined,
                                            ),
                                            label: const Text('Phone (OTP)'),
                                          ),
                                        OutlinedButton.icon(
                                          onPressed: _busy
                                              ? null
                                              : () => _externalSignIn(
                                                  phone: false,
                                                ),
                                          icon: const Icon(
                                            Icons.account_circle_outlined,
                                          ),
                                          label: const Text(
                                            'Sign in with Google',
                                          ),
                                        ),
                                      ],
                                      const SizedBox(height: 4),
                                      TextButton(
                                        onPressed: _busy
                                            ? null
                                            : () {
                                                _form.currentState?.reset();
                                                setState(() {
                                                  _creatingAccount = !creating;
                                                  _password.clear();
                                                  _confirm.clear();
                                                  _hidePassword = true;
                                                  _hideConfirmation = true;
                                                  _message = null;
                                                });
                                              },
                                        child: Text(
                                          creating
                                              ? 'Back to sign in'
                                              : 'Create an account',
                                        ),
                                      ),
                                      if (_message case final message?)
                                        Semantics(
                                          liveRegion: true,
                                          child: Text(
                                            message,
                                            textAlign: TextAlign.center,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _passwordField({required bool confirmation}) {
    final hidden = confirmation ? _hideConfirmation : _hidePassword;
    return TextFormField(
      controller: confirmation ? _confirm : _password,
      enabled: !_busy,
      obscureText: hidden,
      autofillHints: [
        _creatingAccount ? AutofillHints.newPassword : AutofillHints.password,
      ],
      decoration: InputDecoration(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 10,
        ),
        labelText: confirmation ? 'Confirm password' : 'Password',
        prefixIcon: const Icon(Icons.lock_outline),
        suffixIcon: IconButton(
          tooltip:
              '${hidden ? 'Show' : 'Hide'} ${confirmation ? 'password confirmation' : 'password'}',
          icon: Icon(
            hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined,
          ),
          onPressed: () => setState(() {
            if (confirmation) {
              _hideConfirmation = !hidden;
            } else {
              _hidePassword = !hidden;
            }
          }),
        ),
      ),
      onFieldSubmitted: !_creatingAccount || confirmation
          ? (_) => _submit()
          : null,
      validator: (value) {
        if (confirmation)
          return value == _password.text ? null : 'Passwords do not match.';
        if ((value ?? '').isEmpty || (_creatingAccount && value!.length < 6)) {
          return 'Enter a password of at least six characters.';
        }
        return null;
      },
    );
  }
}
