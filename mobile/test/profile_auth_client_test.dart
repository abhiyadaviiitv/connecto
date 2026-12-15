import 'dart:convert';

import 'package:connecto_mobile/auth/auth_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'linked hosts can load and update their own profile with the sign-in token',
    () async {
      final requests = <http.Request>[];
      final client = AuthClient(
        MockClient((request) async {
          requests.add(request);
          if (request.url.path == '/api/auth/me') {
            return http.Response(
              '{"account":{"role":"host","accountStatus":"pending"}}',
              200,
            );
          }
          return http.Response('{"displayName":"Test host"}', 200);
        }),
      );

      final account = await client.resolveIdentity('test-token');
      final token = account.profileToken!;
      expect(account.onboardingToken, isNull);
      await client.profile(token);
      const changes = {
        'displayName': 'Test host',
        'languageIds': ['test-en'],
        'location': {'state': 'Gujarat', 'district': 'Surat'},
      };
      await client.profile(token, changes: changes);

      expect(requests.map((request) => request.method), [
        'GET',
        'GET',
        'PATCH',
      ]);
      expect(requests.last.url.path, '/api/profiles/me');
      expect(requests.last.headers['authorization'], 'Bearer test-token');
      expect(jsonDecode(requests.last.body), changes);
    },
  );
}
