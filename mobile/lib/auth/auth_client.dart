import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class SignInFailure implements Exception {
  const SignInFailure(this.message);
  final String message;
}

class SignedInAccount {
  const SignedInAccount(this.role, this.status);

  final String? role;
  final String? status;
}

class AuthClient {
  AuthClient(this._client);

  static const _key = String.fromEnvironment('FIREBASE_WEB_API_KEY');
  static const _apiOrigin = String.fromEnvironment('CONNECTO_API_ORIGIN');
  final http.Client _client;

  Future<void> signUp(String email, String password) async {
    final token = await _getToken('signUp', email, password);
    final response = await _firebase('sendOobCode', {
      'requestType': 'VERIFY_EMAIL',
      'idToken': token,
    });
    if (response.statusCode != 200) {
      throw const SignInFailure(
        'Account created, but the verification email could not be sent.',
      );
    }
  }

  Future<SignedInAccount> signIn(String email, String password) async {
    final token = await _getToken('signInWithPassword', email, password);
    return resolveIdentity(token);
  }

  Future<SignedInAccount> resolveIdentity(String token) async {
    final api = Uri.tryParse(_apiOrigin);
    final local =
        kDebugMode &&
        api?.scheme == 'http' &&
        const ['localhost', '127.0.0.1', '10.0.2.2'].contains(api?.host);
    if (api == null ||
        api.host.isEmpty ||
        (api.scheme != 'https' && !local) ||
        api.userInfo.isNotEmpty) {
      throw const SignInFailure('Set CONNECTO_API_ORIGIN before signing in.');
    }
    final result = await _client
        .get(
          api.replace(path: '/api/auth/me', query: null, fragment: null),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 15));
    final data = _body(result);
    if (result.statusCode != 200) {
      final error = data['error'];
      final code = error is Map<String, dynamic> ? error['code'] : null;
      if (code == 'VERIFICATION_REQUIRED') {
        throw const SignInFailure(
          'Open the verification email, then sign in again.',
        );
      }
      throw const SignInFailure('Connecto could not verify your account.');
    }
    final account = data['account'];
    if (account == null && data['onboardingRequired'] == true) {
      return const SignedInAccount(null, null);
    }
    if (account is Map<String, dynamic> &&
        account['role'] is String &&
        account['accountStatus'] is String) {
      return SignedInAccount(
        account['role'] as String,
        account['accountStatus'] as String,
      );
    }
    throw const SignInFailure('Connecto returned an invalid account response.');
  }

  Future<String> _getToken(String action, String email, String password) async {
    final result = await _firebase(action, {
      'email': email,
      'password': password,
      'returnSecureToken': true,
    });
    final body = _body(result);
    final token = body['idToken'];
    if (result.statusCode == 200 && token is String && token.isNotEmpty) {
      return token;
    }
    final error = body['error'];
    final code = error is Map<String, dynamic> ? error['message'] : null;
    throw SignInFailure(switch (code) {
      'WEAK_PASSWORD' => 'Use a stronger password.',
      'EMAIL_EXISTS' => 'This email already has an account. Try signing in.',
      'OPERATION_NOT_ALLOWED' =>
        'Email sign-in is unavailable for this Firebase project.',
      'TOO_MANY_ATTEMPTS_TRY_LATER' => 'Too many attempts. Try again later.',
      _ =>
        action == 'signUp'
            ? 'Could not create the account. Check your email and password.'
            : 'Could not sign in. Check your email and password.',
    });
  }

  Future<http.Response> _firebase(String action, Map<String, Object> body) {
    if (_key.isEmpty) {
      throw const SignInFailure(
        'Set FIREBASE_WEB_API_KEY before using email sign-in.',
      );
    }
    return _client
        .post(
          Uri.https('identitytoolkit.googleapis.com', '/v1/accounts:$action', {
            'key': _key,
          }),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 15));
  }

  Map<String, dynamic> _body(http.Response response) {
    try {
      final body = jsonDecode(response.body);
      if (body is Map<String, dynamic>) return body;
    } on FormatException {
      // The service may return plain text during a proxy failure.
    }
    return const {};
  }
}
