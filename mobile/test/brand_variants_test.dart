import 'package:connecto_mobile/brand.dart';
import 'package:connecto_mobile/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final brand in Brand.values) {
    testWidgets('${brand.title} shares sign-in and role navigation', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(ConnectoApp(brand: brand));
      expect(find.text(brand.title), findsOneWidget);
      if (brand == Brand.connecto) {
        expect(find.byType(Image), findsOneWidget);
      } else {
        expect(find.byIcon(brand.mark), findsOneWidget);
      }
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Email'),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Email'), findsOneWidget);
      final handle = tester.ensureSemantics();
      try {
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      } finally {
        handle.dispose();
      }
    });
  }
}
