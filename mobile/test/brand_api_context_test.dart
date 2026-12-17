import 'package:flutter/services.dart';
import 'package:connecto_mobile/auth/auth_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'wallet, discovery and communication use the same API brand context',
    () {
      final build = appFlavor ?? const String.fromEnvironment('CONNECTO_BRAND');
      const override = String.fromEnvironment('CONNECTO_API_BRAND_ID');
      final expected = override.isNotEmpty
          ? override
          : {
              'demo_a': 'demo_brand_a',
              'brandA': 'demo_brand_a',
              'branda': 'demo_brand_a',
              'brandb': 'demo_brand_b',
              'brandC': 'demo_brand_c',
              'brandB': 'demo_brand_b',
              'brandc': 'demo_brand_c',
              'demo_b': 'demo_brand_b',
              'demo_c': 'demo_brand_c',
            }[build];
      for (final path in [
        '/api/wallet/recharge-packages',
        '/api/hosts/discover',
        '/api/sessions',
        '/api/conversations',
        '/api/host/earnings',
      ]) {
        final uri = AuthClient.endpoint(path, query: {'page': '2'});
        expect(uri.path, path);
        expect(uri.queryParameters['page'], '2');
        expect(uri.queryParameters['brand'], expected);
      }
    },
  );
}
