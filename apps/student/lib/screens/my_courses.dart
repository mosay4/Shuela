// «دوراتي»: subscribed courses with visual progress (no numbers), remaining time and state.
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/app_state.dart';
import 'home.dart';
import 'learn.dart';
import 'shell.dart';

class MyCoursesScreen extends StatelessWidget {
  const MyCoursesScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final s = context.s;
    final subs = ((app.home?['subscriptions'] as List?) ?? const []).cast<Map>();
    return RefreshIndicator(
      onRefresh: () => app.refreshHome(),
      child: CustomScrollView(physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()), slivers: [
        SliverToBoxAdapter(child: ShuelaTopBar(title: s.t('learn.title'), showBack: false)),
        if (subs.isEmpty)
          SliverFillRemaining(hasScrollBody: false, child: StateView(kind: StateKind.empty, message: s.t('learn.empty'), actionLabel: s.t('learn.browse'), onAction: () => ShellController.of(context)?.selectTab(0)))
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 120),
            sliver: SliverList.builder(
              itemCount: subs.length,
              itemBuilder: (context, i) {
                final sub = subs[i];
                final c = app.course(sub['courseId'] as String);
                if (c == null) return const SizedBox();
                final active = sub['state'] == 'active';
                final rem = remaining(sub['endsAt'] as int, app.now);
                return Reveal(
                  delayMs: 50 * i,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: GlassCard(
                      padding: const EdgeInsets.all(12),
                      onTap: () => go(context, LearnScreen(courseId: c['id'] as String)),
                      child: Row(children: [
                        ClipRRect(borderRadius: BorderRadius.circular(16), child: SizedBox(width: 108, height: 80, child: CourseCover(course: c))),
                        const SizedBox(width: 14),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(s.pick(c['title']), maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.titleMedium),
                          const SizedBox(height: 6),
                          Text(active ? '${s.t('learn.remaining')}: ${rem.days > 0 ? '${rem.days} ${s.t('learn.day')}' : '${rem.hours} ${s.t('learn.hour')}'}' : s.t('course.expired'),
                            style: TextStyle(color: active ? context.pal.muted : context.pal.notice, fontSize: 13, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 10),
                          ClipRRect(borderRadius: BorderRadius.circular(5), child: TweenAnimationBuilder<double>(tween: Tween(begin: 0, end: ((sub['fill'] as num?) ?? 0).toDouble()), duration: const Duration(milliseconds: 900), curve: Curves.easeOutCubic, builder: (_, v, _) => LinearProgressIndicator(value: v, minHeight: 6, color: context.pal.success))),
                        ])),
                        const SizedBox(width: 6),
                        Icon(Icons.chevron_right_rounded, color: context.pal.muted),
                      ]),
                    ),
                  ),
                );
              },
            ),
          ),
      ]),
    );
  }
}
