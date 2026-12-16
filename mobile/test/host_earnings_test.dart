import 'package:connecto_mobile/earnings/host_earnings.dart';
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
    final submit = find.text('Submit demo request');
    await tester.enterText(amount, '499.99');
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('Minimum demo withdrawal is ₹500.00.'), findsOneWidget);

    await tester.enterText(amount, '500.25');
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('₹750.50'), findsOneWidget);
    expect(find.text('₹1100.25'), findsOneWidget);
    expect(find.text('₹500.25'), findsOneWidget);
    expect(find.text('Pending'), findsNWidgets(2));
  });
}
