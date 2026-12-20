// Course learning page: duration card (start / end / remaining + red bar), lesson timeline with
// filling circles, and the final-exam card whose state comes from the server.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/app_state.dart';
import 'course.dart';
import 'exam.dart';
import 'farouq.dart';
import 'player.dart';

class LearnScreen extends StatefulWidget {
  const LearnScreen({super.key, required this.courseId, this.resumeLessonId});
  final String courseId;
  final String? resumeLessonId;
  @override
  State<LearnScreen> createState() => _LearnScreenState();
}

class _LearnScreenState extends State<LearnScreen> {
  Map<String, dynamic>? _d;
  Map<String, dynamic>? _exam;
  Object? _err;
  bool _resumed = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _load();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) { if (mounted) setState(() {}); });
  }

  @override
  void dispose() { _tick?.cancel(); super.dispose(); }

  String get _cacheKey => 'learn:${widget.courseId}';

  Future<void> _load() async {
    final app = AppState.I;
    final acc = app.token?.substring(0, 8) ?? '_';
    if (_d == null) { final c = await Api.getLocal(acc, _cacheKey); if (c is Map && mounted) setState(() => _d = c.cast<String, dynamic>()); }
    try {
      final r = await app.api.get('/api/v1/learn/${widget.courseId}');
      final d = (r as Map).cast<String, dynamic>();
      Api.putLocal(acc, _cacheKey, d);
      if (!mounted) return;
      setState(() { _d = d; _err = null; _exam = (d['exam'] as Map?)?.cast<String, dynamic>(); });
      if (!_resumed && widget.resumeLessonId != null) { _resumed = true; _openLesson(widget.resumeLessonId!); }
    } catch (e) {
      if (mounted) setState(() => _err = e);
    }
  }

  List<Map> get _lessons => [for (final s in ((_d?['sections'] as List?) ?? const [])) ...((s['lessons'] as List?) ?? const []).cast<Map>()];

  Future<void> _openLesson(String id) async {
    final ent = (_d?['entitlement'] as Map?) ?? const {};
    if (ent['state'] != 'active') { showToast(context, context.t('learn.expired_banner')); return; }
    await go(context, PlayerScreen(courseId: widget.courseId, lessons: _lessons, startLessonId: id));
    if (mounted) { _load(); AppState.I.refreshHome().catchError((_) {}); }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final s = context.s;
    final d = _d;
    if (d == null) {
      return Scaffold(appBar: ShuelaTopBar(title: s.pick(app.course(widget.courseId)?['title'])), body: _err != null ? StateView(kind: (_err is ApiException && (_err as ApiException).isOffline) ? StateKind.offline : StateKind.error, message: _err.toString(), actionLabel: s.t('common.retry'), onAction: _load) : const Center(child: CircularProgressIndicator()));
    }
    final course = (d['course'] as Map?) ?? const {};
    final ent = (d['entitlement'] as Map?) ?? const {};
    final active = ent['state'] == 'active';
    final sections = ((d['sections'] as List?) ?? const []).cast<Map>();
    var n = 0;
    return Scaffold(
      appBar: ShuelaTopBar(title: s.pick(course['title']), orgName: s.t('splash.org_name'), actions: [
        IconButton(tooltip: s.t('farouq.title'), onPressed: () => openFarouq(context, widget.courseId), icon: const Icon(Icons.chat_bubble_outline_rounded)),
      ]),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 60),
          children: [
            Reveal(child: _DurationCard(ent: ent)),
            if (!active) ...[
              const SizedBox(height: 14),
              Reveal(delayMs: 40, child: GlassCard(
                color: context.pal.notice.withValues(alpha: 0.08),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(s.t('learn.expired_banner'), style: context.tt.titleSmall?.copyWith(height: 1.6)),
                  const SizedBox(height: 12),
                  PrimaryButton(label: s.t('course.renew'), height: 48, onPressed: () async {
                    final c = app.course(widget.courseId);
                    if (c != null) await openCheckout(context, c, renew: true);
                    _load();
                  }),
                ]),
              )),
            ],
            const SizedBox(height: 18),
            for (final sec in sections) ...[
              Padding(padding: const EdgeInsets.fromLTRB(4, 10, 4, 10), child: Text(s.pick(sec['title']), style: context.tt.titleLarge?.copyWith(fontSize: 19))),
              for (final l in ((sec['lessons'] as List?) ?? const []).cast<Map>())
                Reveal(delayMs: 30 * (n++).clamp(0, 12), child: _LessonRow(lesson: l, last: false, enabled: active, onTap: () => _openLesson(l['id'] as String))),
            ],
            const SizedBox(height: 8),
            Reveal(delayMs: 100, child: _ExamCard(courseId: widget.courseId, exam: _exam, onChanged: _load)),
          ],
        ),
      ),
    );
  }
}

class _DurationCard extends StatelessWidget {
  const _DurationCard({required this.ent});
  final Map ent;
  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final s = context.s;
    final start = ent['startsAt'] as int?;
    final end = ent['endsAt'] as int?;
    if (start == null || end == null) return const SizedBox();
    final now = app.now;
    final frac = ((now - start) / (end - start)).clamp(0.0, 1.0);
    final rem = remaining(end, now);
    final remText = rem.days > 0 ? '${rem.days} ${s.t('learn.day')}' : rem.hours > 0 ? '${rem.hours} ${s.t('learn.hour')}' : '${rem.minutes} ${s.t('learn.minute')}';
    Widget col(String a, String b, {Color? color}) => Expanded(child: Column(children: [
          Text(a, style: TextStyle(color: context.pal.muted, fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(b, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: color)),
        ]));
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
      child: Column(children: [
        Row(children: [
          col(s.t('learn.start'), date(start, ar: s.ar)),
          Container(width: 1, height: 34, color: context.pal.border),
          col(s.t('learn.end'), date(end, ar: s.ar)),
          Container(width: 1, height: 34, color: context.pal.border),
          col(s.t('learn.remaining'), ent['state'] == 'active' ? remText : s.t('course.expired'), color: context.cs.primary),
        ]),
        const SizedBox(height: 16),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: TweenAnimationBuilder<double>(tween: Tween(begin: 0, end: frac), duration: const Duration(milliseconds: 1100), curve: Curves.easeOutCubic, builder: (_, v, _) => LinearProgressIndicator(value: v, minHeight: 7)),
        ),
      ]),
    );
  }
}

class _LessonRow extends StatelessWidget {
  const _LessonRow({required this.lesson, required this.last, required this.enabled, required this.onTap});
  final Map lesson;
  final bool last, enabled;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final done = lesson['done'] == true;
    final fill = ((lesson['fill'] as num?) ?? 0).toDouble();
    final pos = (lesson['position'] as int?) ?? 0;
    final started = pos > 5 && !done;
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 36,
          child: Column(children: [
            const SizedBox(height: 18),
            FillRing(fill: fill, done: done, size: 26),
            Expanded(child: Container(width: 2, margin: const EdgeInsets.symmetric(vertical: 4), color: done ? context.pal.success.withValues(alpha: 0.5) : context.cs.onSurface.withValues(alpha: 0.1))),
          ]),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: GlassCard(
              onTap: enabled ? onTap : null,
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s.pick(lesson['title']), style: context.tt.titleMedium?.copyWith(fontSize: 15.5)),
                  const SizedBox(height: 4),
                  Row(children: [
                    Icon(Icons.schedule_rounded, size: 14, color: context.pal.muted),
                    const SizedBox(width: 4),
                    Text(clock((lesson['durationSec'] as int?) ?? 0), style: TextStyle(color: context.pal.muted, fontSize: 12.5)),
                    if (lesson['saved'] == true) ...[const SizedBox(width: 10), Icon(Icons.bookmark_rounded, size: 15, color: context.cs.primary)],
                    if (((lesson['attachments'] as List?) ?? const []).isNotEmpty) ...[const SizedBox(width: 10), Icon(Icons.attach_file_rounded, size: 15, color: context.pal.muted)],
                  ]),
                ])),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(color: enabled ? context.cs.primary.withValues(alpha: started ? 1 : 0.1) : context.cs.onSurface.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(12)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(enabled ? Icons.play_arrow_rounded : Icons.lock_outline_rounded, size: 18, color: started ? Colors.white : (enabled ? context.cs.primary : context.pal.muted)),
                    const SizedBox(width: 2),
                    Text(started ? s.t('learn.resume') : s.t('learn.watch'), style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: started ? Colors.white : (enabled ? context.cs.primary : context.pal.muted))),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

class _ExamCard extends StatelessWidget {
  const _ExamCard({required this.courseId, required this.exam, required this.onChanged});
  final String courseId;
  final Map<String, dynamic>? exam;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final st = exam?['state'] as String? ?? 'locked';
    final locked = st == 'locked';
    final (IconData icon, String sub, String? btn) = switch (st) {
      'ready' => (Icons.quiz_rounded, s.t('learn.final_exam'), s.t('learn.start_exam')),
      'in_progress' => (Icons.edit_note_rounded, s.t('learn.final_exam'), s.t('learn.resume_exam')),
      'frozen' => (Icons.ac_unit_rounded, s.t('exam.frozen'), null),
      'awaiting_result' => (Icons.hourglass_top_rounded, s.t('learn.awaiting_result'), s.t('learn.view_result')),
      'passed' => (Icons.workspace_premium_rounded, s.t('exam.passed'), s.t('exam.view_certificate')),
      'failed_can_retake' => (Icons.replay_rounded, s.t('exam.failed'), s.t('exam.retake')),
      'failed_final' => (Icons.info_outline_rounded, s.t('exam.final_fail'), s.t('learn.view_result')),
      _ => (Icons.lock_rounded, exam?['reason'] == 'expired' ? s.t('learn.expired_banner') : s.t('learn.exam_locked'), null),
    };
    final red = context.cs.primary;
    return GlassCard(
      color: locked ? null : red.withValues(alpha: context.isDark ? 0.18 : 0.06),
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(width: 52, height: 52, decoration: BoxDecoration(color: locked ? context.cs.onSurface.withValues(alpha: 0.06) : red, borderRadius: BorderRadius.circular(16)), child: Icon(icon, color: locked ? context.pal.muted : Colors.white, size: 28)),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.t('learn.final_exam'), style: context.tt.titleLarge?.copyWith(fontSize: 19)),
            const SizedBox(height: 2),
            Text(sub, style: TextStyle(color: context.pal.muted, height: 1.5)),
          ])),
        ]),
        if (btn != null) ...[
          const SizedBox(height: 14),
          PrimaryButton(label: btn, height: 50, onPressed: () async {
            await openExamFlow(context, courseId, exam!);
            onChanged();
          }),
        ],
      ]),
    );
  }
}
