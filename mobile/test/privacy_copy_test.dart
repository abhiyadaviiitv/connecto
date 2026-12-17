import 'package:connecto_mobile/privacy/privacy_copy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('privacy and settings copy covers the four offered languages', () {
    expect(privacyLanguages.keys, unorderedEquals(['en', 'hi', 'bn', 'te']));
    for (final text in PrivacyText.values) {
      expect(privacyText('unknown', text), privacyText('en', text));
      for (final locale in privacyLanguages.keys) {
        expect(privacyText(locale, text).trim(), isNotEmpty);
      }
    }
    expect(
      privacyLanguages.keys
          .map((locale) => privacyText(locale, PrivacyText.title))
          .toSet(),
      hasLength(4),
    );
  });
}
