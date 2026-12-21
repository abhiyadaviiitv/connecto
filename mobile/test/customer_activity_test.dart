import 'package:connecto_mobile/design/customer_activity.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('activity routes expose one back button and open discovery', (
    tester,
  ) async {
    var discoveries = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (_) => Scaffold(
                  appBar: activityAppBar('Recents'),
                  body: ActivityFeed(
                    refresh: () async {},
                    children: const [],
                    empty: EmptyActivity(
                      icon: Icons.schedule,
                      title: 'No Calls yet.',
                      subtitle: 'Make more friends now!',
                      onDiscover: () => discoveries++,
                    ),
                  ),
                ),
              ),
            ),
            child: const Text('Open Recents'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open Recents'));
    await tester.pumpAndSettle();
    expect(find.byType(BackButton), findsOneWidget);
    await tester.tap(find.text('Call Experts'));
    expect(discoveries, 1);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Open Recents'), findsOneWidget);
  });
}
