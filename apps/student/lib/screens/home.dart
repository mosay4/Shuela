// Home (owner board, 21-12): greeting and notifications, then the training courses straight away as a
// two-column grid of square-ish cards. No logo and no packages; Farouq lives in the bottom bar.
// Section order and visibility follow the published control-centre configuration.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/app_state.dart';
import 'checkout.dart';
import 'course.dart';
import 'learn.dart';
import 'notifications.dart';
import 'pages.dart';
import 'shell.dart';
import 'store.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => HomeScreenState();
}

class HomeScreenState extends State<HomeScreen> {
  final _scroll = ScrollController();
  bool _loading = false;
  Object? _error;

  void scrollToTop() { if (_scroll.hasClients) _scroll.animateTo(0, duration: const Duration(milliseconds: 500), curve: Curves.easeOutCubic); }

  @override
  void initState() {
    super.initState();
    if (AppState.I.courses.isEmpty) _refresh();
  }

  @override
  void dispose() { _scroll.dispose(); super.dispose(); }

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
    final courses = app.courses;
    final banners = ((app.catalog['banners'] as List?) ?? const []).cast<Map>();
    final saved = (app.config['homeOrder'] as List?)?.cast<String>() ?? const ['home.banners', 'home.courses'];
    final order = [...saved, if (!saved.contains('home.tools')) 'home.tools'];

    final sections = <Widget>[];
    for (final id in order) {
      if (!app.visible(id)) continue;
      switch (id) {
        case 'home.banners':
          if (banners.isNotEmpty) sections.add(_Banners(banners: banners));
        case 'home.courses':
          sections.add(Padding(padding: const EdgeInsets.fromLTRB(20, 18, 20, 12), child: FitText(s.t('home.courses_title'), style: context.tt.headlineSmall?.copyWith(fontSize: 24))));
          if (courses.isEmpty && !_loading) {
            sections.add(Padding(padding: const EdgeInsets.only(top: 40), child: StateView(kind: _error != null ? StateKind.offline : StateKind.empty, message: _error != null ? s.t('common.offline') : s.t('home.empty'), actionLabel: s.t('common.retry'), onAction: _refresh, compact: true)));
          } else {
            sections.add(_grid(courses));
          }
        case 'home.tools':
          if (app.tools.isEmpty) continue;
          sections.add(Padding(padding: const EdgeInsets.fromLTRB(20, 14, 12, 10), child: Row(children: [
            Expanded(child: FitText(s.t('store.home_title'), style: context.tt.headlineSmall?.copyWith(fontSize: 24))),
            TextButton(onPressed: () => Shell.open(Shell.store), child: Text(s.t('store.see_all'), style: const TextStyle(fontWeight: FontWeight.w800))),
          ])));
          sections.add(Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: ToolGrid(tools: app.tools.take(6).toList())));
      }
    }

    return DotsRefresh(
      onRefresh: _refresh,
      edgeOffset: MediaQuery.paddingOf(context).top + 60,
      child: CustomScrollView(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        slivers: [
          SliverToBoxAdapter(child: SafeArea(bottom: false, child: app.visible('home.header') ? const _Header() : const SizedBox(height: 8))),
          if (app.catalogFromCache) SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 6), child: Row(children: [Icon(Icons.cloud_off_rounded, size: 16, color: context.pal.muted), const SizedBox(width: 6), Text(s.t('common.offline_cached'), style: TextStyle(color: context.pal.muted, fontSize: 13))]))),
          if (app.signedIn) SliverList(delegate: SliverChildListDelegate([
            for (final o in ((app.home?['rejected'] as List?) ?? const []).cast<Map>())
              Padding(key: ValueKey(o['id']), padding: const EdgeInsets.fromLTRB(16, 8, 16, 0), child: RejectedNote(order: o, onTap: () => openTarget(context, 'course_details:${o['courseId']}'))),
          ])),
          SliverList(delegate: SliverChildListDelegate(sections)),
          const SliverToBoxAdapter(child: SizedBox(height: 130)),
        ],
      ),
    );
  }

  /// Two cards a row on phones, more on wide screens; cards of a row share one height.
  Widget _grid(List<Map<String, dynamic>> courses) => LayoutBuilder(builder: (context, c) {
        final cols = (c.maxWidth / 260).round().clamp(2, 4);
        final n = courses.isEmpty ? 4 : courses.length;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(children: [
            for (var i = 0; i < n; i += cols)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: IntrinsicHeight(
                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    for (var j = i; j < i + cols; j++) ...[
                      if (j > i) const SizedBox(width: 12),
                      Expanded(child: j >= n ? const SizedBox() : courses.isEmpty ? const Skeleton(height: 250, radius: 22) : Reveal(delayMs: 60 * j.clamp(0, 6), child: CourseCard(course: courses[j]))),
                    ],
                  ]),
                ),
              ),
          ]),
        );
      });
}

class _Header extends StatelessWidget {
  const _Header();
  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final s = context.s;
    final me = app.me;
    final hour = DateTime.now().hour;
    final first = (me?['fullName'] as String?)?.trim().split(RegExp(r'\s+')).first;
    final unread = (app.home?['unreadNotifications'] as int?) ?? 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 4),
      child: Row(children: [
        Expanded(
          child: Pressable(
            onTap: Shell.openAccount,
            glow: false,
            child: Row(children: [
              Avatar(url: me?['avatar'] != null ? app.privateFile(me!['avatar'] as String) : null, headers: app.authHeaders, name: first ?? 'ش', size: 50),
              const SizedBox(width: 12),
              Expanded(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(hour < 12 ? s.t('home.morning') : s.t('home.evening'), style: TextStyle(color: context.pal.muted, fontSize: 13.5, fontWeight: FontWeight.w600, height: 1.4)),
                FitText(first ?? s.t('home.guest'), style: context.tt.titleLarge?.copyWith(fontSize: 19)),
              ])),
            ]),
          ),
        ),
        const SizedBox(width: 12),
        if (app.visible('home.notifications_btn'))
          CircleButton(
            icon: Icons.notifications_none_rounded,
            size: 50,
            tooltip: s.t('account.notifications'),
            onTap: () async {
              if (!app.signedIn) { showToast(context, s.t('home.login_needed')); return; }
              await go(context, const NotificationsScreen());
              app.refreshHome().catchError((_) {});
            },
            child: Stack(alignment: Alignment.center, children: [
              const SizedBox.expand(),
              const Icon(Icons.notifications_none_rounded, size: 26),
              if (unread > 0) PositionedDirectional(top: 11, end: 12, child: Container(width: 11, height: 11, decoration: BoxDecoration(color: context.cs.primary, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 1.5)))),
            ]),
          ),
      ]),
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
                        ColoredBox(color: context.cs.primary.withValues(alpha: 0.08), child: NetPicture(app.media(b['image'] as String?, w: 960))),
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

/// Price shown to the student: the currency the administration chose for this course, otherwise the
/// one they paid with last, otherwise dollars.
MapEntry<String, Map>? displayPrice(Map course) {
  final prices = (course['prices'] as Map?) ?? const {};
  if (prices.isEmpty) return null;
  for (final k in [course['displayCurrency'], AppState.I.prefs.getString('currency'), 'USD', prices.keys.first]) {
    if (k is String && prices.containsKey(k)) return MapEntry(k, prices[k] as Map);
  }
  return null;
}

/// Bright, readable green for prices in both looks.
Color priceGreen(BuildContext context) => context.isDark ? const Color(0xFF3FCF7F) : const Color(0xFF12934A);

/// Text under the picture: the short card text, or the start of the full description.
String cardText(BuildContext context, Map course) {
  final short = context.s.pick(course['card']);
  return short.isNotEmpty ? short : context.s.pick(course['summary']);
}

class CourseCard extends StatelessWidget {
  const CourseCard({super.key, required this.course});
  final Map<String, dynamic> course;

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final s = context.s;
    final id = course['id'] as String;
    final state = app.subscription(id)?['state'] as String?;
    final order = app.openOrder(id);
    final price = displayPrice(course);
    final discount = (price?.value['discountPct'] as int?) ?? 0;
    void details() => go(context, CourseScreen(courseId: id));

    final (String label, VoidCallback action) = switch (state) {
      'active' => (s.t('home.continue'), () => go(context, LearnScreen(courseId: id))),
      'expired' => (s.t('home.renew_short'), () => openCheckout(context, course, renew: true)),
      _ when order != null && order['status'] == 'pending_review' => (s.t('home.pending_short'), details),
      _ when order != null => (s.t('home.continue'), () => openOrderSheet(context, course, order)),
      _ => (s.t('home.subscribe_short'), () {
          if (!app.signedIn) { showToast(context, s.t('auth.guest_gate_body')); openTarget(context, 'open_login'); return; }
          openCheckout(context, course);
        }),
    };
    final showPrice = price != null && state != 'active' && order == null;
    final amount = price == null ? 0 : (state == 'expired' ? (price.value['renew'] ?? price.value['price']) : price.value['price']) as int;
    final button = Pressable(
      onTap: action,
      radius: 12,
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: context.cs.primary, borderRadius: BorderRadius.circular(12)),
        child: FitText(label, alignment: Alignment.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13.5)),
      ),
    );

    return GlassCard(
      padding: const EdgeInsets.all(8),
      radius: 22,
      color: context.isDark ? null : Colors.white,
      onTap: state == 'active' ? () => go(context, LearnScreen(courseId: id)) : details,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AspectRatio(
          aspectRatio: 1.12,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Stack(fit: StackFit.expand, children: [
              Hero(tag: 'cover-$id', child: CourseCover(course: course)),
              if (state == 'active') PositionedDirectional(top: 8, start: 8, child: Tag(s.t('home.subscribed'), color: context.pal.success, solid: true))
              else if (state == 'expired') PositionedDirectional(top: 8, start: 8, child: Tag(s.t('course.expired'), color: Colors.black87, solid: true))
              else if (discount > 0) PositionedDirectional(top: 8, start: 8, child: Tag('${s.t('home.discount')} $discount%', solid: true)),
            ]),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(s.pick(course['title']), maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.titleMedium?.copyWith(fontSize: 15.5, fontWeight: FontWeight.w800, height: 1.35)),
              const SizedBox(height: 4),
              Text(cardText(context, course), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.pal.muted, fontSize: 12.5, height: 1.5)),
              const Spacer(),
              const SizedBox(height: 10),
              if (showPrice)
                Row(children: [
                  button,
                  const SizedBox(width: 8),
                  Expanded(child: FitText(money(amount, price.key, ar: s.ar), alignment: AlignmentDirectional.centerEnd, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: priceGreen(context)))),
                ])
              else button,
            ]),
          ),
        ),
      ]),
    );
  }
}

/// Course cover image, or a branded gradient with the course icon when none was uploaded.
class CourseCover extends StatelessWidget {
  const CourseCover({super.key, required this.course, this.w = 480});
  final Map course;
  final int w;
  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final red = context.cs.primary;
    final fallback = Container(
      decoration: BoxDecoration(gradient: LinearGradient(begin: AlignmentDirectional.topStart, end: AlignmentDirectional.bottomEnd, colors: [red.withValues(alpha: 0.9), const Color(0xFF3A0000)])),
      child: Center(child: course['icon'] != null ? NetPicture(app.media(course['icon'] as String, w: 160), height: 70, fit: BoxFit.contain, fallback: const FlameLogo(height: 70, color: Colors.white)) : const FlameLogo(height: 70, color: Colors.white)),
    );
    if (course['cover'] == null) return fallback;
    return NetPicture(app.media(course['cover'] as String, w: w), fallback: fallback);
  }
}

/// «تم رفض عملية الدفع»: shown until the student subscribes again or closes it.
class RejectedNote extends StatefulWidget {
  const RejectedNote({super.key, required this.order, this.onTap});
  final Map order;
  final VoidCallback? onTap;
  @override
  State<RejectedNote> createState() => _RejectedNoteState();
}

class _RejectedNoteState extends State<RejectedNote> {
  String get _key => 'rejected.closed.${widget.order['id']}';
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    if (AppState.I.prefs.getBool(_key) == true) return const SizedBox.shrink();
    final course = context.app.course(widget.order['courseId'] as String);
    final red = context.cs.primary;
    return GlassCard(
      onTap: widget.onTap,
      color: red.withValues(alpha: context.isDark ? 0.2 : 0.07),
      padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 4, 12),
      child: Row(children: [
        Icon(Icons.cancel_rounded, color: red, size: 28),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(course == null || widget.onTap == null ? s.t('home.rejected') : '${s.t('home.rejected')} — ${s.pick(course['title'])}', style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w800, height: 1.5)),
          if ((widget.order['reason'] as String?)?.isNotEmpty == true) Text(widget.order['reason'] as String, style: TextStyle(color: context.pal.muted, fontSize: 13, height: 1.5)),
        ])),
        IconButton(tooltip: s.t('common.close'), onPressed: () async { await AppState.I.prefs.setBool(_key, true); if (mounted) setState(() {}); }, icon: Icon(Icons.close_rounded, size: 20, color: context.pal.muted)),
      ]),
    );
  }
}
