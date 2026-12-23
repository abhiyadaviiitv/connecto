import 'package:connecto_mobile/earnings/earnings_api.dart';
import 'package:connecto_mobile/earnings/payout_method_form.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';

class _PayoutApi extends EarningsApi {
  _PayoutApi()
    : super(MockClient((_) async => throw StateError('Unexpected HTTP')));
  Map<String, Object>? submitted;

  @override
  Future<PayoutMethod> savePayoutMethod(Map<String, Object> details) async {
    submitted = details;
    return (
      id: 'saved',
      label: 'Test payout',
      status: 'pending',
      selectable: true,
    );
  }
}

void main() {
  for (final bank in [false, true]) {
    testWidgets(
      'saves a ${bank ? 'bank account' : 'UPI ID'} as a payout method',
      (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 760));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final api = _PayoutApi();
        PayoutMethod? returned;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async => returned = await Navigator.of(context)
                      .push<PayoutMethod>(
                        MaterialPageRoute(
                          builder: (_) => PayoutMethodForm(api: api),
                        ),
                      ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        final save = find.text('Save payout method');
        if (bank) {
          await tester.tap(find.text('Bank account'));
          await tester.pumpAndSettle();
          await tester.tap(find.byType(DropdownButtonFormField<String>).first);
          await tester.pumpAndSettle();
          await tester.tap(find.text('State Bank of India').last);
          await tester.pumpAndSettle();
          final fields = find.byType(TextFormField);
          for (final (index, value) in [
            'Fixture Branch',
            'Test Host',
            '0000123456',
            '0000123457',
            'TEST0000001',
          ].indexed) {
            await tester.ensureVisible(fields.at(index));
            await tester.enterText(fields.at(index), value);
          }
          await tester.ensureVisible(save);
          await tester.tap(save);
          await tester.pumpAndSettle();
          expect(find.text('Account numbers must match.'), findsOneWidget);
          expect(api.submitted, isNull);
          await tester.ensureVisible(fields.at(3));
          await tester.enterText(fields.at(3), '0000123456');
        } else {
          await tester.enterText(find.byType(TextFormField), 'fixture@testpsp');
        }
        await tester.ensureVisible(save);
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(returned?.status, 'pending');
        expect(
          api.submitted,
          bank
              ? {
                  'type': 'bank',
                  'bank': 'State Bank of India',
                  'branch': 'Fixture Branch',
                  'holder': 'Test Host',
                  'accountNumber': '0000123456',
                  'ifsc': 'TEST0000001',
                  'accountType': 'savings',
                }
              : {'type': 'upi', 'upiId': 'fixture@testpsp'},
        );
      },
    );
  }
}
