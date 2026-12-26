// Study plan: the course's banner with its title, the lessons as a timeline with a picture
// and a short text each, and the final-exam card whose state comes from the server.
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

  @override
  void initState() {
    super.initState();
    AppState.I.liveTick.addListener(_load);
    _load();
  }

  @override
  void dispose() { AppState.I.liveTick.removeListener(_load); super.dispose(); }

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
      final next = _next;
      if (next != null && (d['entitlement'] as Map?)?['state'] == 'active' && _lessons.any((l) => l['id'] == next && l['hasVideo'] == true) && Downloads.I.state(next) != Saved.done) app.prepareLesson(next);
      fetchPictures([for (final l in _lessons) if (l['thumb'] != null) app.media(l['thumb'] as String, w: 480)]);
      if (!_resumed && widget.resumeLessonId != null) { _resumed = true; _openLesson(widget.resumeLessonId!); }
    } catch (e) {
      if (mounted) setState(() => _err = e);
    }
  }

  List<Map> get _lessons => [for (final s in ((_d?['sections'] as List?) ?? const [])) ...((s['lessons'] as List?) ?? const []).cast<Map>()];

  /// Where the student stopped, otherwise the first lesson with a video.
  String? get _next {
    final all = _lessons, last = (_d?['lastWatch'] as Map?)?['lessonId'];
    for (final l in all) { if (l['id'] == last && l['hasVideo'] == true) return last as String; }
    for (final l in all) { if (l['hasVideo'] == true && l['done'] != true) return l['id'] as String; }
    for (final l in all) { if (l['hasVideo'] == true) return l['id'] as String; }
    return all.isEmpty ? null : all.first['id'] as String;
  }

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
      appBar: ShuelaTopBar(title: s.t('nav.my_courses')),
      body: DotsRefresh(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 60),
          children: [
            _CourseBanner(course: {...?app.course(widget.courseId), ...course}, lessons: _lessons.length, started: d['lastWatch'] != null, onPlay: active && _next != null ? () => _openLesson(_next!) : null),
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

/// The course's own banner: picture, title over it, and one button that continues where the student stopped.
class _CourseBanner extends StatelessWidget {
  const _CourseBanner({required this.course, required this.lessons, required this.started, required this.onPlay});
  final Map course;
  final int lessons;
  final bool started;
  final VoidCallback? onPlay;
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return ClipRRect(
      borderRadius: BorderRadius.circular(26),
      child: AspectRatio(aspectRatio: 1.35, child: Stack(fit: StackFit.expand, children: [
        CourseCover(course: course, w: 960),
        const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x14000000), Color(0x33000000), Color(0xE6100001)], stops: [0, 0.42, 1]))),
        Padding(padding: const EdgeInsets.all(18), child: Column(mainAxisAlignment: MainAxisAlignment.end, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(s.pick(course['title']), maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 25, fontWeight: FontWeight.w800, height: 1.4, shadows: [Shadow(color: Color(0x99000000), blurRadius: 12)])),
          const SizedBox(height: 12),
          Row(children: [
            if (onPlay != null) Pressable(onTap: onPlay, radius: 16, child: Container(
              height: 46, padding: const EdgeInsetsDirectional.fromSTEB(14, 0, 20, 0),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.play_arrow_rounded, color: kFlameRed, size: 27), const SizedBox(width: 6),
                Text(s.t(started ? 'learn.enter' : 'learn.start'), style: const TextStyle(color: kFlameRed, fontWeight: FontWeight.w800, fontSize: 15.5)),
              ]),
            )),
            const Spacer(),
            const Icon(Icons.play_lesson_outlined, color: Colors.white, size: 19), const SizedBox(width: 6),
            Text(lessonsText(lessons, ar: s.ar), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
          ]),
        ])),
      ])),
    );
  }
}

/// A lesson's picture, or the course cover when it has none.
class LessonPicture extends StatelessWidget {
  const LessonPicture({super.key, required this.lesson, required this.courseId});
  final Map lesson;
  final String courseId;
  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final cover = CourseCover(course: app.course(courseId) ?? const {});
    final thumb = lesson['thumb'] as String?;
    return thumb == null ? cover : NetPicture(app.media(thumb, w: 480), fallback: cover);
  }
}

/// Picture of a lesson with its length in the corner; falls back to the course cover.
class LessonThumb extends StatelessWidget {
  const LessonThumb({super.key, required this.lesson, required this.courseId, this.width = 104, this.wide = false});
  /// 16:9 as in the player's list; otherwise a little taller.
  final bool wide;
  final Map lesson;
  final String courseId;
  final double width;
  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: SizedBox(width: width, height: width * 9 / 16 * (wide ? 1 : 1.24), child: Stack(fit: StackFit.expand, children: [
        LessonPicture(lesson: lesson, courseId: courseId),
        if (((lesson['durationSec'] as int?) ?? 0) > 0) PositionedDirectional(bottom: 5, end: 5, child: Container(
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
                  if (lesson['hasVideo'] != true) ...[const SizedBox(height: 3), Text(s.t('learn.video_soon'), style: TextStyle(color: context.pal.notice, fontSize: 12.5, height: 1.5, fontWeight: FontWeight.w600))]
                  else if (short.isNotEmpty) ...[const SizedBox(height: 3), Text(short, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.pal.muted, fontSize: 12.5, height: 1.5))],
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
