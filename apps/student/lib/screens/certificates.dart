// «شهاداتي»: list, the certificate on screen exactly as its PDF, saving and sharing the PDF,
// WhatsApp sharing of the public verification link.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shuela_ui/shuela_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/app_state.dart';

class CertificatesScreen extends StatefulWidget {
  const CertificatesScreen({super.key});
  @override
  State<CertificatesScreen> createState() => _CertificatesScreenState();
}

class _CertificatesScreenState extends State<CertificatesScreen> {
  List<Map>? _items;
  Object? _err;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    final app = AppState.I;
    if (!app.signedIn) return;
    final acc = app.token!.substring(0, 8);
    if (_items == null) { final c = await Api.getLocal(acc, 'certs'); if (c is List && mounted) setState(() => _items = c.cast<Map>()); }
    try {
      final r = await app.api.get('/api/v1/certificates');
      final items = ((r['items'] as List?) ?? const []).cast<Map>();
      Api.putLocal(acc, 'certs', items);
      if (mounted) setState(() { _items = items; _err = null; });
    } catch (e) { if (mounted) setState(() => _err = e); }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final items = _items;
    return DotsRefresh(
      onRefresh: _load,
      child: CustomScrollView(physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()), slivers: [
        SliverToBoxAdapter(child: ShuelaTopBar(title: s.t('certs.title'), showBack: false)),
        if (items == null)
          SliverFillRemaining(hasScrollBody: false, child: _err != null ? StateView(kind: StateKind.offline, message: s.t('common.offline'), actionLabel: s.t('common.retry'), onAction: _load) : const Center(child: LoadingDots()))
        else if (items.isEmpty)
          const SliverToBoxAdapter(child: _HowToEarn())
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 2, 20, 130),
            sliver: SliverList.list(children: [
              Padding(padding: const EdgeInsets.fromLTRB(4, 0, 4, 14), child: Text(s.t('certs.intro'), style: TextStyle(color: context.pal.muted, height: 1.6))),
              for (final c in items) Padding(padding: const EdgeInsets.only(bottom: 18), child: _CertificateCard(c: c)),
            ]),
          ),
      ]),
    );
  }
}

/// One certificate as a formal document: a quiet double frame, the course, the holder and the serial.
class _CertificateCard extends StatelessWidget {
  const _CertificateCard({required this.c});
  final Map c;
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final revoked = c['status'] == 'revoked';
    final accent = revoked ? context.pal.muted : context.cs.primary;
    final paper = context.isDark ? const Color(0xFF17171A) : const Color(0xFFFFFDFB);
    final holder = (c['holderName'] as String?) ?? (context.app.me?['fullName'] as String?) ?? '';
    Widget cell(String k, String v, {bool ltr = false}) => Expanded(child: Column(children: [
          Text(k, style: TextStyle(color: context.pal.muted, fontSize: 12, fontWeight: FontWeight.w600)), const SizedBox(height: 3),
          FitText(v, alignment: Alignment.center, textDirection: ltr ? TextDirection.ltr : null, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
        ]));
    final line = Container(width: 1, height: 30, color: context.pal.border);
    return Pressable(
      onTap: () => go(context, CertificateScreen(code: c['code'] as String)),
      radius: 22,
      child: Container(
        padding: const EdgeInsets.all(7),
        decoration: BoxDecoration(color: paper, borderRadius: BorderRadius.circular(22), border: Border.all(color: accent.withValues(alpha: 0.75), width: 1.6), boxShadow: [BoxShadow(color: context.pal.shadow, blurRadius: 26, offset: const Offset(0, 10))]),
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), border: Border.all(color: accent.withValues(alpha: 0.28))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const FlameLogo(height: 30), const SizedBox(width: 10),
              Expanded(child: FitText(s.t('splash.org_name'), style: TextStyle(color: context.pal.muted, fontWeight: FontWeight.w700, fontSize: 13.5))),
              const SizedBox(width: 8),
              Tag(s.t(revoked ? 'certs.revoked' : 'certs.valid'), color: revoked ? context.pal.notice : context.pal.success, icon: revoked ? Icons.block_rounded : Icons.verified_rounded),
            ]),
            const SizedBox(height: 18),
            Text(s.pick(c['courseTitle']), textAlign: TextAlign.center, style: context.tt.titleLarge?.copyWith(fontSize: 20, height: 1.5, fontWeight: FontWeight.w800)),
            if (holder.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(s.t('certs.holder'), textAlign: TextAlign.center, style: TextStyle(color: context.pal.muted, fontSize: 12.5)),
              const SizedBox(height: 2),
              FitText(holder, alignment: Alignment.center, style: TextStyle(color: accent, fontSize: 19, fontWeight: FontWeight.w800, height: 1.5)),
            ],
            const SizedBox(height: 16), Divider(height: 1, color: accent.withValues(alpha: 0.2)), const SizedBox(height: 12),
            Row(children: [cell(s.t('certs.issued'), date(c['issuedAt'] as int, ar: s.ar), ltr: true), line, cell(s.t('certs.score'), '${c['scorePct']}%', ltr: true), line, cell(s.t('certs.number'), '${c['serial'] ?? c['code']}', ltr: true)]),
            const SizedBox(height: 14),
            Container(height: 44, alignment: Alignment.center, decoration: BoxDecoration(color: accent.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(13)), child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.description_outlined, size: 19, color: accent), const SizedBox(width: 8), Text(s.t('certs.view'), style: TextStyle(color: accent, fontWeight: FontWeight.w800)),
            ])),
          ]),
        ),
      ),
    );
  }
}

/// Before the first certificate: what one looks like and the three steps to it.
class _HowToEarn extends StatelessWidget {
  const _HowToEarn();
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return Padding(padding: const EdgeInsets.fromLTRB(20, 4, 20, 130), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ClipRRect(borderRadius: BorderRadius.circular(20), child: Opacity(opacity: context.isDark ? 0.8 : 1, child: const CertificateView(name: ''))),
      const SizedBox(height: 18),
      Text(s.t('certs.empty'), textAlign: TextAlign.center, style: context.tt.titleMedium?.copyWith(height: 1.7)),
      SectionTitle(s.t('certs.steps'), padding: const EdgeInsets.only(top: 22, bottom: 10)),
      GlassCard(color: context.isDark ? null : Colors.white, child: Column(children: [
        for (final (i, icon) in const [(1, Icons.play_lesson_outlined), (2, Icons.fact_check_outlined), (3, Icons.workspace_premium_outlined)])
          Padding(padding: const EdgeInsets.symmetric(vertical: 9), child: Row(children: [
            Container(width: 42, height: 42, decoration: BoxDecoration(color: context.cs.primary.withValues(alpha: 0.09), borderRadius: BorderRadius.circular(13)), child: Icon(icon, color: context.cs.primary, size: 23)),
            const SizedBox(width: 13), Expanded(child: Text(s.t('certs.step$i'), style: const TextStyle(fontWeight: FontWeight.w700, height: 1.5))),
          ])),
      ])),
    ]));
  }
}

class CertificateScreen extends StatefulWidget {
  const CertificateScreen({super.key, required this.code});
  final String code;
  @override
  State<CertificateScreen> createState() => _CertificateScreenState();
}

class _CertificateScreenState extends State<CertificateScreen> {
  Map<String, dynamic>? _d;
  Object? _err;
  bool _busy = false;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    try {
      final r = await AppState.I.api.get('/api/v1/certificates/${widget.code}');
      if (mounted) setState(() => _d = (r as Map).cast<String, dynamic>());
    } catch (e) { if (mounted) setState(() => _err = e); }
  }

  Future<File> _pdf() async {
    final d = _d!;
    final c = (d['certificate'] as Map).cast<String, dynamic>();
    final design = (d['template'] as Map?)?['imageFile'] as String?;
    final bytes = await certificatePdf(
      design: design == null ? null : await AppState.I.api.bytes('/media/p/$design'),
      layout: CertLayout.of((d['template'] as Map?)?['layout']), name: c['holderName'] as String, url: d['verifyUrl'] as String,
    );
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/SHUELA-${c['serial']}.pdf');
    await f.writeAsBytes(bytes, flush: true);
    return f;
  }

  Future<void> _sharePdf() async {
    setState(() => _busy = true);
    try {
      final f = await _pdf();
      await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: 'application/pdf')], text: _d!['verifyUrl'] as String));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _whatsapp() async {
    final s = context.s;
    final c = _d!['certificate'] as Map;
    final text = '${s.ar ? 'شهادتي في دورة' : 'My certificate in'} «${s.pick(c['courseTitle'])}» — ${_d!['verifyUrl']}';
    final uri = Uri.parse('https://wa.me/?text=${Uri.encodeComponent(text)}');
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) && mounted) showToast(context, s.t('common.error'));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final d = _d;
    if (d == null) return Scaffold(appBar: ShuelaTopBar(title: s.t('certs.title')), body: _err != null ? StateView(kind: StateKind.error, message: _err.toString(), actionLabel: s.t('common.retry'), onAction: _load) : const Center(child: LoadingDots()));
    final c = (d['certificate'] as Map).cast<String, dynamic>();
    final revoked = c['status'] == 'revoked';
    final design = (d['template'] as Map?)?['imageFile'] as String?;
    return Scaffold(
      appBar: ShuelaTopBar(title: s.pick(c['courseTitle'])),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 40), children: [
        Reveal(child: Container(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.14), blurRadius: 28, offset: const Offset(0, 12))]),
          child: ClipRRect(borderRadius: BorderRadius.circular(16), child: InteractiveViewer(maxScale: 4, child: CertificateView(
            design: design == null ? null : CachedPicture(AppState.I.media(design)), layout: CertLayout.of((d['template'] as Map?)?['layout']),
            name: c['holderName'] as String, url: d['verifyUrl'] as String,
          ))),
        )),
        const SizedBox(height: 18),
        if (revoked) GlassCard(color: context.pal.notice.withValues(alpha: 0.08), child: Text(s.t('certs.revoked'), style: TextStyle(color: context.pal.notice, fontWeight: FontWeight.w800)))
        else GlassCard(child: Row(children: [Icon(Icons.verified_rounded, color: context.pal.success), const SizedBox(width: 10), Expanded(child: Text(s.t('certs.verified'), style: context.tt.bodyMedium))])),
        const SizedBox(height: 12),
        GlassCard(child: Column(children: [
          _kv(context, s.t('certs.number'), c['serial'] as String),
          _kv(context, s.t('certs.issued'), date(c['issuedAt'] as int, ar: s.ar)),
          _kv(context, s.t('certs.link'), d['verifyUrl'] as String, copy: true),
        ])),
        const SizedBox(height: 18),
        if (!revoked) ...[
          PrimaryButton(label: s.t('certs.download'), icon: Icons.picture_as_pdf_rounded, loading: _busy, onPressed: _sharePdf),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: SoftButton(label: s.t('certs.whatsapp'), leading: const Icon(Icons.chat_rounded, color: Color(0xFF25D366)), onPressed: _whatsapp)),
            const SizedBox(width: 10),
            Expanded(child: SoftButton(label: s.t('certs.share'), leading: const Icon(Icons.ios_share_rounded), onPressed: () => SharePlus.instance.share(ShareParams(text: d['verifyUrl'] as String)))),
          ]),
        ],
      ]),
    );
  }

  Widget _kv(BuildContext context, String k, String v, {bool copy = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Text(k, style: TextStyle(color: context.pal.muted)),
          const SizedBox(width: 12),
          Expanded(child: Text(v, textAlign: TextAlign.end, textDirection: TextDirection.ltr, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
          if (copy) IconButton(onPressed: () { Clipboard.setData(ClipboardData(text: v)); showToast(context, context.t('checkout.copied'), success: true); }, icon: const Icon(Icons.copy_rounded, size: 18)),
        ]),
      );
}
