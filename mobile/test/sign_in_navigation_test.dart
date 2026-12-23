import 'package:connecto_mobile/brand.dart';
import 'package:connecto_mobile/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('sign-in does not offer role previews', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const ConnectoApp(brand: Brand.connecto));
    await tester.drag(
      find.byType(SingleChildScrollView).first,
      const Offset(0, -700),
    );
    await tester.pumpAndSettle();
    expect(find.text('Customer preview'), findsNothing);
    expect(find.text('Host preview'), findsNothing);
  });

  testWidgets('authentication actions fit on a compact portrait screen', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const ConnectoApp(brand: Brand.connecto));
    await tester.pumpAndSettle();
    final createLink = find.text('Create an account');
    expect(createLink.hitTestable(), findsOneWidget);
    await tester.tap(createLink);
    await tester.binding.setSurfaceSize(const Size(360, 640));
    await tester.pumpAndSettle();
    expect(find.text('Back to sign in').hitTestable(), findsOneWidget);
    expect(
      find.widgetWithText(FilledButton, 'Create account').hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets('Guftagu opens sign-in and account creation', (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const ConnectoApp(brand: Brand.connecto));
    await tester.pumpAndSettle();

    expect(find.text('Guftagu'), findsOneWidget);
    expect(find.text('Connecto'), findsNothing);
    expect(find.text('Video track test'), findsNothing);
    expect(find.text('Email'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    await tester.ensureVisible(find.text('Create an account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create an account'));
    await tester.pumpAndSettle();

    expect(find.text('Confirm password'), findsOneWidget);
    expect(find.text('Mobile number'), findsOneWidget);
    final create = find.widgetWithText(FilledButton, 'Create account');
    await tester.ensureVisible(create);
    await tester.pumpAndSettle();
    await tester.tap(create);
    await tester.pumpAndSettle();
    expect(find.text('Enter your email.'), findsOneWidget);
    expect(
      find.text('Enter a password of at least six characters.'),
      findsOneWidget,
    );
  });

  testWidgets('Android offers both providers and validates a phone number', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const ConnectoApp(brand: Brand.connecto));
    await tester.pumpAndSettle();

    expect(find.text('Sign in with Google'), findsOneWidget);
    await tester.tap(find.text('Phone (OTP)'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('+91'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'United King');
    await tester.pumpAndSettle();
    await tester.tap(find.text('United Kingdom'));
    await tester.pumpAndSettle();
    expect(find.textContaining('+44'), findsOneWidget);
    await tester.tap(find.text('Send code'));
    await tester.pumpAndSettle();
    expect(
      find.text('Enter a phone number for the selected country.'),
      findsOneWidget,
    );
  });
}
