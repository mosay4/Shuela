// The download button of one lesson and the «whole course» control above the lessons.
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/downloads.dart';

/// Arrow → filling ring → green tick. A tap on the ring stops it; a tap on the tick offers to remove the copy.
class LessonDownloadButton extends StatelessWidget {
  const LessonDownloadButton({super.key, required this.courseId, required this.lessonId});
  final String courseId, lessonId;

  Future<void> _tap(BuildContext context, Saved st) async {
    final s = context.s;
    final d = Downloads.I;
    switch (st) {
      case Saved.none:
      case Saved.failed:
        d.add(courseId, [lessonId]);
        if (st == Saved.none) showToast(context, s.t('player.download_note'), icon: Icons.download_for_offline_rounded);
      case Saved.queued:
      case Saved.running:
        d.cancel([lessonId]);
      case Saved.done:
        if (await confirmDialog(context, title: s.t('player.downloaded'), message: s.t('player.download_remove'), confirm: s.t('common.delete'), cancel: s.t('common.cancel'), destructive: true)) d.remove(lessonId);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Downloads.I,
        builder: (context, _) {
          final s = context.s;
          final st = Downloads.I.state(lessonId);
          final failed = st == Saved.failed;
          return IconButton(
            tooltip: switch (st) { Saved.none => s.t('player.download'), Saved.failed => _why(s), Saved.done => s.t('player.downloaded'), _ => s.t('player.downloading') },
            onPressed: () { if (failed) showToast(context, _why(s)); _tap(context, st); },
            icon: switch (st) {
              Saved.done => Icon(Icons.download_done_rounded, color: context.pal.success),
              Saved.running || Saved.queued => SizedBox(width: 24, height: 24, child: Stack(alignment: Alignment.center, children: [
                  CircularProgressIndicator(value: st == Saved.queued ? 0 : Downloads.I.progress(lessonId).clamp(0.03, 1), strokeWidth: 2.6, backgroundColor: context.cs.primary.withValues(alpha: 0.15)),
                  Icon(Icons.stop_rounded, size: 13, color: context.cs.primary),
                ])),
              _ => Icon(failed ? Icons.downloading_rounded : Icons.file_download_outlined, color: failed ? context.pal.notice : null),
            },
          );
        },
      );
}

String _why(Strings s) { final e = Downloads.I.lastError; return e == 'space' ? s.t('player.no_space') : e ?? s.t('player.download_failed'); }

/// «تنزيل الدورة كاملة» → the overall progress → «محفوظة داخل التطبيق».
class CourseDownloadButton extends StatelessWidget {
  const CourseDownloadButton({super.key, required this.courseId, required this.lessonIds});
  final String courseId;
  final List<String> lessonIds;
  @override
  Widget build(BuildContext context) => lessonIds.isEmpty ? const SizedBox.shrink() : ListenableBuilder(
        listenable: Downloads.I,
        builder: (context, _) {
          final s = context.s;
          final d = Downloads.I;
          final states = [for (final id in lessonIds) d.state(id)];
          final done = states.where((x) => x == Saved.done).length;
          final running = states.any((x) => x == Saved.running || x == Saved.queued);
          final sum = [for (final id in lessonIds) d.state(id) == Saved.done ? 1.0 : d.state(id) == Saved.running ? d.progress(id) : 0.0].fold(0.0, (a, b) => a + b) / lessonIds.length;
          if (done == lessonIds.length) {
            return Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.download_done_rounded, size: 19, color: context.pal.success), const SizedBox(width: 6), Text(s.t('player.downloaded'), style: TextStyle(color: context.pal.success, fontWeight: FontWeight.w700, fontSize: 13))]);
          }
          return Pressable(
            radius: 14,
            onTap: () {
              if (running) { d.cancel(lessonIds); return; }
              d.add(courseId, lessonIds);
              showToast(context, s.t('player.download_note'), icon: Icons.download_for_offline_rounded);
            },
            child: Container(
              height: 38, padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(color: context.cs.primary.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(14)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (running) SizedBox(width: 18, height: 18, child: CircularProgressIndicator(value: sum.clamp(0.02, 1), strokeWidth: 2.4, backgroundColor: context.cs.primary.withValues(alpha: 0.15)))
                else Icon(Icons.download_for_offline_outlined, size: 20, color: context.cs.primary),
                const SizedBox(width: 7),
                Text(running ? '$done / ${lessonIds.length}' : s.t('learn.download_all'), style: TextStyle(color: context.cs.primary, fontWeight: FontWeight.w800, fontSize: 13)),
                if (running) Padding(padding: const EdgeInsetsDirectional.only(start: 6), child: Icon(Icons.close_rounded, size: 17, color: context.cs.primary)),
              ]),
            ),
          );
        },
      );
}
