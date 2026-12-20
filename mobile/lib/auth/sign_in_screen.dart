import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../design/connecto_theme.dart';
import '../notifications/device_notifications.dart';
import '../onboarding/onboarding_screen.dart';
import 'auth_client.dart';
import 'native_providers.dart';
import 'phone_sign_in_screen.dart';

class SignInScreen extends StatefulWidget {
  const SignInScreen({
    required this.onSignedIn,
    this.header,
    this.footer,
    super.key,
  });

  final Widget? header;
  final Widget? footer;

  final Widget Function(SignedInAccount) onSignedIn;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _form = GlobalKey<FormState>();
  final _http = http.Client();
  bool _busy = false;
  bool _creatingAccount = false;
  String? _message;

  Future<void> _openAccount(SignedInAccount account) async {
    try {
      await _presentAccount(account);
    } finally {
      await DeviceNotifications.instance.stop();
      final firebase = await NativeProviders.auth();
      await firebase.signOut();
    }
  }

  Future<void> _presentAccount(SignedInAccount account) async {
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
    try {
      if (_creatingAccount) {
        await NativeProviders.signUp(email, password);
        if (!mounted) return;
        setState(() {
          _creatingAccount = false;
          _message = 'Open the verification link in your email, then sign in.';
        });
      } else {
        final account = await NativeProviders.signIn(client, email, password);
        await _openAccount(account);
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
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final action = _creatingAccount ? 'Create account' : 'Sign in';
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: widget.header == null ? AppBar(title: Text(action)) : null,
      body: DecoratedBox(
        decoration: BoxDecoration(gradient: profileBackdrop(colors)),
        child: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Form(
                key: _form,
                child: AutofillGroup(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
                    children: [
                      if (widget.header case final header?) ...[
                        header,
                        const SizedBox(height: 20),
                      ],
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: colors.surfaceContainerLowest,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                            color: colors.outlineVariant.withValues(alpha: 0.7),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: colors.primary.withValues(alpha: 0.06),
                              blurRadius: 20,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (!_creatingAccount &&
                                NativeProviders.available) ...[
                              FilledButton.icon(
                                onPressed: _busy
                                    ? null
                                    : () => _externalSignIn(phone: true),
                                icon: const Icon(Icons.phone_android),
                                label: const Text('Continue with phone (OTP)'),
                              ),
                              const SizedBox(height: 16),
                              Row(
                                children: [
                                  Expanded(
                                    child: Divider(
                                      color: colors.outlineVariant,
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                    child: Text(
                                      'or with email',
                                      style: text.bodySmall?.copyWith(
                                        color: colors.onSurfaceVariant,
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: Divider(
                                      color: colors.outlineVariant,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),
                            ],
                            Text(
                              _creatingAccount
                                  ? 'Create an email account'
                                  : 'Sign in with email',
                              style: text.titleMedium?.copyWith(
                                color: colors.onSurface,
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _email,
                              enabled: !_busy,
                              keyboardType: TextInputType.emailAddress,
                              autofillHints: const [AutofillHints.email],
                              decoration: const InputDecoration(
                                labelText: 'Email',
                                prefixIcon: Icon(Icons.mail_outline),
                              ),
                              validator: (value) =>
                                  (value ?? '').trim().contains('@')
                                  ? null
                                  : 'Enter your email.',
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _password,
                              enabled: !_busy,
                              obscureText: true,
                              autofillHints: [
                                _creatingAccount
                                    ? AutofillHints.newPassword
                                    : AutofillHints.password,
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Password',
                                prefixIcon: Icon(Icons.lock_outline),
                              ),
                              onFieldSubmitted: (_) => _submit(),
                              validator: (value) =>
                                  (value ?? '').isEmpty ||
                                      (_creatingAccount && value!.length < 6)
                                  ? 'Enter a password of at least six characters.'
                                  : null,
                            ),
                            const SizedBox(height: 20),
                            FilledButton(
                              onPressed: _busy ? null : _submit,
                              child: Text(_busy ? 'Please wait…' : action),
                            ),
                            const SizedBox(height: 4),
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => setState(() {
                                      _creatingAccount = !_creatingAccount;
                                      _message = null;
                                    }),
                              child: Text(
                                _creatingAccount
                                    ? 'Back to sign in'
                                    : 'Create an account',
                              ),
                            ),
                            if (!_creatingAccount &&
                                NativeProviders.available) ...[
                              const SizedBox(height: 4),
                              OutlinedButton.icon(
                                onPressed: _busy
                                    ? null
                                    : () => _externalSignIn(phone: false),
                                icon: const Icon(Icons.account_circle_outlined),
                                label: const Text('Sign in with Google'),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (_message != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 14),
                          child: Semantics(
                            liveRegion: true,
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: colors.secondaryContainer,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Text(
                                _message!,
                                style: TextStyle(
                                  color: colors.onSecondaryContainer,
                                ),
                              ),
                            ),
                          ),
                        ),
                      if (!_creatingAccount && widget.footer != null) ...[
                        const SizedBox(height: 16),
                        widget.footer!,
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
