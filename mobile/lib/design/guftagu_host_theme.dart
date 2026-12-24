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
const guftaguBackdrop = _GuftaguBackdrop();

class _GuftaguBackdrop extends Decoration {
  const _GuftaguBackdrop();

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _GuftaguBackdropPainter();
}

class _GuftaguBackdropPainter extends BoxPainter {
  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size;
    if (size == null || size.isEmpty) return;
    final rect = offset & size;
    canvas.drawRect(rect, Paint()..color = const Color(0xFFF9FAFA));
    for (final glow in const [
      RadialGradient(
        center: Alignment(-1.1, -1.06),
        radius: 1.05,
        colors: [Color(0xFFCCEAE8), Color(0x00CCEAE8)],
      ),
      RadialGradient(
        center: Alignment(1.12, -1.08),
        radius: .95,
        colors: [Color(0xFFFCDDD4), Color(0x00FCDDD4)],
      ),
      RadialGradient(
        center: Alignment(1, 1.32),
        radius: 1.05,
        colors: [Color(0xFFE9EFF2), Color(0x00E9EFF2)],
      ),
    ]) {
      canvas.drawRect(rect, Paint()..shader = glow.createShader(rect));
    }
  }
}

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
