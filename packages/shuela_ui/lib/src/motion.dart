// Motion vocabulary: page transitions, pressable glow, staggered reveals, count-up numbers,
// skeleton shimmer. Everything respects Reduce Motion.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'ambient.dart';
import 'tokens.dart';

bool reduceMotion(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) == true || MotionPrefs.of(context).reduce;

/// App-level motion preference (from settings) shared through the tree.
class MotionPrefs extends InheritedWidget {
  const MotionPrefs({super.key, required this.reduce, required super.child});
  final bool reduce;
  static MotionPrefs of(BuildContext c) => c.dependOnInheritedWidgetOfExactType<MotionPrefs>() ?? const MotionPrefs(reduce: false, child: SizedBox());
  @override
  bool updateShouldNotify(MotionPrefs o) => o.reduce != reduce;
}

/// Fade-through page transition: the outgoing page is fully gone (and ignores touches) before the
/// incoming page starts to appear, so two pages are never drawn on top of each other. Pages are
/// transparent over the ambient background, so any overlap would show both at once (owner, 21-12).
class ShuelaPageTransitionsBuilder extends PageTransitionsBuilder {
  const ShuelaPageTransitionsBuilder({this.durationMs = 420});
  final int durationMs;
  @override
  Duration get transitionDuration => Duration(milliseconds: durationMs);
  @override
  Duration get reverseTransitionDuration => Duration(milliseconds: (durationMs * 0.85).round());
  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation, Animation<double> secondary, Widget child) =>
      FadeThroughTransition(animation: animation, secondary: secondary, child: child);
}

/// The incoming page appears in the last 62% of the timeline; the outgoing one leaves in the first 38%.
class FadeThroughTransition extends StatelessWidget {
  const FadeThroughTransition({super.key, required this.animation, required this.secondary, required this.child});
  final Animation<double> animation, secondary;
  final Widget child;
  static const split = 0.38;
  @override
  Widget build(BuildContext context) {
    final reduce = reduceMotion(context);
    return AnimatedBuilder(
      animation: Listenable.merge([animation, secondary]),
      child: child,
      builder: (context, child) {
        final a = animation.value, s = secondary.value;
        final inT = Curves.easeOutCubic.transform(((a - split) / (1 - split)).clamp(0.0, 1.0));
        final outT = Curves.easeInCubic.transform((s / split).clamp(0.0, 1.0));
        final opacity = (inT * (1 - outT)).clamp(0.0, 1.0);
        final busy = a < 1 || s > 0; // mid-transition: never take touches
        Widget w = child!;
        if (!reduce) {
          final scale = (0.94 + 0.06 * inT) * (1 + 0.03 * outT);
          w = Transform.scale(scale: scale, child: Transform.translate(offset: Offset(0, (1 - inT) * 22), child: w));
        }
        return IgnorePointer(ignoring: busy && opacity < 1, child: Opacity(opacity: opacity, child: w));
      },
    );
  }
}

/// The app's route: opaque, fade-through, used for every push.
class ShuelaRoute<T> extends PageRoute<T> {
  ShuelaRoute({required this.builder, super.settings, this.durationMs = 420});
  final WidgetBuilder builder;
  final int durationMs;
  @override
  bool get opaque => true;
  @override
  bool get maintainState => true;
  @override
  Color? get barrierColor => null;
  @override
  String? get barrierLabel => null;
  @override
  Duration get transitionDuration => Duration(milliseconds: durationMs);
  @override
  Duration get reverseTransitionDuration => Duration(milliseconds: (durationMs * 0.85).round());
  @override
  Widget buildPage(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation) => builder(context);
  @override
  Widget buildTransitions(BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) =>
      FadeThroughTransition(animation: animation, secondary: secondaryAnimation, child: child);
  @override
  bool canTransitionTo(TransitionRoute<dynamic> nextRoute) => nextRoute is PageRoute; // the old page fades out under every page push
}

/// Route helper using the same transition everywhere (plus an ambient pulse).
Route<T> shuelaRoute<T>(Widget page, {String? name, int durationMs = 420}) => ShuelaRoute<T>(builder: (_) => page, settings: RouteSettings(name: name), durationMs: durationMs);

Future<T?> go<T>(BuildContext context, Widget page) {
  AmbientScope.maybeOf(context)?.pulse();
  return Navigator.of(context).push<T>(shuelaRoute(page));
}

/// Keeps every tab alive but shows one: the old tab fades out completely before the new one fades
/// in, and hidden tabs ignore touches and stop their tickers.
class FadeThroughStack extends StatefulWidget {
  const FadeThroughStack({super.key, required this.index, required this.children, this.durationMs = 380});
  final int index;
  final List<Widget> children;
  final int durationMs;
  @override
  State<FadeThroughStack> createState() => _FadeThroughStackState();
}

class _FadeThroughStackState extends State<FadeThroughStack> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: Duration(milliseconds: widget.durationMs), value: 1);
  late int _from = widget.index;
  @override
  void didUpdateWidget(FadeThroughStack old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) {
      _from = old.index;
      _c.forward(from: reduceMotion(context) ? 1 : 0);
    }
  }
  @override
  void dispose() { _c.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = _c.value;
        const split = 0.4;
        return Stack(fit: StackFit.expand, children: [
          for (var i = 0; i < widget.children.length; i++)
            Builder(builder: (context) {
              final current = i == widget.index;
              final leaving = i == _from && !current && t < split;
              double o = 0;
              var scale = 1.0;
              if (current) { final x = Curves.easeOutCubic.transform(((t - split) / (1 - split)).clamp(0.0, 1.0)); o = x; scale = 0.97 + 0.03 * x; }
              if (leaving) { o = 1 - Curves.easeInCubic.transform(t / split); scale = 1 + 0.02 * (1 - o); }
              final visible = o > 0;
              return Offstage(
                offstage: !visible && !current,
                child: IgnorePointer(
                  ignoring: !current || t < 1,
                  child: TickerMode(
                    enabled: current || leaving,
                    child: Opacity(opacity: o, child: Transform.scale(scale: scale, child: widget.children[i])),
                  ),
                ),
              );
            }),
        ]);
      },
    );
  }
}

/// Any tappable surface: gentle press-in, soft red glow, light haptic, ambient pulse.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, this.onTap, this.onLongPress, this.radius = 18, this.glow = true, this.scale = 0.965, this.semanticLabel, this.haptic = true});
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double radius;
  final bool glow;
  final double scale;
  final String? semanticLabel;
  final bool haptic;
  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 140), reverseDuration: const Duration(milliseconds: 360));
  bool get _enabled => widget.onTap != null || widget.onLongPress != null;

  @override
  void dispose() { _c.dispose(); super.dispose(); }

  void _down(_) { if (_enabled) _c.forward(); }
  void _up([_]) { if (_enabled) _c.reverse(); }

  @override
  Widget build(BuildContext context) {
    final reduce = reduceMotion(context);
    final red = Theme.of(context).colorScheme.primary;
    return Semantics(
      button: _enabled,
      label: widget.semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: _down,
        onTapUp: _up,
        onTapCancel: _up,
        onLongPress: widget.onLongPress == null ? null : () { _up(); HapticFeedback.mediumImpact(); widget.onLongPress!(); },
        onTap: widget.onTap == null ? null : () {
          if (widget.haptic) HapticFeedback.selectionClick();
          AmbientScope.maybeOf(context)?.pulse(0.45);
          widget.onTap!();
        },
        child: AnimatedBuilder(
          animation: _c,
          child: widget.child,
          builder: (context, child) {
            final v = Curves.easeOut.transform(_c.value);
            return Transform.scale(
              scale: reduce ? 1 : 1 - (1 - widget.scale) * v,
              child: widget.glow && v > 0
                  ? DecoratedBox(
                      decoration: BoxDecoration(borderRadius: BorderRadius.circular(widget.radius), boxShadow: [BoxShadow(color: red.withValues(alpha: 0.16 * v), blurRadius: 22 * v, spreadRadius: 1)]),
                      child: child,
                    )
                  : child,
            );
          },
        ),
      ),
    );
  }
}

/// Fades and lifts its child in, optionally after a delay (for staggered lists).
class Reveal extends StatefulWidget {
  const Reveal({super.key, required this.child, this.delayMs = 0, this.offset = 18, this.durationMs = 520});
  final Widget child;
  final int delayMs;
  final double offset;
  final int durationMs;
  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: Duration(milliseconds: widget.durationMs));
  late final Animation<double> _a = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
  @override
  void initState() {
    super.initState();
    Future.delayed(Duration(milliseconds: widget.delayMs), () { if (mounted) _c.forward(); });
  }
  @override
  void dispose() { _c.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    if (reduceMotion(context)) return widget.child;
    return AnimatedBuilder(
      animation: _a,
      child: widget.child,
      builder: (_, child) => Opacity(opacity: _a.value, child: Transform.translate(offset: Offset(0, (1 - _a.value) * widget.offset), child: child)),
    );
  }
}

/// Animated number that counts from its previous value (used for learner counts and dashboards).
class CountUp extends StatelessWidget {
  const CountUp({super.key, required this.value, this.style, this.format, this.durationMs = 1100});
  final num value;
  final TextStyle? style;
  final String Function(num)? format;
  final int durationMs;
  @override
  Widget build(BuildContext context) {
    final f = format ?? (n) => n.round().toString();
    if (reduceMotion(context)) return Text(f(value), style: style);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.toDouble()),
      duration: Duration(milliseconds: durationMs),
      curve: Curves.easeOutCubic,
      builder: (_, v, _) => Text(f(v), style: style),
    );
  }
}

/// Soft shimmering placeholder used for loading states.
class Skeleton extends StatefulWidget {
  const Skeleton({super.key, this.height = 16, this.width, this.radius = 12});
  final double height;
  final double? width;
  final double radius;
  @override
  State<Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<Skeleton> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();
  @override
  void dispose() { _c.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.06);
    final hi = Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.12);
    return AnimatedBuilder(
      animation: _c,
      builder: (_, _) {
        final t = reduceMotion(context) ? 0.5 : _c.value;
        return Container(
          height: widget.height,
          width: widget.width,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            gradient: LinearGradient(begin: Alignment(-1 + 2 * t - 0.6, 0), end: Alignment(-1 + 2 * t + 0.6, 0), colors: [base, hi, base]),
          ),
        );
      },
    );
  }
}

/// Circular progress ring that fills (visual only — no numbers for students).
class FillRing extends StatelessWidget {
  const FillRing({super.key, required this.fill, required this.done, this.size = 26, this.color});
  final double fill;
  final bool done;
  final double size;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final green = color ?? Theme.of(context).extension<ShuelaPalette>()?.success ?? const Color(0xFF1E8E4E);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: done ? 1 : fill.clamp(0, 1)),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 350),
        transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
        child: done
            ? Container(key: const ValueKey('done'), width: size, height: size, decoration: BoxDecoration(shape: BoxShape.circle, color: green), child: Icon(Icons.check_rounded, size: size * 0.7, color: Colors.white))
            : CustomPaint(key: const ValueKey('ring'), size: Size.square(size), painter: _RingPainter(v, green, Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.28))),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.v, this.color, this.track);
  final double v;
  final Color color, track;
  @override
  void paint(Canvas canvas, Size s) {
    final r = s.width / 2 - 1.5;
    final c = s.center(Offset.zero);
    canvas.drawCircle(c, r, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = track);
    if (v > 0) canvas.drawArc(Rect.fromCircle(center: c, radius: r), -math.pi / 2, 2 * math.pi * v, false, Paint()..style = PaintingStyle.stroke..strokeWidth = 2.6..strokeCap = StrokeCap.round..color = color);
  }
  @override
  bool shouldRepaint(_RingPainter o) => o.v != v || o.color != color;
}
