// Course details (hero cover, outcomes, curriculum, instructor, features, reviews) and the checkout
// flow: currency → coupon → method → transfer details → receipt upload → order under review.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/app_state.dart';
import 'home.dart';
import 'learn.dart';
import 'pages.dart';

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
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() => _err = null);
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
      return Scaffold(appBar: const ShuelaTopBar(title: ''), body: _err != null ? StateView(kind: StateKind.error, message: _err.toString(), actionLabel: s.t('common.retry'), onAction: _load) : const Center(child: CircularProgressIndicator()));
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

    return Scaffold(
      body: Stack(children: [
        RefreshIndicator(
          onRefresh: _load,
          child: CustomScrollView(slivers: [
            SliverAppBar(
              expandedHeight: MediaQuery.sizeOf(context).width * 9 / 16 + MediaQuery.paddingOf(context).top,
              pinned: true,
              stretch: true,
              backgroundColor: context.isDark ? Colors.black : kMilk,
              leading: Padding(padding: const EdgeInsets.all(6), child: CircleAvatar(backgroundColor: Colors.black38, child: IconButton(onPressed: () => Navigator.maybePop(context), icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 20)))),
              flexibleSpace: FlexibleSpaceBar(stretchModes: const [StretchMode.zoomBackground], background: Hero(tag: 'cover-${widget.courseId}', child: CourseCover(course: d))),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 140),
              sliver: SliverList(delegate: SliverChildListDelegate([
                Reveal(child: Text(s.pick(d['title']), style: context.tt.headlineSmall?.copyWith(fontSize: 26))),
                const SizedBox(height: 10),
                Reveal(delayMs: 40, child: Wrap(spacing: 10, runSpacing: 8, children: [
                  Tag(s.t('level.${d['level'] ?? 'beginner'}'), color: context.cs.onSurface.withValues(alpha: 0.7)),
                  Tag('${d['lessons']} ${s.t('home.lessons')}', color: context.cs.onSurface.withValues(alpha: 0.7), icon: Icons.play_lesson_outlined),
                  Tag('${hoursLabel((d['totalSec'] as int?) ?? 0)} ${s.t('home.hours')}', color: context.cs.onSurface.withValues(alpha: 0.7), icon: Icons.schedule_rounded),
                  Tag('${d['beneficiaries']} ${s.t('home.beneficiaries')}', color: context.cs.onSurface.withValues(alpha: 0.7), icon: Icons.groups_2_outlined),
                  if (rating['avg'] != null) Tag('${(rating['avg'] as num).toStringAsFixed(1)} (${rating['count']})', color: const Color(0xFFB7791F), icon: Icons.star_rounded),
                ])),
                if (s.pick(d['summary']).isNotEmpty) ...[
                  SectionTitle(s.t('course.about'), padding: const EdgeInsets.only(top: 22, bottom: 8)),
                  Reveal(delayMs: 80, child: Text(s.pick(d['summary']), style: context.tt.bodyLarge)),
                ],
                if (outcomes.isNotEmpty && app.visible('course.outcomes')) ...[
                  SectionTitle(s.t('course.outcomes'), padding: const EdgeInsets.only(top: 22, bottom: 8)),
                  GlassCard(child: Column(children: [
                    for (final o in outcomes) Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(Icons.check_circle_rounded, color: context.pal.success, size: 20), const SizedBox(width: 10), Expanded(child: Text(s.pick(o), style: context.tt.bodyLarge))])),
                  ])),
                ],
                if (sections.isNotEmpty) ...[
                  SectionTitle(s.t('course.curriculum'), padding: const EdgeInsets.only(top: 22, bottom: 8)),
                  for (var i = 0; i < sections.length; i++) Reveal(delayMs: 30 * i, child: _SectionTile(index: i, section: sections[i], open: i == 0)),
                ],
                if (instructor != null) ...[
                  SectionTitle(s.t('course.instructor'), padding: const EdgeInsets.only(top: 22, bottom: 8)),
                  GlassCard(child: Row(children: [
                    Avatar(url: instructor['photo'] != null ? app.media(instructor['photo'] as String) : null, name: s.pick(instructor['name']), size: 56),
                    const SizedBox(width: 14),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(s.pick(instructor['name']), style: context.tt.titleMedium),
                      if (s.pick(instructor['bio']).isNotEmpty) Text(s.pick(instructor['bio']), style: TextStyle(color: context.pal.muted)),
                    ])),
                  ])),
                ],
                if (features.isNotEmpty && app.visible('course.features')) ...[
                  SectionTitle(s.t('course.features'), padding: const EdgeInsets.only(top: 22, bottom: 8)),
                  Wrap(spacing: 10, runSpacing: 10, children: [for (final f in features) Tag(s.pick(f), icon: Icons.bolt_rounded)]),
                ],
                if (app.visible('course.reviews')) ...[
                  SectionTitle(s.t('course.reviews'), padding: const EdgeInsets.only(top: 22, bottom: 8), trailing: personal['canReview'] == true ? TextButton.icon(onPressed: () => _review(personal['myReview'] as Map?), icon: const Icon(Icons.rate_review_outlined, size: 18), label: Text(s.t('course.write_review'))) : null),
                  if (reviews.isEmpty) Text(s.t('course.no_reviews'), style: TextStyle(color: context.pal.muted)),
                  for (final r in reviews) _ReviewTile(r: r),
                ],
              ])),
            ),
          ]),
        ),
        Positioned(
          left: 0, right: 0, bottom: 0,
          child: GlassCard(
            blur: true,
            radius: 0,
            padding: EdgeInsets.fromLTRB(20, 14, 20, 14 + MediaQuery.paddingOf(context).bottom),
            child: Row(children: [
              if (price != null && state != 'active') Expanded(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(money((state == 'expired' ? (price.value['renew'] ?? price.value['price']) : price.value['price']) as int, price.key, ar: s.ar), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: context.cs.primary)),
                if (price.value['compare'] != null && state != 'expired') Text(money(price.value['compare'] as int, price.key, ar: s.ar), style: TextStyle(color: context.pal.muted, decoration: TextDecoration.lineThrough)),
              ])),
              SizedBox(width: price != null && state != 'active' ? 190 : MediaQuery.sizeOf(context).width - 40, child: cta()),
            ]),
          ),
        ),
      ]),
    );
  }

  Future<void> _review(Map? mine) async {
    final s = context.s;
    int stars = (mine?['stars'] as int?) ?? 5;
    final body = TextEditingController(text: mine?['body'] as String?);
    final ok = await showGlassSheet<bool>(context, builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
      var busy = false;
      return Padding(
        padding: const EdgeInsets.fromLTRB(22, 16, 22, 22),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(s.t('course.write_review'), style: ctx.tt.titleLarge, textAlign: TextAlign.center),
          const SizedBox(height: 14),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (var i = 1; i <= 5; i++) IconButton(onPressed: () => set(() => stars = i), icon: AnimatedScale(scale: i <= stars ? 1.15 : 1, duration: const Duration(milliseconds: 200), child: Icon(i <= stars ? Icons.star_rounded : Icons.star_outline_rounded, size: 36, color: const Color(0xFFE0A100)))),
          ]),
          const SizedBox(height: 10),
          ShuelaField(controller: body, hint: s.t('course.review_hint'), maxLines: 4, maxLength: 1500),
          const SizedBox(height: 16),
          PrimaryButton(label: s.t('common.send'), loading: busy, onPressed: () async {
            set(() => busy = true);
            try {
              await AppState.I.api.post('/api/v1/courses/${widget.courseId}/reviews', {'stars': stars, 'body': body.text.trim()});
              if (ctx.mounted) Navigator.pop(ctx, true);
            } catch (e) { set(() => busy = false); if (ctx.mounted) showError(ctx, e); }
          }),
        ]),
      );
    }));
    if (ok == true && mounted) { showToast(context, s.t('course.review_sent'), success: true); _load(); }
  }
}

class _SectionTile extends StatefulWidget {
  const _SectionTile({required this.index, required this.section, this.open = false});
  final int index;
  final Map section;
  final bool open;
  @override
  State<_SectionTile> createState() => _SectionTileState();
}

class _SectionTileState extends State<_SectionTile> {
  late bool _open = widget.open;
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final lessons = ((widget.section['lessons'] as List?) ?? const []).cast<Map>();
    final total = lessons.fold<int>(0, (a, l) => a + ((l['durationSec'] as int?) ?? 0));
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(
        padding: EdgeInsets.zero,
        child: Column(children: [
          Pressable(
            onTap: () => setState(() => _open = !_open),
            glow: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                Container(width: 34, height: 34, alignment: Alignment.center, decoration: BoxDecoration(color: context.cs.primary.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)), child: Text('${widget.index + 1}', style: TextStyle(color: context.cs.primary, fontWeight: FontWeight.w800))),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s.pick(widget.section['title']), style: context.tt.titleMedium),
                  Text('${lessons.length} ${s.t('course.lesson_count')} • ${(total / 60).round()} ${s.t('course.minutes')}', style: TextStyle(color: context.pal.muted, fontSize: 13)),
                ])),
                AnimatedRotation(turns: _open ? 0.5 : 0, duration: const Duration(milliseconds: 250), child: const Icon(Icons.expand_more_rounded)),
              ]),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 320),
            curve: Curves.easeOutCubic,
            child: _open
                ? Column(children: [
                    for (final l in lessons)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        child: Row(children: [
                          Icon(Icons.lock_outline_rounded, size: 18, color: context.pal.muted),
                          const SizedBox(width: 12),
                          Expanded(child: Text(s.pick(l['title']), style: context.tt.bodyMedium)),
                          Text(clock((l['durationSec'] as int?) ?? 0), style: TextStyle(color: context.pal.muted, fontSize: 13, fontFeatures: const [FontFeature.tabularFigures()])),
                        ]),
                      ),
                  ])
                : const SizedBox(width: double.infinity),
          ),
        ]),
      ),
    );
  }
}

class _ReviewTile extends StatelessWidget {
  const _ReviewTile({required this.r});
  final Map r;
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Avatar(name: (r['name'] as String?) ?? '', size: 36),
          const SizedBox(width: 10),
          Expanded(child: Text(((r['name'] as String?) ?? '').split(' ').take(2).join(' '), style: context.tt.titleSmall)),
          for (var i = 1; i <= 5; i++) Icon(i <= ((r['stars'] as int?) ?? 0) ? Icons.star_rounded : Icons.star_outline_rounded, size: 16, color: const Color(0xFFE0A100)),
        ]),
        if ((r['body'] as String?)?.isNotEmpty == true) ...[const SizedBox(height: 8), Text(r['body'] as String, style: context.tt.bodyMedium)],
        if ((r['reply'] as String?)?.isNotEmpty == true) ...[
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: context.cs.primary.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(s.t('course.admin_reply'), style: TextStyle(fontWeight: FontWeight.w800, color: context.cs.primary, fontSize: 13)), const SizedBox(height: 4), Text(r['reply'] as String)]),
          ),
        ],
      ])),
    );
  }
}

// ───────────────────────────── Checkout ─────────────────────────────

Future<void> openCheckout(BuildContext context, Map course, {bool renew = false}) async {
  if (!AppState.I.signedIn) { openTarget(context, 'open_login'); return; }
  final done = await showGlassSheet<bool>(context, builder: (_) => _Checkout(course: course, renew: renew));
  if (done == true) await AppState.I.refreshHome().catchError((_) {});
}

/// Re-opens an existing order at the transfer/receipt step.
Future<void> openOrderSheet(BuildContext context, Map course, Map order) async {
  try {
    final r = await AppState.I.api.get('/api/v1/orders/${order['id']}');
    if (!context.mounted) return;
    final done = await showGlassSheet<bool>(context, builder: (_) => _Checkout(course: course, existing: (r['order'] as Map).cast<String, dynamic>()));
    if (done == true) await AppState.I.refreshHome().catchError((_) {});
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}

class _Checkout extends StatefulWidget {
  const _Checkout({required this.course, this.renew = false, this.existing});
  final Map course;
  final bool renew;
  final Map<String, dynamic>? existing;
  @override
  State<_Checkout> createState() => _CheckoutState();
}

class _CheckoutState extends State<_Checkout> {
  late String _currency;
  final _coupon = TextEditingController();
  Map<String, dynamic>? _quote;
  List<Map> _methods = const [];
  String? _method;
  Map<String, dynamic>? _order;
  bool _busy = false, _uploaded = false, _activated = false, _couponOk = false;

  @override
  void initState() {
    super.initState();
    final prices = (widget.course['prices'] as Map?) ?? const {};
    _currency = displayPrice(widget.course)?.key ?? (prices.keys.isNotEmpty ? prices.keys.first as String : 'USD');
    _order = widget.existing;
    if (_order == null) { _loadQuote(); _loadMethods(); }
  }

  Future<void> _loadMethods() async {
    try {
      final r = await AppState.I.api.get('/api/v1/payment-methods');
      if (mounted) setState(() => _methods = ((r['items'] as List?) ?? const []).cast<Map>());
    } catch (_) {}
  }

  Future<void> _loadQuote({bool withCoupon = false}) async {
    try {
      final q = await AppState.I.api.post('/api/v1/quote', {'courseId': widget.course['id'], 'currency': _currency, if (withCoupon && _coupon.text.trim().isNotEmpty) 'coupon': _coupon.text.trim()});
      if (!mounted) return;
      setState(() { _quote = (q as Map).cast<String, dynamic>(); _couponOk = withCoupon && q['coupon'] != null; });
      if (withCoupon && q['coupon'] != null) { Sounds.play(Tone.success, volume: 0.35); showToast(context, context.t('checkout.coupon_applied'), success: true); }
    } catch (e) {
      if (mounted) { showError(context, e); if (withCoupon) setState(() => _couponOk = false); }
    }
  }

  List<Map> get _usable => _methods.where((m) => ((m['currencies'] as List?) ?? const []).contains(_currency)).toList();

  Future<void> _create() async {
    final free = ((_quote?['finalMinor'] as int?) ?? 1) == 0;
    if (!free && _method == null) { showToast(context, context.t('checkout.pay_method')); return; }
    setState(() => _busy = true);
    try {
      final r = await AppState.I.api.post('/api/v1/orders', {'courseId': widget.course['id'], 'currency': _currency, if (_method != null) 'methodId': _method, if (_couponOk) 'coupon': _coupon.text.trim()});
      if (!mounted) return;
      await AppState.I.prefs.setString('currency', _currency);
      setState(() { _order = (r['order'] as Map).cast<String, dynamic>(); _activated = r['activated'] == true; });
      if (_activated) Sounds.play(Tone.success);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _upload() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85, maxWidth: 2200);
    if (x == null) return;
    setState(() => _busy = true);
    try {
      final bytes = await x.readAsBytes();
      await AppState.I.api.upload('/api/v1/orders/${_order!['id']}/receipt', bytes, x.name);
      if (!mounted) return;
      Sounds.play(Tone.success);
      setState(() => _uploaded = true);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 14, 22, 22),
      child: AnimatedSize(
        duration: const Duration(milliseconds: 380),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 380),
          transitionBuilder: (c, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0.06, 0), end: Offset.zero).animate(a), child: c)),
          child: _activated
              ? _Done(key: const ValueKey('a'), icon: Icons.verified_rounded, title: s.t('checkout.activated'), onOk: () => Navigator.pop(context, true))
              : _uploaded
                  ? _Done(key: const ValueKey('u'), icon: Icons.mark_email_read_rounded, title: s.t('checkout.receipt_done'), subtitle: '${s.t('checkout.order_no')}: ${_order?['number']}', onOk: () => Navigator.pop(context, true))
                  : _order != null
                      ? _transfer(context)
                      : _choose(context),
        ),
      ),
    );
  }

  Widget _choose(BuildContext context) {
    final s = context.s;
    final prices = ((widget.course['prices'] as Map?) ?? const {}).keys.cast<String>().toList();
    final q = _quote;
    return Column(key: const ValueKey('c'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(widget.renew ? s.t('checkout.renew_title') : s.t('checkout.title'), style: context.tt.titleLarge, textAlign: TextAlign.center),
      const SizedBox(height: 4),
      Text(s.pick(widget.course['title']), style: TextStyle(color: context.pal.muted), textAlign: TextAlign.center),
      const SizedBox(height: 18),
      if (prices.length > 1) ...[
        Text(s.t('checkout.currency'), style: context.tt.titleSmall),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          segments: [for (final c in prices) ButtonSegment(value: c, label: Text(s.t('common.currency_$c')))],
          selected: {_currency},
          showSelectedIcon: false,
          onSelectionChanged: (v) { setState(() { _currency = v.first; _method = null; _quote = null; }); _loadQuote(withCoupon: _couponOk); },
        ),
        const SizedBox(height: 16),
      ],
      Row(children: [
        Expanded(child: ShuelaField(controller: _coupon, hint: s.t('checkout.coupon'), icon: Icons.local_offer_outlined, textDirection: TextDirection.ltr)),
        const SizedBox(width: 10),
        SizedBox(width: 96, child: SoftButton(label: s.t('checkout.apply'), height: 58, onPressed: () => _loadQuote(withCoupon: true))),
      ]),
      const SizedBox(height: 16),
      GlassCard(child: q == null ? const Center(child: Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator())) : Column(children: [
        _row(context, s.t('checkout.duration'), '${q['days']} ${s.t('checkout.days')}'),
        if ((q['discountMinor'] as int? ?? 0) > 0) _row(context, s.t('home.discount'), '- ${money(q['discountMinor'] as int, _currency, ar: s.ar)}', color: context.pal.success),
        const Divider(height: 22),
        _row(context, s.t('checkout.total'), money(q['finalMinor'] as int, _currency, ar: s.ar), big: true),
      ])),
      if (q != null && (q['finalMinor'] as int) > 0) ...[
        const SizedBox(height: 18),
        Text(s.t('checkout.pay_method'), style: context.tt.titleSmall),
        const SizedBox(height: 8),
        if (_usable.isEmpty) Text(s.t('checkout.no_methods'), style: TextStyle(color: context.pal.notice)),
        for (final m in _usable)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Pressable(
              onTap: () => setState(() => _method = m['id'] as String),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: context.pal.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: _method == m['id'] ? context.cs.primary : context.pal.border, width: _method == m['id'] ? 1.6 : 1)),
                child: Row(children: [
                  Icon(Icons.account_balance_rounded, color: context.cs.primary),
                  const SizedBox(width: 12),
                  Expanded(child: Text(s.pick(m['name']), style: context.tt.titleMedium)),
                  AnimatedScale(scale: _method == m['id'] ? 1 : 0, duration: const Duration(milliseconds: 220), curve: Curves.easeOutBack, child: Icon(Icons.check_circle_rounded, color: context.cs.primary)),
                ]),
              ),
            ),
          ),
      ],
      const SizedBox(height: 18),
      PrimaryButton(label: q != null && q['finalMinor'] == 0 ? s.t('checkout.free_activate') : s.t('checkout.continue'), loading: _busy, onPressed: q == null ? null : _create),
    ]);
  }

  Widget _transfer(BuildContext context) {
    final s = context.s;
    final o = _order!;
    final method = ((o['snapshot'] as Map?)?['method'] as Map?) ?? const {};
    final reupload = o['status'] == 'reupload_requested';
    return Column(key: const ValueKey('t'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(s.t('checkout.transfer_to'), style: context.tt.titleLarge, textAlign: TextAlign.center),
      const SizedBox(height: 6),
      Text('${s.t('checkout.order_no')}: ${o['number']}', textAlign: TextAlign.center, style: TextStyle(color: context.pal.muted, fontWeight: FontWeight.w700)),
      if (reupload) ...[
        const SizedBox(height: 12),
        Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: context.pal.notice.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(14)), child: Text('${s.t('checkout.reupload_needed')}${(o['decisionReason'] as String?)?.isNotEmpty == true ? ': ${o['decisionReason']}' : ''}', style: TextStyle(color: context.pal.notice, fontWeight: FontWeight.w700))),
      ],
      const SizedBox(height: 16),
      GlassCard(child: Column(children: [
        _copyRow(context, Icons.account_balance_rounded, s.pick(method['name']), null),
        _copyRow(context, Icons.person_outline_rounded, s.t('checkout.beneficiary'), method['beneficiary'] as String?),
        _copyRow(context, Icons.numbers_rounded, s.t('checkout.account'), method['account'] as String?),
        _copyRow(context, Icons.payments_outlined, s.t('checkout.amount'), money(o['finalMinor'] as int, o['currency'] as String, ar: s.ar), raw: ((o['finalMinor'] as int) / 100).toStringAsFixed((o['finalMinor'] as int) % 100 == 0 ? 0 : 2)),
      ])),
      const SizedBox(height: 18),
      PrimaryButton(label: s.t('checkout.upload_receipt'), icon: Icons.upload_rounded, loading: _busy, onPressed: _upload),
    ]);
  }

  Widget _row(BuildContext context, String a, String b, {bool big = false, Color? color}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(child: Text(a, style: big ? context.tt.titleMedium : TextStyle(color: context.pal.muted))),
          Text(b, style: TextStyle(fontWeight: FontWeight.w800, fontSize: big ? 22 : 15, color: color ?? (big ? context.cs.primary : null))),
        ]),
      );

  Widget _copyRow(BuildContext context, IconData icon, String label, String? value, {String? raw}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Icon(icon, size: 20, color: context.pal.muted),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: TextStyle(color: value == null ? null : context.pal.muted, fontSize: value == null ? 16 : 13, fontWeight: value == null ? FontWeight.w800 : FontWeight.w600)),
            if (value != null) SelectableText(value, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
          ])),
          if (value != null)
            IconButton(
              tooltip: context.t('checkout.copy'),
              onPressed: () { Clipboard.setData(ClipboardData(text: raw ?? value)); HapticFeedback.lightImpact(); showToast(context, context.t('checkout.copied'), success: true); },
              icon: const Icon(Icons.copy_rounded, size: 20),
            ),
        ]),
      );
}

class _Done extends StatelessWidget {
  const _Done({super.key, required this.icon, required this.title, this.subtitle, required this.onOk});
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onOk;
  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        const SizedBox(height: 10),
        TweenAnimationBuilder<double>(tween: Tween(begin: 0, end: 1), duration: const Duration(milliseconds: 700), curve: Curves.elasticOut, builder: (_, v, child) => Transform.scale(scale: v, child: child), child: Container(width: 92, height: 92, decoration: BoxDecoration(shape: BoxShape.circle, color: context.pal.success.withValues(alpha: 0.12)), child: Icon(icon, size: 48, color: context.pal.success))),
        const SizedBox(height: 18),
        Text(title, textAlign: TextAlign.center, style: context.tt.titleMedium?.copyWith(height: 1.6)),
        if (subtitle != null) ...[const SizedBox(height: 6), Text(subtitle!, style: TextStyle(color: context.pal.muted, fontWeight: FontWeight.w700))],
        const SizedBox(height: 22),
        PrimaryButton(label: context.t('common.ok'), onPressed: onOk),
      ]);
}
