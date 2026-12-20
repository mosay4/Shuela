// «شهاداتي»: list, an on-screen certificate, a PDF (Arabic font + verification QR) to save/share,
// WhatsApp sharing of the public verification link.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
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
    return RefreshIndicator(
      onRefresh: _load,
      child: CustomScrollView(physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()), slivers: [
        SliverToBoxAdapter(child: ShuelaTopBar(title: s.t('certs.title'), showBack: false)),
        if (items == null)
          SliverFillRemaining(hasScrollBody: false, child: _err != null ? StateView(kind: StateKind.offline, message: s.t('common.offline'), actionLabel: s.t('common.retry'), onAction: _load) : const Center(child: CircularProgressIndicator()))
        else if (items.isEmpty)
          SliverFillRemaining(hasScrollBody: false, child: StateView(kind: StateKind.empty, message: s.t('certs.empty')))
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 120),
            sliver: SliverList.builder(itemCount: items.length, itemBuilder: (context, i) {
              final c = items[i];
              final revoked = c['status'] == 'revoked';
              return Reveal(delayMs: 50 * i, child: Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: GlassCard(
                  onTap: () => go(context, CertificateScreen(code: c['code'] as String)),
                  child: Row(children: [
                    Container(width: 58, height: 58, decoration: BoxDecoration(color: (revoked ? context.pal.muted : context.cs.primary).withValues(alpha: 0.1), borderRadius: BorderRadius.circular(16)), child: Icon(Icons.workspace_premium_rounded, color: revoked ? context.pal.muted : context.cs.primary, size: 32)),
                    const SizedBox(width: 14),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(s.pick(c['courseTitle']), style: context.tt.titleMedium),
                      const SizedBox(height: 4),
                      Text('${s.t('certs.issued')}: ${date(c['issuedAt'] as int, ar: s.ar)} • ${c['scorePct']}%', style: TextStyle(color: context.pal.muted, fontSize: 13)),
                    ])),
                    if (revoked) Tag(s.t('certs.revoked'), color: context.pal.notice),
                  ]),
                ),
              ));
            }),
          ),
      ]),
    );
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
    final s = context.s;
    final bold = pw.Font.ttf(await rootBundle.load('packages/shuela_ui/assets/fonts/Almarai-ExtraBold.ttf'));
    final reg = pw.Font.ttf(await rootBundle.load('packages/shuela_ui/assets/fonts/Almarai-Regular.ttf'));
    final tpl = (d['template'] as Map?)?['imageFile'] as String?;
    Uint8List? bg;
    if (tpl != null) { try { bg = await AppState.I.api.bytes('/media/p/$tpl'); } catch (_) {} }
    const red = PdfColor.fromInt(0xFFA00102);
    final doc = pw.Document(theme: pw.ThemeData.withFont(base: reg, bold: bold));
    doc.addPage(pw.Page(
      pageFormat: PdfPageFormat.a4.landscape,
      margin: pw.EdgeInsets.zero,
      textDirection: pw.TextDirection.rtl,
      build: (_) => pw.Stack(children: [
        if (bg != null) pw.Positioned.fill(child: pw.Image(pw.MemoryImage(bg), fit: pw.BoxFit.cover))
        else pw.Positioned.fill(child: pw.Container(margin: const pw.EdgeInsets.all(22), decoration: pw.BoxDecoration(border: pw.Border.all(color: red, width: 3), borderRadius: pw.BorderRadius.circular(14)))),
        pw.Positioned.fill(child: pw.Padding(
          padding: const pw.EdgeInsets.fromLTRB(70, 60, 70, 50),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
            pw.Text('مؤسسة شعلة التعليمية', style: pw.TextStyle(font: bold, fontSize: 22, color: red)),
            pw.SizedBox(height: 26),
            pw.Text('شهادة إتمام', style: pw.TextStyle(font: bold, fontSize: 40)),
            pw.SizedBox(height: 18),
            pw.Text('تشهد مؤسسة شعلة التعليمية بأن', style: const pw.TextStyle(fontSize: 16)),
            pw.SizedBox(height: 10),
            pw.Text(c['holderName'] as String, style: pw.TextStyle(font: bold, fontSize: 32, color: red)),
            pw.SizedBox(height: 10),
            pw.Text('قد أتمّ بنجاح دورة', style: const pw.TextStyle(fontSize: 16)),
            pw.SizedBox(height: 8),
            pw.Text(s.pick(c['courseTitle']), style: pw.TextStyle(font: bold, fontSize: 24)),
            pw.SizedBox(height: 8),
            pw.Text('بدرجة ${c['scorePct']}%', style: const pw.TextStyle(fontSize: 16)),
            pw.Spacer(),
            pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
              pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.Text('رقم الشهادة: ${c['serial']}', style: const pw.TextStyle(fontSize: 12)),
                pw.Text('رمز التحقق: ${c['code']}', style: const pw.TextStyle(fontSize: 12)),
                pw.Text('تاريخ الإصدار: ${date(c['issuedAt'] as int, ar: true)}', style: const pw.TextStyle(fontSize: 12)),
              ]),
              pw.Spacer(),
              pw.Column(children: [
                pw.BarcodeWidget(barcode: pw.Barcode.qrCode(), data: d['verifyUrl'] as String, width: 84, height: 84, color: PdfColors.black),
                pw.SizedBox(height: 4),
                pw.Text('امسح للتحقق', style: const pw.TextStyle(fontSize: 10)),
              ]),
            ]),
          ]),
        )),
      ]),
    ));
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/SHUELA-${c['serial']}.pdf');
    await f.writeAsBytes(await doc.save(), flush: true);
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
    if (d == null) return Scaffold(appBar: ShuelaTopBar(title: s.t('certs.title')), body: _err != null ? StateView(kind: StateKind.error, message: _err.toString(), actionLabel: s.t('common.retry'), onAction: _load) : const Center(child: CircularProgressIndicator()));
    final c = (d['certificate'] as Map).cast<String, dynamic>();
    final revoked = c['status'] == 'revoked';
    return Scaffold(
      appBar: ShuelaTopBar(title: s.pick(c['courseTitle'])),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 40), children: [
        Reveal(child: AspectRatio(
          aspectRatio: 1.414,
          child: Container(
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 30, offset: const Offset(0, 14))]),
            padding: const EdgeInsets.all(10),
            child: Container(
              decoration: BoxDecoration(border: Border.all(color: kRed, width: 2), borderRadius: BorderRadius.circular(12)),
              padding: const EdgeInsets.all(14),
              child: FittedBox(child: SizedBox(width: 560, height: 370, child: DefaultTextStyle(
                style: const TextStyle(color: Colors.black, fontFamily: 'packages/shuela_ui/Almarai'),
                child: Column(children: [
                  const Row(mainAxisAlignment: MainAxisAlignment.center, children: [FlameLogo(height: 34), SizedBox(width: 8), Text('مؤسسة شعلة التعليمية', style: TextStyle(color: kRed, fontWeight: FontWeight.w800, fontSize: 18))]),
                  const SizedBox(height: 16),
                  const Text('شهادة إتمام', style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 10),
                  const Text('تشهد مؤسسة شعلة التعليمية بأن', style: TextStyle(fontSize: 14)),
                  const SizedBox(height: 6),
                  Text(c['holderName'] as String, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: kRed)),
                  const SizedBox(height: 6),
                  const Text('قد أتمّ بنجاح دورة', style: TextStyle(fontSize: 14)),
                  Text(s.pick(c['courseTitle']), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                  Text('بدرجة ${c['scorePct']}%', style: const TextStyle(fontSize: 14)),
                  const Spacer(),
                  Row(children: [
                    Text('${c['serial']}  •  ${date(c['issuedAt'] as int, ar: true)}', style: const TextStyle(fontSize: 11, color: Colors.black54)),
                    const Spacer(),
                    Text(c['code'] as String, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.5)),
                  ]),
                ]),
              ))),
            ),
          ),
        )),
        const SizedBox(height: 18),
        if (revoked) GlassCard(color: context.pal.notice.withValues(alpha: 0.08), child: Text(s.t('certs.revoked'), style: TextStyle(color: context.pal.notice, fontWeight: FontWeight.w800)))
        else GlassCard(child: Row(children: [Icon(Icons.verified_rounded, color: context.pal.success), const SizedBox(width: 10), Expanded(child: Text(s.t('certs.verified'), style: context.tt.bodyMedium))])),
        const SizedBox(height: 12),
        GlassCard(child: Column(children: [
          _kv(context, s.t('certs.number'), c['serial'] as String),
          _kv(context, s.t('certs.issued'), date(c['issuedAt'] as int, ar: s.ar)),
          _kv(context, s.ar ? 'رابط التحقق' : 'Verification link', d['verifyUrl'] as String, copy: true),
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
