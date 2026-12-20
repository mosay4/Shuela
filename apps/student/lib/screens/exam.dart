// Final exam: name confirmation → one question per page (answers autosaved) → review → submit →
// result hidden until the configured delay → pass (certificate) / fail (review + retake).
import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/app_state.dart';
import 'certificates.dart';

Future<void> openExamFlow(BuildContext context, String courseId, Map<String, dynamic> exam) async {
  final st = exam['state'] as String?;
  final app = AppState.I;
  final s = context.s;
  switch (st) {
    case 'in_progress':
      await go(context, ExamScreen(attemptId: exam['attemptId'] as String));
    case 'awaiting_result':
    case 'failed_final':
      await go(context, ResultScreen(attemptId: exam['attemptId'] as String));
    case 'passed':
      final code = exam['certificateCode'] as String?;
      if (code != null) { await go(context, CertificateScreen(code: code)); } else { await go(context, ResultScreen(attemptId: exam['attemptId'] as String)); }
    case 'failed_can_retake':
      final ok = await confirmDialog(context, title: s.t('exam.retake'), message: s.t('exam.retake_confirm'), confirm: s.t('exam.retake'), cancel: s.t('common.cancel'));
      if (ok && context.mounted) await _start(context, courseId);
    case 'ready':
      final name = (app.me?['fullName'] as String?) ?? '';
      final ok = app.me?['nameConfirmed'] == true || await _confirmName(context, name);
      if (ok && context.mounted) await _start(context, courseId);
  }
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
  final _pc = PageController();
  int _page = 0;
  Timer? _save;
  bool _submitting = false;
  Object? _err;

  @override
  void initState() {
    super.initState();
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
    // Gentle auto-advance after choosing.
    Future.delayed(const Duration(milliseconds: 380), () {
      if (mounted && _page < _qs.length - 1 && _pc.hasClients) _pc.nextPage(duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic);
    });
  }

  Future<void> _persist() async {
    try { await AppState.I.api.put('/api/v1/attempts/${widget.attemptId}/answers', {'answers': _answers}); } catch (_) {/* kept locally and sent with submit */}
  }

  @override
  void dispose() { _save?.cancel(); _persist(); super.dispose(); }

  Future<void> _submit() async {
    final s = context.s;
    final missing = _qs.length - _answers.length;
    final ok = await confirmDialog(context, title: s.t('exam.submit'), message: '${missing > 0 ? '${s.t('exam.unanswered_warn')} ($missing)\n' : ''}${s.t('exam.submit_confirm')}', confirm: s.t('exam.submit'), cancel: s.t('common.cancel'));
    if (!ok) return;
    setState(() => _submitting = true);
    try {
      await AppState.I.api.post('/api/v1/attempts/${widget.attemptId}/submit', {'answers': _answers});
      if (!mounted) return;
      Sounds.play(Tone.success);
      Navigator.of(context).pushReplacement(shuelaRoute(ResultScreen(attemptId: widget.attemptId, justSubmitted: true)));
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
              onTap: () { Navigator.pop(ctx); _pc.animateToPage(i, duration: const Duration(milliseconds: 420), curve: Curves.easeOutCubic); },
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
    if (_a == null) return Scaffold(appBar: ShuelaTopBar(title: s.t('exam.title')), body: _err != null ? StateView(kind: StateKind.error, message: _err.toString(), actionLabel: s.t('common.retry'), onAction: _load) : const Center(child: CircularProgressIndicator()));
    final qs = _qs;
    return Scaffold(
      appBar: ShuelaTopBar(title: s.t('exam.title'), actions: [TextButton(onPressed: _review, child: Text(s.t('exam.review')))]),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
          child: Column(children: [
            Row(children: [
              Text('${s.t('exam.question')} ${_page + 1} ${s.t('exam.of')} ${qs.length}', style: context.tt.titleSmall),
              const Spacer(),
              Text('${s.t('exam.answered')} ${_answers.length}', style: TextStyle(color: context.pal.muted, fontWeight: FontWeight.w600)),
            ]),
            const SizedBox(height: 8),
            ClipRRect(borderRadius: BorderRadius.circular(6), child: TweenAnimationBuilder<double>(tween: Tween(end: qs.isEmpty ? 0 : (_page + 1) / qs.length), duration: const Duration(milliseconds: 400), curve: Curves.easeOutCubic, builder: (_, v, _) => LinearProgressIndicator(value: v, minHeight: 6))),
          ]),
        ),
        Expanded(
          child: PageView.builder(
            controller: _pc,
            itemCount: qs.length,
            onPageChanged: (i) => setState(() => _page = i),
            itemBuilder: (context, i) {
              final q = qs[i];
              final chosen = _answers[q['id']];
              final choices = ((q['choices'] as List?) ?? const []).cast<Map>();
              return ListView(padding: const EdgeInsets.fromLTRB(20, 12, 20, 20), children: [
                Reveal(child: GlassCard(padding: const EdgeInsets.all(20), child: Text(s.pick(q['text']), style: context.tt.titleLarge?.copyWith(fontSize: 20, height: 1.6)))),
                const SizedBox(height: 18),
                for (var j = 0; j < choices.length; j++)
                  Reveal(
                    delayMs: 50 * (j + 1),
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Pressable(
                        onTap: () => _choose(q['id'] as String, choices[j]['id'] as String),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 240),
                          curve: Curves.easeOutCubic,
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: chosen == choices[j]['id'] ? context.cs.primary : context.pal.card,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: chosen == choices[j]['id'] ? context.cs.primary : context.pal.border),
                            boxShadow: chosen == choices[j]['id'] ? [BoxShadow(color: context.cs.primary.withValues(alpha: 0.25), blurRadius: 16, offset: const Offset(0, 6))] : [],
                          ),
                          child: Row(children: [
                            AnimatedContainer(duration: const Duration(milliseconds: 240), width: 30, height: 30, alignment: Alignment.center, decoration: BoxDecoration(shape: BoxShape.circle, color: chosen == choices[j]['id'] ? Colors.white : context.pal.field), child: q['kind'] == 'tf' ? Icon(choices[j]['id'] == 't' ? Icons.check_rounded : Icons.close_rounded, size: 18, color: chosen == choices[j]['id'] ? context.cs.primary : context.pal.muted) : Text((s.ar ? const ['أ', 'ب', 'ج', 'د', 'هـ', 'و'] : const ['A', 'B', 'C', 'D', 'E', 'F'])[j % 6], style: TextStyle(fontWeight: FontWeight.w800, color: chosen == choices[j]['id'] ? context.cs.primary : context.pal.muted))),
                            const SizedBox(width: 14),
                            Expanded(child: Text(s.pick(choices[j]), style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: chosen == choices[j]['id'] ? Colors.white : null))),
                          ]),
                        ),
                      ),
                    ),
                  ),
              ]);
            },
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 14),
            child: Row(children: [
              Expanded(child: SoftButton(label: s.t('common.back'), height: 52, onPressed: _page > 0 ? () => _pc.previousPage(duration: const Duration(milliseconds: 380), curve: Curves.easeOutCubic) : null)),
              const SizedBox(width: 10),
              Expanded(child: _page == qs.length - 1
                  ? PrimaryButton(label: s.t('exam.submit'), height: 52, loading: _submitting, onPressed: _submit)
                  : PrimaryButton(label: s.t('player.next'), height: 52, onPressed: () => _pc.nextPage(duration: const Duration(milliseconds: 380), curve: Curves.easeOutCubic))),
            ]),
          ),
        ),
      ]),
    );
  }
}

class ResultScreen extends StatefulWidget {
  const ResultScreen({super.key, required this.attemptId, this.justSubmitted = false});
  final String attemptId;
  final bool justSubmitted;
  @override
  State<ResultScreen> createState() => _ResultScreenState();
}

class _ResultScreenState extends State<ResultScreen> {
  Map<String, dynamic>? _r;
  Object? _err;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _load();
    _t = Timer.periodic(const Duration(seconds: 1), (_) { if (mounted && _r?['published'] == false) setState(() {}); });
  }

  @override
  void dispose() { _t?.cancel(); super.dispose(); }

  Future<void> _load() async {
    try {
      final r = await AppState.I.api.get('/api/v1/attempts/${widget.attemptId}/result');
      if (!mounted) return;
      setState(() { _r = (r as Map).cast<String, dynamic>(); _err = null; });
      if (r['published'] == true && r['passed'] == true) Sounds.play(Tone.success);
    } catch (e) { if (mounted) setState(() => _err = e); }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final r = _r;
    Widget body;
    if (r == null) {
      body = _err != null ? StateView(kind: StateKind.error, message: _err.toString(), actionLabel: s.t('common.retry'), onAction: _load) : const Center(child: CircularProgressIndicator());
    } else if (r['published'] != true) {
      final at = r['availableAt'] as int?;
      final rem = at == null ? null : Duration(milliseconds: math.max(0, at - AppState.I.now));
      if (rem != null && rem == Duration.zero) { Future.microtask(_load); }
      body = Center(child: Padding(padding: const EdgeInsets.all(28), child: Column(mainAxisSize: MainAxisSize.min, children: [
        const _Pulse(child: Icon(Icons.hourglass_top_rounded, size: 52)),
        const SizedBox(height: 18),
        Text(widget.justSubmitted ? s.t('exam.submitted') : s.t('exam.awaiting'), textAlign: TextAlign.center, style: context.tt.titleMedium?.copyWith(height: 1.7)),
        if (rem != null) ...[
          const SizedBox(height: 18),
          Directionality(textDirection: TextDirection.ltr, child: Text('${rem.inHours.toString().padLeft(2, '0')}:${(rem.inMinutes % 60).toString().padLeft(2, '0')}:${(rem.inSeconds % 60).toString().padLeft(2, '0')}', style: TextStyle(fontSize: 40, fontWeight: FontWeight.w800, color: context.cs.primary, fontFeatures: const [FontFeature.tabularFigures()]))),
        ],
      ])));
    } else {
      final passed = r['passed'] == true;
      final review = ((r['review'] as List?) ?? const []).cast<Map>();
      body = ListView(padding: const EdgeInsets.fromLTRB(20, 10, 20, 40), children: [
        Reveal(child: Center(child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1), duration: const Duration(milliseconds: 900), curve: Curves.elasticOut,
          builder: (_, v, child) => Transform.scale(scale: v, child: child),
          child: Container(width: 120, height: 120, decoration: BoxDecoration(shape: BoxShape.circle, color: (passed ? context.pal.success : context.pal.muted).withValues(alpha: 0.12)), child: Center(child: passed ? const FlameLogo(height: 64) : Icon(Icons.sentiment_neutral_rounded, size: 56, color: context.pal.muted))),
        ))),
        const SizedBox(height: 18),
        Text(passed ? s.t('exam.passed') : (r['finalFail'] == true ? s.t('exam.final_fail') : s.t('exam.failed')), textAlign: TextAlign.center, style: context.tt.titleLarge?.copyWith(height: 1.6)),
        const SizedBox(height: 14),
        Center(child: GlassCard(padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16), child: Column(children: [
          Text(s.t('exam.your_score'), style: TextStyle(color: context.pal.muted)),
          CountUp(value: (r['scorePct'] as num?) ?? 0, format: (n) => '${n.round()}%', style: TextStyle(fontSize: 44, fontWeight: FontWeight.w800, color: passed ? context.pal.success : context.cs.onSurface)),
          Text('${r['correct']} / ${r['total']}', style: TextStyle(color: context.pal.muted, fontWeight: FontWeight.w700)),
        ]))),
        const SizedBox(height: 20),
        if (passed && r['certificateCode'] != null) PrimaryButton(label: s.t('exam.view_certificate'), icon: Icons.workspace_premium_rounded, onPressed: () => Navigator.of(context).pushReplacement(shuelaRoute(CertificateScreen(code: r['certificateCode'] as String)))),
        if (r['canRetake'] == true) PrimaryButton(label: s.t('exam.retake'), icon: Icons.replay_rounded, onPressed: () => Navigator.maybePop(context)),
        if (review.isNotEmpty) ...[
          SectionTitle(s.t('exam.review'), padding: const EdgeInsets.only(top: 24, bottom: 10)),
          for (var i = 0; i < review.length; i++) _ReviewItem(n: i + 1, q: review[i]),
        ],
      ]);
    }
    return Scaffold(appBar: ShuelaTopBar(title: s.t('exam.title')), body: AnimatedSwitcher(duration: const Duration(milliseconds: 400), child: KeyedSubtree(key: ValueKey(r?['published']), child: body)));
  }
}

class _ReviewItem extends StatelessWidget {
  const _ReviewItem({required this.n, required this.q});
  final int n;
  final Map q;
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final choices = ((q['choices'] as List?) ?? const []).cast<Map>();
    String label(String? id) => id == null ? '—' : s.pick(choices.firstWhere((c) => c['id'] == id, orElse: () => const {}));
    final ok = q['answer'] == q['correct'];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(ok ? Icons.check_circle_rounded : Icons.cancel_rounded, color: ok ? context.pal.success : context.pal.notice, size: 22),
          const SizedBox(width: 10),
          Expanded(child: Text('$n. ${s.pick(q['text'])}', style: context.tt.titleSmall?.copyWith(height: 1.6))),
        ]),
        const SizedBox(height: 8),
        Text('${s.t('exam.your_answer')}: ${label(q['answer'] as String?)}', style: TextStyle(color: ok ? context.pal.success : context.pal.notice, fontWeight: FontWeight.w700)),
        if (!ok) Text('${s.t('exam.correct_answer')}: ${label(q['correct'] as String?)}', style: TextStyle(color: context.pal.success, fontWeight: FontWeight.w700)),
      ])),
    );
  }
}

class _Pulse extends StatefulWidget {
  const _Pulse({required this.child});
  final Widget child;
  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600))..repeat(reverse: true);
  @override
  void dispose() { _c.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => AnimatedBuilder(animation: _c, builder: (_, child) => Container(
        width: 110, height: 110,
        decoration: BoxDecoration(shape: BoxShape.circle, color: context.cs.primary.withValues(alpha: 0.08 + 0.06 * _c.value), boxShadow: [BoxShadow(color: context.cs.primary.withValues(alpha: 0.15 * _c.value), blurRadius: 30 * _c.value + 10)]),
        child: IconTheme(data: IconThemeData(color: context.cs.primary), child: Center(child: child)),
      ), child: widget.child);
}
