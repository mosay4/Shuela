// Home: greeting header (flame ↔ «متابعة التعلم» pill), banners, category pills, course cards and the
// Farouq card. Section order and visibility follow the published control-centre configuration.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/app_state.dart';
import 'course.dart';
import 'farouq.dart';
import 'learn.dart';
import 'notifications.dart';
import 'pages.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => HomeScreenState();
}

class HomeScreenState extends State<HomeScreen> {
  final _scroll = ScrollController();
  String _cat = '';
  bool _loading = false;
  Object? _error;

  void scrollToTop() => _scroll.animateTo(0, duration: const Duration(milliseconds: 500), curve: Curves.easeOutCubic);
  void selectCategory(String id) { setState(() => _cat = id); scrollToTop(); }

  @override
  void initState() {
    super.initState();
    if (AppState.I.courses.isEmpty) _refresh();
  }

  Future<void> _refresh() async {
    setState(() { _loading = true; _error = null; });
    try {
      await Future.wait([AppState.I.refreshCatalog(), AppState.I.refreshHome()]);
    } catch (e) {
      _error = e;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final s = context.s;
    final cats = ((app.catalog['categories'] as List?) ?? const []).cast<Map>();
    final courses = app.courses.where((c) => _cat.isEmpty || c['categoryId'] == _cat).toList();
    final banners = ((app.catalog['banners'] as List?) ?? const []).cast<Map>();
    final order = ((app.config['homeOrder'] as List?)?.cast<String>()) ?? const ['home.banners', 'home.categories', 'home.courses', 'home.farouq'];

    final sections = <Widget>[];
    for (final id in order) {
      if (!app.visible(id)) continue;
      switch (id) {
        case 'home.banners':
          if (banners.isNotEmpty) sections.add(_Banners(banners: banners));
        case 'home.categories':
          if (cats.isNotEmpty) {
            final items = ['', ...cats.map((c) => c['id'] as String)];
            sections.add(Padding(padding: const EdgeInsets.only(top: 18), child: PillTabs<String>(items: items, selected: _cat, onSelect: (v) => setState(() => _cat = v), label: (v) => v.isEmpty ? s.t('home.all') : s.pick(cats.firstWhere((c) => c['id'] == v)['name']))));
          }
        case 'home.courses':
          sections.add(AnimatedSwitcher(
            duration: const Duration(milliseconds: 350),
            child: Column(key: ValueKey(_cat), children: [
              if (courses.isEmpty && !_loading) Padding(padding: const EdgeInsets.only(top: 40), child: StateView(kind: _error != null ? StateKind.offline : StateKind.empty, message: _error != null ? s.t('common.offline') : s.t('home.empty'), actionLabel: s.t('common.retry'), onAction: _refresh, compact: true)),
              if (courses.isEmpty && _loading) for (var i = 0; i < 2; i++) const Padding(padding: EdgeInsets.fromLTRB(20, 18, 20, 0), child: Skeleton(height: 300, radius: 22)),
              for (var i = 0; i < courses.length; i++) Reveal(delayMs: 60 * i.clamp(0, 6), child: CourseCard(course: courses[i])),
            ]),
          ));
        case 'home.farouq':
          sections.add(const Reveal(delayMs: 120, child: _FarouqCard()));
      }
    }

    return RefreshIndicator(
      onRefresh: _refresh,
      edgeOffset: MediaQuery.paddingOf(context).top + 60,
      child: CustomScrollView(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        slivers: [
          SliverToBoxAdapter(child: SafeArea(bottom: false, child: app.visible('home.header') ? const _Header() : const SizedBox(height: 8))),
          if (app.catalogFromCache) SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 6), child: Row(children: [Icon(Icons.cloud_off_rounded, size: 16, color: context.pal.muted), const SizedBox(width: 6), Text(s.t('common.offline_cached'), style: TextStyle(color: context.pal.muted, fontSize: 13))]))),
          SliverList(delegate: SliverChildListDelegate(sections)),
          const SliverToBoxAdapter(child: SizedBox(height: 120)),
        ],
      ),
    );
  }
}

class _Header extends StatefulWidget {
  const _Header();
  @override
  State<_Header> createState() => _HeaderState();
}

class _HeaderState extends State<_Header> {
  bool _pill = false;
  Timer? _first, _every;

  @override
  void initState() {
    super.initState();
    final k = AppState.I.tokens;
    _first = Timer(Duration(milliseconds: k.flameSwapFirstMs), () {
      if (!mounted) return;
      setState(() => _pill = true);
      _every = Timer.periodic(Duration(milliseconds: k.flameSwapEveryMs), (_) { if (mounted) setState(() => _pill = !_pill); });
    });
  }

  @override
  void dispose() { _first?.cancel(); _every?.cancel(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final s = context.s;
    final me = app.me;
    final hour = DateTime.now().hour;
    final greet = hour < 12 ? s.t('home.morning') : s.t('home.evening');
    final first = (me?['fullName'] as String?)?.trim().split(RegExp(r'\s+')).first;
    final lw = (app.home?['lastWatch'] as List?) ?? const [];
    final canContinue = lw.isNotEmpty && app.visible('home.continue');
    final unread = (app.home?['unreadNotifications'] as int?) ?? 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: SizedBox(
        height: 64,
        child: Stack(alignment: Alignment.center, children: [
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Pressable(
              onTap: me == null ? () => openTarget(context, 'open_login') : () => openTarget(context, 'open_account'),
              glow: false,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Avatar(url: me?['avatar'] != null ? app.media(me!['avatar'] as String) : null, name: first ?? 'ش', size: 46),
                const SizedBox(width: 10),
                Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(greet, style: TextStyle(color: context.pal.muted, fontSize: 13, fontWeight: FontWeight.w600)),
                  Text(first ?? s.t('home.login'), style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                ]),
              ]),
            ),
          ),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 520),
            switchInCurve: Curves.easeOutBack,
            switchOutCurve: Curves.easeIn,
            transitionBuilder: (c, a) => FadeTransition(opacity: a, child: ScaleTransition(scale: Tween(begin: 0.7, end: 1.0).animate(a), child: c)),
            child: canContinue && _pill
                ? Pressable(
                    key: const ValueKey('pill'),
                    onTap: () => openTarget(context, 'continue_learning'),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                      decoration: BoxDecoration(color: context.cs.primary, borderRadius: BorderRadius.circular(22), boxShadow: [BoxShadow(color: context.cs.primary.withValues(alpha: 0.3), blurRadius: 16, offset: const Offset(0, 6))]),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 20), const SizedBox(width: 4), Text(s.t('home.continue_learning'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13))]),
                    ),
                  )
                : Pressable(key: const ValueKey('flame'), onTap: canContinue ? () => setState(() => _pill = true) : null, glow: false, child: const FlameLogo(height: 46)),
          ),
          if (app.visible('home.notifications_btn'))
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Pressable(
                onTap: () async {
                  if (!app.signedIn) { showToast(context, s.t('home.login_needed')); return; }
                  await go(context, const NotificationsScreen());
                  app.refreshHome().catchError((_) {});
                },
                child: Container(
                  width: 48, height: 48,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: context.pal.card, border: Border.all(color: context.pal.border)),
                  child: Stack(alignment: Alignment.center, children: [
                    const Icon(Icons.notifications_none_rounded, size: 26),
                    if (unread > 0) PositionedDirectional(top: 9, end: 10, child: TweenAnimationBuilder<double>(tween: Tween(begin: 0, end: 1), duration: const Duration(milliseconds: 500), curve: Curves.elasticOut, builder: (_, v, _) => Transform.scale(scale: v, child: Container(width: 11, height: 11, decoration: BoxDecoration(color: context.cs.primary, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)))))),
                  ]),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}

class _Banners extends StatefulWidget {
  const _Banners({required this.banners});
  final List<Map> banners;
  @override
  State<_Banners> createState() => _BannersState();
}

class _BannersState extends State<_Banners> {
  final _pc = PageController(viewportFraction: 0.9);
  int _i = 0;
  Timer? _t;

  @override
  void initState() { super.initState(); _schedule(); }
  void _schedule() {
    _t?.cancel();
    if (widget.banners.length < 2) return;
    final ms = (widget.banners[_i % widget.banners.length]['durationMs'] as int?) ?? 5000;
    _t = Timer(Duration(milliseconds: ms), () {
      if (!mounted || !_pc.hasClients) return;
      final next = (_i + 1) % widget.banners.length;
      _pc.animateToPage(next, duration: const Duration(milliseconds: 650), curve: Curves.easeInOutCubic);
    });
  }

  @override
  void dispose() { _t?.cancel(); _pc.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final aspect = ((widget.banners.first['aspect'] as num?) ?? 3.2).toDouble();
    final h = (MediaQuery.sizeOf(context).width * 0.9) / aspect;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(children: [
        SizedBox(
          height: h,
          child: PageView.builder(
            controller: _pc,
            itemCount: widget.banners.length,
            onPageChanged: (i) { setState(() => _i = i); _schedule(); },
            itemBuilder: (context, i) {
              final b = widget.banners[i];
              return AnimatedBuilder(
                animation: _pc,
                builder: (context, child) {
                  final page = _pc.hasClients && _pc.position.haveDimensions ? (_pc.page ?? _i.toDouble()) : _i.toDouble();
                  final d = (page - i).abs().clamp(0.0, 1.0);
                  return Transform.scale(scale: 1 - d * 0.06, child: Opacity(opacity: 1 - d * 0.35, child: child));
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5),
                  child: Pressable(
                    onTap: b['target'] == null ? null : () => openTarget(context, b['target'] as String),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(22),
                      child: Stack(fit: StackFit.expand, children: [
                        Image.network(app.media(b['image'] as String?), fit: BoxFit.cover, errorBuilder: (_, _, _) => Container(color: context.cs.primary.withValues(alpha: 0.1))),
                        if ((b['title'] as String?)?.isNotEmpty == true)
                          Align(alignment: AlignmentDirectional.bottomStart, child: Container(
                            width: double.infinity,
                            padding: const EdgeInsets.fromLTRB(16, 24, 16, 12),
                            decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Color(0x99000000)])),
                            child: Text(b['title'] as String, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
                          )),
                      ]),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        if (widget.banners.length > 1) ...[
          const SizedBox(height: 10),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 0; i < widget.banners.length; i++)
              AnimatedContainer(duration: const Duration(milliseconds: 300), margin: const EdgeInsets.symmetric(horizontal: 3), width: i == _i ? 22 : 7, height: 7, decoration: BoxDecoration(color: i == _i ? context.cs.primary : context.cs.onSurface.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(4))),
          ]),
        ],
      ]),
    );
  }
}

/// Picks the price shown on cards: the student's last chosen currency when available.
MapEntry<String, Map>? displayPrice(Map course) {
  final prices = (course['prices'] as Map?) ?? const {};
  if (prices.isEmpty) return null;
  final pref = AppState.I.prefs.getString('currency');
  final key = pref != null && prices.containsKey(pref) ? pref : (prices.containsKey('USD') ? 'USD' : prices.keys.first as String);
  return MapEntry(key, prices[key] as Map);
}

class CourseCard extends StatelessWidget {
  const CourseCard({super.key, required this.course});
  final Map<String, dynamic> course;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final s = context.s;
    final id = course['id'] as String;
    final sub = app.subscription(id);
    final order = app.openOrder(id);
    final price = displayPrice(course);
    final discount = (price?.value['discountPct'] as int?) ?? 0;
    final hours = hoursLabel((course['totalSec'] as int?) ?? 0);
    final state = sub?['state'] as String?;
    final red = context.cs.primary;

    final (String label, VoidCallback action) = switch (state) {
      'active' => (s.t('home.continue'), () => go(context, LearnScreen(courseId: id))),
      'expired' => (s.t('course.renew'), () => openCheckout(context, course, renew: true)),
      _ when order != null && order['status'] == 'pending_review' => (s.t('home.pending'), () => go(context, CourseScreen(courseId: id))),
      _ when order != null => (s.t('checkout.upload_receipt'), () => openOrderSheet(context, course, order)),
      _ => (s.t('home.subscribe'), () => openCheckout(context, course)),
    };

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
      child: GlassCard(
        padding: EdgeInsets.zero,
        radius: 24,
        onTap: () => state == 'active' ? go(context, LearnScreen(courseId: id)) : go(context, CourseScreen(courseId: id)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(fit: StackFit.expand, children: [
              Hero(tag: 'cover-$id', child: CourseCover(course: course)),
              if (discount > 0 && state == null)
                PositionedDirectional(top: 12, start: 12, child: Tag('${s.t('home.discount')} $discount%', solid: true)),
              if (state == 'active') PositionedDirectional(top: 12, start: 12, child: Tag(s.t('home.subscribed'), color: context.pal.success, solid: true, icon: Icons.check_rounded)),
              if (state == 'expired') PositionedDirectional(top: 12, start: 12, child: Tag(s.t('course.expired'), color: Colors.black87, solid: true)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(s.pick(course['title']), style: context.tt.titleLarge?.copyWith(fontSize: 21))),
                Tag(s.t('level.${course['level'] ?? 'beginner'}'), color: context.cs.onSurface.withValues(alpha: 0.7)),
              ]),
              if (s.pick(course['summary']).isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(s.pick(course['summary']), maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.bodyMedium?.copyWith(color: context.pal.muted)),
              ],
              const SizedBox(height: 12),
              Wrap(spacing: 16, runSpacing: 6, children: [
                _Stat(icon: Icons.play_lesson_outlined, text: '${course['lessons']} ${s.t('home.lessons')}'),
                _Stat(icon: Icons.schedule_rounded, text: '$hours ${s.t('home.hours')}'),
                _Stat(icon: Icons.groups_2_outlined, child: Row(mainAxisSize: MainAxisSize.min, children: [CountUp(value: (course['beneficiaries'] as int?) ?? 0, style: const TextStyle(fontWeight: FontWeight.w700)), Text(' ${s.t('home.beneficiaries')}')])),
              ]),
              if (state == 'active') ...[
                const SizedBox(height: 14),
                ClipRRect(borderRadius: BorderRadius.circular(6), child: TweenAnimationBuilder<double>(tween: Tween(begin: 0, end: ((sub?['fill'] as num?) ?? 0).toDouble()), duration: const Duration(milliseconds: 900), curve: Curves.easeOutCubic, builder: (_, v, _) => LinearProgressIndicator(value: v, minHeight: 6, color: context.pal.success))),
              ],
              const SizedBox(height: 16),
              Row(children: [
                if (price != null && state == null) Expanded(
                  child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
                    Text(money(price.value['price'] as int, price.key, ar: s.ar), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: red)),
                    if (price.value['compare'] != null) Text(money(price.value['compare'] as int, price.key, ar: s.ar), style: TextStyle(fontSize: 15, color: context.pal.muted, decoration: TextDecoration.lineThrough)),
                  ]),
                ) else const Spacer(),
                SizedBox(width: 150, child: PrimaryButton(label: label, height: 48, onPressed: () { if (!app.signedIn && state == null) { showToast(context, s.t('auth.guest_gate_body')); openTarget(context, 'open_login'); return; } action(); })),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.icon, this.text, this.child});
  final IconData icon;
  final String? text;
  final Widget? child;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 18, color: context.pal.muted),
        const SizedBox(width: 5),
        DefaultTextStyle.merge(style: TextStyle(color: context.cs.onSurface.withValues(alpha: 0.75), fontSize: 13.5, fontWeight: FontWeight.w600), child: child ?? Text(text ?? '')),
      ]);
}

/// Course cover image, or a branded gradient with the course icon when none was uploaded.
class CourseCover extends StatelessWidget {
  const CourseCover({super.key, required this.course});
  final Map course;
  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final red = context.cs.primary;
    final fallback = Container(
      decoration: BoxDecoration(gradient: LinearGradient(begin: AlignmentDirectional.topStart, end: AlignmentDirectional.bottomEnd, colors: [red.withValues(alpha: 0.9), const Color(0xFF3A0000)])),
      child: Center(child: course['icon'] != null ? Image.network(app.media(course['icon'] as String), height: 70, errorBuilder: (_, _, _) => const FlameLogo(height: 70, color: Colors.white)) : const FlameLogo(height: 70, color: Colors.white)),
    );
    if (course['cover'] == null) return fallback;
    return Image.network(app.media(course['cover'] as String), fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, _, _) => fallback,
      frameBuilder: (_, child, frame, sync) => sync ? child : AnimatedOpacity(opacity: frame == null ? 0 : 1, duration: const Duration(milliseconds: 400), child: child));
  }
}

class _FarouqCard extends StatelessWidget {
  const _FarouqCard();
  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final s = context.s;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 0),
      child: GlassCard(
        onTap: () => openFarouqPicker(context),
        radius: 24,
        padding: const EdgeInsets.all(18),
        child: Row(children: [
          FarouqAvatar(photo: app.catalog['farouqPhoto'] as String?, size: 62),
          const SizedBox(width: 14),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.t('farouq.title'), style: context.tt.titleLarge),
            const SizedBox(height: 2),
            Text(s.t('farouq.subtitle'), style: TextStyle(color: context.pal.muted, fontWeight: FontWeight.w600)),
          ])),
          Container(width: 44, height: 44, decoration: BoxDecoration(color: context.cs.primary, shape: BoxShape.circle), child: const Icon(Icons.chat_bubble_rounded, color: Colors.white, size: 20)),
        ]),
      ),
    );
  }
}
