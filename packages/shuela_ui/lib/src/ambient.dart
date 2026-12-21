// AnimatedAmbientBackground (spec §02): organic red light layers of varied size, position, speed and
// opacity (≈3–12%), at the edges and partly inside, heavily blurred. Built once behind the Navigator
// so it keeps moving across page and sheet changes.
//
// Performance: each layer is a pre-blurred radial gradient (a Gaussian falloff baked into the shader
// stops) — no per-frame blur filter. One ticker, throttled to ~30 fps, inside a RepaintBoundary and
// IgnorePointer; paused when the app is in the background; static under Reduce Motion.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'fx.dart' show ThemeSweep;

class AmbientController extends ChangeNotifier {
  double _boost = 0; // 0..1 extra intensity after interactions
  double _target = 0;
  double get boost => _boost;
  /// Called on taps, navigation and sheets: the light swells gently and settles back.
  void pulse([double strength = 1]) { _target = math.max(_target, strength.clamp(0, 1)); notifyListeners(); }
  bool _step(double dt) {
    final before = _boost;
    if (_target > _boost) {
      _boost = math.min(_target, _boost + dt * 3.2);
      if (_boost >= _target) _target = 0;
    } else {
      _boost = math.max(0, _boost - dt * 0.9);
    }
    return before != _boost;
  }
}

class AmbientScope extends InheritedWidget {
  const AmbientScope({super.key, required this.controller, required super.child});
  final AmbientController controller;
  static AmbientController? maybeOf(BuildContext c) => c.getInheritedWidgetOfExactType<AmbientScope>()?.controller;
  @override
  bool updateShouldNotify(AmbientScope old) => old.controller != controller;
}

class _Blob {
  _Blob(this.x, this.y, this.r, this.alpha, this.speed, this.phase, this.ax, this.ay);
  final double x, y, r, alpha, speed, phase, ax, ay;
}

class AnimatedAmbientBackground extends StatefulWidget {
  const AnimatedAmbientBackground({super.key, required this.child, required this.color, required this.base, this.enabled = true, this.intensity = 1, this.speed = 1, this.reduceMotion = false, this.controller});
  final Widget child;
  final Color color;
  final Color base;
  final bool enabled;
  final double intensity;
  final double speed;
  final bool reduceMotion;
  final AmbientController? controller;
  @override
  State<AnimatedAmbientBackground> createState() => _AmbientState();
}

class _AmbientState extends State<AnimatedAmbientBackground> with TickerProviderStateMixin, WidgetsBindingObserver {
  late final AmbientController _ctl = widget.controller ?? AmbientController();
  late final Ticker _ticker = createTicker(_onTick);
  final ValueNotifier<double> _time = ValueNotifier(0);
  Duration _last = Duration.zero;
  double _acc = 0;
  late final List<_Blob> _blobs = _seed();
  // Theme sweep: the new background grows from the toggle while the old one withdraws.
  late final AnimationController _sweep = AnimationController(vsync: this, duration: const Duration(milliseconds: 900), value: 1);
  late Color _fromBase = widget.base;
  Offset? _origin;

  List<_Blob> _seed() {
    final rnd = math.Random(7);
    // Edges first, a few inside; sizes and speeds deliberately uneven.
    const spots = [
      [1.05, -0.05, 0.62], [-0.08, 0.18, 0.48], [0.92, 0.55, 0.44], [-0.1, 0.86, 0.6],
      [0.55, 1.08, 0.5], [0.35, 0.32, 0.3], [0.7, 0.18, 0.26], [0.22, 0.62, 0.24],
    ];
    return [
      for (var i = 0; i < spots.length; i++)
        _Blob(spots[i][0], spots[i][1], spots[i][2], 0.03 + rnd.nextDouble() * 0.09, 0.05 + rnd.nextDouble() * 0.11, rnd.nextDouble() * math.pi * 2, 0.04 + rnd.nextDouble() * 0.07, 0.03 + rnd.nextDouble() * 0.06),
    ];
  }

  bool get _animate => widget.enabled && !widget.reduceMotion;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_animate) _ticker.start();
  }

  @override
  void didUpdateWidget(AnimatedAmbientBackground old) {
    super.didUpdateWidget(old);
    if (old.base != widget.base) {
      _fromBase = _sweep.value < 1 ? Color.lerp(_fromBase, old.base, Curves.easeInOut.transform(_sweep.value))! : old.base;
      _origin = ThemeSweep.origin;
      ThemeSweep.origin = null;
      if (widget.reduceMotion) { _sweep.value = 1; } else { _sweep.forward(from: 0); }
    }
    if (_animate && !_ticker.isActive) { _last = Duration.zero; _ticker.start(); }
    if (!_animate && _ticker.isActive) _ticker.stop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) { if (_animate && !_ticker.isActive) { _last = Duration.zero; _ticker.start(); } }
    else if (_ticker.isActive) { _ticker.stop(); }
  }

  void _onTick(Duration now) {
    final dt = _last == Duration.zero ? 0.016 : (now - _last).inMicroseconds / 1e6;
    _last = now;
    _acc += dt;
    final boosted = _ctl._step(dt);
    if (_acc >= 1 / 30 || boosted) { // ~30 fps is plenty for slow light
      _time.value += _acc * widget.speed;
      _acc = 0;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _sweep.dispose();
    _time.dispose();
    if (widget.controller == null) _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AmbientScope(
      controller: _ctl,
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _AmbientPainter(_time, _blobs, widget.color, widget.base, widget.enabled ? widget.intensity : 0, _ctl, _sweep, _fromBase, _origin),
                isComplex: true,
                willChange: _animate,
              ),
            ),
          ),
          widget.child,
        ],
      ),
    );
  }
}

class _AmbientPainter extends CustomPainter {
  _AmbientPainter(this.time, this.blobs, this.color, this.base, this.intensity, this.ctl, this.sweep, this.fromBase, this.origin) : super(repaint: Listenable.merge([time, ctl, sweep]));
  final ValueNotifier<double> time;
  final List<_Blob> blobs;
  final Color color, base, fromBase;
  final double intensity;
  final AmbientController ctl;
  final Animation<double> sweep;
  final Offset? origin;

  @override
  void paint(Canvas canvas, Size size) {
    final sw = sweep.value;
    if (sw >= 1) {
      canvas.drawRect(Offset.zero & size, Paint()..color = base);
    } else {
      // Old colour underneath; the new one spreads from the toggle in a soft-edged circle.
      canvas.drawRect(Offset.zero & size, Paint()..color = fromBase);
      final o = origin ?? Offset(size.width / 2, 0);
      final far = [Offset.zero, Offset(size.width, 0), Offset(0, size.height), Offset(size.width, size.height)].map((p) => (p - o).distance).reduce(math.max);
      final r = math.max(1.0, far * 1.25 * Curves.easeInOutCubic.transform(sw));
      canvas.drawCircle(o, r, Paint()..shader = RadialGradient(colors: [base, base, base.withValues(alpha: 0)], stops: const [0, 0.8, 1]).createShader(Rect.fromCircle(center: o, radius: r)));
    }
    if (intensity <= 0) return;
    final t = time.value;
    final boost = ctl.boost;
    final dim = math.max(size.width, size.height);
    for (final b in blobs) {
      // Slow Lissajous drift; breathing opacity so layers fade in and out gradually.
      final dx = math.sin(t * b.speed * 2 * math.pi * 0.12 + b.phase) * b.ax + boost * 0.015 * math.cos(b.phase);
      final dy = math.cos(t * b.speed * 2 * math.pi * 0.09 + b.phase * 1.3) * b.ay;
      final breath = 0.62 + 0.38 * math.sin(t * b.speed * 1.7 + b.phase * 2);
      final a = (b.alpha * breath * intensity * (1 + boost * 0.55)).clamp(0.0, 0.16);
      final center = Offset((b.x + dx) * size.width, (b.y + dy) * size.height);
      final r = b.r * dim * (1 + boost * 0.04);
      final shader = RadialGradient(
        colors: [color.withValues(alpha: a), color.withValues(alpha: a * 0.62), color.withValues(alpha: a * 0.24), color.withValues(alpha: a * 0.06), color.withValues(alpha: 0)],
        stops: const [0, 0.28, 0.55, 0.8, 1],
      ).createShader(Rect.fromCircle(center: center, radius: r));
      canvas.drawCircle(center, r, Paint()..shader = shader);
    }
  }

  @override
  bool shouldRepaint(_AmbientPainter old) => old.color != color || old.base != base || old.intensity != intensity || old.fromBase != fromBase;
}
