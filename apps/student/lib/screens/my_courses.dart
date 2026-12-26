// «دوراتي»: subscribed courses with their picture and the days left, from green to red.
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/app_state.dart';
import 'checkout.dart';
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
    return DotsRefresh(
      onRefresh: () => app.refreshHome(),
      child: CustomScrollView(physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()), slivers: [
        SliverToBoxAdapter(child: ShuelaTopBar(title: s.t('learn.title'), showBack: false)),
        if (subs.isEmpty)
          SliverFillRemaining(hasScrollBody: false, child: StateView(kind: StateKind.empty, message: s.t('learn.empty'), actionLabel: s.t('learn.browse'), onAction: () => Shell.open(Shell.home)))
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
                return Reveal(
                  delayMs: 50 * i,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: GlassCard(
                      padding: EdgeInsets.zero, radius: 24,
                      color: context.isDark ? null : Colors.white,
                      onTap: () => go(context, LearnScreen(courseId: c['id'] as String)),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        AspectRatio(aspectRatio: 2.1, child: CourseCover(course: c, w: 960)),
                        Padding(padding: const EdgeInsets.fromLTRB(16, 13, 16, 16), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Text(s.pick(c['title']), maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.titleMedium?.copyWith(fontSize: 17, fontWeight: FontWeight.w800, height: 1.4)),
                          const SizedBox(height: 12),
                          SubscriptionMeter(sub: sub),
                          const SizedBox(height: 14),
                          PrimaryButton(label: active ? s.t('learn.enter') : s.t('course.renew'), height: 46, icon: active ? Icons.play_arrow_rounded : Icons.refresh_rounded, onPressed: () async {
                            if (active) { await go(context, LearnScreen(courseId: c['id'] as String)); } else { await openCheckout(context, c, renew: true); }
                          }),
                        ])),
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

/// Days left: full and green at the start (about a month), then yellow, orange, and red near the end.
class SubscriptionMeter extends StatelessWidget {
  const SubscriptionMeter({super.key, required this.sub});
  final Map sub;

  static Color colorAt(double left, bool dark) {
    const stops = [(0.0, Color(0xFFD3261B)), (0.2, Color(0xFFE8622A)), (0.45, Color(0xFFEBAE1F)), (0.7, Color(0xFF7DB83A)), (1.0, Color(0xFF1E9E55))];
    var c = stops.last.$2;
    for (var i = 0; i < stops.length - 1; i++) {
      if (left <= stops[i + 1].$1) { c = Color.lerp(stops[i].$2, stops[i + 1].$2, (left - stops[i].$1) / (stops[i + 1].$1 - stops[i].$1))!; break; }
    }
    return dark ? Color.lerp(c, Colors.white, 0.14)! : c;
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final now = context.app.now;
    final end = sub['endsAt'] as int?, start = sub['startsAt'] as int?;
    final active = sub['state'] == 'active' && end != null;
    // The colour follows the real days left (30 = green), the length follows the whole subscription.
    final days = active ? (end - now) / 86400000 : 0.0;
    final span = start != null && end != null && end > start ? (end - start) / 86400000 : 30.0;
    final part = active ? (days / span).clamp(0.02, 1.0) : 0.0;
    final color = colorAt((days / (span < 30 ? span : 30)).clamp(0.0, 1.0), context.isDark);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Icon(active ? Icons.schedule_rounded : Icons.lock_clock_rounded, size: 18, color: color),
        const SizedBox(width: 7),
        Expanded(child: Text(active ? s.t('learn.days_left') : s.t('course.expired'), style: TextStyle(color: context.pal.muted, fontWeight: FontWeight.w600, fontSize: 13.5))),
        if (active) Text(timeLeft(end, now, ar: s.ar), style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 16)),
      ]),
      const SizedBox(height: 8),
      ClipRRect(borderRadius: BorderRadius.circular(6), child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: part), duration: const Duration(milliseconds: 1000), curve: Curves.easeOutCubic,
        builder: (_, v, _) => LinearProgressIndicator(value: v, minHeight: 9, color: color, backgroundColor: color.withValues(alpha: 0.15)),
      )),
    ]);
  }
}
