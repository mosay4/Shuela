// Interactive effects shared by both apps (owner round 21-12):
// • DotsRefresh — pull-to-refresh with three brand-gradient dots instead of the spinner circle.
// • FitText — any label that could be long shrinks to fit instead of being cut with «…».
// • DayNightToggle — one switch: sun and clouds by day, moon and stars by night.
// • LanguageGlobe — a globe button with the flag of the current language; switching plays a short
//   globe flight between Saudi Arabia and the United States.
// • AnimatedWordmark — the opening motion: «شعله» appears, stretches to «شـــعــــله», the ع falls
//   and the flame bursts in its place.
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'brand.dart';
import 'motion.dart';
import 'sounds.dart';

// Identity gradient (from the flame): deep maroon → brand red → ember.
const kFlameDeep = Color(0xFF5A0001);
const kFlameRed = Color(0xFFA00102);
const kFlameEmber = Color(0xFFE0452B);
const kFlameGradient = [kFlameDeep, kFlameRed, kFlameEmber];

// ───────────────────────────── FitText ─────────────────────────────

/// One-line text that scales down to fit its width (never truncated).
class FitText extends StatelessWidget {
  const FitText(this.text, {super.key, this.style, this.alignment = AlignmentDirectional.centerStart, this.textAlign, this.textDirection});
  final String text;
  final TextStyle? style;
  final AlignmentGeometry alignment;
  final TextAlign? textAlign;
  final TextDirection? textDirection;
  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: alignment,
        child: Text(text, style: style, maxLines: 1, softWrap: false, textAlign: textAlign, textDirection: textDirection),
      );
}

// ──────────────────────────── DotsRefresh ───────────────────────────

/// Pull-to-refresh with three gradient dots. Works with clamping and bouncing scroll physics.
class DotsRefresh extends StatefulWidget {
  const DotsRefresh({super.key, required this.onRefresh, required this.child, this.edgeOffset, this.trigger = 78});
  final Future<void> Function() onRefresh;
  final Widget child;
  /// Distance from the top where the dots rest; defaults to the status-bar inset (zero under an app bar).
  final double? edgeOffset;
  final double trigger;
  @override
  State<DotsRefresh> createState() => _DotsRefreshState();
}

class _DotsRefreshState extends State<DotsRefresh> with TickerProviderStateMixin {
  late final AnimationController _wave = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  late final AnimationController _settle = AnimationController(vsync: this, duration: const Duration(milliseconds: 320));
  double _pull = 0;
  double _settleFrom = 0;
  bool _refreshing = false;
  bool _dragging = false;
  bool _armedHaptic = false;

  @override
  void initState() {
    super.initState();
    _settle.addListener(() => setState(() => _pull = _settleFrom * (1 - Curves.easeOutCubic.transform(_settle.value))));
  }

  @override
  void dispose() { _wave.dispose(); _settle.dispose(); super.dispose(); }

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0 || n.metrics.axis != Axis.vertical || _refreshing) return false;
    final m = n.metrics;
    if (n is ScrollStartNotification) _dragging = n.dragDetails != null;
    if (n is ScrollUpdateNotification) {
      if (n.dragDetails == null && _dragging) _release();
      if (m.pixels < m.minScrollExtent) {
        _set((m.minScrollExtent - m.pixels) * 1.0);
      } else if (_pull > 0 && (n.scrollDelta ?? 0) > 0) {
        _set(math.max(0, _pull - n.scrollDelta!));
      }
    } else if (n is OverscrollNotification) {
      if (n.overscroll < 0 && n.dragDetails != null && m.pixels <= m.minScrollExtent) _set(_pull + (-n.overscroll) * 0.55);
    } else if (n is ScrollEndNotification) {
      _release();
    } else if (n is UserScrollNotification && n.direction.name == 'idle') {
      _release();
    }
    return false;
  }

  void _set(double v) {
    v = v.clamp(0, widget.trigger * 1.6);
    if (v >= widget.trigger && !_armedHaptic) { _armedHaptic = true; HapticFeedback.selectionClick(); }
    if (v < widget.trigger) _armedHaptic = false;
    _settle.stop();
    setState(() => _pull = v);
  }

  Future<void> _release() async {
    _dragging = false;
    if (_refreshing) return;
    if (_pull >= widget.trigger) {
      setState(() { _refreshing = true; _pull = widget.trigger; });
      _wave.repeat();
      try { await widget.onRefresh(); } catch (_) {}
      if (!mounted) return;
      _wave.stop();
      setState(() => _refreshing = false);
    }
    if (_pull > 0) { _settleFrom = _pull; _settle.forward(from: 0); }
  }

  @override
  Widget build(BuildContext context) {
    final progress = (_pull / widget.trigger).clamp(0.0, 1.0);
    final top = (widget.edgeOffset ?? MediaQuery.paddingOf(context).top) - 46 + 70 * Curves.easeOut.transform(progress);
    return Stack(children: [
      NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: ScrollConfiguration(behavior: ScrollConfiguration.of(context).copyWith(overscroll: false), child: widget.child),
      ),
      if (_pull > 0.5 || _refreshing)
        Positioned(
          top: top,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: Center(
              child: Opacity(
                opacity: progress,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: Theme.of(context).brightness == Brightness.dark ? const Color(0xE61A1A1F) : const Color(0xF2FFFFFF),
                    borderRadius: BorderRadius.circular(22),
                    boxShadow: [BoxShadow(color: kFlameRed.withValues(alpha: 0.18), blurRadius: 18, offset: const Offset(0, 6))],
                  ),
                  child: AnimatedBuilder(animation: _wave, builder: (context, _) => ThreeDots(progress: progress, wave: _refreshing ? _wave.value : null)),
                ),
              ),
            ),
          ),
        ),
    ]);
  }
}

/// Three dots in the flame gradient. With [wave] they bounce in sequence; otherwise they appear one by
/// one with [progress].
class ThreeDots extends StatelessWidget {
  const ThreeDots({super.key, this.progress = 1, this.wave, this.size = 11});
  final double progress;
  final double? wave;
  final double size;
  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, textDirection: TextDirection.ltr, children: [
      for (var i = 0; i < 3; i++)
        Builder(builder: (_) {
          final appear = ((progress - i * 0.25) / 0.5).clamp(0.0, 1.0);
          double lift = 0, scale = Curves.easeOutBack.transform(appear);
          if (wave != null) {
            final ph = (wave! - i * 0.16) % 1.0;
            final b = math.sin(ph * math.pi * 2).clamp(0.0, 1.0);
            lift = b * size * 0.75;
            scale = 1 + 0.25 * b;
          }
          return Padding(
            padding: EdgeInsets.symmetric(horizontal: size * 0.3),
            child: Transform.translate(
              offset: Offset(0, -lift),
              child: Transform.scale(
                scale: scale,
                child: Container(
                  width: size,
                  height: size,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [kFlameGradient[i], Color.lerp(kFlameGradient[i], kFlameEmber, 0.45)!]),
                    boxShadow: [BoxShadow(color: kFlameGradient[i].withValues(alpha: 0.35), blurRadius: 6)],
                  ),
                ),
              ),
            ),
          );
        }),
    ]);
  }
}

// ─────────────────────────── Theme sweep ────────────────────────────

/// Where the next theme change starts its sweep (global position of the toggle).
class ThemeSweep {
  static Offset? origin;
}

// ────────────────────────── DayNightToggle ──────────────────────────

/// A single switch: day (sun + clouds) ⇄ night (moon + stars).
class DayNightToggle extends StatefulWidget {
  const DayNightToggle({super.key, required this.dark, required this.onChanged, this.width = 86, this.semanticLabel});
  final bool dark;
  final ValueChanged<bool> onChanged;
  final double width;
  final String? semanticLabel;
  @override
  State<DayNightToggle> createState() => _DayNightToggleState();
}

class _DayNightToggleState extends State<DayNightToggle> with TickerProviderStateMixin {
  late final AnimationController _t = AnimationController(vsync: this, duration: const Duration(milliseconds: 650), value: widget.dark ? 1 : 0);
  late final AnimationController _idle = AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();

  @override
  void didUpdateWidget(DayNightToggle old) {
    super.didUpdateWidget(old);
    if (old.dark != widget.dark) widget.dark ? _t.forward() : _t.reverse();
  }

  @override
  void dispose() { _t.dispose(); _idle.dispose(); super.dispose(); }

  void _tap() {
    final box = context.findRenderObject() as RenderBox?;
    if (box != null) ThemeSweep.origin = box.localToGlobal(box.size.center(Offset.zero));
    HapticFeedback.lightImpact();
    Sounds.play(widget.dark ? Tone.day : Tone.night, volume: 0.45);
    widget.onChanged(!widget.dark);
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.width * 0.47;
    return Semantics(
      button: true,
      toggled: widget.dark,
      label: widget.semanticLabel,
      child: Pressable(
        onTap: _tap,
        radius: h / 2,
        scale: 0.94,
        child: SizedBox(
          width: widget.width,
          height: h,
          child: AnimatedBuilder(
            animation: Listenable.merge([_t, _idle]),
            builder: (_, _) => CustomPaint(painter: _DayNightPainter(Curves.easeInOutCubic.transform(_t.value), _idle.value)),
          ),
        ),
      ),
    );
  }
}

class _DayNightPainter extends CustomPainter {
  _DayNightPainter(this.t, this.idle);
  final double t, idle;
  @override
  void paint(Canvas canvas, Size s) {
    final r = s.height / 2;
    final rr = RRect.fromRectAndRadius(Offset.zero & s, Radius.circular(r));
    final top = Color.lerp(const Color(0xFF6FC3F7), const Color(0xFF0B1030), t)!;
    final bottom = Color.lerp(const Color(0xFFBFE7FF), const Color(0xFF2B2F63), t)!;
    canvas.drawRRect(rr, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [top, bottom]).createShader(Offset.zero & s));
    canvas.save();
    canvas.clipRRect(rr);
    // Stars (night).
    final starA = ((t - 0.35) / 0.65).clamp(0.0, 1.0);
    if (starA > 0) {
      const stars = [[0.18, 0.28, 1.4], [0.32, 0.62, 1.0], [0.44, 0.22, 1.2], [0.26, 0.82, 0.9], [0.52, 0.5, 0.8], [0.12, 0.6, 0.9]];
      for (var i = 0; i < stars.length; i++) {
        final tw = 0.55 + 0.45 * math.sin(idle * math.pi * 2 * (1 + i * 0.3) + i);
        canvas.drawCircle(Offset(stars[i][0] * s.width, stars[i][1] * s.height), stars[i][2] * s.height / 26, Paint()..color = Colors.white.withValues(alpha: starA * tw));
      }
    }
    // Clouds (day), drifting gently.
    final cloudA = (1 - t * 1.6).clamp(0.0, 1.0);
    if (cloudA > 0) {
      final p = Paint()..color = Colors.white.withValues(alpha: 0.92 * cloudA);
      void cloud(double cx, double cy, double k) {
        canvas.drawCircle(Offset(cx, cy), 0.16 * s.height * k, p);
        canvas.drawCircle(Offset(cx + 0.13 * s.height * k, cy - 0.07 * s.height * k), 0.2 * s.height * k, p);
        canvas.drawCircle(Offset(cx + 0.3 * s.height * k, cy), 0.15 * s.height * k, p);
        canvas.drawRRect(RRect.fromLTRBR(cx - 0.05 * s.height * k, cy - 0.02 * s.height * k, cx + 0.42 * s.height * k, cy + 0.15 * s.height * k, Radius.circular(0.1 * s.height)), p);
      }
      final drift = math.sin(idle * math.pi * 2) * s.width * 0.03;
      cloud(s.width * 0.56 + drift + t * s.width * 0.4, s.height * 0.42, 1);
      cloud(s.width * 0.7 - drift + t * s.width * 0.4, s.height * 0.72, 0.75);
    }
    canvas.restore();
    // Knob: sun on the left by day, moon on the right by night.
    final kr = r * 0.78;
    final cx = r + (s.width - 2 * r) * t;
    final c = Offset(cx, r);
    final sunColor = Color.lerp(const Color(0xFFFFC83D), const Color(0xFFE9E9F2), t)!;
    canvas.drawCircle(c, kr + 4 * (1 - t), Paint()..color = const Color(0xFFFFD66B).withValues(alpha: 0.35 * (1 - t))..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5));
    canvas.drawCircle(c, kr, Paint()..shader = RadialGradient(colors: [Color.lerp(const Color(0xFFFFE38A), Colors.white, t)!, sunColor]).createShader(Rect.fromCircle(center: c, radius: kr)));
    if (t > 0.01) {
      // Moon craters fade in; a crescent shadow slides across.
      final cr = Paint()..color = const Color(0xFFC9C9D6).withValues(alpha: t);
      canvas.drawCircle(c + Offset(-kr * 0.28, -kr * 0.2), kr * 0.2, cr);
      canvas.drawCircle(c + Offset(kr * 0.25, kr * 0.28), kr * 0.14, cr);
      canvas.drawCircle(c + Offset(kr * 0.3, -kr * 0.3), kr * 0.09, cr);
    }
    canvas.drawCircle(c, kr, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.2..color = Colors.black.withValues(alpha: 0.06));
  }
  @override
  bool shouldRepaint(_DayNightPainter o) => o.t != t || o.idle != idle;
}

// ─────────────────────────── LanguageGlobe ──────────────────────────

const _ksa = (45.0, 24.0); // lon, lat
const _usa = (-98.0, 39.0);

String flagFor(String lang) => lang == 'ar' ? '🇸🇦' : '🇺🇸';

/// Small globe button with the current language's flag. Tapping plays the flight and switches.
class LanguageGlobe extends StatelessWidget {
  const LanguageGlobe({super.key, required this.lang, required this.onSwitch, this.size = 46, this.semanticLabel});
  final String lang;
  final Future<void> Function(String lang) onSwitch;
  final double size;
  final String? semanticLabel;
  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      child: Pressable(
        onTap: () => playLanguageFlight(context, to: lang == 'ar' ? 'en' : 'ar', onSwitch: onSwitch),
        radius: size,
        scale: 0.9,
        child: SizedBox(
          width: size + 8,
          height: size + 6,
          child: Stack(clipBehavior: Clip.none, children: [
            Positioned(left: 0, top: 0, child: SizedBox.square(dimension: size, child: CustomPaint(painter: GlobePainter(lon0: lang == 'ar' ? _ksa.$1 : _usa.$1, lat0: 18)))),
            Positioned(right: 0, bottom: 0, child: Container(
              padding: const EdgeInsets.all(1.5),
              decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.18), blurRadius: 4)]),
              child: Text(flagFor(lang), style: TextStyle(fontSize: size * 0.36, height: 1.1)),
            )),
          ]),
        ),
      ),
    );
  }
}

/// Full-screen globe flight: KSA → USA (arrow) for English, USA → KSA (rocket) for Arabic.
/// [onSwitch] runs at the moment the destination flag pops, so the language changes on cue.
Future<void> playLanguageFlight(BuildContext context, {required String to, required Future<void> Function(String) onSwitch}) async {
  final overlay = Overlay.of(context, rootOverlay: true);
  final reduce = reduceMotion(context);
  if (reduce) { await onSwitch(to); return; }
  late OverlayEntry entry;
  final done = Completer<void>();
  entry = OverlayEntry(builder: (_) => _GlobeFlight(to: to, onSwitch: onSwitch, onDone: () { entry.remove(); done.complete(); }));
  overlay.insert(entry);
  HapticFeedback.lightImpact();
  Sounds.play(Tone.whoosh, volume: 0.45);
  return done.future;
}

class _GlobeFlight extends StatefulWidget {
  const _GlobeFlight({required this.to, required this.onSwitch, required this.onDone});
  final String to;
  final Future<void> Function(String) onSwitch;
  final VoidCallback onDone;
  @override
  State<_GlobeFlight> createState() => _GlobeFlightState();
}

class _GlobeFlightState extends State<_GlobeFlight> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1750));
  bool _switched = false;

  @override
  void initState() {
    super.initState();
    _c.addListener(() {
      if (!_switched && _c.value >= 0.66) {
        _switched = true;
        HapticFeedback.mediumImpact();
        Sounds.play(Tone.pop, volume: 0.5);
        widget.onSwitch(widget.to);
      }
    });
    _c.forward().whenComplete(widget.onDone);
  }

  @override
  void dispose() { _c.dispose(); super.dispose(); }

  double _seg(double t, double a, double b) => ((t - a) / (b - a)).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final toEn = widget.to == 'en';
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = _c.value;
        final fadeIn = Curves.easeOut.transform(_seg(t, 0, 0.12));
        final fadeOut = Curves.easeIn.transform(_seg(t, 0.86, 1));
        final vis = fadeIn * (1 - fadeOut);
        final from = toEn ? _ksa : _usa, dest = toEn ? _usa : _ksa;
        final mid = (from.$1 + dest.$1) / 2;
        // Rotation: start on the origin country, swing to show both, finish on the destination.
        final rot1 = Curves.easeInOutCubic.transform(_seg(t, 0.05, 0.4));
        final rot2 = Curves.easeInOutCubic.transform(_seg(t, 0.55, 0.85));
        final lon0 = from.$1 + (mid - from.$1) * rot1 + (dest.$1 - mid) * rot2;
        // Arabic: zoom into America first, then launch the rocket back home.
        final zoom = toEn ? 1.0 + 0.06 * math.sin(math.pi * _seg(t, 0.1, 0.9)) : 1.0 + 0.22 * Curves.easeOut.transform(_seg(t, 0.0, 0.2)) - 0.22 * Curves.easeInOut.transform(_seg(t, 0.2, 0.55));
        final arc = Curves.easeInOutCubic.transform(_seg(t, 0.22, 0.7));
        final pop = Curves.elasticOut.transform(_seg(t, 0.66, 0.95));
        final size = math.min(MediaQuery.sizeOf(context).width * 0.72, 300.0);
        return IgnorePointer(
          child: Opacity(
            opacity: vis,
            child: Stack(children: [
              Positioned.fill(child: BackdropFilter(filter: ui.ImageFilter.blur(sigmaX: 12 * vis, sigmaY: 12 * vis), child: Container(color: Colors.black.withValues(alpha: 0.35)))),
              Center(
                child: Transform.scale(
                  scale: (0.8 + 0.2 * fadeIn) * zoom,
                  child: SizedBox.square(
                    dimension: size,
                    child: CustomPaint(
                      painter: GlobePainter(lon0: lon0, lat0: 22, from: from, to: dest, arc: arc, rocket: !toEn, glow: true),
                      child: LayoutBuilder(builder: (context, c) {
                        final g = GlobePainter(lon0: lon0, lat0: 22);
                        final pf = g.project(from, c.biggest), pd = g.project(dest, c.biggest);
                        final fromFlag = 1 - Curves.easeIn.transform(_seg(t, 0.62, 0.8));
                        return Stack(clipBehavior: Clip.none, children: [
                          if (pf != null && fromFlag > 0) _flagAt(pf, toEn ? 'ar' : 'en', fromFlag, size),
                          if (pd != null && pop > 0) _flagAt(pd, widget.to, pop, size),
                        ]);
                      }),
                    ),
                  ),
                ),
              ),
            ]),
          ),
        );
      },
    );
  }

  Widget _flagAt(Offset p, String lang, double scale, double size) {
    final fs = size * 0.13;
    return Positioned(
      left: p.dx - fs * 0.7,
      top: p.dy - fs * 1.55,
      child: Transform.scale(
        scale: scale,
        alignment: Alignment.bottomCenter,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(8), boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 8)]),
            child: Text(flagFor(lang), style: TextStyle(fontSize: fs, height: 1.1)),
          ),
          Container(width: 2, height: fs * 0.3, color: Colors.white),
        ]),
      ),
    );
  }
}

/// Orthographic globe with coarse continents, an optional flight arc and pins.
class GlobePainter extends CustomPainter {
  GlobePainter({required this.lon0, this.lat0 = 18, this.from, this.to, this.arc = 0, this.rocket = false, this.glow = false});
  final double lon0, lat0, arc;
  final (double, double)? from, to;
  final bool rocket, glow;

  static const _land = <List<List<double>>>[
    [[-168, 66], [-150, 71], [-120, 70], [-90, 70], [-75, 62], [-60, 55], [-55, 48], [-67, 44], [-76, 36], [-81, 27], [-82, 24], [-90, 29], [-97, 26], [-97, 20], [-90, 16], [-84, 10], [-78, 8], [-85, 14], [-95, 16], [-105, 20], [-110, 24], [-115, 30], [-122, 37], [-124, 45], [-130, 54], [-140, 60], [-152, 59], [-160, 58]],
    [[-78, 8], [-72, 12], [-60, 10], [-50, 0], [-35, -6], [-38, -15], [-42, -23], [-48, -28], [-58, -38], [-65, -42], [-68, -52], [-72, -50], [-74, -40], [-71, -30], [-70, -18], [-76, -12], [-81, -5], [-80, 0]],
    [[-55, 60], [-45, 60], [-20, 70], [-20, 80], [-60, 82], [-70, 77]],
    [[-10, 36], [-9, 43], [-2, 44], [-5, 48], [0, 50], [5, 53], [8, 57], [5, 62], [10, 64], [18, 70], [28, 71], [40, 67], [40, 60], [30, 55], [28, 45], [23, 40], [26, 36], [22, 37], [15, 38], [12, 44], [8, 44], [3, 43], [-5, 36]],
    [[-17, 21], [-17, 14], [-12, 7], [-5, 5], [5, 4], [9, 4], [10, -2], [13, -10], [12, -18], [15, -27], [18, -34], [25, -34], [32, -28], [35, -22], [40, -15], [40, -5], [43, 0], [51, 11], [43, 12], [38, 18], [33, 28], [30, 31], [20, 32], [10, 37], [-5, 36], [-10, 30]],
    [[35, 30], [39, 29], [48, 29], [51, 25], [56, 26], [59, 22], [55, 17], [48, 14], [43, 13], [39, 20]],
    [[40, 67], [60, 70], [80, 73], [105, 77], [140, 72], [170, 68], [180, 65], [160, 60], [155, 55], [140, 48], [130, 42], [122, 38], [121, 30], [118, 24], [108, 20], [105, 10], [100, 13], [98, 8], [92, 20], [88, 22], [80, 15], [77, 8], [73, 20], [66, 25], [60, 25], [57, 26], [50, 30], [48, 29], [44, 37], [36, 36], [28, 41], [30, 45], [40, 47], [50, 47], [55, 52], [50, 57], [40, 60]],
    [[114, -22], [114, -34], [122, -34], [135, -35], [145, -38], [150, -37], [153, -28], [145, -15], [137, -12], [130, -12], [122, -17]],
  ];

  /// (x, y, visible) on the unit disc.
  (double, double, bool) _p(double lon, double lat) {
    final l = (lon - lon0) * math.pi / 180, f = lat * math.pi / 180, f0 = lat0 * math.pi / 180;
    final x = math.cos(f) * math.sin(l);
    final y = math.cos(f0) * math.sin(f) - math.sin(f0) * math.cos(f) * math.cos(l);
    final z = math.sin(f0) * math.sin(f) + math.cos(f0) * math.cos(f) * math.cos(l);
    return (x, y, z > 0);
  }

  Offset? project((double, double) ll, Size s) {
    final r = s.shortestSide / 2;
    final (x, y, v) = _p(ll.$1, ll.$2);
    if (!v) return null;
    return Offset(s.width / 2 + x * r, s.height / 2 - y * r);
  }

  @override
  void paint(Canvas canvas, Size s) {
    final r = s.shortestSide / 2;
    final c = s.center(Offset.zero);
    if (glow) canvas.drawCircle(c, r * 1.06, Paint()..color = const Color(0xFF7FC8FF).withValues(alpha: 0.35)..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.12));
    final disc = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(c, r, Paint()..shader = const RadialGradient(center: Alignment(-0.35, -0.4), radius: 1.1, colors: [Color(0xFF4FA8F0), Color(0xFF1B5FC4), Color(0xFF0B2F72)], stops: [0, 0.55, 1]).createShader(disc));
    canvas.save();
    canvas.clipPath(Path()..addOval(disc));
    // Graticule.
    final grid = Paint()..style = PaintingStyle.stroke..strokeWidth = math.max(0.5, r / 160)..color = Colors.white.withValues(alpha: 0.12);
    for (var lon = -180.0; lon < 180; lon += 30) {
      final path = Path();
      var started = false;
      for (var lat = -90.0; lat <= 90; lat += 6) {
        final (x, y, v) = _p(lon, lat);
        if (!v) { started = false; continue; }
        final o = Offset(c.dx + x * r, c.dy - y * r);
        if (!started) { path.moveTo(o.dx, o.dy); started = true; } else { path.lineTo(o.dx, o.dy); }
      }
      canvas.drawPath(path, grid);
    }
    // Land: hidden points are pushed to the horizon so shapes wrap around the edge.
    final land = Paint()..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF7CC576), Color(0xFF2F8A43)]).createShader(disc);
    for (final poly in _land) {
      final path = Path();
      var any = false;
      for (var i = 0; i < poly.length; i++) {
        var (x, y, v) = _p(poly[i][0], poly[i][1]);
        if (v) { any = true; } else { final n = math.sqrt(x * x + y * y); if (n > 0) { x /= n; y /= n; } }
        final o = Offset(c.dx + x * r, c.dy - y * r);
        if (i == 0) { path.moveTo(o.dx, o.dy); } else { path.lineTo(o.dx, o.dy); }
      }
      path.close();
      if (any) canvas.drawPath(path, land);
    }
    canvas.restore();
    // Shine + rim.
    canvas.drawCircle(c, r, Paint()..shader = RadialGradient(center: const Alignment(-0.45, -0.5), radius: 0.9, colors: [Colors.white.withValues(alpha: 0.32), Colors.white.withValues(alpha: 0)]).createShader(disc));
    canvas.drawCircle(c, r, Paint()..shader = RadialGradient(radius: 1, colors: [Colors.transparent, Colors.black.withValues(alpha: 0.28)], stops: const [0.75, 1]).createShader(disc));
    // Flight arc.
    if (from != null && to != null && arc > 0) {
      final a = project(from!, s), b = project(to!, s);
      if (a != null && b != null) {
        final ctrl = Offset((a.dx + b.dx) / 2, math.min(a.dy, b.dy) - r * 0.75);
        Offset q(double t) => Offset((1 - t) * (1 - t) * a.dx + 2 * (1 - t) * t * ctrl.dx + t * t * b.dx, (1 - t) * (1 - t) * a.dy + 2 * (1 - t) * t * ctrl.dy + t * t * b.dy);
        final path = Path()..moveTo(a.dx, a.dy);
        const steps = 40;
        for (var i = 1; i <= (steps * arc).round(); i++) { final o = q(i / steps); path.lineTo(o.dx, o.dy); }
        canvas.drawPath(path, Paint()..style = PaintingStyle.stroke..strokeWidth = r * 0.035..strokeCap = StrokeCap.round..color = kFlameEmber.withValues(alpha: 0.35)..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.03));
        canvas.drawPath(path, Paint()..style = PaintingStyle.stroke..strokeWidth = r * 0.022..strokeCap = StrokeCap.round..shader = ui.Gradient.linear(a, b, [Colors.white, kFlameEmber, kFlameRed]));
        final tip = q(arc), prev = q(math.max(0, arc - 0.03));
        final ang = math.atan2(tip.dy - prev.dy, tip.dx - prev.dx);
        if (rocket) {
          final tp = TextPainter(text: TextSpan(text: '🚀', style: TextStyle(fontSize: r * 0.22)), textDirection: TextDirection.ltr)..layout();
          canvas.save();
          canvas.translate(tip.dx, tip.dy);
          canvas.rotate(ang + math.pi / 4); // the emoji points up-right
          tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
          canvas.restore();
        } else {
          final head = Path()..moveTo(0, 0)..lineTo(-r * 0.1, -r * 0.055)..lineTo(-r * 0.075, 0)..lineTo(-r * 0.1, r * 0.055)..close();
          canvas.save();
          canvas.translate(tip.dx, tip.dy);
          canvas.rotate(ang);
          canvas.drawPath(head, Paint()..color = kFlameRed);
          canvas.restore();
        }
      }
    }
    for (final p in [from, to]) {
      if (p == null) continue;
      final o = project(p, s);
      if (o != null) {
        canvas.drawCircle(o, r * 0.05, Paint()..color = Colors.white);
        canvas.drawCircle(o, r * 0.032, Paint()..color = kFlameRed);
      }
    }
  }

  @override
  bool shouldRepaint(GlobePainter o) => o.lon0 != lon0 || o.arc != arc || o.lat0 != lat0;
}

// ────────────────────────── AnimatedWordmark ─────────────────────────

/// Opening motion of the name. Total ≈ 2.4 s; calls [onDone] at the end. The resting state matches
/// [ShuelaWordmark] exactly, so it can hand over without a jump.
class AnimatedWordmark extends StatefulWidget {
  const AnimatedWordmark({super.key, this.fontSize = 56, this.onDone, this.subtitle, this.play = true});
  final double fontSize;
  final VoidCallback? onDone;
  final String? subtitle;
  final bool play;
  @override
  State<AnimatedWordmark> createState() => _AnimatedWordmarkState();
}

class _AnimatedWordmarkState extends State<AnimatedWordmark> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));
  bool _burst = false;

  @override
  void initState() {
    super.initState();
    _c.addListener(() {
      if (!_burst && _c.value >= 0.56) { _burst = true; Sounds.play(Tone.ignite, volume: 0.6); HapticFeedback.lightImpact(); }
    });
    if (widget.play) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (reduceMotion(context)) { _c.value = 1; widget.onDone?.call(); return; }
        Sounds.play(Tone.splash, volume: 0.45);
        _c.forward().whenComplete(() => widget.onDone?.call());
      });
    } else {
      _c.value = 1;
    }
  }

  @override
  void dispose() { _c.dispose(); super.dispose(); }

  double _seg(double t, double a, double b) => ((t - a) / (b - a)).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final fs = widget.fontSize;
    final color = Theme.of(context).colorScheme.onSurface;
    final style = TextStyle(fontSize: fs, fontWeight: FontWeight.w800, color: color, height: 1.25);
    final ainW = _measure('ـعـ', style).width;
    final flameH = fs * 1.15;
    final flameW = flameH * kFlameAspect;
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = _c.value;
        final appear = Curves.easeOutCubic.transform(_seg(t, 0, 0.24));
        final stretch = Curves.easeInOutCubic.transform(_seg(t, 0.24, 0.47));
        final fall = Curves.easeInQuad.transform(_seg(t, 0.5, 0.78));
        final burst = _seg(t, 0.55, 0.85);
        final settle = Curves.easeInOutCubic.transform(_seg(t, 0.56, 0.8));
        final sub = Curves.easeOut.transform(_seg(t, 0.8, 1));
        // Connectors: none → long (stretch) → the wordmark's resting length.
        final conn = fs * (0.62 * stretch - (0.62 - kWordmarkConnector) * settle);
        final slotW = ainW + (flameW - ainW) * settle;
        final flameScale = burst == 0 ? 0.0 : Curves.elasticOut.transform(burst);
        return Column(mainAxisSize: MainAxisSize.min, children: [
          Opacity(
            opacity: appear,
            child: Transform.translate(
              offset: Offset(0, (1 - appear) * fs * 0.35),
              child: _MaybeBlur(
                sigma: (1 - appear) * 6,
                child: Directionality(
                  textDirection: TextDirection.rtl,
                  child: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Text('شـ', style: style),
                    Kashida(width: conn, style: style),
                    SizedBox(
                      width: slotW,
                      height: flameH + fs * 0.22,
                      child: Stack(clipBehavior: Clip.none, alignment: Alignment.bottomCenter, children: [
                        // The ع falls away.
                        if (fall < 1)
                          Positioned(
                            bottom: 0,
                            child: Opacity(
                              opacity: 1 - fall,
                              child: Transform.translate(offset: Offset(fs * 0.15 * fall, fs * 1.6 * fall), child: Transform.rotate(angle: 0.6 * fall, child: Text('ـعـ', style: style))),
                            ),
                          ),
                        // The flame bursts in its place.
                        if (flameScale > 0)
                          Positioned(
                            bottom: fs * 0.22,
                            child: Transform.scale(
                              scale: flameScale,
                              alignment: Alignment.bottomCenter,
                              child: Stack(clipBehavior: Clip.none, alignment: Alignment.center, children: [
                                Container(width: flameW * 1.6, height: flameH * 0.9, decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: kFlameEmber.withValues(alpha: 0.45 * (1 - sub * 0.6)), blurRadius: fs * 0.9, spreadRadius: fs * 0.05)])),
                                FlameLogo(height: flameH),
                              ]),
                            ),
                          ),
                        if (burst > 0 && burst < 1) Positioned.fill(child: CustomPaint(painter: _SparkPainter(burst, fs))),
                      ]),
                    ),
                    Kashida(width: conn, style: style),
                    Text('ـلـه', style: style),
                  ]),
                ),
              ),
            ),
          ),
          if (widget.subtitle != null) ...[
            SizedBox(height: fs * 0.2),
            Opacity(opacity: sub, child: Transform.translate(offset: Offset(0, (1 - sub) * 10), child: Text(widget.subtitle!, textAlign: TextAlign.center, style: TextStyle(fontSize: fs * 0.3, fontWeight: FontWeight.w700, color: color.withValues(alpha: 0.6))))),
          ],
        ]);
      },
    );
  }
}

class _MaybeBlur extends StatelessWidget {
  const _MaybeBlur({required this.sigma, required this.child});
  final double sigma;
  final Widget child;
  @override
  Widget build(BuildContext context) => sigma < 0.05 ? child : ImageFiltered(imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma), child: child);
}

Size _measure(String text, TextStyle style) {
  final tp = TextPainter(text: TextSpan(text: text, style: style), textDirection: TextDirection.rtl, maxLines: 1)..layout();
  return tp.size;
}

/// A stretched tatweel (ـ) of any width that joins the letters on either side seamlessly.
class Kashida extends StatelessWidget {
  const Kashida({super.key, required this.width, required this.style});
  final double width;
  final TextStyle style;
  @override
  Widget build(BuildContext context) {
    if (width <= 0.5) return const SizedBox.shrink();
    final m = _measure('ـ', style);
    return SizedBox(width: width, height: m.height, child: FittedBox(fit: BoxFit.fill, child: Text('ـ', style: style)));
  }
}

class _SparkPainter extends CustomPainter {
  _SparkPainter(this.t, this.fs);
  final double t, fs;
  @override
  void paint(Canvas canvas, Size s) {
    final c = Offset(s.width / 2, s.height * 0.55);
    final rnd = math.Random(3);
    for (var i = 0; i < 14; i++) {
      final a = -math.pi / 2 + (rnd.nextDouble() - 0.5) * math.pi * 1.4;
      final d = fs * (0.4 + rnd.nextDouble() * 0.9) * Curves.easeOut.transform(t);
      final p = c + Offset(math.cos(a) * d, math.sin(a) * d);
      final col = Color.lerp(kFlameEmber, const Color(0xFFFFC14D), rnd.nextDouble())!;
      canvas.drawCircle(p, fs * 0.035 * (1 - t), Paint()..color = col.withValues(alpha: 1 - t));
    }
  }
  @override
  bool shouldRepaint(_SparkPainter o) => o.t != t;
}

/// Looping three-dot loader in the flame gradient (replaces spinner circles).
class LoadingDots extends StatefulWidget {
  const LoadingDots({super.key, this.size = 12});
  final double size;
  @override
  State<LoadingDots> createState() => _LoadingDotsState();
}

class _LoadingDotsState extends State<LoadingDots> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();
  @override
  void dispose() { _c.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => AnimatedBuilder(animation: _c, builder: (_, _) => ThreeDots(wave: _c.value, size: widget.size));
}
