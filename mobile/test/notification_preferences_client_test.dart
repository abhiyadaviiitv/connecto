import 'dart:convert';

import 'package:connecto_mobile/auth/auth_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'reads and updates customer notification preferences with the bearer token',
    () async {
      final requests = <http.Request>[];
      final client = AuthClient(
        MockClient((request) async {
          requests.add(request);
          expect(
            request.url.path,
            '/api/customers/me/notification-preferences',
          );
          expect(request.headers['authorization'], 'Bearer customer-token');
          return http.Response(
            jsonEncode({
              'calls': request.method == 'GET',
              'messages': true,
              'promotions': false,
            }),
            200,
          );
        }),
      );
      final original = await client.notificationPreferences('customer-token');
      expect(original, (calls: true, messages: true, promotions: false));
      final changed = await client.notificationPreferences(
        'customer-token',
        changes: {'calls': false},
      );
      expect(changed, (calls: false, messages: true, promotions: false));
      expect(requests.map((request) => request.method), ['GET', 'PATCH']);
      expect(jsonDecode(requests.last.body), {'calls': false});
    },
  );
}
