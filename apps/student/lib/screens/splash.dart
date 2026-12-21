// Opening motion (owner, 21-12): «شعله» appears, stretches to «شـــعــــله», the ع falls and the
// flame bursts in its place with a soft sound; then home (or sign-in).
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

class _SplashScreenState extends State<SplashScreen> {
  late final Future<void> _work;
  bool _left = false;

  @override
  void initState() {
    super.initState();
    final app = AppState.I;
    // Network work happens during the motion, never after it.
    _work = Future.wait([
      app.refreshCatalog().catchError((_) {}),
      app.loadAuthConfig(),
      if (app.signedIn) app.refreshHome().catchError((_) {}),
    ]).timeout(const Duration(seconds: 8), onTimeout: () => const []);
  }

  Future<void> _afterMotion() async {
    if (_left) return;
    _left = true;
    final app = AppState.I;
    await Future.wait([_work, Future.delayed(const Duration(milliseconds: 450))]);
    if (app.firstRun) await app.markSplashSeen();
    if (!mounted) return;
    app.ambient.pulse();
    Navigator.of(context).pushReplacement(shuelaRoute(app.signedIn ? const Shell() : const AuthGate(), durationMs: 650));
  }

  @override
  Widget build(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    return Scaffold(
      body: Center(
        // The logo appears once: inside the name, replacing the letter ع.
        child: AnimatedWordmark(fontSize: (w * 0.16).clamp(44.0, 72.0), subtitle: context.t('splash.org_name'), onDone: _afterMotion),
      ),
    );
  }
}
