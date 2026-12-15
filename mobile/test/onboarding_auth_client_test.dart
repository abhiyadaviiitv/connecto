import 'dart:convert';

import 'package:connecto_mobile/auth/auth_client.dart';
import 'package:connecto_mobile/onboarding/onboarding_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'a verified unlinked identity submits onboarding with its bearer token',
    () async {
      final requests = <http.Request>[];
      final client = AuthClient(
        MockClient((request) async {
          requests.add(request);
          if (request.url.path == '/api/auth/me') {
            return http.Response(
              '{"account":null,"onboardingRequired":true}',
              200,
            );
          }
          if (request.method == 'GET') {
            return http.Response(
              jsonEncode({
                'version': 'connecto-consent-v1.0.0',
                'termsUrl': 'https://example.test/terms',
                'privacyUrl': 'https://example.test/privacy',
              }),
              200,
            );
          }
          return http.Response(
            '{"account":{"role":"host","accountStatus":"pending"}}',
            201,
          );
        }),
      );

      final identity = await client.resolveIdentity('verified-token');
      final policy = await client.onboardingPolicy();
      final account = await client.submitOnboarding(
        identity.onboardingToken!,
        OnboardingSubmission(
          birthDate: '1990-01-01',
          accountType: OnboardingAccountType.host,
          consentVersion: policy.version,
        ),
      );

      expect(requests.map((request) => request.url.path), [
        '/api/auth/me',
        '/api/onboarding',
        '/api/onboarding',
      ]);
      expect(requests.last.headers['authorization'], 'Bearer verified-token');
      expect(jsonDecode(requests.last.body)['accountType'], 'host');
      expect(account.role, 'host');
      expect(account.status, 'pending');
      expect(account.onboardingToken, isNull);
    },
  );
}
