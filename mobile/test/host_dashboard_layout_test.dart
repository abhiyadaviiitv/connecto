import 'dart:convert';

import 'package:connecto_mobile/availability/host_dashboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('Host Home exposes availability controls on a compact screen', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 650));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final availability = <String, Object>{
      'online': false,
      'canGoOnline': true,
      'status': 'offline',
      'chatEnabled': false,
      'audioEnabled': true,
      'videoEnabled': true,
    };
    final patches = <Map<String, dynamic>>[];
    final client = MockClient((request) async {
      if (request.method == 'PATCH') {
        final changes = jsonDecode(request.body) as Map<String, dynamic>;
        patches.add(changes);
        availability.addAll(changes.cast<String, Object>());
        availability['status'] = 'available';
      }
      return http.Response(jsonEncode(availability), 200);
    });

    await http.runWithClient(() async {
      await tester.pumpWidget(
        const MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(1.3)),
            child: Scaffold(body: HostDashboard(token: 'host-token')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Offline'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byType(Switch).first);
      await tester.pumpAndSettle();
      expect(find.text('Available'), findsOneWidget);

      final chat = find.widgetWithText(SwitchListTile, 'Chat');
      await tester.ensureVisible(chat);
      await tester.tap(chat);
      await tester.pumpAndSettle();
      expect(patches, [
        {'online': true},
        {'chatEnabled': true},
      ]);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => client);
  });
}
