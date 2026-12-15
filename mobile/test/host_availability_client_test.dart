import 'dart:convert';

import 'package:connecto_mobile/auth/auth_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('host availability uses the signed-in host token for settings and heartbeat', () async {
    final requests = <http.Request>[];
    final client = AuthClient(
      MockClient((request) async {
        requests.add(request);
        expect(request.url.path, '/api/hosts/me/availability');
        expect(request.headers['authorization'], 'Bearer host-token');
        return http.Response('''{
        "online":true,"chatEnabled":false,"audioEnabled":true,"videoEnabled":false,
        "canGoOnline":true,"status":"available"
      }''', 200);
      }),
    );
    final state = await client.hostAvailability('host-token');
    expect(state.online, isTrue);
    expect(state.audio, isTrue);
    expect(state.status, 'available');
    await client.hostAvailability(
      'host-token',
      changes: {'videoEnabled': true},
    );
    await client.hostAvailability('host-token', heartbeat: true);
    expect(requests.map((request) => request.method), ['GET', 'PATCH', 'POST']);
    expect(jsonDecode(requests[1].body), {'videoEnabled': true});
    expect(requests[2].body, isEmpty);
  });
}
