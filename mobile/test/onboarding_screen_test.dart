import 'package:connecto_mobile/onboarding/onboarding_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'development onboarding submits only the two draft acknowledgments',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      OnboardingSubmission? submitted;
      await tester.pumpWidget(
        MaterialApp(
          home: OnboardingScreen(
            consentVersion: 'connecto-consent-dev-v1',
            openTerms: () {},
            openPrivacyPolicy: () {},
            submit: (value) async {
              submitted = value;
              return null;
            },
          ),
        ),
      );
      await tester.enterText(find.byType(TextFormField), '1990-01-01');
      final continueButton = find.widgetWithText(FilledButton, 'Continue');
      expect(find.byType(CheckboxListTile), findsNWidgets(2));
      await tester.tap(find.text('I agree to the Terms of Service'));
      await tester.tap(continueButton);
      await tester.pumpAndSettle();
      expect(submitted, isNull);
      await tester.tap(find.text('I acknowledge the Privacy Notice'));
      await tester.tap(continueButton);
      await tester.pumpAndSettle();
      expect(submitted?.toJson()['consent'], {
        'version': 'connecto-consent-dev-v1',
        'termsAccepted': true,
        'privacyAccepted': true,
      });
    },
  );
  testWidgets('onboarding requires a valid date and all three consents', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 920));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final submissions = <OnboardingSubmission>[];
    await tester.pumpWidget(
      MaterialApp(
        home: OnboardingScreen(
          consentVersion: 'connecto-consent-v1.0.0',
          openTerms: () {},
          openPrivacyPolicy: () {},
          submit: (submission) async {
            submissions.add(submission);
            return submissions.length == 1 ? 'Try again.' : null;
          },
        ),
      ),
    );

    final date = find.byType(TextFormField);
    final continueButton = find.widgetWithText(FilledButton, 'Continue');
    Future<void> tapContinue() async {
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        continueButton.hitTestable(),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(continueButton);
      await tester.pumpAndSettle();
    }

    await tester.enterText(date, '2000-02-30');
    await tapContinue();
    expect(find.text('Enter a valid birth date.'), findsOneWidget);
    expect(submissions, isEmpty);

    await tester.ensureVisible(date);
    await tester.enterText(date, '2000-02-29');
    final host = find.text('Host applicant');
    await tester.ensureVisible(host);
    await tester.tap(host);
    await tester.pumpAndSettle();
    await tapContinue();
    expect(
      find.text('Accept all three required items to continue.'),
      findsOneWidget,
    );
    expect(submissions, isEmpty);

    for (var index = 0; index < 3; index++) {
      final tile = find.byType(CheckboxListTile).at(index);
      await tester.ensureVisible(tile);
      await tester.tap(tile);
      await tester.pumpAndSettle();
    }
    await tapContinue();
    expect(find.text('Try again.'), findsOneWidget);
    expect(submissions.single.toJson(), {
      'birthDate': '2000-02-29',
      'accountType': 'host',
      'consent': {
        'version': 'connecto-consent-v1.0.0',
        'termsAccepted': true,
        'privacyAccepted': true,
        'processingAccepted': true,
      },
    });

    await tapContinue();
    expect(submissions, hasLength(2));
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Submitted'))
          .onPressed,
      isNull,
    );
  });
}
