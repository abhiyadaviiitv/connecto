import 'package:connecto_mobile/settings/settings_information.dart';
import 'package:connecto_mobile/wallet/payment_review.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('FAQ expands its wallet answer', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: SettingsInformation(title: 'FAQs')),
    );
    await tester.tap(
      find.text(
        'Money was deducted but did not reach my wallet. What should I do?',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Check payment'), findsOneWidget);
  });

  testWidgets('payment cancellation stays in review until confirmed', (
    tester,
  ) async {
    RechargeMethod? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            return TextButton(
              onPressed: () async =>
                  result = await Navigator.of(context).push<RechargeMethod>(
                    MaterialPageRoute(
                      builder: (_) => const PaymentReview(
                        price: 14000,
                        credit: 14000,
                        bonus: 2800,
                      ),
                    ),
                  ),
              child: const Text('Open review'),
            );
          },
        ),
      ),
    );
    await tester.tap(find.text('Open review'));
    await tester.pumpAndSettle();
    expect(find.byType(BackButton), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();
    expect(find.text('Select Payment Method'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yes, Cancel'));
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(find.text('Open review'), findsOneWidget);
  });
}
