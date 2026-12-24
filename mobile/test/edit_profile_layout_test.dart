import 'dart:convert';

import 'package:connecto_mobile/design/connecto_theme.dart';
import 'package:connecto_mobile/profile/profile_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets(
    'host profile retains its details and saves on a compact screen',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final profile = <String, dynamic>{
        'displayName': 'Test host',
        'bio': 'I help people practise English.',
        'approvalStatus': 'approved',
        'categories': [
          {'id': 'movies', 'label': 'Movies'},
        ],
        'languageIds': ['en', 'hi'],
        'languages': [
          {'id': 'en', 'label': 'English'},
          {'id': 'hi', 'label': 'Hindi'},
        ],
      };
      Map<String, dynamic>? saved;
      final client = MockClient((request) async {
        if (request.method == 'PATCH') {
          saved = jsonDecode(request.body) as Map<String, dynamic>;
          profile.addAll(saved!);
        }
        return http.Response(jsonEncode(profile), 200);
      });
      addTearDown(client.close);
      await tester.pumpWidget(
        MaterialApp(
          home: ProfileScreen(token: 'host-test', host: true, client: client),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Application: approved'), findsOneWidget);
      expect(find.text('English, Hindi'), findsOneWidget);
      expect(find.text('Add Balance'), findsNothing);
      await tester.tap(find.text('Edit Profile'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Updated host');
      final movies = find.widgetWithText(FilterChip, 'Movies');
      await tester.ensureVisible(movies);
      await tester.tap(movies);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save Profile'));
      await tester.tap(find.text('Save Profile'));
      await tester.pumpAndSettle();
      expect(saved?['displayName'], 'Updated host');
      expect(saved?['categoryIds'], ['movies']);
      expect(find.text('Updated host'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'profile fields are centered and state changes clear city before saving',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 850));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      Map<String, dynamic>? saved;
      var balance = 0;
      final profile = <String, dynamic>{
        'displayName': 'Test member',
        'bio': 'A short bio',
        'location': {'state': 'Madhya Pradesh', 'district': 'Khargone'},
        'languageIds': ['en'],
        'languages': [
          {'id': 'en', 'label': 'English'},
        ],
      };
      final client = MockClient((request) async {
        if (request.url.path == '/api/wallet/balance') {
          return http.Response(jsonEncode({'totalPaise': balance}), 200);
        }
        if (request.method == 'PATCH') {
          saved = jsonDecode(request.body) as Map<String, dynamic>;
          profile.addAll(saved!);
        }
        return http.Response(jsonEncode(profile), 200);
      });
      addTearDown(client.close);
      await tester.pumpWidget(
        MaterialApp(
          theme: connectoTheme(const Color(0xff3757cf)),
          home: ProfileScreen(token: 'test', host: false, client: client),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('₹0.00'), findsOneWidget);
      balance = 2500;
      await tester.drag(find.byType(RefreshIndicator), const Offset(0, 400));
      await tester.pumpAndSettle();
      expect(find.text('₹25.00'), findsOneWidget);
      await tester.tap(find.text('Edit Profile'));
      await tester.pumpAndSettle();

      final fields = find.byType(InputDecorator);
      expect(fields, findsNWidgets(5));
      final save = find.widgetWithText(FilledButton, 'Save Profile');
      for (final width in [390.0, 700.0]) {
        await tester.binding.setSurfaceSize(Size(width, 850));
        await tester.pumpAndSettle();
        for (final field in [for (var i = 0; i < 5; i++) fields.at(i), save]) {
          final rect = tester.getRect(field);
          expect(rect.width, closeTo(width == 390 ? 351 : 480, 0.01));
          expect(rect.center.dx, closeTo(width / 2, 0.01));
        }
      }

      expect(find.text('Khargone'), findsOneWidget);
      await tester.tap(find.text('Madhya Pradesh'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Search locations'),
        'Gujarat',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Gujarat'));
      await tester.pumpAndSettle();
      expect(find.text('Khargone'), findsNothing);
      expect(find.text('Select city or district'), findsOneWidget);

      await tester.tap(find.text('Select city or district'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Search locations'),
        'Khargone',
      );
      await tester.pumpAndSettle();
      expect(find.text('No matching locations.'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextField, 'Search locations'),
        'Surat',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Surat'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      expect(saved?['location'], {'state': 'Gujarat', 'district': 'Surat'});
      expect(find.text('My Profile'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
