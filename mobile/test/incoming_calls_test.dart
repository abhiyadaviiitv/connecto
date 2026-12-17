import 'package:connecto_mobile/auth/auth_client.dart';
import 'package:connecto_mobile/calls/call_client.dart';
import 'package:connecto_mobile/calls/incoming_calls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

void main() {
  testWidgets('a ringing call appears over host home and can be declined', (
    tester,
  ) async {
    final calls = _Calls();
    await tester.pumpWidget(
      MaterialApp(
        home: IncomingCalls(
          account: const SignedInAccount('host', 'active'),
          client: calls,
          child: const Scaffold(body: Text('Host home')),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Host home'), findsOneWidget);
    expect(find.text('Incoming audio call'), findsNothing);

    calls.status = 'ringing';
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.text('Host home'), findsOneWidget);
    expect(find.text('Test caller'), findsOneWidget);
    expect(find.text('Incoming audio call'), findsOneWidget);
    expect(find.byIcon(Icons.person), findsOneWidget);
    expect(find.byTooltip('Accept call'), findsOneWidget);

    await tester.tap(find.byTooltip('Decline call'));
    await tester.pumpAndSettle();

    expect(calls.declined, 'test-call');
    expect(find.text('Incoming audio call'), findsNothing);
  });
}

class _Calls extends CallClient {
  _Calls()
    : super(MockClient((_) async => throw StateError('Unexpected HTTP')));

  String? status;
  String? declined;

  CallSession _session(String status) => CallSession.fromJson({
    'id': 'test-call',
    'status': status,
    'service': 'audio',
    'callerName': 'Test caller',
  });

  @override
  Future<void> refreshHostPresence() async {}

  @override
  Future<CallSession?> activeCall() async {
    final value = status;
    return value == null ? null : _session(value);
  }

  @override
  Future<CallSession> act(String id, String action) async {
    expect(action, 'decline');
    declined = id;
    status = null;
    return _session('rejected');
  }
}
