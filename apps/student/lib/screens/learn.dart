// Study plan: days left with one progress line (no dates), the lessons as a timeline with a picture
// and a short text each, and the final-exam card whose state comes from the server.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/app_state.dart';
import '../core/downloads.dart';
import 'checkout.dart';
import 'download_ui.dart';
import 'exam.dart';
import 'home.dart';
import 'player.dart';
import 'reviews.dart';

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
      return Scaffold(appBar: ShuelaTopBar(title: s.pick(app.course(widget.courseId)?['title'])), body: _err != null ? StateView(kind: (_err is ApiException && (_err as ApiException).isOffline) ? StateKind.offline : StateKind.error, message: _err.toString(), actionLabel: s.t('common.retry'), onAction: _load) : const Center(child: LoadingDots()));
    }
    final course = (d['course'] as Map?) ?? const {};
    final ent = (d['entitlement'] as Map?) ?? const {};
    final active = ent['state'] == 'active';
    final sections = ((d['sections'] as List?) ?? const []).cast<Map>();
    var n = 0;
    return Scaffold(
      appBar: ShuelaTopBar(title: s.pick(course['title'])),
      body: DotsRefresh(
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
            Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 10), child: Row(children: [
              Expanded(child: Text(s.t('learn.course_lessons'), style: context.tt.titleLarge?.copyWith(fontSize: 19))),
              if (active && app.visible('player.download_btn')) CourseDownloadButton(courseId: widget.courseId, lessonIds: [for (final l in _lessons) if (l['hasVideo'] == true) l['id'] as String]),
            ])),
            for (final sec in sections) ...[
              if (sections.length > 1) Padding(padding: const EdgeInsets.fromLTRB(4, 4, 4, 10), child: Text(s.pick(sec['title']), style: TextStyle(color: context.cs.primary, fontWeight: FontWeight.w800, fontSize: 15))),
              for (final l in ((sec['lessons'] as List?) ?? const []).cast<Map>())
                Reveal(delayMs: 30 * n.clamp(0, 12), child: _LessonRow(lesson: l, first: n == 0, last: ++n == _lessons.length, enabled: active, courseId: widget.courseId, onTap: () => _openLesson(l['id'] as String))),
            ],
            const SizedBox(height: 8),
            Reveal(delayMs: 100, child: _ExamCard(courseId: widget.courseId, exam: _exam, onChanged: _load)),
            if (app.visible('course.reviews')) ...[
              const SizedBox(height: 14),
              Reveal(delayMs: 140, child: ReviewComposer(courseId: widget.courseId, mine: d['myReview'] as Map?, allowed: active || d['myReview'] != null, title: s.t('learn.rate_title'), onSent: _load)),
            ],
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
    // The line empties as the days pass, matching the number beside it.
    final left = ((end - now) / (end - start)).clamp(0.0, 1.0);
    return GlassCard(
      color: context.isDark ? null : Colors.white,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      child: Column(children: [
        Row(children: [
          Expanded(child: Text(s.t('learn.left_of_sub'), style: context.tt.titleMedium)),
          Text(ent['state'] == 'active' ? timeLeft(end, now, ar: s.ar) : s.t('course.expired'), style: TextStyle(color: context.cs.primary, fontWeight: FontWeight.w800, fontSize: 19)),
        ]),
        const SizedBox(height: 14),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: TweenAnimationBuilder<double>(tween: Tween(begin: 0, end: left), duration: const Duration(milliseconds: 1100), curve: Curves.easeOutCubic, builder: (_, v, _) => LinearProgressIndicator(value: v, minHeight: 7)),
        ),
      ]),
    );
  }
}

/// Picture of a lesson with its length in the corner; falls back to the course cover.
class LessonThumb extends StatelessWidget {
  const LessonThumb({super.key, required this.lesson, required this.courseId, this.width = 104});
  final Map lesson;
  final String courseId;
  final double width;
  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final cover = CourseCover(course: app.course(courseId) ?? const {});
    final thumb = lesson['thumb'] as String?;
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(width: width, height: width * 0.7, child: Stack(fit: StackFit.expand, children: [
        if (thumb == null) cover else Image.network(app.media(thumb), fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, _, _) => cover),
        PositionedDirectional(bottom: 5, start: 5, child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          decoration: BoxDecoration(color: const Color(0xCC000000), borderRadius: BorderRadius.circular(7)),
          child: Text(clock((lesson['durationSec'] as int?) ?? 0), style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
        )),
      ])),
    );
  }
}

class _LessonRow extends StatelessWidget {
  const _LessonRow({required this.lesson, required this.first, required this.last, required this.enabled, required this.courseId, required this.onTap});
  final Map lesson;
  final bool first, last, enabled;
  final String courseId;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final done = lesson['done'] == true;
    final line = context.cs.onSurface.withValues(alpha: 0.12);
    final short = s.pick(lesson['short']);
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(width: 32, child: Column(children: [
          Expanded(child: Container(width: 2, color: first ? Colors.transparent : line)),
          AnimatedContainer(
            duration: const Duration(milliseconds: 300),
            width: 25, height: 25,
            decoration: BoxDecoration(shape: BoxShape.circle, color: done ? context.pal.success : Colors.transparent, border: Border.all(color: done ? context.pal.success : context.cs.onSurface.withValues(alpha: 0.28), width: 1.8)),
            child: done ? const Icon(Icons.check_rounded, color: Colors.white, size: 16) : null,
          ),
          Expanded(child: Container(width: 2, color: last ? Colors.transparent : line)),
        ])),
        const SizedBox(width: 8),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: GlassCard(
              onTap: enabled ? onTap : null,
              color: context.isDark ? null : Colors.white,
              padding: const EdgeInsets.all(10),
              child: Row(children: [
                Opacity(opacity: enabled ? 1 : 0.55, child: LessonThumb(lesson: lesson, courseId: courseId)),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s.pick(lesson['title']), maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.titleMedium?.copyWith(fontSize: 15.5, height: 1.4)),
                  if (short.isNotEmpty) ...[const SizedBox(height: 3), Text(short, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.pal.muted, fontSize: 12.5, height: 1.5))],
                ])),
                if (!enabled) Icon(Icons.lock_outline_rounded, size: 18, color: context.pal.muted)
                else ListenableBuilder(listenable: Downloads.I, builder: (context, _) => Downloads.I.state(lesson['id'] as String) == Saved.done ? Icon(Icons.download_done_rounded, size: 18, color: context.pal.success) : const SizedBox.shrink()),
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
      'ready' => (Icons.workspace_premium_rounded, s.t('learn.exam_ready'), s.t('learn.start_exam')),
      'in_progress' => (Icons.edit_note_rounded, s.t('learn.exam_running'), s.t('learn.resume_exam')),
      'frozen' => (Icons.ac_unit_rounded, s.t('exam.frozen'), null),
      'awaiting_result' => (Icons.check_circle_rounded, s.t('learn.awaiting_result'), null),
      'passed' => (Icons.workspace_premium_rounded, s.t('exam.passed'), s.t('learn.view_result')),
      'failed_can_retake' => (Icons.replay_rounded, s.t('exam.failed'), s.t('learn.view_result')),
      'failed_final' => (Icons.info_outline_rounded, s.t('exam.final_fail'), s.t('learn.view_result')),
      _ => (Icons.workspace_premium_outlined, exam?['reason'] == 'expired' ? s.t('learn.expired_banner') : s.t('learn.exam_locked'), null),
    };
    final red = context.cs.primary;
    return GlassCard(
      color: context.isDark ? null : Colors.white,
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(width: 52, height: 52, decoration: BoxDecoration(color: st == 'awaiting_result' ? context.pal.success : locked ? red.withValues(alpha: 0.09) : red, shape: BoxShape.circle), child: Icon(icon, color: locked ? red : Colors.white, size: 28)),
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
        if (st == 'failed_can_retake') ...[
          const SizedBox(height: 9),
          SoftButton(label: s.t('exam.retake'), height: 48, leading: const Icon(Icons.replay_rounded), onPressed: () async { await retakeExam(context, courseId); onChanged(); }),
        ],
      ]),
    );
  }
}
