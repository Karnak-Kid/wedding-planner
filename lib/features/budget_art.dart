import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Small pen-and-ink vignettes for the budget options.
class VenueIllustration extends CustomPainter {
  const VenueIllustration(this.variant);

  final int variant;
  static const backgrounds = [
    Color(0xffe9eee3),
    Color(0xfff3e8df),
    Color(0xffe5edf1),
  ];
  static const inks = [Color(0xff6e8167), Color(0xffa18173), Color(0xff728a97)];

  @override
  void paint(Canvas canvas, Size size) {
    final style = variant % 3;
    final color = inks[style];
    canvas.drawColor(backgrounds[style], BlendMode.srcOver);
    final compact = size.width < 120;
    final scale = math.min(
      size.width / (compact ? 187 : 270),
      size.height / 102,
    );
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(
      (size.width - 270 * scale) / 2,
      size.height - 102 * scale - (compact ? 10 : 0),
    );
    canvas.scale(scale);
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.35
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final faint = Paint()
      ..color = color.withAlpha(105)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85
      ..strokeCap = StrokeCap.round;
    void path(Path p, [Paint? paint]) => canvas.drawPath(p, paint ?? pen);
    void line(double x1, double y1, double x2, double y2, [Paint? p]) =>
        canvas.drawLine(Offset(x1, y1), Offset(x2, y2), p ?? pen);
    void rect(double x, double y, double w, double h, [Paint? p]) =>
        canvas.drawRect(Rect.fromLTWH(x, y, w, h), p ?? pen);
    void arch(double x, double bottom, double w, double h, [Paint? p]) {
      final y = bottom - h;
      path(
        Path()
          ..moveTo(x, bottom)
          ..lineTo(x, y + w / 2)
          ..cubicTo(x, y - w / 7, x + w, y - w / 7, x + w, y + w / 2)
          ..lineTo(x + w, bottom),
        p,
      );
    }

    void shrub(double x, double y, double s, {bool conifer = false}) {
      path(
        Path()
          ..moveTo(x, y)
          ..lineTo(x, y - s),
        faint,
      );
      if (conifer) {
        path(
          Path()
            ..moveTo(x - s * .22, y - 2)
            ..quadraticBezierTo(x - s * .42, y - s * .24, x, y - s * 1.15)
            ..quadraticBezierTo(x + s * .44, y - s * .23, x + s * .21, y - 2)
            ..close(),
          faint,
        );
      } else {
        for (var i = 1; i < 5; i++) {
          final dy = y - s * i / 5;
          final dx = s * .27 * (1.08 - i / 8);
          path(
            Path()
              ..moveTo(x, dy)
              ..quadraticBezierTo(x - dx, dy - s * .03, x - dx, dy - s * .22)
              ..quadraticBezierTo(x - dx * .24, dy - s * .18, x, dy),
            faint,
          );
          path(
            Path()
              ..moveTo(x, dy - 2)
              ..quadraticBezierTo(x + dx, dy - s * .1, x + dx, dy - s * .28)
              ..quadraticBezierTo(x + dx * .2, dy - s * .22, x, dy - 2),
            faint,
          );
        }
      }
    }

    // Short broken ground strokes keep the buildings light on the paper.
    line(29, 86, 241, 86, faint);
    line(56, 89, 91, 89, faint);
    line(116, 90, 152, 90, faint);
    line(193, 89, 217, 89, faint);
    if (style == 0) {
      // A Victorian palm house with curved glass wings and a central cupola.
      shrub(43, 84, 34);
      shrub(56, 84, 24);
      shrub(219, 84, 36);
      shrub(229, 84, 24);
      rect(63, 65, 144, 18);
      path(
        Path()
          ..moveTo(60, 65)
          ..quadraticBezierTo(71, 53, 88, 48)
          ..lineTo(113, 48),
      );
      path(
        Path()
          ..moveTo(157, 48)
          ..lineTo(182, 48)
          ..quadraticBezierTo(198, 53, 210, 65),
      );
      for (var i = 0; i < 5; i++) {
        final x = 66.0 + i * 10;
        line(x, 65, x + (113 - x) * .45, 49, faint);
        line(270 - x, 65, 270 - (x + (113 - x) * .45), 49, faint);
        line(x + 4, 66, x + 4, 83, faint);
        line(266 - x, 66, 266 - x, 83, faint);
      }
      line(65, 73, 111, 73, faint);
      line(159, 73, 205, 73, faint);
      rect(111, 49, 48, 34);
      path(
        Path()
          ..moveTo(108, 49)
          ..quadraticBezierTo(110, 38, 119, 32)
          ..quadraticBezierTo(128, 28, 131, 21)
          ..lineTo(139, 21)
          ..quadraticBezierTo(142, 28, 151, 32)
          ..quadraticBezierTo(160, 38, 162, 49)
          ..close(),
      );
      for (final x in [118.0, 127.0, 143.0, 152.0]) {
        path(
          Path()
            ..moveTo(x, 48)
            ..quadraticBezierTo(x, 36, 135, 22),
          faint,
        );
      }
      rect(131, 17, 8, 4);
      path(
        Path()
          ..moveTo(129, 17)
          ..lineTo(135, 12)
          ..lineTo(141, 17)
          ..close(),
      );
      line(135, 12, 135, 8, faint);
      line(114, 55, 156, 55, faint);
      arch(127, 83, 16, 25);
      line(135, 63, 135, 83, faint);
      rect(115, 60, 8, 16, faint);
      rect(147, 60, 8, 16, faint);
      line(124, 85, 146, 85);
    } else if (style == 1) {
      // A symmetrical old country house.
      shrub(40, 84, 43, conifer: true);
      shrub(53, 84, 29, conifer: true);
      shrub(223, 84, 37, conifer: true);
      shrub(234, 84, 24, conifer: true);
      rect(64, 53, 142, 30);
      path(
        Path()
          ..moveTo(60, 53)
          ..lineTo(70, 39)
          ..lineTo(198, 39)
          ..lineTo(210, 53)
          ..close(),
      );
      path(
        Path()
          ..moveTo(109, 49)
          ..lineTo(135, 29)
          ..lineTo(161, 49)
          ..close(),
      );
      path(
        Path()
          ..moveTo(116, 47)
          ..lineTo(135, 33)
          ..lineTo(154, 47)
          ..close(),
        faint,
      );
      canvas.drawCircle(const Offset(135, 42), 2.8, faint);
      rect(113, 50, 44, 33);
      for (final x in [116.0, 122.0, 147.0, 153.0]) {
        line(x, 51, x, 80, faint);
      }
      arch(129, 81, 12, 21);
      line(135, 65, 135, 81, faint);
      for (final x in [70.0, 83.0, 96.0, 165.0, 178.0, 191.0]) {
        rect(x, 56, 7, 7, faint);
        rect(x, 69, 7, 10, faint);
        line(x + 3.5, 69, x + 3.5, 79, faint);
        line(x, 73, x + 7, 73, faint);
      }
      line(66, 65.5, 112, 65.5, faint);
      line(158, 65.5, 204, 65.5, faint);
      for (final x in [81.0, 183.0]) {
        rect(x, 27, 6, 12);
        rect(x - 1, 25, 8, 3);
      }
      line(109, 84, 161, 84);
    } else {
      // A seaside pavilion, framed by wind-bent beach grass.
      for (final x in [38.0, 49.0, 60.0, 216.0, 228.0]) {
        path(
          Path()
            ..moveTo(x, 84)
            ..quadraticBezierTo(x - 1, 72, x - 6, 68)
            ..moveTo(x, 84)
            ..quadraticBezierTo(x + 2, 66, x + 8, 60)
            ..moveTo(x, 84)
            ..quadraticBezierTo(x + 5, 75, x + 11, 72),
          faint,
        );
      }
      line(135, 17, 135, 7);
      path(
        Path()
          ..moveTo(136, 7)
          ..quadraticBezierTo(143, 5, 148, 10)
          ..quadraticBezierTo(143, 9, 136, 13),
        faint,
      );
      path(
        Path()
          ..moveTo(64, 52)
          ..quadraticBezierTo(108, 47, 135, 16)
          ..quadraticBezierTo(160, 45, 206, 52)
          ..close(),
      );
      for (final x in [83.0, 101.0, 118.0, 152.0, 169.0, 187.0]) {
        path(
          Path()
            ..moveTo(135, 18)
            ..quadraticBezierTo(135 + (x - 135) * .2, 36, x, 51),
          faint,
        );
      }
      for (var i = 0; i < 10; i++) {
        final x = 65 + i * 14.0;
        path(
          Path()
            ..moveTo(x, 53)
            ..quadraticBezierTo(x + 7, 62, x + 14, 53),
          faint,
        );
      }
      for (final x in [70.0, 101.0, 167.0, 197.0]) {
        line(x, 55, x, 82);
      }
      path(
        Path()
          ..moveTo(72, 56)
          ..quadraticBezierTo(78, 66, 89, 68)
          ..quadraticBezierTo(79, 72, 76, 82)
          ..lineTo(72, 82)
          ..close(),
        faint,
      );
      path(
        Path()
          ..moveTo(195, 56)
          ..quadraticBezierTo(189, 66, 178, 68)
          ..quadraticBezierTo(188, 72, 191, 82)
          ..lineTo(195, 82)
          ..close(),
        faint,
      );
      line(67, 83, 201, 83);
      path(
        Path()
          ..moveTo(209, 27)
          ..quadraticBezierTo(214, 24, 217, 28)
          ..quadraticBezierTo(220, 23, 225, 24),
        faint,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(VenueIllustration oldDelegate) =>
      oldDelegate.variant != variant;
}

/// A trailing line-drawn sprig for the projected-cost banner.
class BudgetSprig extends CustomPainter {
  const BudgetSprig();
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = const Color(0xfff0d0c5).withAlpha(70)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.save();
    canvas.translate(size.width, size.height);
    final s = math.min(size.width / 145, size.height / 145);
    canvas.scale(s);
    void leaf(double x, double y, double angle, double length, double width) {
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(angle);
      canvas.drawPath(
        Path()
          ..moveTo(0, 0)
          ..quadraticBezierTo(-width, -length * .48, 0, -length)
          ..quadraticBezierTo(width, -length * .49, 0, 0)
          ..close(),
        pen,
      );
      canvas.drawLine(Offset.zero, Offset(0, -length * .87), pen);
      canvas.restore();
    }

    canvas.drawPath(
      Path()
        ..moveTo(-10, 9)
        ..cubicTo(-26, -15, -46, -65, -40, -132)
        ..moveTo(-23, -14)
        ..quadraticBezierTo(-51, -38, -96, -40)
        ..moveTo(-34, -45)
        ..quadraticBezierTo(-16, -68, 4, -80),
      pen,
    );
    leaf(-39, -79, -.88, 40, 10);
    leaf(-40, -99, .58, 34, 8);
    leaf(-40, -117, -.2, 29, 7);
    leaf(-36, -59, -1.04, 34, 9);
    leaf(-46, -31, -1.75, 32, 8);
    leaf(-65, -36, -.6, 27, 7);
    leaf(-80, -38, -1.5, 23, 5);
    leaf(-20, -62, .19, 29, 7);
    leaf(-13, -68, 1.17, 28, 7);
    canvas.restore();
  }

  @override
  bool shouldRepaint(BudgetSprig oldDelegate) => false;
}
