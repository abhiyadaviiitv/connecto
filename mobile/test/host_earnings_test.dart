import 'package:connecto_mobile/earnings/host_earnings.dart';
import 'package:connecto_mobile/earnings/mock_earnings_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('valid withdrawal moves demo funds to a pending request', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: HostEarnings())),
    );
    await tester.pumpAndSettle();
    expect(find.text('₹1250.75'), findsOneWidget);
    expect(find.text('₹600.00'), findsNWidgets(2));
    expect(find.text('₹875.50'), findsOneWidget);
    expect(find.text('Paid'), findsOneWidget);
    await tester.tap(find.text('Request withdrawal'));
    await tester.pumpAndSettle();
    final amount = find.byType(TextFormField);
    final review = find.text('Review request');
    await tester.enterText(amount, '499.99');
    await tester.tap(review);
    await tester.pumpAndSettle();
    expect(find.text('Minimum demo withdrawal is ₹500.00.'), findsOneWidget);
    expect(find.text('Select a demo payout method.'), findsOneWidget);

    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Demo bank account').last);
    await tester.pumpAndSettle();
    await tester.enterText(amount, '500.25');
    await tester.tap(review);
    await tester.pumpAndSettle();
    expect(find.text('Available after request'), findsOneWidget);
    expect(find.text('₹750.50'), findsOneWidget);
    await tester.tap(find.text('Edit request'));
    await tester.pumpAndSettle();
    expect(find.text('500.25'), findsOneWidget);
    await tester.tap(review);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm demo withdrawal'));
    await tester.pumpAndSettle();
    expect(find.text('₹750.50'), findsOneWidget);
    expect(find.text('₹1100.25'), findsOneWidget);
    expect(find.text('₹500.25'), findsOneWidget);
    expect(find.text('Pending'), findsNWidgets(2));
  });

  test(
    'demo API validates payout and balance and replays an operation once',
    () async {
      final api = MockEarningsApi();
      final operation = Object();
      Future<WithdrawalRequest> submit(
        Object key,
        int amount, {
        String payout = MockEarningsApi.demoPayoutId,
      }) => api.requestWithdrawal(
        operation: key,
        amountPaise: amount,
        payoutId: payout,
      );

      await expectLater(
        submit(operation, 90000, payout: 'invalid'),
        throwsStateError,
      );
      await expectLater(submit(operation, 100001), throwsStateError);
      final first = await submit(operation, 90000);
      expect(await submit(operation, 90000), first);
      await expectLater(submit(operation, 85000), throwsStateError);
      await expectLater(submit(Object(), 50000), throwsStateError);
      final result = await api.load();
      expect(result.availablePaise, 35075);
      expect(result.requests, hasLength(3));
    },
  );
}
