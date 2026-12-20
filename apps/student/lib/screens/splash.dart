// First launch: flame ignites, wordmark + institution name, a soft tone, then «أهلاً بك» and sign-in.
// Later launches: a short flame breath, then straight to home (or sign-in).
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/app_state.dart';
import 'auth.dart';
import 'shell.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});
  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with TickerProviderStateMixin {
  late final AnimationController _ignite = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  late final AnimationController _breath = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))..repeat(reverse: true);
  bool _welcome = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  Future<void> _run() async {
    final app = AppState.I;
    final k = app.tokens;
    final first = app.firstRun;
    _ignite.forward();
    if (first) Sounds.play(Tone.splash, volume: 0.5);
    // Network work happens during the animation, never after it.
    final work = Future.wait([
      app.refreshCatalog().catchError((_) {}),
      app.loadAuthConfig(),
      if (app.signedIn) app.refreshHome().catchError((_) {}),
    ]).timeout(const Duration(seconds: 8), onTimeout: () => const []);
    await Future.wait([work, Future.delayed(Duration(milliseconds: first ? k.splashFirstMs : k.splashLaterMs))]);
    if (!mounted) return;
    if (first) {
      setState(() => _welcome = true);
      app.ambient.pulse();
      await Future.delayed(Duration(milliseconds: k.splashWelcomeMs));
      await app.markSplashSeen();
      if (!mounted) return;
    }
    Navigator.of(context).pushReplacement(PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 700),
      pageBuilder: (_, _, _) => app.signedIn ? const Shell() : const AuthGate(),
      transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: CurvedAnimation(parent: a, curve: Curves.easeOut), child: child),
    ));
  }

  @override
  void dispose() { _ignite.dispose(); _breath.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final reduce = reduceMotion(context);
    return Scaffold(
      body: Center(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 600),
          switchInCurve: Curves.easeOutCubic,
          transitionBuilder: (c, a) => FadeTransition(opacity: a, child: ScaleTransition(scale: Tween(begin: 0.96, end: 1.0).animate(a), child: c)),
          child: _welcome
              ? Column(key: const ValueKey('w'), mainAxisSize: MainAxisSize.min, children: [
                  const FlameLogo(height: 74),
                  const SizedBox(height: 22),
                  Text(context.t('splash.welcome'), style: context.tt.headlineMedium?.copyWith(fontSize: 34)),
                ])
              : AnimatedBuilder(
                  key: const ValueKey('s'),
                  animation: Listenable.merge([_ignite, _breath]),
                  builder: (context, _) {
                    final t = reduce ? 1.0 : Curves.easeOutBack.transform(_ignite.value.clamp(0, 1));
                    final fade = reduce ? 1.0 : Curves.easeOut.transform(((_ignite.value - 0.35) / 0.65).clamp(0, 1));
                    final b = reduce ? 0.0 : Curves.easeInOut.transform(_breath.value);
                    final red = context.cs.primary;
                    return Column(mainAxisSize: MainAxisSize.min, children: [
                      Container(
                        decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [BoxShadow(color: red.withValues(alpha: 0.18 + 0.1 * b), blurRadius: 70 + 30 * b, spreadRadius: 6)]),
                        child: Transform.scale(scale: 0.6 + 0.4 * t + 0.02 * b, child: Transform.rotate(angle: (1 - t) * -0.12 + math.sin(b * math.pi) * 0.01, child: const FlameLogo(height: 132))),
                      ),
                      const SizedBox(height: 34),
                      Opacity(opacity: fade, child: Transform.translate(offset: Offset(0, (1 - fade) * 14), child: const ShuelaWordmark(fontSize: 46))),
                      const SizedBox(height: 10),
                      Opacity(opacity: fade, child: Text(context.t('splash.org_name'), style: context.tt.titleMedium?.copyWith(color: context.pal.muted, letterSpacing: 0.2))),
                    ]);
                  },
                ),
        ),
      ),
    );
  }
}
