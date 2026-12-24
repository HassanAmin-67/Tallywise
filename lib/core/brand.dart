import 'package:flutter/material.dart';

const appName = 'Tallywise';
const appVersion = '1.2.2';

const denim = Color(0xFF214670);
const powder = Color(0xFFA6D0F2);

/// The mark: a T whose stem is a small bar chart. Drawn on the same 108-unit
/// grid as the launcher icon (ic_launcher_foreground.xml); keep both alike.
class LogoPainter extends CustomPainter {
  const LogoPainter({this.stem = Colors.white, this.bar = powder});
  final Color stem;
  final Color bar;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 108);
    void pill(double x, double y, double width, double height, Color color) => canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(x, y, width, height), const Radius.circular(4.6)),
      Paint()..color = color,
    );
    pill(34, 35, 40, 9.2, bar);
    pill(37.4, 49, 8.8, 13, stem);
    pill(49.6, 49, 8.8, 26, stem);
    pill(61.8, 49, 8.8, 18, stem);
  }

  @override
  bool shouldRepaint(LogoPainter old) => old.stem != stem || old.bar != bar;
}

/// The mark on its denim tile.
class LogoTile extends StatelessWidget {
  const LogoTile({super.key, this.size = 40});
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '$appName logo',
    child: ClipRRect(
      borderRadius: BorderRadius.circular(size * .26),
      child: ColoredBox(
        color: denim,
        child: SizedBox.square(
          dimension: size,
          // The launcher grid keeps a wide safe margin; crop into it here.
          child: Transform.scale(scale: 1.5, child: const CustomPaint(painter: LogoPainter())),
        ),
      ),
    ),
  );
}
