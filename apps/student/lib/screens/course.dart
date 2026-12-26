// Course details: cover, trainer, description, curriculum, and reviews with an inline composer.
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/app_state.dart';
import 'checkout.dart';
import 'home.dart';
import 'learn.dart';
import 'pages.dart';
import 'reviews.dart';

class CourseScreen extends StatefulWidget {
  const CourseScreen({super.key, required this.courseId});
  final String courseId;
  @override
  State<CourseScreen> createState() => _CourseScreenState();
}

class _CourseScreenState extends State<CourseScreen> {
  Map<String, dynamic>? _d;
  Object? _err;

  @override
  void initState() { super.initState(); AppState.I.liveTick.addListener(_load); _load(); }
  @override
  void dispose() { AppState.I.liveTick.removeListener(_load); super.dispose(); }

  Future<void> _load() async {
    if (_err != null) setState(() => _err = null);
    try {
      final r = await AppState.I.api.get('/api/v1/courses/${widget.courseId}');
      if (mounted) setState(() => _d = (r as Map).cast<String, dynamic>());
    } catch (e) {
      if (mounted) setState(() => _err = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final s = context.s;
    final summary = app.course(widget.courseId);
    final d = _d ?? summary;
    if (d == null) {
      return Scaffold(appBar: const ShuelaTopBar(title: ''), body: _err != null ? StateView(kind: StateKind.error, message: _err.toString(), actionLabel: s.t('common.retry'), onAction: _load) : const Center(child: LoadingDots()));
    }
    final personal = (d['personal'] as Map?) ?? const {};
    final state = (personal['state'] as String?) ?? (app.subscription(widget.courseId)?['state'] as String?);
    final order = app.openOrder(widget.courseId);
    final price = displayPrice(d);
    final sections = ((d['sections'] as List?) ?? const []).cast<Map>();
    final outcomes = ((d['outcomes'] as List?) ?? const []).cast<dynamic>();
    final features = ((d['features'] as List?) ?? const []).cast<dynamic>();
    final reviews = ((d['reviews'] as List?) ?? const []).cast<Map>();
    final instructor = d['instructor'] as Map?;
    final rating = (d['rating'] as Map?) ?? const {};

    Widget cta() {
      if (state == 'active') return PrimaryButton(label: s.t('course.open_course'), icon: Icons.play_arrow_rounded, onPressed: () => Navigator.of(context).pushReplacement(shuelaRoute(LearnScreen(courseId: widget.courseId))));
      if (state == 'expired') return PrimaryButton(label: s.t('course.renew'), onPressed: () => openCheckout(context, d, renew: true));
      if (order != null && order['status'] == 'pending_review') return SoftButton(label: s.t('home.pending'), leading: const Icon(Icons.hourglass_top_rounded), onPressed: () => showToast(context, s.t('checkout.receipt_done')));
      if (order != null) return PrimaryButton(label: s.t('checkout.upload_receipt'), onPressed: () => openOrderSheet(context, d, order));
      return PrimaryButton(label: s.t('home.subscribe'), onPressed: () {
        if (!app.signedIn) { showToast(context, s.t('auth.guest_gate_body')); openTarget(context, 'open_login'); return; }
        openCheckout(context, d);
      });
    }

    final about = s.pick(d['summary']);
    return Scaffold(
      appBar: ShuelaTopBar(title: s.t('course.details_title')),
      body: DotsRefresh(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 30),
          children: [
            Hero(tag: 'cover-${widget.courseId}', child: ClipRRect(borderRadius: BorderRadius.circular(22), child: AspectRatio(aspectRatio: 16 / 9, child: CourseCover(course: d, w: 960)))),
            const SizedBox(height: 16),
            if (state != 'active' && order == null && app.rejected(widget.courseId) != null) ...[RejectedNote(order: app.rejected(widget.courseId)!), const SizedBox(height: 14)],
            Text(s.pick(d['title']), style: context.tt.headlineSmall?.copyWith(fontSize: 24)),
            if (instructor != null) ...[
              const SizedBox(height: 12),
              Row(children: [
                Avatar(url: instructor['photo'] != null ? app.media(instructor['photo'] as String, w: 160) : null, name: s.pick(instructor['name']), size: 48, square: true),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s.pick(instructor['name']), style: context.tt.titleMedium),
                  Text(s.pick(instructor['bio']).isNotEmpty ? s.pick(instructor['bio']) : s.t('course.instructor'), style: TextStyle(color: context.pal.muted, fontSize: 13.5)),
                ])),
              ]),
            ],
            if (about.isNotEmpty) ...[const SizedBox(height: 12), Text(about, style: context.tt.bodyLarge?.copyWith(height: 1.75))],
            const SizedBox(height: 14),
            Wrap(spacing: 8, runSpacing: 8, children: [
              Tag(s.t('level.${d['level'] ?? 'beginner'}'), color: context.cs.onSurface.withValues(alpha: 0.7)),
              Tag(lessonsText((d['lessons'] as int?) ?? 0, ar: s.ar), color: context.cs.onSurface.withValues(alpha: 0.7), icon: Icons.play_lesson_outlined),
              Tag('${d['beneficiaries']} ${s.t('home.beneficiaries')}', color: context.cs.onSurface.withValues(alpha: 0.7), icon: Icons.groups_2_outlined),
            ]),
            if (outcomes.isNotEmpty && app.visible('course.outcomes')) ...[
              SectionTitle(s.t('course.outcomes'), padding: const EdgeInsets.only(top: 22, bottom: 8)),
              GlassCard(child: Column(children: [
                for (final o in outcomes) Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(Icons.check_circle_rounded, color: context.pal.success, size: 20), const SizedBox(width: 10), Expanded(child: Text(s.pick(o), style: context.tt.bodyLarge))])),
              ])),
            ],
            if (sections.isNotEmpty) ...[const SizedBox(height: 18), _Curriculum(sections: sections)],
            if (features.isNotEmpty && app.visible('course.features')) ...[
              SectionTitle(s.t('course.features'), padding: const EdgeInsets.only(top: 22, bottom: 8)),
              Wrap(spacing: 10, runSpacing: 10, children: [for (final f in features) Tag(s.pick(f), icon: Icons.verified_outlined)]),
            ],
            if (app.visible('course.reviews') && _d != null) ...[
              SectionTitle(s.t('course.reviews'), padding: const EdgeInsets.only(top: 22, bottom: 8), trailing: rating['avg'] == null ? null : Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.star_rounded, color: context.cs.primary, size: 20),
                const SizedBox(width: 4),
                Text('${(rating['avg'] as num).toStringAsFixed(1)} (${rating['count']})', style: const TextStyle(fontWeight: FontWeight.w800)),
              ])),
              if (reviews.isEmpty) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(s.t('course.no_reviews'), style: TextStyle(color: context.pal.muted))),
              if (reviews.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 10), child: RatingSummary(rating: rating, breakdown: ((d['ratingBreakdown'] as List?) ?? const []).cast<Map>())),
              for (final r in reviews) ReviewTile(r: r),
              ReviewComposer(courseId: widget.courseId, mine: personal['myReview'] as Map?, allowed: personal['canReview'] == true, onSent: _load),
            ],
          ],
        ),
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(color: context.isDark ? const Color(0xFF121215) : Colors.white, border: Border(top: BorderSide(color: context.pal.border))),
        padding: EdgeInsets.fromLTRB(20, 12, 20, 12 + MediaQuery.paddingOf(context).bottom),
        child: Row(children: [
          if (price != null && state != 'active') ...[
            Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(money((state == 'expired' ? (price.value['renew'] ?? price.value['price']) : price.value['price']) as int, price.key, ar: s.ar), style: TextStyle(fontSize: 24, height: 1.3, fontWeight: FontWeight.w800, color: priceGreen(context))),
              if (price.value['compare'] != null && state != 'expired') Text(money(price.value['compare'] as int, price.key, ar: s.ar), style: TextStyle(color: context.pal.muted, decoration: TextDecoration.lineThrough)),
            ]),
            const SizedBox(width: 18),
          ],
          Expanded(child: cta()),
        ]),
      ),
    );
  }
}

/// «محاور الدورة · ٤ دروس» — closed by default, opens in place.
class _Curriculum extends StatefulWidget {
  const _Curriculum({required this.sections});
  final List<Map> sections;
  @override
  State<_Curriculum> createState() => _CurriculumState();
}

class _CurriculumState extends State<_Curriculum> {
  bool _open = false;
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final count = widget.sections.fold<int>(0, (a, x) => a + (((x['lessons'] as List?) ?? const []).length));
    return GlassCard(
      color: context.isDark ? null : Colors.white,
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Pressable(
          onTap: () => setState(() => _open = !_open),
          glow: false,
          child: Padding(padding: const EdgeInsets.all(16), child: Row(children: [
            Expanded(child: Text(s.t('course.curriculum'), style: context.tt.titleMedium)),
            Text(lessonsText(count, ar: s.ar), style: TextStyle(color: context.pal.muted, fontWeight: FontWeight.w600)),
            const SizedBox(width: 8),
            AnimatedRotation(turns: _open ? 0.5 : 0, duration: const Duration(milliseconds: 250), child: const Icon(Icons.expand_more_rounded)),
          ])),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: !_open ? const SizedBox(width: double.infinity) : Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final sec in widget.sections) ...[
                Padding(padding: const EdgeInsets.only(top: 6, bottom: 8), child: Text(s.pick(sec['title']), style: TextStyle(fontWeight: FontWeight.w800, color: context.cs.primary))),
                for (final l in ((sec['lessons'] as List?) ?? const []).cast<Map>())
                  Padding(padding: const EdgeInsets.only(bottom: 10), child: Row(children: [
                    Icon(Icons.play_circle_outline_rounded, size: 19, color: context.pal.muted),
                    const SizedBox(width: 10),
                    Expanded(child: Text(s.pick(l['title']), style: context.tt.bodyMedium)),
                    const SizedBox(width: 8),
                    Text(clock((l['durationSec'] as int?) ?? 0), style: TextStyle(color: context.pal.muted, fontSize: 13, fontFeatures: const [FontFeature.tabularFigures()])),
                  ])),
              ],
            ]),
          ),
        ),
      ]),
    );
  }
}

