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

  static const _apiOrigin = String.fromEnvironment(
    'CONNECTO_API_ORIGIN',
    defaultValue: kDebugMode ? 'http://127.0.0.1:3000' : '',
  );
  final http.Client _client;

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
