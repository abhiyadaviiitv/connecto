import 'package:connecto_mobile/brand.dart';
import 'package:connecto_mobile/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('entry and role preview fit a compact Android screen', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(const ConnectoApp(brand: Brand.connecto));
    expect(find.text('Video track test'), findsNothing);
    final customer = find.text('Customer preview');
    await tester.scrollUntilVisible(
      customer,
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(customer);
    await tester.pumpAndSettle();
    expect(find.text('Home preview'), findsOneWidget);
    await tester.tap(find.text('Recent'));
    await tester.pumpAndSettle();
    expect(find.text('Recent preview'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Connecto opens sign-in and account creation', (tester) async {
    await tester.pumpWidget(const ConnectoApp(brand: Brand.connecto));
    await tester.pumpAndSettle();

    expect(find.text('Video track test'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Email'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Email'), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Create an account'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Create an account'));
    await tester.pumpAndSettle();

    expect(find.text('Back to sign in'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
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
    await tester.pumpWidget(const ConnectoApp(brand: Brand.connecto));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Sign in with Google'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Sign in with Google'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Sign in with phone'),
      -120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Sign in with phone'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send code'));
    await tester.pumpAndSettle();
    expect(
      find.text('Enter a phone number with its country code.'),
      findsOneWidget,
    );
  });
}
