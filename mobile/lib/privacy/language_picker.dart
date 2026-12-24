import 'package:flutter/material.dart';

import '../design/guftagu_host_theme.dart';
import 'privacy_copy.dart';

Future<String?> pickLanguage(BuildContext context, String current) =>
    Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => _LanguagePicker(current: current)),
    );

class _LanguagePicker extends StatefulWidget {
  const _LanguagePicker({required this.current});

  final String current;

  @override
  State<_LanguagePicker> createState() => _LanguagePickerState();
}

class _LanguagePickerState extends State<_LanguagePicker> {
  late String _selected = widget.current;
  static const _names = {
    'en': 'English',
    'hi': 'Hindi',
    'bn': 'Bangla',
    'te': 'Telugu',
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: guftaguHostAppBar('Choose your language'),
    body: DecoratedBox(
      decoration: guftaguBackdrop,
      child: GridView.extent(
        maxCrossAxisExtent: 250,
        childAspectRatio: 1.55,
        padding: const EdgeInsets.all(18),
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        children: [
          for (final entry in privacyLanguages.entries)
            Semantics(
              selected: _selected == entry.key,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  backgroundColor: _selected == entry.key
                      ? guftaguTeal
                      : Colors.white,
                  foregroundColor: _selected == entry.key
                      ? Colors.white
                      : guftaguInk,
                  padding: const EdgeInsets.all(10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
                onPressed: () => setState(() => _selected = entry.key),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      _selected == entry.key
                          ? Icons.check_circle_outline
                          : Icons.radio_button_unchecked,
                    ),
                    const SizedBox(height: 4),
                    Text(_names[entry.key] ?? entry.value),
                    if (entry.key != 'en') Text(entry.value),
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
    bottomNavigationBar: SafeArea(
      minimum: const EdgeInsets.all(16),
      child: FilledButton(
        style: guftaguActionStyle,
        onPressed: _selected == widget.current
            ? null
            : () => Navigator.pop(context, _selected),
        child: const Text('Save changes'),
      ),
    ),
  );
}
