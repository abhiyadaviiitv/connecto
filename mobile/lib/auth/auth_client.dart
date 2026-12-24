import '../brand.dart';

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
      categories =
          (data['categories'] as List?)?.whereType<String>().toList() ??
          const [],
      reviews =
          (data['reviews'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(
                (row) => (
                  stars: row['stars'] as int,
                  date: DateTime.parse(row['createdAt'] as String),
                ),
              )
              .toList() ??
          const [],
      avatarUrl = data['avatarUrl'] as String?,
      age = (data['age'] as num?)?.toInt(),
      rating = (data['rating'] as num?)?.toDouble(),
      ratingCount = (data['ratingCount'] as num?)?.toInt() ?? 0,
      featured = data['featured'] == true,
      favorite = data['favorite'] == true,
      status = data['status'] as String?,
      availableServices = Set<String>.from(
        data['availableServices'] as List? ?? const [],
      ),
      rates =
          (data['rates'] as List?)
              ?.whereType<Map<String, dynamic>>()
              .map(HostRate.fromJson)
              .toList() ??
          const [],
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
  final List<String> categories;
  final List<({int stars, DateTime date})> reviews;
  final String? avatarUrl;
  final int? age;
  final double? rating;
  final int ratingCount;
  final bool featured;
  final bool favorite;
  final String? status;
  final List<HostRate> rates;
  final Set<String> availableServices;
}

typedef DiscoveryOptions = ({
  Map<String, String> languages,
  Map<String, String> categories,
  Map<String, Set<String>> districtsByState,
});

class HostRate {
  HostRate.fromJson(Map<String, dynamic> data)
    : service = data['service'] as String,
      unit = data['unit'] as String,
      amountPaise = data['amountPaise'] as int,
      rateVersion = data['rateVersion'] as int?,
      minimumPaidPaise = data['minimumPaidPaise'] as int?;

  final String service;
  final String unit;
  final int amountPaise;
  final int? rateVersion;
  final int? minimumPaidPaise;
}

class HostAvailability {
  HostAvailability.fromJson(Map<String, dynamic> data)
    : online = data['online'] as bool,
      chat = data['chatEnabled'] as bool,
      audio = data['audioEnabled'] as bool,
      video = data['videoEnabled'] as bool,
      canGoOnline = data['canGoOnline'] as bool,
      status = data['status'] as String;

  final bool online;
  final bool chat;
  final bool audio;
  final bool video;
  final bool canGoOnline;
  final String status;
}

typedef NotificationPreferences = ({
  bool calls,
  bool messages,
  bool promotions,
});

class AuthClient {
  AuthClient(this._client);

  static const _apiOrigin = String.fromEnvironment(
    'CONNECTO_API_ORIGIN',
    defaultValue: kDebugMode ? 'http://127.0.0.1:3000' : '',
  );
  final http.Client _client;

  static Uri endpoint(String path, {Map<String, String>? query}) {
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
    const override = String.fromEnvironment('CONNECTO_API_BRAND_ID');
    final brand = override.isNotEmpty
        ? override
        : switch (Brand.configuredFlavor) {
            'brandA' || 'branda' || 'demo_a' => 'demo_brand_a',
            'brandB' || 'brandb' || 'demo_b' => 'demo_brand_b',
            'brandC' || 'brandc' || 'demo_c' => 'demo_brand_c',
            _ => '',
          };
    final parameters = {...?query, if (brand.isNotEmpty) 'brand': brand};
    return Uri(
      scheme: api.scheme,
      host: api.host,
      port: api.hasPort ? api.port : null,
      path: path,
      queryParameters: parameters.isEmpty ? null : parameters,
    );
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
      if (code == 'BRAND_FORBIDDEN') {
        throw const SignInFailure(
          'This account does not have access to this brand.',
        );
      }
      if (code == 'BRAND_UNAVAILABLE') {
        throw const SignInFailure('This brand is currently unavailable.');
      }
      if (code == 'VERIFICATION_REQUIRED') {
        throw const SignInFailure(
          'Open the verification email, then sign in again.',
        );
      }
      throw const SignInFailure('Guftagu could not verify your account.');
    }
    final account = data['account'];
    if (account == null && data['onboardingRequired'] == true) {
      return SignedInAccount(null, null, onboardingToken: token);
    }
    return _linkedAccount(account, token);
  }

  Future<NotificationPreferences> notificationPreferences(
    String token, {
    Map<String, bool>? changes,
  }) async {
    final uri = endpoint('/api/customers/me/notification-preferences');
    final headers = {'Authorization': 'Bearer $token'};
    final request = changes == null
        ? _client.get(uri, headers: headers)
        : _client.patch(
            uri,
            headers: {...headers, 'Content-Type': 'application/json'},
            body: jsonEncode(changes),
          );
    final response = await request.timeout(const Duration(seconds: 15));
    final data = _body(response);
    if (response.statusCode == 200 &&
        data['calls'] is bool &&
        data['messages'] is bool &&
        data['promotions'] is bool) {
      return (
        calls: data['calls'] as bool,
        messages: data['messages'] as bool,
        promotions: data['promotions'] as bool,
      );
    }
    if (response.statusCode == 401)
      throw const SignInFailure(
        'Your sign-in expired. Go back and sign in again.',
      );
    throw SignInFailure(
      changes == null
          ? 'Could not load notification preferences.'
          : 'Could not save notification preferences.',
    );
  }

  Future<HostAvailability> hostAvailability(
    String token, {
    Map<String, bool>? changes,
    bool heartbeat = false,
  }) async {
    final uri = endpoint('/api/hosts/me/availability');
    final headers = {'Authorization': 'Bearer $token'};
    final request = changes != null
        ? _client.patch(
            uri,
            headers: {...headers, 'Content-Type': 'application/json'},
            body: jsonEncode(changes),
          )
        : heartbeat
        ? _client.post(uri, headers: headers)
        : _client.get(uri, headers: headers);
    final response = await request.timeout(const Duration(seconds: 15));
    final data = _body(response);
    if (response.statusCode == 200) return HostAvailability.fromJson(data);
    final error = data['error'];
    throw SignInFailure(switch (response.statusCode) {
      401 => 'Your sign-in expired. Go back and sign in again.',
      403 when error is Map && error['message'] is String =>
        error['message'] as String,
      _ => 'Could not update host availability. Try again.',
    });
  }

  Future<
    ({List<DiscoveredHost> hosts, int? nextPage, DiscoveryOptions options})
  >
  discoverHosts(
    String token,
    int page, {
    Map<String, String> filters = const {},
  }) async {
    final response = await _client
        .get(
          endpoint('/api/hosts/discover', query: {...filters, 'page': '$page'}),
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
      throw SignInFailure(
        response.statusCode == 400
            ? 'Check your filters and try again.'
            : 'Could not load hosts. Try again.',
      );
    }
    final options = data['options'] as Map?;
    Map<String, String> catalog(String key) => {
      for (final item in (options?[key] as List? ?? []))
        item['id'] as String: item['label'] as String,
    };
    final districtsByState = <String, Set<String>>{};
    for (final location in (options?['locations'] as List? ?? [])) {
      final state = location['state'] as String;
      final district = location['district'] as String;
      districtsByState.putIfAbsent(state, () => {}).add(district);
    }
    return (
      hosts: (data['hosts'] as List)
          .map((host) => DiscoveredHost.fromJson(host as Map<String, dynamic>))
          .toList(),
      nextPage: data['nextPage'] as int?,
      options: (
        languages: catalog('languages'),
        categories: catalog('categories'),
        districtsByState: districtsByState,
      ),
    );
  }

  Future<
    ({
      DiscoveredHost host,
      List<String> categories,
      double? rating,
      int ratingCount,
      List<HostRate> rates,
      String? brandId,
      Set<String> availableServices,
    })
  >
  hostDetails(String token, String hostId) async {
    final uri = endpoint(
      '/api/hosts',
      query: {'includeFavorite': 'true'},
    ).replace(pathSegments: ['api', 'hosts', hostId]);
    final response = await _client
        .get(uri, headers: {'Authorization': 'Bearer $token'})
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw SignInFailure(switch (response.statusCode) {
        401 => 'Your sign-in expired. Go back and sign in again.',
        404 => 'This host is no longer listed.',
        _ => 'Could not load the host profile. Try again.',
      });
    }
    final data = _body(response);
    return (
      host: DiscoveredHost.fromJson(data),
      categories: List<String>.from(data['categories'] as List),
      rating: (data['rating'] as num?)?.toDouble(),
      ratingCount: data['ratingCount'] as int,
      brandId: data['brandId'] as String?,
      availableServices:
          (data['availableServices'] as List?)?.whereType<String>().toSet() ??
          const {},
      rates: (data['rates'] as List)
          .map((rate) => HostRate.fromJson(rate as Map<String, dynamic>))
          .toList(),
    );
  }

  Future<void> setFavorite(String token, String hostId, bool saved) async {
    final uri = endpoint('/api/hosts')
        .replace(pathSegments: ['api', 'hosts', hostId]);
    final headers = {'Authorization': 'Bearer $token'};
    final response =
        await (saved
                ? _client.put(uri, headers: headers)
                : _client.delete(uri, headers: headers))
            .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200)
      throw const SignInFailure('Could not update Favorites. Try again.');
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
    bool includeInterests = false,
  }) async {
    final profileUri = endpoint(
      '/api/profiles/me',
      query: {if (includeInterests) 'includeInterests': 'true'},
    );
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

  Future<({String status, String? reason})> hostApplication(
    String token, {
    Map<String, Object?>? application,
  }) async {
    final uri = endpoint('/api/hosts/me/application');
    final headers = {'Authorization': 'Bearer $token'};
    final response =
        await (application == null
                ? _client.get(uri, headers: headers)
                : _client.post(
                    uri,
                    headers: {...headers, 'Content-Type': 'application/json'},
                    body: jsonEncode(application),
                  ))
            .timeout(const Duration(seconds: 15));
    final data = _body(response);
    if ((response.statusCode == 200 || response.statusCode == 201) &&
        data['status'] is String) {
      return (
        status: data['status'] as String,
        reason: data['reason'] as String?,
      );
    }
    final error = data['error'];
    throw SignInFailure(
      error is Map && error['message'] is String
          ? error['message'] as String
          : 'Could not load or submit your application. Try again.',
    );
  }

  Future<String> uploadProfilePhoto(String token, List<int> bytes) async {
    final response = await _client
        .post(
          endpoint('/api/profiles/me'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/octet-stream',
          },
          body: bytes,
        )
        .timeout(const Duration(seconds: 30));
    final data = _body(response);
    if (response.statusCode == 200 && data['avatarUrl'] is String) {
      return data['avatarUrl'] as String;
    }
    final error = data['error'];
    throw SignInFailure(
      error is Map && error['message'] is String
          ? error['message'] as String
          : 'Could not upload your photo. Try again.',
    );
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
    throw const SignInFailure('Guftagu returned an invalid account response.');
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
