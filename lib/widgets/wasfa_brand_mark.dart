import 'package:material_ui/material_ui.dart';

import '../theme/wasfa_theme.dart';

class WasfaBrandMark extends StatelessWidget {
  const WasfaBrandMark({this.size = 112, super.key});
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = WasfaPalette.of(context);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Semantics(
        label: 'wasfa',
        excludeSemantics: true,
        child: SizedBox(
          width: size,
          child: FittedBox(
            child: Row(
              children: [
                CustomPaint(
                  size: const Size(36, 40),
                  painter: _CapsuleW(p.inkPrimary, p.accentLime),
                ),
                Text(
                  'asfa',
                  style: TextStyle(
                    fontFamily: 'Readex Pro',
                    fontSize: 40,
                    fontWeight: FontWeight.w700,
                    fontVariations: const [FontVariation('wght', 700)],
                    letterSpacing: -1.6,
                    height: 1,
                    color: p.inkPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CapsuleW extends CustomPainter {
  const _CapsuleW(this.ink, this.lime);
  final Color ink, lime;
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(
      Path()
        ..moveTo(4, 15)
        ..lineTo(10, 32)
        ..lineTo(17, 16)
        ..lineTo(24, 32),
      pen,
    );
    canvas.translate(24, 32);
    canvas.rotate(.36);
    final capsule = RRect.fromRectAndRadius(
      const Rect.fromLTRB(-4, -23, 4, 3.5),
      const Radius.circular(4),
    );
    canvas.drawRRect(capsule, Paint()..color = ink);
    canvas.clipRRect(capsule);
    canvas.drawRect(
      const Rect.fromLTRB(-4, -23, 4, -10),
      Paint()..color = lime,
    );
  }

  @override
  bool shouldRepaint(_CapsuleW old) => old.ink != ink || old.lime != lime;
}
