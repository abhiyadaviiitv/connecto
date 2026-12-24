import 'dart:convert';

import 'package:connecto_mobile/auth/auth_client.dart';
import 'package:connecto_mobile/discovery/online_host_search.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  const account = SignedInAccount(
    'customer',
    'active',
    profileToken: 'fixture',
  );

  testWidgets('chat history is the default until searching by name', (
    tester,
  ) async {
    final queries = <Map<String, String>>[];
    await http.runWithClient(() async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: OnlineHostSearch(
              account: account,
              emptyQueryContent: Text('Previous conversations'),
            ),
          ),
        ),
      );
      expect(find.text('Previous conversations'), findsOneWidget);
      expect(queries, isEmpty);
      final field = find.byType(TextField);
      await tester.enterText(field, 'Mi');
      await tester.enterText(field, 'Mira');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(queries.single['name'], 'Mira');
      expect(queries.single['availableOnly'], 'true');
      expect(find.text('Mira Shah'), findsOneWidget);
      expect(find.text('Previous conversations'), findsNothing);
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      expect(find.text('Previous conversations'), findsOneWidget);
      expect(find.text('Mira Shah'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    }, () => _client(queries));
  });

  testWidgets(
    'Calls shows both buttons and only enables an available service',
    (tester) async {
      final queries = <Map<String, String>>[];
      String? selected;
      await http.runWithClient(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: OnlineHostSearch(
                account: account,
                onCall: (host, service) => selected = '${host.id}:$service',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(queries.single['callsOnly'], 'true');
        expect(find.text('Search hosts by name'), findsOneWidget);
        final video = tester.widget<OutlinedButton>(
          find.widgetWithText(OutlinedButton, 'Video call'),
        );
        expect(video.onPressed, isNull);
        await tester.tap(find.text('Audio call'));
        expect(selected, 'mira:audio');
        await tester.pumpWidget(const SizedBox.shrink());
      }, () => _client(queries));
    },
  );
}

http.Client _client(List<Map<String, String>> queries) =>
    MockClient((request) async {
      queries.add(request.url.queryParameters);
      return http.Response(
        jsonEncode({
          'hosts': [
            {
              'hostId': 'mira',
              'displayName': 'Mira Shah',
              'bio': '',
              'languages': [],
              'availableServices': ['audio'],
              'rates': [
                {'service': 'audio', 'unit': 'minute', 'amountPaise': 500},
              ],
            },
          ],
          'nextPage': null,
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
