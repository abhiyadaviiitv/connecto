import 'dart:convert';
import 'dart:ui' as ui;

import 'package:connecto_mobile/profile/host_application_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('bundled expert banner decodes at its original aspect ratio', () async {
    final bytes = await rootBundle.load(
      'assets/profile/become-a-connecto-expert.png',
    );
    final codec = await ui.instantiateImageCodec(
      bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
    );
    final frame = await codec.getNextFrame();
    expect(frame.image.width, frame.image.height * 2);
    frame.image.dispose();
    codec.dispose();
  });

  testWidgets('compact host form submits the existing application contract', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Map<String, dynamic>? submitted;
    final client = MockClient((request) async {
      expect(request.url.path, '/api/hosts/me/application');
      expect(request.headers['Authorization'], 'Bearer test-token');
      if (request.method == 'POST') {
        submitted = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response('{"status":"pending"}', 201);
      }
      return http.Response('{"status":"not_applied"}', 200);
    });
    addTearDown(client.close);
    await tester.pumpWidget(
      MaterialApp(
        home: HostApplicationScreen(
          initialName: 'Test Expert',
          initialLanguageIds: const {},
          languages: const {'en': 'English', 'hi': 'Hindi'},
          onApproved: null,
          client: client,
          tokenProvider: () async => 'test-token',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Submit application').hitTestable(), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    await tester.tap(find.text('Submit application'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid mobile number.'), findsOneWidget);
    expect(submitted, isNull);
    await tester.ensureVisible(find.byType(TextFormField).at(1));
    await tester.enterText(find.byType(TextFormField).at(1), '9876543210');
    await tester.ensureVisible(find.text('Gender'));
    await tester.tap(find.text('Gender'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Woman').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Preferred time slot'));
    await tester.tap(find.text('Preferred time slot'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Evening').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Choose languages'));
    await tester.tap(find.text('Choose languages'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'hin');
    await tester.pumpAndSettle();
    expect(find.text('English'), findsNothing);
    await tester.tap(find.text('Hindi'));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(TextFormField).at(2));
    await tester.enterText(
      find.byType(TextFormField).at(2),
      'I enjoy conversation.',
    );
    await tester.tap(find.text('Submit application'));
    await tester.pumpAndSettle();

    expect(submitted, {
      'name': 'Test Expert',
      'mobileNumber': '+919876543210',
      'gender': 'woman',
      'timeSlot': 'evening',
      'bio': 'I enjoy conversation.',
      'languageIds': ['hi'],
    });
    expect(find.text('Pending admin review'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
