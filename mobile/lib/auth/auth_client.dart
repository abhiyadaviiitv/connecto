import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../onboarding/onboarding_screen.dart';

class SignInFailure implements Exception {
  const SignInFailure(this.message);
  final String message;
}

class SignedInAccount {
  const SignedInAccount(
    this.role,
    this.status, {
    this.onboardingToken,
    this.profileToken,
    this.brandIds = const [],
  });

  final String? role;
  final String? status;
  final String? onboardingToken;
  final String? profileToken;
  final List<String> brandIds;
}

class DiscoveredHost {
  DiscoveredHost.fromJson(Map<String, dynamic> data)
    : id = data['hostId'] as String,
      name = data['displayName'] as String,
      bio = data['bio'] as String,
      languages = List<String>.from(data['languages'] as List),
      location = data['location'] is Map
          ? [
              data['location']['district'],
              data['location']['state'],
            ].whereType<String>().where((part) => part.isNotEmpty).join(', ')
          : '';

  final String id;
  final String name;
  final String bio;
  final List<String> languages;
  final String location;
}

class AuthClient {
  AuthClient(this._client);

  static const _apiOrigin = String.fromEnvironment(
    'CONNECTO_API_ORIGIN',
    defaultValue: kDebugMode ? 'http://127.0.0.1:3000' : '',
  );
  final http.Client _client;

  static Uri endpoint(String path) {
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
    return api.replace(path: path, query: null, fragment: null);
  }

  Future<SignedInAccount> resolveIdentity(String token) async {
    final result = await _client
        .get(
          endpoint('/api/auth/me'),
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
      return SignedInAccount(null, null, onboardingToken: token);
    }
    return _linkedAccount(account, token);
  }

  Future<({List<DiscoveredHost> hosts, int? nextPage})> discoverHosts(
    String token,
    int page,
  ) async {
    final response = await _client
        .get(
          endpoint('/api/hosts/discover')
              .replace(queryParameters: {'page': '$page'}),
          headers: {'Authorization': 'Bearer $token'},
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode == 401) {
      throw const SignInFailure(
        'Your sign-in expired. Go back and sign in again.',
      );
    }
    final data = _body(response);
    if (response.statusCode != 200 || data['hosts'] is! List) {
      throw const SignInFailure('Could not load hosts. Try again.');
    }
    return (
      hosts: (data['hosts'] as List)
          .map((host) => DiscoveredHost.fromJson(host as Map<String, dynamic>))
          .toList(),
      nextPage: data['nextPage'] as int?,
    );
  }

  Future<({String version, Uri terms, Uri privacy})> onboardingPolicy() async {
    final response = await _client
        .get(endpoint('/api/onboarding'))
        .timeout(const Duration(seconds: 15));
    final data = _body(response);
    final version = data['version'];
    final terms = Uri.tryParse(
      data['termsUrl'] is String ? data['termsUrl'] as String : '',
    );
    final privacy = Uri.tryParse(
      data['privacyUrl'] is String ? data['privacyUrl'] as String : '',
    );
    if (response.statusCode != 200 ||
        version is! String ||
        terms?.scheme != 'https' ||
        privacy?.scheme != 'https') {
      throw const SignInFailure(
        'Onboarding is unavailable until its policies are published.',
      );
    }
    return (version: version, terms: terms!, privacy: privacy!);
  }

  Future<SignedInAccount> submitOnboarding(
    String token,
    OnboardingSubmission submission,
  ) async {
    final response = await _client
        .post(
          endpoint('/api/onboarding'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode(submission.toJson()),
        )
        .timeout(const Duration(seconds: 15));
    final data = _body(response);
    if (response.statusCode == 201)
      return _linkedAccount(data['account'], token);
    final error = data['error'];
    final code = error is Map<String, dynamic> ? error['code'] : null;
    if (code == 'ACCOUNT_ALREADY_LINKED') return resolveIdentity(token);
    throw SignInFailure(switch (code) {
      'UNAUTHENTICATED' => 'Your sign-in expired. Go back and sign in again.',
      'MINIMUM_AGE_REQUIRED' => 'You must be at least 18 to continue.',
      'INVALID_BIRTH_DATE' => 'Enter a valid date of birth.',
      'CONSENT_VERSION_CHANGED' =>
        'The policy changed. Go back and sign in again to review it.',
      _ => 'Could not submit onboarding. Try again.',
    });
  }

  Future<Map<String, dynamic>> profile(
    String token, {
    Map<String, Object?>? changes,
  }) async {
    final profileUri = endpoint('/api/profiles/me');
    final headers = {'Authorization': 'Bearer $token'};
    final request = changes == null
        ? _client.get(profileUri, headers: headers)
        : _client.patch(
            profileUri,
            headers: {...headers, 'Content-Type': 'application/json'},
            body: jsonEncode(changes),
          );
    final response = await request.timeout(const Duration(seconds: 15));
    final data = _body(response);
    if (response.statusCode == 200 && data['displayName'] is String)
      return data;
    final error = data['error'];
    throw SignInFailure(switch (response.statusCode) {
      401 => 'Your sign-in expired. Go back and sign in again.',
      400 when error is Map && error['message'] is String =>
        error['message'] as String,
      _ =>
        'Could not ${changes == null ? 'load' : 'save'} your profile. Try again.',
    });
  }

  SignedInAccount _linkedAccount(Object? account, String token) {
    if (account is Map<String, dynamic> &&
        account['role'] is String &&
        account['accountStatus'] is String) {
      return SignedInAccount(
        account['role'] as String,
        account['accountStatus'] as String,
        brandIds: account['brandIds'] is List
            ? (account['brandIds'] as List).whereType<String>().toList()
            : const [],
        profileToken: account['role'] == 'customer' || account['role'] == 'host'
            ? token
            : null,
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
