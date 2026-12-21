// Course details (cover, trainer, description, curriculum, reviews with an inline composer) and the checkout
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
            Hero(tag: 'cover-${widget.courseId}', child: ClipRRect(borderRadius: BorderRadius.circular(22), child: AspectRatio(aspectRatio: 16 / 9, child: CourseCover(course: d)))),
            const SizedBox(height: 16),
            Text(s.pick(d['title']), style: context.tt.headlineSmall?.copyWith(fontSize: 24)),
            if (instructor != null) ...[
              const SizedBox(height: 12),
              Row(children: [
                Avatar(url: instructor['photo'] != null ? app.media(instructor['photo'] as String) : null, name: s.pick(instructor['name']), size: 48, square: true),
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
              for (final r in reviews) _ReviewTile(r: r),
              _ReviewComposer(key: ValueKey((personal['myReview'] as Map?)?['stars']), courseId: widget.courseId, mine: personal['myReview'] as Map?, allowed: personal['canReview'] == true, onSent: _load),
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

/// Stars and a short comment written in place, like a small chat box under the reviews.
class _ReviewComposer extends StatefulWidget {
  const _ReviewComposer({super.key, required this.courseId, required this.mine, required this.allowed, required this.onSent});
  final String courseId;
  final Map? mine;
  final bool allowed;
  final VoidCallback onSent;
  @override
  State<_ReviewComposer> createState() => _ReviewComposerState();
}

class _ReviewComposerState extends State<_ReviewComposer> {
  late int _stars = (widget.mine?['stars'] as int?) ?? 0;
  late final _body = TextEditingController(text: widget.mine?['body'] as String?);
  bool _busy = false;

  @override
  void dispose() { _body.dispose(); super.dispose(); }

  Future<void> _send() async {
    final s = context.s;
    if (!widget.allowed) { showToast(context, s.t('course.review_after_sub')); return; }
    if (_stars == 0) { showToast(context, s.t('course.pick_stars')); return; }
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      await AppState.I.api.post('/api/v1/courses/${widget.courseId}/reviews', {'stars': _stars, 'body': _body.text.trim()});
      if (!mounted) return;
      showToast(context, s.t('course.review_sent'), success: true);
      widget.onSent();
    } catch (e) { if (mounted) showError(context, e); } finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return GlassCard(
      color: context.isDark ? null : Colors.white,
      padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 8, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          controller: _body,
          readOnly: !widget.allowed,
          onTap: widget.allowed ? null : () => showToast(context, s.t('course.review_after_sub')),
          minLines: 1, maxLines: 4, maxLength: 1500,
          decoration: InputDecoration(hintText: s.t('course.write_here'), counterText: '', filled: false, isDense: true, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, contentPadding: const EdgeInsets.symmetric(vertical: 10)),
        ),
        Row(children: [
          for (var i = 1; i <= 5; i++)
            IconButton(
              tooltip: '$i/5',
              padding: EdgeInsets.zero, constraints: const BoxConstraints(minWidth: 38, minHeight: 42),
              onPressed: () { if (!widget.allowed) { showToast(context, s.t('course.review_after_sub')); return; } HapticFeedback.selectionClick(); setState(() => _stars = i); },
              icon: Icon(i <= _stars ? Icons.star_rounded : Icons.star_outline_rounded, size: 27, color: context.cs.primary),
            ),
          const Spacer(),
          _busy
              ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)))
              : IconButton(tooltip: s.t('common.send'), onPressed: _send, icon: Icon(Icons.send_rounded, color: context.cs.primary)),
        ]),
      ]),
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
          for (var i = 1; i <= 5; i++) Icon(i <= ((r['stars'] as int?) ?? 0) ? Icons.star_rounded : Icons.star_outline_rounded, size: 17, color: context.cs.primary),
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
