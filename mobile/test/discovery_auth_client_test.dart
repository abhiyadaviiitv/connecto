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
          expect(request.url.queryParameters['state'], 'Gujarat');
          expect(request.headers['authorization'], 'Bearer test-customer');
          return http.Response('''{
        "hosts":[{"hostId":"host-a","displayName":"Test host","bio":"Host bio",
          "location":{"district":"Surat","state":"Gujarat"},"languages":["English"]}],
        "nextPage":3,"options":{"languages":[{"id":"en","label":"English"}],"categories":[],
          "locations":[{"state":"Gujarat","district":"Surat"}]}
      }''', 200);
        }),
      );
      final result = await client.discoverHosts(
        'test-customer',
        2,
        filters: {'state': 'Gujarat'},
      );
      expect(result.nextPage, 3);
      expect(result.hosts.single.name, 'Test host');
      expect(result.hosts.single.location, 'Surat, Gujarat');
      expect(result.hosts.single.languages, ['English']);
      expect(result.options.languages, {'en': 'English'});
      expect(result.options.districtsByState, {
        'Gujarat': {'Surat'},
      });
    },
  );

  test('host details preserve the approved amount and billing unit', () async {
    final client = AuthClient(
      MockClient((request) async {
        expect(request.url.pathSegments, ['api', 'hosts', 'host-a']);
        expect(request.headers['authorization'], 'Bearer test-customer');
        return http.Response('''{
        "hostId":"host-a","displayName":"Test host","bio":"Host bio","languages":[],
        "categories":["Friendship"],"rating":4.5,"ratingCount":2,
        "rates":[{"service":"audio","amountPaise":750,"unit":"minute","currency":"INR","rateVersion":2}]
      }''', 200);
      }),
    );
    final detail = await client.hostDetails('test-customer', 'host-a');
    expect(detail.categories, ['Friendship']);
    expect(detail.rating, 4.5);
    expect(detail.rates.single.amountPaise, 750);
    expect(detail.rates.single.unit, 'minute');
  });
}
