import 'dart:async';

import 'package:country_picker/country_picker.dart';
import 'package:phone_numbers_parser/phone_numbers_parser.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../design/connecto_theme.dart';
import '../design/guftagu_host_theme.dart';

import 'auth_client.dart';
import 'native_providers.dart';

class PhoneSignInScreen extends StatefulWidget {
  const PhoneSignInScreen({required this.client, super.key});

  final AuthClient client;

  @override
  State<PhoneSignInScreen> createState() => _PhoneSignInScreenState();
}

class _PhoneSignInScreenState extends State<PhoneSignInScreen> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  String? _verificationId;
  String? _message;
  bool _sending = false;
  bool _checking = false;
  int _attempt = 0;
  Country _country = Country.parse('IN');

  IsoCode get _region => IsoCode.values.byName(_country.countryCode);
  String get _callingCode => PhoneNumber(isoCode: _region, nsn: '').countryCode;

  void _chooseCountry() {
    FocusScope.of(context).unfocus();
    showCountryPicker(
      context: context,
      showPhoneCode: true,
      countryFilter: IsoCode.values.map((region) => region.name).toList(),
      favorite: const ['IN'],
      onSelect: (country) => setState(() {
        _country = country;
        _message = null;
      }),
    );
  }

  String? _internationalNumber() {
    try {
      final number = PhoneNumber.parse(
        _phone.text.trim(),
        callerCountry: _region,
      );
      final international = '+${number.countryCode}${number.nsn}';
      return number.countryCode == _callingCode &&
              RegExp(r'^\+[1-9]\d{6,14}$').hasMatch(international)
          ? international
          : null;
    } on PhoneNumberException {
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<void> _send() async {
    final phone = _internationalNumber();
    if (phone == null) {
      setState(
        () => _message = 'Enter a phone number for the selected country.',
      );
      return;
    }
    final attempt = ++_attempt;
    setState(() {
      _sending = true;
      _message = null;
    });
    bool current() => mounted && attempt == _attempt;
    try {
      final auth = await NativeProviders.auth();
      if (!current()) return;
      await auth.verifyPhoneNumber(
        phoneNumber: phone,
        verificationCompleted: (credential) {
          if (current()) unawaited(_verify(credential));
        },
        verificationFailed: (error) {
          if (!current() || _checking) return;
          setState(() {
            _sending = false;
            _message = _errorMessage(error);
          });
        },
        codeSent: (verificationId, _) {
          if (!current()) return;
          setState(() {
            _verificationId = verificationId;
            _sending = false;
            _message = 'Enter the code sent to your phone.';
          });
        },
        codeAutoRetrievalTimeout: (verificationId) {
          if (!current()) return;
          setState(() {
            _verificationId = verificationId;
            _sending = false;
          });
        },
      );
    } catch (error) {
      if (!current()) return;
      setState(() {
        _sending = false;
        _message = _errorMessage(error);
      });
    }
  }

  Future<void> _verify(PhoneAuthCredential credential) async {
    if (_checking) return;
    setState(() {
      _checking = true;
      _message = null;
    });
    try {
      final account = await NativeProviders.exchange(credential, widget.client);
      if (mounted) Navigator.of(context).pop(account);
    } catch (error) {
      if (mounted) {
        setState(() {
          _checking = false;
          _sending = false;
          _message = _errorMessage(error);
        });
      }
    }
  }

  String _errorMessage(Object error) {
    if (error is SignInFailure) return error.message;
    if (error is FirebaseAuthException) {
      if (kDebugMode) debugPrint('Connecto phone sign-in: ${error.code}');
      return switch (error.code) {
        'invalid-phone-number' =>
          'Enter a valid phone number with a country code.',
        'invalid-verification-code' => 'That code is incorrect. Try again.',
        'session-expired' => 'That code expired. Request a new code.',
        'too-many-requests' ||
        'quota-exceeded' => 'Too many SMS requests. Try again later.',
        'operation-not-allowed' => 'Enable Phone sign-in in Firebase.',
        'app-not-authorized' || 'invalid-app-credential' => 'Firebase could not verify this build. Check its Android signing fingerprints.',
        'billing-not-enabled' => 'Real SMS requires Firebase billing. Use the configured test number for development.',
        _ => 'Phone verification failed. Check the Firebase configuration and try again.',
      };
    }
    return 'Phone verification failed. Try again.';
  }

  void _submitCode() {
    final code = _code.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() => _message = 'Enter the six-digit verification code.');
      return;
    }
    unawaited(
      _verify(
        PhoneAuthProvider.credential(
          verificationId: _verificationId!,
          smsCode: code,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final codeSent = _verificationId != null;
    final busy = _sending || _checking;
    return Scaffold(
      backgroundColor: guftaguCream,
      appBar: AppBar(
        backgroundColor: guftaguCream,
        title: const Row(
          children: [
            GuftaguMark(),
            SizedBox(width: 8),
            Flexible(child: Text('Sign in with phone')),
          ],
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            ScreenIntro(
              icon: Icons.phone_android_outlined,
              title: codeSent ? 'Verification code' : 'Your mobile number',
            ),
            TextField(
              controller: _phone,
              enabled: !busy && !codeSent,
              keyboardType: TextInputType.phone,
              autofillHints: const [AutofillHints.telephoneNumberNational],
              decoration: InputDecoration(
                labelText: 'Mobile number',
                prefixIcon: TextButton(
                  onPressed: busy || codeSent ? null : _chooseCountry,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('${_country.flagEmoji} +$_callingCode'),
                      const Icon(Icons.arrow_drop_down),
                    ],
                  ),
                ),
              ),
            ),
            if (codeSent)
              TextField(
                controller: _code,
                enabled: !busy,
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.oneTimeCode],
                decoration: const InputDecoration(
                  labelText: 'Verification code',
                ),
              ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: busy
                  ? null
                  : codeSent
                  ? _submitCode
                  : _send,
              child: Text(
                busy
                    ? 'Please wait…'
                    : codeSent
                    ? 'Verify code'
                    : 'Send code',
              ),
            ),
            if (codeSent)
              TextButton(
                onPressed: busy
                    ? null
                    : () => setState(() {
                        _attempt++;
                        _verificationId = null;
                        _code.clear();
                        _message = null;
                      }),
                child: const Text('Change number or request a new code'),
              ),
            if (_message != null)
              Semantics(liveRegion: true, child: Text(_message!)),
          ],
        ),
      ),
    );
  }
}
