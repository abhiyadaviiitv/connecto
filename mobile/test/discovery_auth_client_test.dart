import 'package:connecto_mobile/auth/auth_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'discover hosts sends the sign-in token and parses public host fields',
    () async {
      final client = AuthClient(
        MockClient((request) async {
          expect(request.url.path, '/api/hosts/discover');
          expect(request.url.queryParameters['page'], '2');
          expect(request.headers['authorization'], 'Bearer test-customer');
          return http.Response('''{
        "hosts":[{"hostId":"host-a","displayName":"Test host","bio":"Host bio",
          "location":{"district":"Surat","state":"Gujarat"},"languages":["English"]}],
        "nextPage":3
      }''', 200);
        }),
      );
      final result = await client.discoverHosts('test-customer', 2);
      expect(result.nextPage, 3);
      expect(result.hosts.single.name, 'Test host');
      expect(result.hosts.single.location, 'Surat, Gujarat');
      expect(result.hosts.single.languages, ['English']);
    },
  );
}
