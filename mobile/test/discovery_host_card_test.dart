import 'package:connecto_mobile/auth/auth_client.dart';
import 'package:connecto_mobile/discovery/host_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'discovery card shows real rates and opens the host on a compact screen',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final host = DiscoveredHost.fromJson({
        'hostId': 'host-01',
        'displayName': 'Asha',
        'bio': 'I enjoy conversations about travel and books.',
        'location': {'state': 'Gujarat', 'district': 'Surat'},
        'languages': ['Hindi', 'English'],
        'age': 30,
        'categories': ['Friendship'],
        'featured': true,
        'rating': 4.5,
        'ratingCount': 2,
        'status': 'available',
        'rates': [
          {'service': 'audio', 'unit': 'minute', 'amountPaise': 750},
        ],
      });
      var opened = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                DiscoveryHostCard(host: host, onOpen: () => opened = true),
              ],
            ),
          ),
        ),
      );
      expect(find.text('Asha, 30'), findsOneWidget);
      expect(find.text('Surat, Gujarat'), findsOneWidget);
      expect(find.text('Hindi · English'), findsOneWidget);
      expect(find.text('Friendship', findRichText: true), findsOneWidget);
      expect(
        find.textContaining('Audio · ₹7.50/min', findRichText: true),
        findsOneWidget,
      );
      await tester.tap(find.text('View call options'));
      expect(opened, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
