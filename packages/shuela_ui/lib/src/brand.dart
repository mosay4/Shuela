// The SHUELA flame, traced from the owner's logo, rendered as a vector so it stays crisp at
// every size. Shape, proportions and colour are kept exactly; only opacity may change.
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'fx.dart' show Kashida;

const String _flamePathData =
    'M5555 8820 c-3 -5 1 -47 10 -92 23 -115 31 -389 16 -529 -43 -401 -232 -792 -600 -1244 -139 -170 -316 -370 -470 -530 -403 -420 -618 -686 -808 -1000 -186 -309 -277 -571 -309 -890 -13 -134 -14 -185 -5 -313 19 -247 55 -405 144 -622 109 -266 238 -453 476 -690 199 -198 473 -412 504 -393 13 8 5 42 -38 162 -76 215 -108 416 -108 686 -1 332 30 498 138 746 140 319 356 631 711 1029 137 153 467 480 484 480 16 0 6 -84 -25 -210 -49 -194 -107 -350 -240 -645 -192 -425 -216 -480 -257 -615 -67 -220 -98 -435 -98 -681 0 -388 115 -767 330 -1090 115 -172 126 -176 166 -57 71 216 189 415 360 605 77 86 224 220 435 398 171 144 377 346 485 475 310 372 442 810 394 1301 -33 333 -131 649 -288 924 -42 73 -143 224 -154 231 -21 13 -36 -21 -42 -99 -32 -369 -224 -778 -503 -1067 -107 -112 -134 -132 -147 -112 -11 18 39 245 157 712 177 707 190 786 191 1170 1 257 -2 295 -46 535 -29 164 -116 414 -208 600 -135 273 -290 492 -509 718 -109 112 -132 129 -146 107z';

/// Aspect ratio (width / height) of the flame's bounding box.
const double kFlameAspect = 388 / 659;

ui.Path? _cached;

/// Parses the potrace path (M, c, l, z) once into image space, normalised to a 1×(1/aspect) box.
ui.Path flamePath() {
  if (_cached != null) return _cached!;
  final tokens = RegExp(r'[MmCcLlZz]|-?\d+(?:\.\d+)?').allMatches(_flamePathData).map((m) => m.group(0)!).toList();
  final p = ui.Path();
  double cx = 0, cy = 0;
  // potrace units → image px: x/10, 1069 - y/10; then shift to the bounding box origin.
  Offset map(double x, double y) => Offset(x / 10 - 338, (1069 - y / 10) - 186);
  var i = 0;
  String cmd = 'M';
  double n() => double.parse(tokens[i++]);
  while (i < tokens.length) {
    final t = tokens[i];
    if (RegExp(r'^[A-Za-z]$').hasMatch(t)) { cmd = t; i++; if (cmd == 'z' || cmd == 'Z') { p.close(); continue; } }
    switch (cmd) {
      case 'M':
        cx = n(); cy = n(); final o = map(cx, cy); p.moveTo(o.dx, o.dy); cmd = 'L'; break;
      case 'm':
        cx += n(); cy += n(); final o = map(cx, cy); p.moveTo(o.dx, o.dy); cmd = 'l'; break;
      case 'c':
        final x1 = cx + n(), y1 = cy + n(), x2 = cx + n(), y2 = cy + n(), x = cx + n(), y = cy + n();
        final a = map(x1, y1), b = map(x2, y2), e = map(x, y);
        p.cubicTo(a.dx, a.dy, b.dx, b.dy, e.dx, e.dy); cx = x; cy = y; break;
      case 'C':
        final x1 = n(), y1 = n(), x2 = n(), y2 = n(), x = n(), y = n();
        final a = map(x1, y1), b = map(x2, y2), e = map(x, y);
        p.cubicTo(a.dx, a.dy, b.dx, b.dy, e.dx, e.dy); cx = x; cy = y; break;
      case 'l':
        cx += n(); cy += n(); final o = map(cx, cy); p.lineTo(o.dx, o.dy); break;
      case 'L':
        cx = n(); cy = n(); final o = map(cx, cy); p.lineTo(o.dx, o.dy); break;
      default:
        i++;
    }
  }
  return _cached = p;
}

class _FlamePainter extends CustomPainter {
  _FlamePainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.height / 659;
    canvas.save();
    canvas.translate((size.width - 388 * s) / 2, 0);
    canvas.scale(s);
    canvas.drawPath(flamePath(), Paint()..color = color..isAntiAlias = true);
    canvas.restore();
  }
  @override
  bool shouldRepaint(_FlamePainter old) => old.color != color;
}

/// The brand flame at a given height.
class FlameLogo extends StatelessWidget {
  const FlameLogo({super.key, this.height = 40, this.color});
  final double height;
  final Color? color;
  @override
  Widget build(BuildContext context) => Semantics(
        label: 'شعلة',
        image: true,
        child: SizedBox(
          height: height,
          width: height * kFlameAspect,
          child: CustomPaint(painter: _FlamePainter(color ?? const Color(0xFFA00102))),
        ),
      );
}

/// Resting length of the tatweel on either side of the flame, as a fraction of the font size.
const double kWordmarkConnector = 0.22;

/// App name with the flame standing in for the letter ع: شـ🔥ـلـه (the logo appears once, inside
/// the name). Matches the last frame of [AnimatedWordmark].
class ShuelaWordmark extends StatelessWidget {
  const ShuelaWordmark({super.key, this.fontSize = 40, this.color, this.flameColor});
  final double fontSize;
  final Color? color;
  final Color? flameColor;
  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.onSurface;
    final style = TextStyle(fontSize: fontSize, fontWeight: FontWeight.w800, color: c, height: 1.25);
    return Semantics(
      label: 'شعلة',
      excludeSemantics: true,
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text('شـ', style: style),
            Kashida(width: fontSize * kWordmarkConnector, style: style),
            Padding(
              padding: EdgeInsets.only(bottom: fontSize * 0.22),
              child: FlameLogo(height: fontSize * 1.15, color: flameColor),
            ),
            Kashida(width: fontSize * kWordmarkConnector, style: style),
            Text('ـلـه', style: style),
          ],
        ),
      ),
    );
  }
}
