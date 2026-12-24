// Final exam: name confirmation → two questions a page with every choice in its fixed place (true over
// false, A-B-C-D; answers autosaved) → submit → a plain «we will tell you» page with no timer →
// once the result is out: a short greeting, the score on a round gauge, then every answer beside the right one.
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/app_state.dart';
import 'certificates.dart';

Future<void> openExamFlow(BuildContext context, String courseId, Map<String, dynamic> exam) async {
  final st = exam['state'] as String?;
  final app = AppState.I;
  switch (st) {
    case 'in_progress':
      await go(context, ExamScreen(attemptId: exam['attemptId'] as String));
    case 'awaiting_result':
    case 'failed_final':
    case 'failed_can_retake':
    case 'passed':
      await go(context, ResultScreen(attemptId: exam['attemptId'] as String));
    case 'ready':
      final name = (app.me?['fullName'] as String?) ?? '';
      final ok = app.me?['nameConfirmed'] == true || await _confirmName(context, name);
      if (ok && context.mounted) await _start(context, courseId);
  }
}

Future<void> retakeExam(BuildContext context, String courseId) async {
  final s = context.s;
  final ok = await confirmDialog(context, title: s.t('exam.retake'), message: s.t('exam.retake_confirm'), confirm: s.t('exam.retake'), cancel: s.t('common.cancel'));
  if (ok && context.mounted) await _start(context, courseId);
}

Future<bool> _confirmName(BuildContext context, String name) async {
  final s = context.s;
  final ok = await showGlassSheet<bool>(context, builder: (ctx) => Padding(
    padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Icon(Icons.badge_outlined, size: 44, color: ctx.cs.primary),
      const SizedBox(height: 10),
      Text(s.t('exam.name_confirm_title'), style: ctx.tt.titleLarge, textAlign: TextAlign.center),
      const SizedBox(height: 8),
      Text(s.t('exam.name_confirm_body'), style: ctx.tt.bodyMedium?.copyWith(color: ctx.pal.muted), textAlign: TextAlign.center),
      const SizedBox(height: 16),
      GlassCard(child: Text(name, textAlign: TextAlign.center, style: ctx.tt.titleLarge?.copyWith(fontSize: 22))),
      const SizedBox(height: 18),
      PrimaryButton(label: s.t('common.confirm'), onPressed: () => Navigator.pop(ctx, true)),
      const SizedBox(height: 8),
      TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('account.edit_name'))),
    ]),
  ));
  if (ok != true) return false;
  try { await AppState.I.api.patch('/api/v1/me', {'confirmName': true}); await AppState.I.refreshHome(); } catch (_) {}
  return true;
}

Future<void> _start(BuildContext context, String courseId) async {
  try {
    final r = await AppState.I.api.post('/api/v1/exam/$courseId/start', {'nameConfirmed': true});
    if (context.mounted) await go(context, ExamScreen(attemptId: r['id'] as String, initial: (r as Map).cast<String, dynamic>()));
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}

class ExamScreen extends StatefulWidget {
  const ExamScreen({super.key, required this.attemptId, this.initial});
  final String attemptId;
  final Map<String, dynamic>? initial;
  @override
  State<ExamScreen> createState() => _ExamScreenState();
}

class _ExamScreenState extends State<ExamScreen> {
  Map<String, dynamic>? _a;
  final Map<String, String> _answers = {};
  static const _perPage = 2;
  final _scroll = ScrollController();
  int _page = 0;
  Timer? _save;
  bool _submitting = false, _done = false;
  Object? _err;

  @override
  void initState() {
    super.initState();
    AppState.I.inExam = true;
    if (widget.initial != null) {
      _set(widget.initial!);
    } else {
      _load();
    }
  }

  void _set(Map<String, dynamic> a) {
    _a = a;
    _answers..clear()..addAll(((a['answers'] as Map?) ?? const {}).map((k, v) => MapEntry(k as String, v as String)));
  }

  Future<void> _load() async {
    try {
      final r = await AppState.I.api.get('/api/v1/attempts/${widget.attemptId}');
      if (mounted) setState(() => _set((r as Map).cast<String, dynamic>()));
    } catch (e) { if (mounted) setState(() => _err = e); }
  }

  List<Map> get _qs => ((_a?['questions'] as List?) ?? const []).cast<Map>();

  void _choose(String q, String c) {
    setState(() => _answers[q] = c);
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 600), _persist);
  }

  int get _pages => (_qs.length / _perPage).ceil();

  void _to(int page) {
    setState(() => _page = page.clamp(0, _pages - 1));
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _persist() async {
    try { await AppState.I.api.put('/api/v1/attempts/${widget.attemptId}/answers', {'answers': _answers}); } catch (_) {/* kept locally and sent with submit */}
  }

  @override
  void dispose() { AppState.I.inExam = false; _save?.cancel(); if (!_done) _persist(); _scroll.dispose(); super.dispose(); }

  Future<void> _submit() async {
    final s = context.s;
    final missing = _qs.length - _answers.length;
    final ok = await confirmDialog(context, title: s.t('exam.submit'), message: '${missing > 0 ? '${s.t('exam.unanswered_warn')} ($missing)\n' : ''}${s.t('exam.submit_confirm')}', confirm: s.t('exam.submit'), cancel: s.t('common.cancel'));
    if (!ok) return;
    setState(() => _submitting = true);
    try {
      await AppState.I.api.post('/api/v1/attempts/${widget.attemptId}/submit', {'answers': _answers});
      _done = true;
      if (!mounted) return;
      Sounds.play(Tone.success);
      Navigator.of(context).pushReplacement(shuelaRoute(ResultScreen(attemptId: widget.attemptId)));
    } catch (e) {
      if (mounted) { setState(() => _submitting = false); showError(context, e); }
    }
  }

  void _review() {
    final s = context.s;
    showGlassSheet(context, builder: (ctx) => Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(s.t('exam.review'), style: ctx.tt.titleLarge),
        const SizedBox(height: 14),
        Wrap(spacing: 10, runSpacing: 10, alignment: WrapAlignment.center, children: [
          for (var i = 0; i < _qs.length; i++)
            Pressable(
              onTap: () { Navigator.pop(ctx); _to(i ~/ _perPage); },
              child: Container(width: 46, height: 46, alignment: Alignment.center, decoration: BoxDecoration(color: _answers.containsKey(_qs[i]['id']) ? ctx.cs.primary : ctx.pal.field, borderRadius: BorderRadius.circular(14)), child: Text('${i + 1}', style: TextStyle(fontWeight: FontWeight.w800, color: _answers.containsKey(_qs[i]['id']) ? Colors.white : null))),
            ),
        ]),
        const SizedBox(height: 18),
        PrimaryButton(label: s.t('exam.submit'), onPressed: () { Navigator.pop(ctx); _submit(); }),
      ]),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    if (_a == null) return Scaffold(appBar: ShuelaTopBar(title: s.t('exam.title')), body: _err != null ? StateView(kind: StateKind.error, message: _err.toString(), actionLabel: s.t('common.retry'), onAction: _load) : const Center(child: LoadingDots()));
    final qs = _qs;
    final from = _page * _perPage;
    final lastPage = _page >= _pages - 1;
    return Scaffold(
      appBar: ShuelaTopBar(title: s.t('exam.title'), actions: [CircleButton(icon: Icons.checklist_rounded, tooltip: s.t('exam.review'), onTap: _review)]),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
          child: ClipRRect(borderRadius: BorderRadius.circular(6), child: TweenAnimationBuilder<double>(tween: Tween(end: qs.isEmpty ? 0 : _answers.length / qs.length), duration: const Duration(milliseconds: 400), curve: Curves.easeOutCubic, builder: (_, v, _) => LinearProgressIndicator(value: v, minHeight: 6))),
        ),
        Expanded(
          child: ListView(controller: _scroll, padding: const EdgeInsets.fromLTRB(20, 6, 20, 16), children: [
            for (var i = from; i < qs.length && i < from + _perPage; i++)
              Padding(key: ValueKey(qs[i]['id']), padding: const EdgeInsets.only(bottom: 14), child: _QuestionCard(n: i + 1, total: qs.length, q: qs[i], chosen: _answers[qs[i]['id']], onChoose: (c) => _choose(qs[i]['id'] as String, c))),
          ]),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 14),
            child: Row(children: [
              if (_page > 0) ...[SizedBox(width: 110, child: SoftButton(label: s.t('player.prev'), height: 54, onPressed: () => _to(_page - 1))), const SizedBox(width: 10)],
              Expanded(child: lastPage
                  ? PrimaryButton(label: s.t('exam.submit'), height: 54, loading: _submitting, onPressed: _submit)
                  : PrimaryButton(label: s.t('player.next'), height: 54, onPressed: () => _to(_page + 1))),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// One question; the choices always keep the same places and labels.
class _QuestionCard extends StatelessWidget {
  const _QuestionCard({required this.n, required this.total, required this.q, required this.chosen, required this.onChoose});
  final int n, total;
  final Map q;
  final String? chosen;
  final ValueChanged<String> onChoose;
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final red = context.cs.primary;
    final tf = q['kind'] == 'tf';
    final choices = ((q['choices'] as List?) ?? const []).cast<Map>();
    return GlassCard(
      color: context.isDark ? null : Colors.white,
      radius: 22,
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${s.t('exam.question')} $n ${s.t('exam.of')} $total', style: TextStyle(color: red, fontWeight: FontWeight.w700, fontSize: 13)),
        const SizedBox(height: 4),
        Text(s.pick(q['text']), style: context.tt.titleMedium?.copyWith(fontSize: 17, fontWeight: FontWeight.w800, height: 1.6)),
        const SizedBox(height: 12),
        for (var j = 0; j < choices.length; j++) () {
          final on = chosen == choices[j]['id'];
          return Padding(
            padding: EdgeInsets.only(bottom: j == choices.length - 1 ? 0 : 9),
            child: Semantics(
              selected: on,
              child: Pressable(
                onTap: () => onChoose(choices[j]['id'] as String),
                radius: 15,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  constraints: const BoxConstraints(minHeight: 52),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(color: on ? red.withValues(alpha: context.isDark ? 0.22 : 0.06) : Colors.transparent, borderRadius: BorderRadius.circular(15), border: Border.all(color: on ? red : context.pal.border, width: 1.5)),
                  child: Row(children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      width: 30, height: 30, alignment: Alignment.center,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: on ? red : context.pal.field),
                      child: tf
                          ? Container(width: 10, height: 10, decoration: BoxDecoration(shape: BoxShape.circle, color: on ? Colors.white : Colors.transparent, border: Border.all(color: on ? Colors.white : context.pal.muted, width: 1.5)))
                          : Text(String.fromCharCode(65 + j), style: TextStyle(fontWeight: FontWeight.w800, height: 1.2, color: on ? Colors.white : context.pal.muted)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text(s.pick(choices[j]), style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: on ? red : null))),
                  ]),
                ),
              ),
            ),
          );
        }(),
      ]),
    );
  }
}

class ResultScreen extends StatefulWidget {
  const ResultScreen({super.key, required this.attemptId});
  final String attemptId;
  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> {
  Map<String, dynamic>? _r;
  Object? _err;
  bool _intro = true;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() { _t?.cancel(); super.dispose(); }

  Future<void> _load() async {
    try {
      final r = await AppState.I.api.get('/api/v1/attempts/${widget.attemptId}/result');
      if (!mounted) return;
      setState(() { _r = (r as Map).cast<String, dynamic>(); _err = null; });
      if (r['published'] == true) {
        if (r['passed'] == true) Sounds.play(Tone.success);
        _t = Timer(const Duration(milliseconds: 2600), _show);
      }
    } catch (e) { if (mounted) setState(() => _err = e); }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final r = _r;
    Widget body;
    if (r == null) {
      body = _err != null ? StateView(kind: StateKind.error, message: _err.toString(), actionLabel: s.t('common.retry'), onAction: _load) : const Center(child: LoadingDots());
    } else if (r['published'] != true) {
      // Only this (owner, 21-12): a green check and one sentence — no timer and no expected time.
      return Scaffold(
        body: SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(28, 20, 28, 20), child: Column(children: [
          Expanded(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1), duration: const Duration(milliseconds: 700), curve: Curves.easeOutBack,
              builder: (_, v, child) => Transform.scale(scale: v, child: child),
              child: Container(width: 128, height: 128, decoration: BoxDecoration(shape: BoxShape.circle, color: context.pal.success.withValues(alpha: 0.12)), child: Center(child: Container(width: 96, height: 96, decoration: BoxDecoration(shape: BoxShape.circle, color: context.pal.success), child: const Icon(Icons.check_rounded, color: Colors.white, size: 58)))),
            ),
            const SizedBox(height: 28),
            Text(s.t('exam.sent_body'), textAlign: TextAlign.center, style: context.tt.titleLarge?.copyWith(height: 1.7)),
          ])),
          SoftButton(label: s.t('exam.back_to_course'), onPressed: () => Navigator.maybePop(context)),
        ]))),
      );
    } else if (_intro) {
      return _ResultIntro(passed: r['passed'] == true, onSkip: _show);
    } else {
      final passed = r['passed'] == true;
      final review = ((r['review'] as List?) ?? const []).cast<Map>();
      body = ListView(padding: const EdgeInsets.fromLTRB(20, 14, 20, 40), children: [
        Center(child: ScoreGauge(pct: ((r['scorePct'] as num?) ?? 0).toDouble())),
        const SizedBox(height: 16),
        Text('${r['correct']} ${s.t('exam.of')} ${r['total']} ${s.t('exam.correct_count')}', textAlign: TextAlign.center, style: context.tt.titleMedium),
        if (!passed) Padding(padding: const EdgeInsets.only(top: 6), child: Text(s.t('exam.failed_note'), textAlign: TextAlign.center, style: TextStyle(color: context.pal.muted, height: 1.6))),
        const SizedBox(height: 18),
        if (passed && r['certificateCode'] != null) PrimaryButton(label: s.t('exam.view_certificate'), icon: Icons.workspace_premium_rounded, onPressed: () => go(context, CertificateScreen(code: r['certificateCode'] as String))),
        if (review.isNotEmpty) ...[
          SectionTitle(s.t('exam.your_answers'), padding: const EdgeInsets.only(top: 18, bottom: 10)),
          for (var i = 0; i < review.length; i++) Reveal(delayMs: 50 * i.clamp(0, 6), child: _ReviewItem(n: i + 1, q: review[i])),
        ],
      ]);
    }
    return Scaffold(appBar: ShuelaTopBar(title: s.t('exam.title')), body: AnimatedSwitcher(duration: const Duration(milliseconds: 400), child: KeyedSubtree(key: ValueKey(r?['published']), child: body)));
  }

  void _show() { _t?.cancel(); if (mounted && _intro) setState(() => _intro = false); }
}

/// «مبروك لقد نجحت 🥳» / «للأسف لم تجتز الاختبار 😢»: rises softly, then gives way to the score. A tap skips it.
class _ResultIntro extends StatelessWidget {
  const _ResultIntro({required this.passed, required this.onSkip});
  final bool passed;
  final VoidCallback onSkip;
  @override
  Widget build(BuildContext context) {
    final text = context.t(passed ? 'exam.passed_intro' : 'exam.failed_intro');
    final emoji = passed ? '🥳' : '😢';
    final words = text.replaceAll(emoji, '').trim();
    final color = passed ? context.pal.success : context.cs.primary;
    return Scaffold(body: GestureDetector(
      behavior: HitTestBehavior.opaque, onTap: onSkip,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1), duration: const Duration(milliseconds: 2600),
        builder: (context, v, _) {
          double part(double a, double b, [Curve c = Curves.easeOutCubic]) => c.transform(((v - a) / (b - a)).clamp(0.0, 1.0));
          final leave = part(0.86, 1, Curves.easeIn);
          return Opacity(opacity: 1 - leave, child: Center(child: Padding(padding: const EdgeInsets.all(28), child: Column(mainAxisSize: MainAxisSize.min, children: [
            Transform.scale(scale: part(0, 0.28, Curves.easeOutBack), child: Container(
              width: 150, height: 150, alignment: Alignment.center,
              decoration: BoxDecoration(shape: BoxShape.circle, color: color.withValues(alpha: 0.1), boxShadow: [BoxShadow(color: color.withValues(alpha: 0.18 * part(0.1, 0.5)), blurRadius: 60, spreadRadius: 6)]),
              child: Text(emoji, style: const TextStyle(fontSize: 74, height: 1.2)),
            )),
            const SizedBox(height: 26),
            Opacity(opacity: part(0.16, 0.36), child: Transform.translate(offset: Offset(0, 22 * (1 - part(0.16, 0.42))), child: Text(words, textAlign: TextAlign.center, style: context.tt.headlineSmall?.copyWith(fontSize: 27, fontWeight: FontWeight.w800, height: 1.5)))),
          ]))));
        },
      ),
    ));
  }
}

/// Red near zero, green near a hundred.
Color scoreColor(double pct) => HSVColor.fromAHSV(1, (pct.clamp(0, 100) * 1.38), 0.84, 0.74 + (pct > 35 && pct < 65 ? 0.12 : 0)).toColor();

class ScoreGauge extends StatelessWidget {
  const ScoreGauge({super.key, required this.pct, this.size = 196});
  final double pct, size;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: pct), duration: const Duration(milliseconds: 1700), curve: Curves.easeOutCubic,
        builder: (context, v, _) => SizedBox(width: size, height: size, child: CustomPaint(
          painter: _GaugePainter(v / 100, scoreColor(v), context.cs.onSurface.withValues(alpha: 0.08)),
          child: Center(child: Text('${v.round()}%', textDirection: TextDirection.ltr, style: TextStyle(fontSize: size * 0.255, height: 1.1, fontWeight: FontWeight.w800, color: scoreColor(v), fontFeatures: const [FontFeature.tabularFigures()]))),
        )),
      );
}

class _GaugePainter extends CustomPainter {
  _GaugePainter(this.v, this.color, this.track);
  final double v;
  final Color color, track;
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width * 0.085, r = Rect.fromLTWH(w / 2, w / 2, size.width - w, size.height - w);
    final p = Paint()..style = PaintingStyle.stroke..strokeWidth = w..strokeCap = StrokeCap.round;
    canvas.drawArc(r, 0, math.pi * 2, false, p..color = track);
    if (v > 0) canvas.drawArc(r, -math.pi / 2, math.pi * 2 * v, false, p..color = color);
  }
  @override
  bool shouldRepaint(_GaugePainter o) => o.v != v || o.color != color;
}

/// The question with all its choices: the right one in green, a wrong pick in red.
class _ReviewItem extends StatelessWidget {
  const _ReviewItem({required this.n, required this.q});
  final int n;
  final Map q;
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final choices = ((q['choices'] as List?) ?? const []).cast<Map>();
    final ok = q['answer'] == q['correct'];
    const bad = Color(0xFFC62828);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(color: context.isDark ? null : Colors.white, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(ok ? Icons.check_circle_rounded : Icons.cancel_rounded, color: ok ? context.pal.success : bad, size: 22),
          const SizedBox(width: 10),
          Expanded(child: Text('$n. ${s.pick(q['text'])}', style: context.tt.titleSmall?.copyWith(height: 1.6, fontWeight: FontWeight.w800))),
        ]),
        const SizedBox(height: 10),
        for (final c in choices) () {
          final right = c['id'] == q['correct'], mine = c['id'] == q['answer'];
          final color = right ? context.pal.success : mine ? bad : null;
          return Container(
            margin: const EdgeInsets.only(bottom: 7),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: color?.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12), border: Border.all(color: color ?? context.pal.border)),
            child: Row(children: [
              Expanded(child: Text(s.pick(c), style: TextStyle(fontWeight: FontWeight.w700, height: 1.5, color: color))),
              if (right || mine) Padding(padding: const EdgeInsetsDirectional.only(start: 8), child: Text(right ? s.t('exam.correct_answer') : s.t('exam.your_answer'), style: TextStyle(color: color, fontSize: 11.5, fontWeight: FontWeight.w800))),
            ]),
          );
        }(),
      ])),
    );
  }
}
