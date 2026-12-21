import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/state.dart';
import 'shell.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _u = TextEditingController(), _p = TextEditingController();
  bool _busy = false, _obscure = true;

  Future<void> _go() async {
    if (_u.text.trim().isEmpty || _p.text.isEmpty) return;
    setState(() => _busy = true);
    try {
      await AdminState.I.login(_u.text.trim(), _p.text);
      Sounds.play(Tone.success, volume: 0.4);
      if (mounted) Navigator.of(context).pushAndRemoveUntil(shuelaRoute(const AdminShell()), (_) => false);
    } catch (e) {
      if (mounted) showErr(context, e);
    } finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(children: [
              const Reveal(child: ShuelaWordmark(fontSize: 54)),
              const SizedBox(height: 6),
              Reveal(delayMs: 60, child: Text(context.L('لوحة الإدارة', 'Administration'), style: context.tt.titleMedium?.copyWith(color: context.pal.muted))),
              const SizedBox(height: 34),
              Reveal(delayMs: 120, child: GlassCard(
                padding: const EdgeInsets.all(22),
                child: AutofillGroup(child: Column(children: [
                  ShuelaField(controller: _u, hint: context.L('اسم المستخدم', 'Username'), icon: Icons.person_outline_rounded, textDirection: TextDirection.ltr, autofill: const [AutofillHints.username], textInputAction: TextInputAction.next),
                  const SizedBox(height: 12),
                  ShuelaField(controller: _p, hint: context.L('كلمة المرور', 'Password'), icon: Icons.lock_outline_rounded, obscure: _obscure, autofill: const [AutofillHints.password], onSubmitted: (_) => _go(),
                    suffix: IconButton(onPressed: () => setState(() => _obscure = !_obscure), icon: Icon(_obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined))),
                  const SizedBox(height: 18),
                  PrimaryButton(label: context.L('دخول', 'Sign in'), loading: _busy, onPressed: _go),
                ])),
              )),
              const SizedBox(height: 18),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                LanguageGlobe(lang: AdminState.I.lang, onSwitch: (l) => AdminState.I.setLang(l)),
                const SizedBox(width: 18),
                DayNightToggle(dark: AdminState.I.isDark, onChanged: AdminState.I.setDark),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}
