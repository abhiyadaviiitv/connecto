import 'dart:convert';

import 'package:connecto_mobile/wallet/recharge_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets(
    'wallet confirms exact recharge amounts and shows a pending order',
    (tester) async {
      var posted = 0;
      var paid = false;
      final client = MockClient((request) async {
        expect(request.headers['Authorization'], 'Bearer test-token');
        if (request.url.path.endsWith('/balance')) {
          return http.Response(
            paid
                ? '{"paidPaise":10400,"promoPaise":1100,"totalPaise":11500}'
                : '{"paidPaise":400,"promoPaise":100,"totalPaise":500}',
            200,
          );
        }
        if (request.url.path.endsWith('/recharge-packages')) {
          return http.Response(
            jsonEncode({
              'sandboxEnabled': true,
              'packages': [
                {
                  'id': 'standard',
                  'label': 'Standard',
                  'pricePaise': 10000,
                  'creditPaise': 10000,
                  'bonusPaise': 1000,
                },
              ],
            }),
            200,
          );
        }
        if (request.method == 'GET') {
          return http.Response(
            paid
                ? '{"order":{"id":"test-order","status":"paid"}}'
                : '{"order":null}',
            200,
          );
        }
        if (request.url.path.endsWith('/simulate')) {
          expect(jsonDecode(request.body), {'outcome': 'paid'});
          paid = true;
          return http.Response('{"id":"test-order","status":"paid"}', 200);
        }
        expect(request.method, 'POST');
        expect(
          request.headers['Idempotency-Key'],
          matches(RegExp(r'^[0-9a-f]{32}$')),
        );
        expect(jsonDecode(request.body), {
          'packageId': 'standard',
          'pricePaise': 10000,
          'creditPaise': 10000,
          'bonusPaise': 1000,
        });
        posted++;
        return http.Response('{"id":"test-order","status":"pending"}', 201);
      });
      addTearDown(client.close);
      await tester.pumpWidget(
        MaterialApp(
          home: RechargeScreen(
            client: client,
            tokenProvider: () async => 'test-token',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('₹5.00'), findsOneWidget);
      expect(find.text('₹100.00'), findsOneWidget);
      await tester.tap(find.text('Standard'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(
        find.text('Price ₹100.00\nWallet credit ₹100.00\nBonus ₹10.00'),
        findsOneWidget,
      );
      expect(posted, 0);
      await tester.tap(find.text('Create test order'));
      await tester.pumpAndSettle();
      expect(posted, 1);
      expect(find.text('Test order pending\ntest-order'), findsOneWidget);
      expect(find.text('₹5.00'), findsOneWidget);
      await tester.tap(find.text('Simulate success'));
      await tester.pumpAndSettle();
      expect(find.text('Test order paid\ntest-order'), findsOneWidget);
      expect(find.text('₹115.00'), findsOneWidget);
    },
  );
}
