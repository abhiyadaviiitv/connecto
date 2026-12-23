import 'package:flutter/material.dart';

const guftaguTeal = Color(0xFF006B65);
const guftaguInk = Color(0xFF172A28);
const guftaguCream = Color(0xFFFCFAF6);
const guftaguMint = Color(0xFFE5F3EF);
const guftaguCoral = Color(0xFFF9DFD6);
const guftaguBorder = Color(0xFFDBE3DC);
const guftaguPanel = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xFF13332F), Color(0xFF205850)],
);
const guftaguBackdrop = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xFFE2F3EF), Color(0xFFFCF6EB), guftaguCoral],
  stops: [0, .62, 1],
);

class GuftaguMark extends StatelessWidget {
  const GuftaguMark({super.key});

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(8),
    child: Image.asset(
      'assets/stitch/guftagu-mark.webp',
      width: 33,
      height: 29,
      fit: BoxFit.contain,
      excludeFromSemantics: true,
    ),
  );
}

AppBar guftaguHostAppBar(String title, {bool showBack = true}) => AppBar(
  backgroundColor: guftaguCream,
  foregroundColor: guftaguInk,
  automaticallyImplyLeading: showBack,
  title: Row(
    children: [
      const GuftaguMark(),
      const SizedBox(width: 8),
      Flexible(child: Text(title)),
    ],
  ),
);

ButtonStyle get guftaguActionStyle => FilledButton.styleFrom(
  backgroundColor: guftaguTeal,
  foregroundColor: Colors.white,
  minimumSize: const Size(0, 48),
);
