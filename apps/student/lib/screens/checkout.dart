// Subscribing on one page: a small currency control in the top corner → the price → payment methods. Tapping
// a method opens its transfer details right under it with the receipt button. The coupon is at the bottom.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/app_state.dart';
import 'home.dart';
import 'pages.dart';

Future<void> openCheckout(BuildContext context, Map course, {bool renew = false, bool tool = false}) async {
  if (!AppState.I.signedIn) { openTarget(context, 'open_login'); return; }
  final done = await showGlassSheet<bool>(context, builder: (_) => CheckoutSheet(course: course, renew: renew, tool: tool));
  if (done == true) await AppState.I.refreshHome().catchError((_) {});
}

/// Re-opens an order whose receipt was asked for again.
Future<void> openOrderSheet(BuildContext context, Map course, Map order) async {
  try {
    final r = await AppState.I.api.get('/api/v1/orders/${order['id']}');
    if (!context.mounted) return;
    final done = await showGlassSheet<bool>(context, builder: (_) => CheckoutSheet(course: course, existing: (r['order'] as Map).cast<String, dynamic>()));
    if (done == true) await AppState.I.refreshHome().catchError((_) {});
  } catch (e) {
    if (context.mounted) showError(context, e);
  }
}

const kCurrencyFlag = {'YER': '🇾🇪', 'SAR': '🇸🇦', 'USD': '🇺🇸'};

class CheckoutSheet extends StatefulWidget {
  const CheckoutSheet({super.key, required this.course, this.renew = false, this.tool = false, this.existing, this.initialMethod});
  /// A store tool: its price comes with it, there is no coupon and no number of days.
  final bool tool;
  final Map course;
  final bool renew;
  final Map<String, dynamic>? existing;
  final String? initialMethod;
  @override
  State<CheckoutSheet> createState() => _CheckoutSheetState();
}

class _CheckoutSheetState extends State<CheckoutSheet> {
  late String _currency;
  final _coupon = TextEditingController();
  Map<String, dynamic>? _quote;
  List<Map>? _methods;
  String? _method, _busy;
  Map<String, dynamic>? _order;
  bool _uploaded = false, _activated = false, _couponOk = false, _couponOpen = false;

  @override
  void initState() {
    super.initState();
    final prices = (widget.course['prices'] as Map?) ?? const {};
    _currency = displayPrice(widget.course)?.key ?? (prices.keys.isNotEmpty ? prices.keys.first as String : 'USD');
    _order = widget.existing;
    if (_order == null) { _loadQuote(); _loadMethods(); }
  }

  @override
  void dispose() { _coupon.dispose(); super.dispose(); }

  Future<void> _loadMethods() async {
    try {
      final r = await AppState.I.api.get('/api/v1/payment-methods');
      if (mounted) setState(() { _methods = ((r['items'] as List?) ?? const []).cast<Map>(); _method ??= widget.initialMethod; });
    } catch (e) { if (mounted) { setState(() => _methods = const []); showError(context, e); } }
  }

  Future<void> _loadQuote({bool withCoupon = false}) async {
    final currency = _currency;
    if (widget.tool) {
      final price = ((widget.course['prices'] as Map?)?[currency] as Map?)?['price'];
      if (price is int) setState(() { _quote = {'finalMinor': price, 'discountMinor': 0}; _order = null; });
      return;
    }
    try {
      final q = await AppState.I.api.post('/api/v1/quote', {'courseId': widget.course['id'], 'currency': currency, if (withCoupon && _coupon.text.trim().isNotEmpty) 'coupon': _coupon.text.trim()});
      if (!mounted || currency != _currency) return;
      final fresh = withCoupon && q['coupon'] != null && !_couponOk;
      setState(() { _quote = (q as Map).cast<String, dynamic>(); _couponOk = withCoupon && q['coupon'] != null; _order = null; });
      if (fresh) { Sounds.play(Tone.success, volume: 0.35); showToast(context, context.t('checkout.coupon_applied'), success: true); }
    } catch (e) {
      if (!mounted || currency != _currency) return;
      showError(context, e);
      if (withCoupon) { setState(() => _couponOk = false); if (_quote == null) _loadQuote(); }
    }
  }

  Future<Map<String, dynamic>> _create(String? method) async {
    final r = widget.tool ? await AppState.I.api.post('/api/v1/tools/${widget.course['id']}/orders', {'currency': _currency, 'methodId': ?method}) : await AppState.I.api.post('/api/v1/orders', {'courseId': widget.course['id'], 'currency': _currency, 'methodId': ?method, if (_couponOk) 'coupon': _coupon.text.trim()});
    AppState.I.prefs.setString('currency', _currency);
    _activated = r['activated'] == true;
    return (r['order'] as Map).cast<String, dynamic>();
  }

  Future<void> _free() async {
    setState(() => _busy = 'free');
    try {
      await _create(null);
      if (_activated) Sounds.play(Tone.success);
    } catch (e) { if (mounted) showError(context, e); } finally { if (mounted) setState(() => _busy = null); }
  }

  /// Picks the picture first, then makes the order and sends the receipt in one go.
  Future<void> _upload(String? method) async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 82, maxWidth: 1800);
    if (x == null || !mounted) return;
    setState(() => _busy = method ?? 'order');
    try {
      final bytes = await x.readAsBytes();
      final keep = _order != null && (widget.existing != null || (_order!['methodPicked'] == method));
      final o = keep ? _order! : (await _create(method)..['methodPicked'] = method);
      _order = o;
      await AppState.I.api.upload('/api/v1/orders/${o['id']}/receipt', bytes, x.name);
      if (!mounted) return;
      Sounds.play(Tone.success);
      setState(() => _uploaded = true);
      AppState.I.refreshHome().catchError((_) {});
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 380),
        transitionBuilder: (c, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0.06, 0), end: Offset.zero).animate(a), child: c)),
        child: _activated
            ? _Done(key: const ValueKey('a'), icon: Icons.verified_rounded, title: s.t(widget.tool ? 'store.open_mine' : 'checkout.activated'), onOk: () => Navigator.pop(context, true))
            : _uploaded
                ? _Done(key: const ValueKey('u'), icon: Icons.mark_email_read_rounded, title: s.t(widget.tool || _order?['kind'] == 'tool' ? 'store.bought' : 'checkout.receipt_done'), subtitle: '${s.t('checkout.order_no')}: ${_order?['number']}', onOk: () => Navigator.pop(context, true))
                : widget.existing != null ? _again(context) : _page(context),
      ),
    );
  }

  Widget _page(BuildContext context) {
    final s = context.s;
    final prices = ((widget.course['prices'] as Map?) ?? const {}).keys.cast<String>().toList();
    final q = _quote;
    final total = q?['finalMinor'] as int?;
    final off = (q?['discountMinor'] as int?) ?? 0;
    return Column(key: const ValueKey('c'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // The small currency control stays in the physical left corner in both languages.
      Row(textDirection: TextDirection.ltr, children: [
        if (prices.length > 1) _CurrencyMenu(value: _currency, all: prices, onPick: (c) {
          if (c == _currency) return;
          HapticFeedback.selectionClick();
          setState(() { _currency = c; _quote = null; _order = null; });
          _loadQuote(withCoupon: _couponOk);
        }),
        const SizedBox(width: 12),
        Expanded(child: Directionality(textDirection: Directionality.of(context), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.tool ? s.t('store.buy_now') : widget.renew ? s.t('checkout.renew_title') : s.t('checkout.title'), style: context.tt.titleLarge),
          Text(s.pick(widget.course['title']), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.pal.muted)),
        ]))),
      ]),
      const SizedBox(height: 14),
      SizedBox(
        height: 74,
        child: Center(child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 280),
          child: total == null ? const LoadingDots() : Column(key: ValueKey('$_currency$total'), mainAxisSize: MainAxisSize.min, children: [
            Text(money(total, _currency, ar: s.ar), style: TextStyle(fontSize: 34, height: 1.25, fontWeight: FontWeight.w800, color: priceGreen(context))),
            if (q?['days'] != null) Text.rich(TextSpan(children: [
              if (off > 0) TextSpan(text: '${money(q!['baseMinor'] as int, _currency, ar: s.ar)}   ', style: const TextStyle(decoration: TextDecoration.lineThrough)),
              TextSpan(text: daysText(q!['days'] as int, ar: s.ar)),
            ]), style: TextStyle(color: context.pal.muted, fontWeight: FontWeight.w600)),
          ]),
        )),
      ),
      const SizedBox(height: 14),
      if (total == 0) PrimaryButton(label: s.t('checkout.free_activate'), loading: _busy != null, onPressed: _free)
      else ...[
        Text(s.t('checkout.pay_method'), style: context.tt.titleMedium),
        const SizedBox(height: 10),
        if (_methods == null) for (var i = 0; i < 4; i++) const Padding(padding: EdgeInsets.only(bottom: 9), child: Skeleton(height: 66, radius: 18))
        else if (_methods!.isEmpty) Text(s.t('checkout.no_methods'), style: TextStyle(color: context.pal.notice))
        else for (final m in _methods!) _MethodCard(
          method: m, open: _method == m['id'], busy: _busy == m['id'],
          amount: total == null ? null : money(total, _currency, ar: s.ar), rawAmount: total == null ? null : _raw(total),
          onTap: () { HapticFeedback.selectionClick(); setState(() => _method = _method == m['id'] ? null : m['id'] as String); },
          onUpload: _busy != null || total == null ? null : () => _upload(m['id'] as String),
        ),
      ],
      const SizedBox(height: 6),
      // Coupon: one small line; it opens only for those who have one.
      if (!widget.tool) AnimatedSize(
        duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic, alignment: Alignment.topCenter,
        child: _couponOpen || _couponOk
            ? Row(children: [
                Expanded(child: SizedBox(height: 44, child: TextField(
                  controller: _coupon, textDirection: TextDirection.ltr, textInputAction: TextInputAction.done, onSubmitted: (_) => _loadQuote(withCoupon: true),
                  onChanged: (_) { if (_couponOk) { setState(() => _couponOk = false); _loadQuote(); } },
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  decoration: InputDecoration(hintText: s.t('checkout.coupon'), isDense: true, contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11), suffixIcon: _couponOk ? Icon(Icons.check_circle_rounded, color: context.pal.success, size: 20) : null),
                ))),
                TextButton(onPressed: () { FocusScope.of(context).unfocus(); _loadQuote(withCoupon: true); }, child: Text(s.t('checkout.apply'))),
              ])
            : Align(alignment: AlignmentDirectional.centerStart, child: TextButton.icon(onPressed: () => setState(() => _couponOpen = true), icon: const Icon(Icons.local_offer_outlined, size: 17), label: Text(s.t('checkout.coupon'), style: const TextStyle(fontSize: 13.5)))),
      ),
    ]);
  }

  /// The administration asked for a clearer picture: same order, same account.
  Widget _again(BuildContext context) {
    final s = context.s;
    final o = _order!;
    final m = ((o['snapshot'] as Map?)?['method'] as Map?) ?? const {};
    return Column(key: const ValueKey('t'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(s.t('checkout.reupload_needed'), style: context.tt.titleLarge, textAlign: TextAlign.center),
      Text('${s.t('checkout.order_no')}: ${o['number']}', textAlign: TextAlign.center, style: TextStyle(color: context.pal.muted, fontWeight: FontWeight.w700)),
      if ((o['decisionReason'] as String?)?.isNotEmpty == true) Padding(padding: const EdgeInsets.only(top: 8), child: Text(o['decisionReason'] as String, textAlign: TextAlign.center, style: TextStyle(color: context.pal.notice, fontWeight: FontWeight.w700))),
      const SizedBox(height: 14),
      GlassCard(child: _TransferDetails(method: m, amount: money(o['finalMinor'] as int, o['currency'] as String, ar: s.ar), rawAmount: _raw(o['finalMinor'] as int))),
      const SizedBox(height: 14),
      _ReceiptButton(busy: _busy != null, onTap: _busy != null ? null : () => _upload(null)),
    ]);
  }

  String _raw(int minor) => (minor / 100).toStringAsFixed(minor % 100 == 0 ? 0 : 2);
}

/// Flag, code and an arrow.
class _CurrencyMenu extends StatelessWidget {
  const _CurrencyMenu({required this.value, required this.all, required this.onPick});
  final String value;
  final List<String> all;
  final ValueChanged<String> onPick;
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return PopupMenuButton<String>(
      tooltip: s.t('checkout.currency'),
      position: PopupMenuPosition.under,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      onSelected: onPick,
      itemBuilder: (_) => [for (final c in all) PopupMenuItem(value: c, height: 46, child: Row(children: [
        Text(kCurrencyFlag[c] ?? '🏳️', style: const TextStyle(fontSize: 22, height: 1.2)),
        const SizedBox(width: 12),
        Expanded(child: Text(s.t('common.currency_$c'), style: const TextStyle(fontWeight: FontWeight.w700))),
        if (c == value) Icon(Icons.check_rounded, color: context.cs.primary, size: 19),
      ]))],
      child: Container(
        height: 40, padding: const EdgeInsets.symmetric(horizontal: 11),
        decoration: BoxDecoration(color: context.pal.field, borderRadius: BorderRadius.circular(14), border: Border.all(color: context.pal.border)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(kCurrencyFlag[value] ?? '🏳️', style: const TextStyle(fontSize: 21, height: 1.2)),
          const SizedBox(width: 3),
          const Icon(Icons.keyboard_arrow_down_rounded, size: 21),
        ]),
      ),
    );
  }
}

class _MethodCard extends StatelessWidget {
  const _MethodCard({required this.method, required this.open, required this.busy, required this.amount, required this.rawAmount, required this.onTap, required this.onUpload});
  final Map method;
  final bool open, busy;
  final String? amount, rawAmount;
  final VoidCallback onTap;
  final VoidCallback? onUpload;
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final app = context.app;
    final logos = ((method['logos'] as List?) ?? const []).cast<String>();
    final network = method['kind'] == 'network';
    final ready = method['ready'] == true;
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        decoration: BoxDecoration(color: context.isDark ? context.pal.card : Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: open ? context.cs.primary : context.pal.border, width: open ? 1.6 : 1)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Semantics(button: true, expanded: open, child: Pressable(
            onTap: onTap, glow: false,
            child: Padding(padding: const EdgeInsets.all(11), child: Row(children: [
              if (logos.isEmpty) PayLogo('', size: 44, media: app.media)
              else if (network) Container(width: 44, height: 44, decoration: BoxDecoration(color: context.cs.primary.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(11)), child: Icon(Icons.swap_horiz_rounded, color: context.cs.primary, size: 26))
              else for (var i = 0; i < logos.length; i++) Padding(padding: EdgeInsetsDirectional.only(start: i == 0 ? 0 : 6), child: PayLogo(logos[i], size: 44, media: app.media)),
              const SizedBox(width: 12),
              Expanded(child: Text(s.pick(method['name']), maxLines: 2, style: context.tt.titleMedium?.copyWith(height: 1.35))),
              AnimatedRotation(turns: open ? 0.5 : 0, duration: const Duration(milliseconds: 240), child: Icon(Icons.expand_more_rounded, color: open ? context.cs.primary : context.pal.muted)),
            ])),
          )),
          AnimatedSize(
            duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic, alignment: Alignment.topCenter,
            child: !open ? const SizedBox(width: double.infinity) : Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (ready) _TransferDetails(method: method, amount: amount, rawAmount: rawAmount)
                else ...[
                  Text(s.t('checkout.method_soon'), style: TextStyle(color: context.pal.muted, height: 1.6)),
                  Align(alignment: AlignmentDirectional.centerStart, child: TextButton.icon(onPressed: () => openTarget(context, 'support'), icon: const Icon(Icons.support_agent_rounded, size: 19), label: Text(s.t('account.support')))),
                ],
                if (network) Padding(padding: const EdgeInsets.only(top: 12), child: Wrap(spacing: 9, runSpacing: 9, children: [for (final l in logos) PayLogo(l, size: 42, media: app.media)])),
                if (ready) ...[const SizedBox(height: 14), _ReceiptButton(busy: busy, onTap: onUpload)],
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

class _ReceiptButton extends StatelessWidget {
  const _ReceiptButton({required this.busy, required this.onTap});
  final bool busy;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => PrimaryButton(label: context.t('checkout.upload_receipt'), icon: Icons.receipt_long_rounded, height: 52, loading: busy, onPressed: onTap);
}

class _TransferDetails extends StatelessWidget {
  const _TransferDetails({required this.method, required this.amount, required this.rawAmount});
  final Map method;
  final String? amount, rawAmount;
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final note = s.pick(method['instructions']);
    final who = (method['beneficiary'] as String?) ?? '';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (who.isNotEmpty) _row(context, s.t('checkout.beneficiary'), who),
      _row(context, s.t('checkout.account'), (method['account'] as String?) ?? ''),
      if (amount != null) _row(context, s.t('checkout.amount'), amount!, raw: rawAmount),
      if (note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(note, style: TextStyle(color: context.pal.muted, height: 1.6))),
    ]);
  }

  Widget _row(BuildContext context, String label, String value, {String? raw}) => Row(children: [
        Expanded(child: Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: TextStyle(color: context.pal.muted, fontSize: 12.5, fontWeight: FontWeight.w600)),
          SelectableText(value, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, height: 1.4)),
        ]))),
        IconButton(
          tooltip: context.t('checkout.copy'),
          onPressed: () { Clipboard.setData(ClipboardData(text: raw ?? value)); HapticFeedback.lightImpact(); showToast(context, context.t('checkout.copied'), success: true); },
          icon: const Icon(Icons.copy_rounded, size: 19),
        ),
      ]);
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
