import 'dart:convert';

import 'package:connecto_mobile/wallet/recharge_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Balance'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(
        find.text('Price ₹100.00\nWallet credit ₹110.00\nBonus ₹10.00'),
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

  for (final custom in [false, true]) {
    testWidgets(
      'Razorpay ${custom ? 'custom' : 'package'} checkout recovers pending payment',
      (tester) async {
        final amount = custom ? 775 : 500;
        var captured = false;
        var opened = false;
        var checks = 0;
        final order = <String, Object>{
          'id': 'local-order',
          'packageId': custom ? 'custom' : 'standard',
          'customAmount': custom,
          'provider': 'razorpay',
          'status': 'pending',
          'amountPaise': amount,
          'checkout': {'keyId': 'rzp_test_fixture', 'orderId': 'order_fixture'},
        };
        final binary = tester.binding.defaultBinaryMessenger;
        binary.setMockMethodCallHandler(
          const MethodChannel('razorpay_flutter'),
          (method) async {
            if (method.method != 'open') return null;
            final payload = method.arguments as Map;
            expect(payload['key'], 'rzp_test_fixture');
            expect(payload['order_id'], 'order_fixture');
            expect(payload['amount'], amount);
            opened = true;
            return {
              'type': 0,
              'data': {
                'razorpay_order_id': 'order_fixture',
                'razorpay_payment_id': 'pay_fixture',
                'razorpay_signature': 'fixture-signature',
              },
            };
          },
        );
        final client = MockClient((request) async {
          final path = request.url.path;
          if (path.endsWith('/balance')) {
            return http.Response(
              jsonEncode({
                'paidPaise': captured ? amount : 0,
                'promoPaise': 0,
                'totalPaise': captured ? amount : 0,
              }),
              200,
            );
          }
          if (path.endsWith('/recharge-packages')) {
            return http.Response(
              jsonEncode({
                'razorpayEnabled': true,
                'sandboxEnabled': false,
                'packages': [
                  {
                    'id': 'standard',
                    'label': 'Standard',
                    'pricePaise': 500,
                    'creditPaise': 500,
                    'bonusPaise': 0,
                  },
                ],
              }),
              200,
            );
          }
          if (path.endsWith('/verify')) {
            checks++;
            expect(
              jsonDecode(request.body),
              checks == 1
                  ? {
                      'razorpayOrderId': 'order_fixture',
                      'razorpayPaymentId': 'pay_fixture',
                      'razorpaySignature': 'fixture-signature',
                    }
                  : {},
            );
            captured = checks == 2;
            return http.Response(
              jsonEncode({...order, 'status': captured ? 'paid' : 'pending'}),
              200,
            );
          }
          if (request.method == 'POST') {
            if (custom) expect(jsonDecode(request.body), {'amountPaise': 775});
            return http.Response(jsonEncode(order), 201);
          }
          return http.Response(
            jsonEncode({
              'order': opened
                  ? {...order, 'status': captured ? 'paid' : 'pending'}
                  : null,
              'pendingOrders': opened && !captured ? [order] : [],
            }),
            200,
          );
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
        if (custom) {
          await tester.tap(find.text('Custom amount'));
          await tester.pumpAndSettle();
          await tester.enterText(find.byType(TextFormField), '0.99');
          await tester.tap(find.text('Review amount'));
          await tester.pump();
          expect(find.text('Enter at least INR 1.00.'), findsOneWidget);
          await tester.enterText(find.byType(TextFormField), '7.75');
          await tester.tap(find.text('Review amount'));
        } else {
          await tester.tap(find.text('Standard'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Add Balance'));
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.tap(
          find.widgetWithText(
            FilledButton,
            'Pay ' + (custom ? '₹7.75' : '₹5.00') + ' with Razorpay',
          ),
        );
        await tester.pumpAndSettle();
        expect(checks, 1);
        expect(find.text('Recharge pending'), findsOneWidget);
        expect(find.text('Simulate success'), findsNothing);
        await tester.tap(find.text('Check payment'));
        await tester.pumpAndSettle();
        expect(checks, 2);
        expect(find.text('Recharge paid'), findsOneWidget);
        expect(find.text('Check payment'), findsNothing);
      },
      variant: const TargetPlatformVariant({TargetPlatform.android}),
    );
  }
}
