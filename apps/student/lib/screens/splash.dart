// Opening (owner, 21-12): only the SHUELA flame, appearing softly in the centre and fading away as
// the first screen comes in. No motion graphics, no name, no sound.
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

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900), reverseDuration: const Duration(milliseconds: 420));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  Future<void> _run() async {
    final app = AppState.I;
    // Network work happens while the flame is on screen, and never holds a returning student back.
    final work = Future.wait([
      app.refreshCatalog().catchError((_) {}),
      app.loadAuthConfig(),
      if (app.signedIn) app.refreshHome().catchError((_) {}),
    ]);
    await _c.forward();
    await Future.wait([
      Future.delayed(const Duration(milliseconds: 550)),
      work.timeout(Duration(milliseconds: app.courses.isEmpty ? 6000 : 1200), onTimeout: () => const []),
    ]);
    if (!mounted) return;
    await _c.reverse();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(shuelaRoute(app.signedIn || app.guest ? const Shell() : const AuthGate(), durationMs: 500));
  }

  @override
  void dispose() { _c.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final a = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic, reverseCurve: Curves.easeIn);
    return Scaffold(
      body: Center(
        child: FadeTransition(
          opacity: a,
          child: ScaleTransition(scale: Tween(begin: reduceMotion(context) ? 1.0 : 0.94, end: 1.0).animate(a), child: const FlameLogo(height: 132)),
        ),
      ),
    );
  }
}
