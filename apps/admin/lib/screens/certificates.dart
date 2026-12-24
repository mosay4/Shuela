// Certificates: the design (a PDF with the places of the name and the QR), and everyone who passed —
// choose a student, see their certificate with their own QR, correct the name, send it.
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/state.dart';
import '../ui/kit.dart';
import 'exams.dart';

final _api = AdminState.I.api;

typedef CertDesign = ({String? image, CertLayout layout});
Future<CertDesign> _design() async {
  final t = (await _api.get('/api/v1/admin/cert-templates/default')) as Map;
  return (image: t['imageFile'] as String?, layout: CertLayout.of(t['layout']));
}
ImageProvider? _picture(CertDesign d) => d.image == null ? null : NetworkImage(AdminState.I.media(d.image));

class CertificatesScreen extends StatelessWidget {
  const CertificatesScreen({super.key});
  @override
  Widget build(BuildContext context) => TabsPage(
        title: context.L('الشهادات', 'Certificates'),
        actions: [IconButton(tooltip: context.L('المواعيد', 'Timing'), icon: const Icon(Icons.schedule_rounded), onPressed: () => showExamSettings(context))],
        tabs: [
          (context.L('الناجحون', 'Passed'), const _Passed(), 0),
          (context.L('تصميم الشهادة', 'Design'), const _Design(), 0),
        ],
      );
}

class _Passed extends StatefulWidget {
  const _Passed();
  @override
  State<_Passed> createState() => _PassedState();
}

class _PassedState extends State<_Passed> with AutomaticKeepAliveClientMixin {
  final _q = TextEditingController();
  final _key = GlobalKey<LoaderState<List>>();
  @override
  bool get wantKeepAlive => true;
  @override
  void dispose() { _q.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 4), child: ShuelaField(controller: _q, hint: context.L('ابحث باسم الطالب', 'Search a student'), icon: Icons.search_rounded, textInputAction: TextInputAction.search, onSubmitted: (_) => _key.currentState?.reload())),
      Expanded(child: Loader<List>(
        key: _key,
        load: () async => (await _api.get('/api/v1/admin/certificate-students', query: {if (_q.text.trim().isNotEmpty) 'q': _q.text.trim()})) as List,
        builder: (context, list, reload) => list.isEmpty ? emptyList(context.L('لا يوجد ناجحون بعد', 'Nobody has passed yet')) : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), children: [
          for (final s in list.cast<Map>()) GlassCard(
            margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsets.all(14),
            onTap: () async { await go(context, CertificateStudentScreen(s: s)); reload(); },
            child: Row(children: [
              Container(width: 50, height: 50, alignment: Alignment.center, decoration: BoxDecoration(shape: BoxShape.circle, color: kSuccess.withValues(alpha: 0.12)), child: Text('${(s['scorePct'] as num).round()}%', style: const TextStyle(fontWeight: FontWeight.w800, color: kSuccess))),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${s['holder'] ?? s['name']}', style: context.tt.titleSmall),
                Text('${s['course']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.pal.muted, fontSize: 12.5)),
              ])),
              const SizedBox(width: 8),
              s['code'] == null
                  ? Tag('${context.L('تُسلَّم', 'due')} ${date(s['dueAt'] as int, ar: context.st.ar)}', color: context.pal.notice)
                  : s['status'] == 'valid' ? Tag(context.L('سُلّمت', 'Delivered'), color: kSuccess) : Tag(context.L('ملغاة', 'Revoked'), color: context.pal.muted),
            ]),
          ),
        ]),
      )),
    ]);
  }
}

class CertificateStudentScreen extends StatefulWidget {
  const CertificateStudentScreen({super.key, required this.s});
  final Map s;
  @override
  State<CertificateStudentScreen> createState() => _CertificateStudentScreenState();
}

class _CertificateStudentScreenState extends State<CertificateStudentScreen> {
  late final _name = TextEditingController(text: '${widget.s['holder'] ?? widget.s['name']}');
  CertDesign? _d;
  bool _busy = false;
  Map get s => widget.s;
  bool get _sent => s['code'] != null;

  @override
  void initState() { super.initState(); _design().then((d) { if (mounted) setState(() => _d = d); }, onError: (Object e) { if (mounted) showErr(context, e); }); _name.addListener(() => setState(() {})); }
  @override
  void dispose() { _name.dispose(); super.dispose(); }

  Future<void> _run(Future<void> Function() f, String done) async {
    setState(() => _busy = true);
    try {
      await f();
      if (!mounted) return;
      Sounds.play(Tone.success, volume: 0.4);
      showToast(context, done, success: true);
      Navigator.of(context).pop();
    } catch (e) { if (mounted) { setState(() => _busy = false); showErr(context, e); } }
  }

  Future<void> _send() async {
    final name = _name.text.trim();
    final early = !_sent && s['publishedAt'] == null;
    final ok = await confirmDialog(context,
      title: _sent ? context.L('إرسال الشهادة بالاسم الجديد', 'Send with the new name') : context.L('إرسال الشهادة الآن', 'Send now'),
      message: _sent ? context.L('تُلغى الشهادة السابقة ورمزها، وتصل الجديدة إلى «شهاداتي» باسم $name.', 'The old certificate stops working and the new one is delivered.') : '${context.L('تصل إلى «شهاداتي» عند الطالب باسم', 'Delivered with the name')} $name.${early ? context.L(' وتصله نتيجة الاختبار الآن أيضًا.', ' The exam result is sent now too.') : ''}',
      confirm: context.L('إرسال', 'Send'), cancel: context.L('إلغاء', 'Cancel'));
    if (!ok || !mounted) return;
    await _run(() => _sent ? _api.post('/api/v1/admin/certificates/${s['code']}/reissue', {'holderName': name}) : _api.post('/api/v1/admin/certificate-students/${s['attemptId']}/issue', {'holderName': name}), context.L('وصلت الشهادة إلى الطالب', 'Delivered'));
  }

  Future<void> _pdf() async {
    setState(() => _busy = true);
    try {
      final d = _d!;
      final bytes = await certificatePdf(design: d.image == null ? null : await _api.bytes('/media/p/${d.image}'), layout: d.layout, name: '${s['holder']}', url: s['verifyUrl'] as String);
      await SharePlus.instance.share(ShareParams(files: [XFile.fromData(bytes, name: 'shuela-certificate.pdf', mimeType: 'application/pdf')], fileNameOverrides: const ['shuela-certificate.pdf']));
    } catch (e) { if (mounted) showErr(context, e); } finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    final valid = _sent && s['status'] == 'valid';
    final renamed = _name.text.trim() != '${s['holder'] ?? s['name']}';
    return AdminPage(
      title: context.L('شهادة الطالب', 'Certificate'),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, 40), children: [
        ClipRRect(borderRadius: BorderRadius.circular(14), child: d == null ? const AspectRatio(aspectRatio: 1.414, child: Center(child: LoadingDots())) : CertificateView(design: _picture(d), layout: d.layout, name: _name.text.trim(), url: s['verifyUrl'] as String?)),
        const SizedBox(height: 14),
        TextField(controller: _name, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700), decoration: InputDecoration(labelText: context.L('الاسم على الشهادة', 'Name on the certificate'))),
        const SizedBox(height: 12),
        GlassCard(padding: const EdgeInsets.all(14), child: Column(children: [
          Row2(context.L('الدورة', 'Course'), '${s['course']}'),
          Row2(context.L('النتيجة', 'Score'), '${(s['scorePct'] as num).round()}%'),
          _sent ? Row2(context.L('سُلّمت', 'Delivered'), date(s['issuedAt'] as int, ar: true, time: true)) : Row2(context.L('تُسلَّم تلقائيًا', 'Automatic on'), date(s['dueAt'] as int, ar: true, time: true)),
          if (_sent) Row2(context.L('الرقم', 'Serial'), '${s['serial']}', ltr: true),
        ])),
        const SizedBox(height: 16),
        if (!_sent || renamed) PrimaryButton(label: _sent ? context.L('إرسال بالاسم الجديد', 'Send with the new name') : context.L('إرسال الآن', 'Send now'), icon: Icons.send_rounded, loading: _busy, onPressed: _name.text.trim().isEmpty ? null : _send),
        if (!_sent) Padding(padding: const EdgeInsets.only(top: 10), child: Text(context.L('رمز الباركود الخاص بالطالب يُنشأ لحظة التسليم.', "The student's own QR is made on delivery."), textAlign: TextAlign.center, style: TextStyle(color: context.pal.muted, fontSize: 12.5))),
        if (valid && !renamed) ...[
          PrimaryButton(label: context.L('تنزيل PDF', 'Get the PDF'), icon: Icons.picture_as_pdf_outlined, loading: _busy, onPressed: d == null ? null : _pdf),
          const SizedBox(height: 6),
          TextButton(onPressed: _busy ? null : () async {
            if (!await confirmDialog(context, title: context.L('إلغاء الشهادة', 'Revoke'), message: context.L('لن يعمل رمز التحقق الخاص بها داخل التطبيق.', 'It stops being valid in the app.'), confirm: context.L('إلغاء الشهادة', 'Revoke'), cancel: context.L('رجوع', 'Back'), destructive: true) || !context.mounted) return;
            await _run(() => _api.post('/api/v1/admin/certificates/${s['code']}/revoke', {}), context.L('أُلغيت الشهادة', 'Revoked'));
          }, child: Text(context.L('إلغاء الشهادة', 'Revoke'), style: TextStyle(color: context.pal.muted))),
        ],
      ]),
    );
  }
}

class _Design extends StatefulWidget {
  const _Design();
  @override
  State<_Design> createState() => _DesignState();
}

class _DesignState extends State<_Design> with AutomaticKeepAliveClientMixin {
  final _name = TextEditingController();
  String? _image;
  CertLayout _layout = const CertLayout();
  bool _ready = false, _dirty = false, _busy = false, _uploading = false;
  @override
  bool get wantKeepAlive => true;
  @override
  void initState() { super.initState(); _name.addListener(() => setState(() {})); _load(); }
  @override
  void dispose() { _name.dispose(); super.dispose(); }

  Future<void> _load() async {
    try { final d = await _design(); if (mounted) setState(() { _image = d.image; _layout = d.layout; _ready = true; }); } catch (e) { if (mounted) showErr(context, e); }
  }

  Future<void> _upload() async {
    final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png']);
    if (f == null) return;
    setState(() => _uploading = true);
    try {
      final r = await _api.upload('/api/v1/admin/certificate-design', await f.readAsBytes(), f.name);
      if (mounted) setState(() { _image = r['fileId'] as String; _dirty = true; });
    } catch (e) { if (mounted) showErr(context, e); } finally { if (mounted) setState(() => _uploading = false); }
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await _api.put('/api/v1/admin/cert-templates/default', {'imageFile': _image, 'layout': _layout.toJson()});
      if (mounted) { setState(() => _dirty = false); Sounds.play(Tone.success, volume: 0.4); showToast(context, context.L('حُفظ التصميم لكل الشهادات', 'Saved for every certificate'), success: true); }
    } catch (e) { if (mounted) showErr(context, e); } finally { if (mounted) setState(() => _busy = false); }
  }

  void _set(CertLayout l) => setState(() { _layout = l; _dirty = true; });

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (!_ready) return const Center(child: LoadingDots());
    final name = _name.text.trim().isEmpty ? context.L('اسم الطالب هنا', 'Student name') : _name.text.trim();
    return ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 40), children: [
      ClipRRect(borderRadius: BorderRadius.circular(14), child: CertificateView(
        design: _image == null ? null : NetworkImage(AdminState.I.media(_image)), layout: _layout, name: name, url: 'https://shuala.wuaze.com/c/',
        overlay: LayoutBuilder(builder: (context, c) {
          final w = c.maxWidth, h = c.maxHeight;
          final n = _layout.name, side = _layout.qrSide;
          return Stack(children: [
            Positioned.fromRect(
              rect: Rect.fromLTWH(n.left * w, n.top * h, n.width * w, n.height * h),
              child: _Handle(
                onMove: (d) => _set(_layout.copyWith(name: Rect.fromLTWH((n.left + d.dx / w).clamp(0, 1 - n.width), (n.top + d.dy / h).clamp(0, 1 - n.height), n.width, n.height))),
                onSize: (d) { final nw = (n.width + d.dx / w).clamp(0.1, 1 - n.left), nh = (n.height + d.dy / h).clamp(0.03, 1 - n.top); _set(_layout.copyWith(name: Rect.fromLTWH(n.left, n.top, nw, nh))); },
              ),
            ),
            Positioned(
              left: _layout.qr.dx * w, top: _layout.qr.dy * h, width: side * w, height: side * w,
              child: _Handle(
                onMove: (d) => _set(_layout.copyWith(qr: Offset((_layout.qr.dx + d.dx / w).clamp(0, 1 - side), (_layout.qr.dy + d.dy / h).clamp(0, 1 - side * w / h)))),
                onSize: (d) => _set(_layout.copyWith(qrSide: (side + d.dx / w).clamp(0.04, 0.3))),
              ),
            ),
          ]);
        }),
      )),
      const SizedBox(height: 8),
      Text(context.L('اسحب مربع الاسم أو الباركود إلى مكانه، ومن زاويته تكبّره.', 'Drag the name or QR box into place; its corner resizes it.'), textAlign: TextAlign.center, style: TextStyle(color: context.pal.muted, fontSize: 12.5)),
      const SizedBox(height: 14),
      TextField(controller: _name, textAlign: TextAlign.center, decoration: InputDecoration(hintText: context.L('اكتب اسمًا لتراه على الشهادة', 'Type a name to see it'))),
      const SizedBox(height: 14),
      _uploading ? const Padding(padding: EdgeInsets.all(14), child: Center(child: LoadingDots())) : SoftButton(label: context.L('رفع شهادة PDF', 'Upload a PDF'), leading: const Icon(Icons.upload_file_rounded), onPressed: _upload),
      if (_dirty) ...[const SizedBox(height: 10), PrimaryButton(label: context.L('حفظ التصميم', 'Save the design'), loading: _busy, onPressed: _save)],
      if (_image != null) TextButton(onPressed: () => setState(() { _image = null; _layout = const CertLayout(); _dirty = true; }), child: Text(context.L('العودة إلى تصميم شعلة', 'Back to the SHUELA design'))),
    ]);
  }
}

class _Handle extends StatelessWidget {
  const _Handle({required this.onMove, required this.onSize});
  final ValueChanged<Offset> onMove, onSize;
  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanUpdate: (e) => onMove(e.delta),
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(border: Border.all(color: context.cs.primary, width: 1.4), borderRadius: BorderRadius.circular(3)))),
          Positioned(right: 0, bottom: 0, child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanUpdate: (e) => onSize(e.delta),
            child: SizedBox(width: 22, height: 22, child: Align(alignment: Alignment.bottomRight, child: Container(width: 13, height: 13, decoration: BoxDecoration(color: context.cs.primary, borderRadius: const BorderRadius.only(topLeft: Radius.circular(8)))))),
          )),
        ]),
      );
}
