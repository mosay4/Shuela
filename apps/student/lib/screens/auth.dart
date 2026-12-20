// Sign-in, sign-up, email verification, password reset and the single-device conflict flow.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/app_state.dart';
import 'pages.dart';
import 'shell.dart';
import 'support.dart';

/// Entry point when not signed in.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key, this.expired = false});
  final bool expired;
  @override
  Widget build(BuildContext context) => LoginScreen(expired: expired);
}

Future<void> _enter(BuildContext context, String token) async {
  await AppState.I.signedInWith(token);
  Sounds.play(Tone.success, volume: 0.4);
  if (!context.mounted) return;
  Navigator.of(context).pushAndRemoveUntil(shuelaRoute(const Shell()), (_) => false);
}

/// Handles device_conflict / email_unverified uniformly for every sign-in path.
Future<bool> _handleAuthError(BuildContext context, Object e, {String? email}) async {
  if (e is ApiException && e.code == 'device_conflict') {
    final d = (e.details as Map?) ?? const {};
    await go(context, DeviceConflictScreen(ticket: d['ticket'] as String?, pending: d['pendingRequest'] == true));
    return true;
  }
  if (e is ApiException && e.code == 'email_unverified') {
    final em = ((e.details as Map?)?['email'] as String?) ?? email;
    if (em != null) { await go(context, VerifyEmailScreen(email: em)); return true; }
  }
  if (context.mounted) showError(context, e);
  return false;
}

class _AuthScaffold extends StatelessWidget {
  const _AuthScaffold({required this.children, this.showBack = false});
  final List<Widget> children;
  final bool showBack;
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: CustomScrollView(slivers: [
              if (showBack)
                SliverToBoxAdapter(child: Align(alignment: AlignmentDirectional.centerStart, child: Padding(padding: const EdgeInsets.all(8), child: IconButton(onPressed: () => Navigator.maybePop(context), icon: const Icon(Icons.arrow_back_ios_new_rounded))))),
              SliverPadding(padding: const EdgeInsets.fromLTRB(24, 12, 24, 28), sliver: SliverList(delegate: SliverChildListDelegate(children))),
            ]),
          ),
        ),
      ),
    );
  }
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.expired = false});
  final bool expired;
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _pw = TextEditingController();
  bool _obscure = true, _busy = false, _gBusy = false;
  String? _lastIdToken;

  @override
  void initState() {
    super.initState();
    if (widget.expired) WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) showToast(context, context.s.ar ? 'انتهت الجلسة، سجّل الدخول من جديد' : 'Session ended, please sign in again'); });
  }

  Future<void> _login() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final app = AppState.I;
    try {
      final r = await app.api.post('/api/v1/auth/login', {'email': _email.text.trim(), 'password': _pw.text, 'device': await app.deviceBody()});
      if (mounted) await _enter(context, r['token'] as String);
    } catch (e) {
      if (mounted) await _handleAuthError(context, e, email: _email.text.trim());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _google() async {
    final app = AppState.I;
    final cfg = app.authConfig;
    if (cfg['googleEnabled'] != true) { showToast(context, context.t('auth.google_not_ready')); return; }
    setState(() => _gBusy = true);
    try {
      final g = GoogleSignIn.instance;
      await g.initialize(serverClientId: cfg['googleServerClientId'] as String?);
      final acc = await g.authenticate();
      final idToken = acc.authentication.idToken;
      _lastIdToken = idToken;
      if (idToken == null) throw ApiException(401, 'google_invalid', 'Google');
      final r = await app.api.post('/api/v1/auth/google', {'idToken': idToken, 'device': await app.deviceBody()});
      if (mounted) await _enter(context, r['token'] as String);
    } on ApiException catch (e) {
      if (!mounted) return;
      final d = (e.details as Map?) ?? const {};
      if (e.code == 'link_required' && _lastIdToken != null) {
        await go(context, LinkGoogleScreen(email: (d['email'] ?? '') as String, idToken: _lastIdToken!));
      } else {
        await _handleAuthError(context, e);
      }
    } on GoogleSignInException catch (e) {
      if (mounted && e.code != GoogleSignInExceptionCode.canceled) showToast(context, context.t('common.error'));
    } catch (e) {
      if (mounted) await _handleAuthError(context, e);
    } finally {
      if (mounted) setState(() => _gBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return _AuthScaffold(children: [
      const SizedBox(height: 18),
      const Reveal(child: Center(child: ShuelaWordmark(fontSize: 52))),
      const SizedBox(height: 6),
      Reveal(delayMs: 60, child: Center(child: Text(s.t('splash.org_name'), style: context.tt.titleSmall?.copyWith(color: context.pal.muted)))),
      const SizedBox(height: 34),
      Reveal(delayMs: 120, child: Text(s.t('auth.login_title'), textAlign: TextAlign.center, style: context.tt.headlineSmall?.copyWith(fontSize: 30))),
      const SizedBox(height: 26),
      Form(
        key: _form,
        child: AutofillGroup(
          child: Column(children: [
            Reveal(delayMs: 160, child: ShuelaField(controller: _email, hint: s.t('auth.email'), icon: Icons.mail_outline_rounded, keyboard: TextInputType.emailAddress, textInputAction: TextInputAction.next, autofill: const [AutofillHints.email], textDirection: TextDirection.ltr, validator: (v) => (v == null || !v.contains('@')) ? s.t('auth.email') : null)),
            const SizedBox(height: 14),
            Reveal(delayMs: 200, child: ShuelaField(controller: _pw, hint: s.t('auth.password'), icon: Icons.lock_outline_rounded, obscure: _obscure, autofill: const [AutofillHints.password], textInputAction: TextInputAction.done, onSubmitted: (_) => _login(), validator: (v) => (v == null || v.isEmpty) ? s.t('auth.password') : null,
              suffix: IconButton(onPressed: () => setState(() => _obscure = !_obscure), icon: Icon(_obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined)))),
          ]),
        ),
      ),
      Align(alignment: AlignmentDirectional.centerStart, child: TextButton(onPressed: () => go(context, ForgotScreen(email: _email.text.trim())), child: Text(s.t('auth.forgot')))),
      const SizedBox(height: 6),
      Reveal(delayMs: 240, child: PrimaryButton(label: s.t('auth.login_btn'), loading: _busy, onPressed: _login)),
      const SizedBox(height: 22),
      Row(children: [const Expanded(child: Divider()), Padding(padding: const EdgeInsets.symmetric(horizontal: 14), child: Text(s.ar ? 'أو' : 'or', style: TextStyle(color: context.pal.muted))), const Expanded(child: Divider())]),
      const SizedBox(height: 22),
      Reveal(delayMs: 280, child: SoftButton(label: s.t('auth.google'), onPressed: _gBusy ? null : _google, leading: _gBusy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const _GoogleMark())),
      const SizedBox(height: 12),
      Reveal(delayMs: 320, child: SoftButton(label: s.t('auth.guest'), leading: const Icon(Icons.person_outline_rounded), onPressed: () async {
        await AppState.I.continueAsGuest();
        if (context.mounted) Navigator.of(context).pushAndRemoveUntil(shuelaRoute(const Shell()), (_) => false);
      })),
      const SizedBox(height: 26),
      Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(s.t('auth.no_account'), style: context.tt.bodyLarge),
        TextButton(onPressed: () => go(context, const RegisterScreen()), child: Text(s.t('auth.create_account'), style: const TextStyle(fontSize: 16))),
      ]),
    ]);
  }
}

class _GoogleMark extends StatelessWidget {
  const _GoogleMark();
  @override
  Widget build(BuildContext context) => Container(
        width: 24, height: 24, alignment: Alignment.center,
        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: context.pal.border, width: 1.5)),
        child: const Text('G', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: Color(0xFF4285F4), fontFamily: 'Roboto')),
      );
}

const kCountryCodes = ['+967', '+966', '+971', '+968', '+974', '+965', '+973', '+20', '+962', '+964', '+963', '+961', '+970', '+212', '+213', '+216', '+218', '+249', '+90', '+1', '+44', '+49', '+33', '+60', '+91'];

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key, this.completeProfile = false});
  final bool completeProfile;
  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController(), _email = TextEditingController(), _wa = TextEditingController(), _pw = TextEditingController(), _pw2 = TextEditingController();
  String _cc = '+967';
  bool _terms = false, _busy = false, _obscure = true;

  String? _nameRule(String? v) {
    final parts = (v ?? '').trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    return parts.length < 4 ? context.t('auth.full_name') : null;
  }

  Future<void> _submit() async {
    final s = context.s;
    if (!_form.currentState!.validate()) return;
    if (_pw.text != _pw2.text) { showToast(context, s.t('auth.passwords_mismatch')); return; }
    if (!_terms) { showToast(context, s.t('auth.must_accept')); return; }
    setState(() => _busy = true);
    final app = AppState.I;
    try {
      final r = await app.api.post('/api/v1/auth/register', {
        'fullName': _name.text.trim(), 'email': _email.text.trim(), 'whatsapp': _wa.text.trim(), 'countryCode': _cc,
        'password': _pw.text, 'passwordConfirm': _pw2.text, 'acceptTerms': true, 'device': await app.deviceBody(),
      });
      if (!mounted) return;
      if (r['verificationRequired'] == true) {
        await go(context, VerifyEmailScreen(email: r['email'] as String));
      } else {
        await _enter(context, r['token'] as String);
      }
    } catch (e) {
      if (mounted) await _handleAuthError(context, e, email: _email.text.trim());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return _AuthScaffold(showBack: true, children: [
      const Center(child: FlameLogo(height: 56)),
      const SizedBox(height: 14),
      Text(s.t('auth.register_title'), textAlign: TextAlign.center, style: context.tt.headlineSmall?.copyWith(fontSize: 28)),
      const SizedBox(height: 22),
      Form(
        key: _form,
        child: Column(children: [
          Reveal(child: ShuelaField(controller: _name, hint: s.t('auth.full_name'), icon: Icons.badge_outlined, validator: _nameRule, textInputAction: TextInputAction.next, autofill: const [AutofillHints.name])),
          const SizedBox(height: 12),
          Reveal(delayMs: 40, child: ShuelaField(controller: _email, hint: s.t('auth.email'), icon: Icons.mail_outline_rounded, keyboard: TextInputType.emailAddress, textDirection: TextDirection.ltr, textInputAction: TextInputAction.next, validator: (v) => (v == null || !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v.trim())) ? s.t('auth.email') : null)),
          const SizedBox(height: 12),
          Reveal(delayMs: 80, child: Row(textDirection: TextDirection.ltr, children: [
            Container(
              height: 58,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(color: context.pal.field, borderRadius: BorderRadius.circular(context.pal.radius)),
              child: DropdownButtonHideUnderline(child: DropdownButton<String>(value: _cc, borderRadius: BorderRadius.circular(16), items: [for (final c in kCountryCodes) DropdownMenuItem(value: c, child: Text(c, textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w700)))], onChanged: (v) => setState(() => _cc = v!))),
            ),
            const SizedBox(width: 10),
            Expanded(child: ShuelaField(controller: _wa, hint: s.t('auth.whatsapp'), icon: Icons.phone_iphone_rounded, keyboard: TextInputType.phone, textDirection: TextDirection.ltr, inputFormatters: [FilteringTextInputFormatter.digitsOnly], validator: (v) => (v == null || v.trim().length < 6) ? s.t('auth.whatsapp') : null)),
          ])),
          const SizedBox(height: 12),
          Reveal(delayMs: 120, child: ShuelaField(controller: _pw, hint: s.t('auth.password'), icon: Icons.lock_outline_rounded, obscure: _obscure, validator: (v) => (v == null || v.length < 8) ? (s.ar ? '٨ أحرف على الأقل' : 'At least 8 characters') : null,
            suffix: IconButton(onPressed: () => setState(() => _obscure = !_obscure), icon: Icon(_obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined)))),
          const SizedBox(height: 12),
          Reveal(delayMs: 160, child: ShuelaField(controller: _pw2, hint: s.t('auth.confirm_password'), icon: Icons.lock_reset_rounded, obscure: _obscure)),
        ]),
      ),
      const SizedBox(height: 10),
      Pressable(
        onTap: () => setState(() => _terms = !_terms),
        glow: false,
        child: Row(children: [
          Checkbox(value: _terms, onChanged: (v) => setState(() => _terms = v ?? false), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6))),
          Expanded(child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(s.t('auth.accept_terms_1')),
            InkWell(onTap: () => go(context, const InfoPage(pageId: 'terms')), child: Text(s.t('auth.terms_link'), style: TextStyle(color: context.cs.primary, fontWeight: FontWeight.w700))),
            Text(' ${s.t('auth.and')} '),
            InkWell(onTap: () => go(context, const InfoPage(pageId: 'privacy')), child: Text(s.t('auth.privacy_link'), style: TextStyle(color: context.cs.primary, fontWeight: FontWeight.w700))),
          ])),
        ]),
      ),
      const SizedBox(height: 16),
      PrimaryButton(label: s.t('auth.register_btn'), loading: _busy, onPressed: _submit),
      const SizedBox(height: 14),
      Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(s.t('auth.have_account')),
        TextButton(onPressed: () => Navigator.maybePop(context), child: Text(s.t('auth.login_btn'))),
      ]),
    ]);
  }
}

/// Six boxes; paste-friendly.
class CodeInput extends StatefulWidget {
  const CodeInput({super.key, required this.onCompleted, this.controller});
  final ValueChanged<String> onCompleted;
  final TextEditingController? controller;
  @override
  State<CodeInput> createState() => _CodeInputState();
}

class _CodeInputState extends State<CodeInput> {
  late final TextEditingController _c = widget.controller ?? TextEditingController();
  final _f = FocusNode();
  @override
  void initState() { super.initState(); _c.addListener(() { setState(() {}); if (_c.text.length == 6) widget.onCompleted(_c.text); }); }
  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => _f.requestFocus(),
      child: Stack(children: [
        Opacity(opacity: 0, child: SizedBox(height: 60, child: TextField(controller: _c, focusNode: _f, autofocus: true, keyboardType: TextInputType.number, maxLength: 6, inputFormatters: [FilteringTextInputFormatter.digitsOnly], autofillHints: const [AutofillHints.oneTimeCode]))),
        Directionality(
          textDirection: TextDirection.ltr,
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            for (var i = 0; i < 6; i++)
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 48, height: 60, alignment: Alignment.center,
                decoration: BoxDecoration(color: context.pal.field, borderRadius: BorderRadius.circular(14), border: Border.all(color: i == _c.text.length ? context.cs.primary.withValues(alpha: 0.6) : Colors.transparent, width: 1.6)),
                child: Text(i < _c.text.length ? _c.text[i] : '', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
              ),
          ]),
        ),
      ]),
    );
  }
}

class VerifyEmailScreen extends StatefulWidget {
  const VerifyEmailScreen({super.key, required this.email});
  final String email;
  @override
  State<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends State<VerifyEmailScreen> {
  final _code = TextEditingController();
  bool _busy = false;
  int _wait = 60;
  Timer? _t;

  @override
  void initState() { super.initState(); _tick(); }
  void _tick() { _t?.cancel(); _wait = 60; _t = Timer.periodic(const Duration(seconds: 1), (t) { if (!mounted) return; setState(() => _wait = (_wait - 1).clamp(0, 60)); if (_wait == 0) t.cancel(); }); }
  @override
  void dispose() { _t?.cancel(); super.dispose(); }

  Future<void> _verify([String? v]) async {
    final code = v ?? _code.text;
    if (code.length != 6 || _busy) return;
    setState(() => _busy = true);
    final app = AppState.I;
    try {
      final r = await app.api.post('/api/v1/auth/verify-email', {'email': widget.email, 'code': code, 'device': await app.deviceBody()});
      if (mounted) await _enter(context, r['token'] as String);
    } catch (e) {
      _code.clear();
      if (mounted) await _handleAuthError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend() async {
    try { await AppState.I.api.post('/api/v1/auth/resend-code', {'email': widget.email}); _tick(); if (mounted) showToast(context, context.t('common.done'), success: true); } catch (e) { if (mounted) showError(context, e); }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return _AuthScaffold(showBack: true, children: [
      const SizedBox(height: 20),
      Center(child: Container(width: 86, height: 86, decoration: BoxDecoration(shape: BoxShape.circle, color: context.cs.primary.withValues(alpha: 0.1)), child: Icon(Icons.mark_email_read_outlined, size: 40, color: context.cs.primary))),
      const SizedBox(height: 20),
      Text(s.t('auth.verify_title'), textAlign: TextAlign.center, style: context.tt.headlineSmall),
      const SizedBox(height: 8),
      Text('${s.t('auth.verify_hint')}\n${widget.email}', textAlign: TextAlign.center, style: context.tt.bodyLarge?.copyWith(color: context.pal.muted)),
      const SizedBox(height: 26),
      CodeInput(controller: _code, onCompleted: _verify),
      const SizedBox(height: 26),
      PrimaryButton(label: s.t('auth.verify_btn'), loading: _busy, onPressed: () => _verify()),
      const SizedBox(height: 10),
      Center(child: _wait > 0 ? Text('${s.t('auth.resend_in')} $_wait', style: TextStyle(color: context.pal.muted)) : TextButton(onPressed: _resend, child: Text(s.t('auth.resend')))),
    ]);
  }
}

class ForgotScreen extends StatefulWidget {
  const ForgotScreen({super.key, this.email = ''});
  final String email;
  @override
  State<ForgotScreen> createState() => _ForgotScreenState();
}

class _ForgotScreenState extends State<ForgotScreen> {
  late final _email = TextEditingController(text: widget.email);
  final _code = TextEditingController(), _pw = TextEditingController();
  bool _sent = false, _busy = false;

  Future<void> _send() async {
    if (!_email.text.contains('@')) { showToast(context, context.t('auth.email')); return; }
    setState(() => _busy = true);
    try { await AppState.I.api.post('/api/v1/auth/forgot', {'email': _email.text.trim()}); if (mounted) setState(() => _sent = true); } catch (e) { if (mounted) showError(context, e); } finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _reset() async {
    if (_code.text.length != 6 || _pw.text.length < 8) { showToast(context, context.s.ar ? 'أدخل الرمز وكلمة مرور من ٨ أحرف على الأقل' : 'Enter the code and an 8+ character password'); return; }
    setState(() => _busy = true);
    try {
      await AppState.I.api.post('/api/v1/auth/reset', {'email': _email.text.trim(), 'code': _code.text, 'password': _pw.text});
      if (!mounted) return;
      showToast(context, context.t('auth.reset_done'), success: true);
      Navigator.maybePop(context);
    } catch (e) { if (mounted) showError(context, e); } finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return _AuthScaffold(showBack: true, children: [
      const SizedBox(height: 20),
      Center(child: Container(width: 86, height: 86, decoration: BoxDecoration(shape: BoxShape.circle, color: context.cs.primary.withValues(alpha: 0.1)), child: Icon(Icons.key_rounded, size: 40, color: context.cs.primary))),
      const SizedBox(height: 20),
      Text(s.t('auth.forgot_title'), textAlign: TextAlign.center, style: context.tt.headlineSmall),
      const SizedBox(height: 8),
      Text(s.t('auth.forgot_hint'), textAlign: TextAlign.center, style: context.tt.bodyLarge?.copyWith(color: context.pal.muted)),
      const SizedBox(height: 24),
      ShuelaField(controller: _email, hint: s.t('auth.email'), icon: Icons.mail_outline_rounded, keyboard: TextInputType.emailAddress, textDirection: TextDirection.ltr, enabled: !_sent),
      AnimatedSize(
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
        child: _sent
            ? Column(children: [
                const SizedBox(height: 18),
                CodeInput(controller: _code, onCompleted: (_) {}),
                const SizedBox(height: 14),
                ShuelaField(controller: _pw, hint: s.t('auth.new_password'), icon: Icons.lock_outline_rounded, obscure: true),
              ])
            : const SizedBox(width: double.infinity),
      ),
      const SizedBox(height: 22),
      PrimaryButton(label: _sent ? s.t('auth.reset_btn') : s.t('auth.send_code'), loading: _busy, onPressed: _sent ? _reset : _send),
    ]);
  }
}

class LinkGoogleScreen extends StatefulWidget {
  const LinkGoogleScreen({super.key, required this.email, required this.idToken});
  final String email, idToken;
  @override
  State<LinkGoogleScreen> createState() => _LinkGoogleScreenState();
}

class _LinkGoogleScreenState extends State<LinkGoogleScreen> {
  final _pw = TextEditingController();
  bool _busy = false;
  Future<void> _link() async {
    setState(() => _busy = true);
    final app = AppState.I;
    try {
      final r = await app.api.post('/api/v1/auth/google', {'idToken': widget.idToken, 'linkPassword': _pw.text, 'device': await app.deviceBody()});
      if (mounted) await _enter(context, r['token'] as String);
    } catch (e) { if (mounted) await _handleAuthError(context, e); } finally { if (mounted) setState(() => _busy = false); }
  }
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return _AuthScaffold(showBack: true, children: [
      const SizedBox(height: 30),
      Text(s.ar ? 'ربط حساب Google' : 'Link your Google account', textAlign: TextAlign.center, style: context.tt.headlineSmall),
      const SizedBox(height: 10),
      Text(s.ar ? 'يوجد حساب بالبريد ${widget.email}. أدخل كلمة المرور لربطه بحساب Google.' : 'An account exists for ${widget.email}. Enter its password to link Google.', textAlign: TextAlign.center, style: context.tt.bodyLarge?.copyWith(color: context.pal.muted)),
      const SizedBox(height: 24),
      ShuelaField(controller: _pw, hint: s.t('auth.password'), icon: Icons.lock_outline_rounded, obscure: true),
      const SizedBox(height: 20),
      PrimaryButton(label: s.t('common.confirm'), loading: _busy, onPressed: _link),
    ]);
  }
}

class DeviceConflictScreen extends StatefulWidget {
  const DeviceConflictScreen({super.key, this.ticket, this.pending = false});
  final String? ticket;
  final bool pending;
  @override
  State<DeviceConflictScreen> createState() => _DeviceConflictScreenState();
}

class _DeviceConflictScreenState extends State<DeviceConflictScreen> {
  late bool _pending = widget.pending;

  Future<void> _request() async {
    final s = context.s;
    final reason = TextEditingController();
    final sent = await showGlassSheet<bool>(context, builder: (ctx) {
      var busy = false;
      return StatefulBuilder(builder: (ctx, set) => Padding(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(s.t('device.request_btn'), style: ctx.tt.titleLarge, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          ShuelaField(controller: reason, hint: s.t('device.reason_hint'), maxLines: 4, maxLength: 500),
          const SizedBox(height: 16),
          PrimaryButton(label: s.t('device.send'), loading: busy, onPressed: () async {
            if (reason.text.trim().length < 3) { showToast(ctx, s.t('device.reason_hint')); return; }
            set(() => busy = true);
            try {
              await AppState.I.api.post('/api/v1/auth/device-request', {'ticket': widget.ticket, 'reason': reason.text.trim()});
              if (ctx.mounted) Navigator.pop(ctx, true);
            } catch (e) {
              set(() => busy = false);
              if (e is ApiException && e.code == 'request_pending' && ctx.mounted) { Navigator.pop(ctx, true); return; }
              if (ctx.mounted) showError(ctx, e);
            }
          }),
        ]),
      ));
    });
    if (sent == true && mounted) {
      setState(() => _pending = true);
      Sounds.play(Tone.success, volume: 0.4);
      showToast(context, s.t('device.request_sent'), success: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return _AuthScaffold(showBack: true, children: [
      const SizedBox(height: 30),
      Center(child: Reveal(child: Container(width: 96, height: 96, decoration: BoxDecoration(shape: BoxShape.circle, color: context.cs.primary.withValues(alpha: 0.1)), child: Icon(Icons.phonelink_lock_rounded, size: 44, color: context.cs.primary)))),
      const SizedBox(height: 22),
      Text(s.t('device.conflict_title'), textAlign: TextAlign.center, style: context.tt.headlineSmall),
      const SizedBox(height: 12),
      Text(s.t('device.conflict_body'), textAlign: TextAlign.center, style: context.tt.bodyLarge?.copyWith(color: context.pal.muted)),
      const SizedBox(height: 28),
      AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        child: _pending
            ? GlassCard(key: const ValueKey('p'), child: Row(children: [Icon(Icons.hourglass_top_rounded, color: context.cs.primary), const SizedBox(width: 12), Expanded(child: Text(s.t('device.pending'), style: context.tt.titleMedium))]))
            : PrimaryButton(key: const ValueKey('b'), label: s.t('device.request_btn'), onPressed: widget.ticket == null ? null : _request),
      ),
      const SizedBox(height: 12),
      SoftButton(label: s.t('device.contact_support'), leading: const Icon(Icons.support_agent_rounded), onPressed: () => go(context, const SupportScreen())),
    ]);
  }
}
