// The store: tools and skills for sale. Each one has its page here — texts, price, demo video, the files
// (encrypted by the server the moment they arrive), how many people may share it, and who owns it.
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/state.dart';
import '../core/uploads.dart';
import '../ui/kit.dart';
import 'students.dart';

final _api = AdminState.I.api;

List<FieldSpec> _toolFields(BuildContext context) => [
      FieldSpec('titleAr', context.L('اسم الأداة', 'Name'), required: true),
      FieldSpec('kind', context.L('ماذا يستلم الطالب؟', 'What does the student receive?'), kind: FieldKind.select, options: {'skill': context.L('ملف أداة مشفّر', 'An encrypted tool file'), 'service': context.L('اشتراك تكتبه له عند القبول', 'A subscription you write on approval')}),
      FieldSpec('cover', context.L('صورة الأداة', 'Picture'), kind: FieldKind.image, uploadKind: 'cover'),
      FieldSpec('cardAr', context.L('وصف قصير (يظهر على البطاقة)', 'Short text (on the card)'), kind: FieldKind.multiline),
      FieldSpec('summaryAr', context.L('الوصف الكامل', 'Full description'), kind: FieldKind.multiline),
      FieldSpec('features', context.L('ماذا يحصل عليه المشتري (سطر لكل نقطة)', 'What the buyer gets (one per line)'), kind: FieldKind.list),
      FieldSpec('seats', context.L('كم شخصًا يستخدمها بشراء واحد؟', 'People per purchase'), kind: FieldKind.number, choices: {1: context.L('المشتري فقط', 'Buyer only'), 2: '2', 3: '3', 5: '5'}),
      FieldSpec('strict', context.L('حماية قصوى: لا تعمل إلا في ذكاء متصل بالإنترنت', 'Strict: works only in an AI with internet access'), kind: FieldKind.toggle, more: true),
      FieldSpec('titleEn', context.L('الاسم بالإنجليزية', 'Name (English)'), more: true),
      FieldSpec('cardEn', context.L('الوصف القصير بالإنجليزية', 'Short text (English)'), kind: FieldKind.multiline, more: true),
      FieldSpec('summaryEn', context.L('الوصف الكامل بالإنجليزية', 'Full description (English)'), kind: FieldKind.multiline, more: true),
    ];

class StoreAdminScreen extends StatefulWidget {
  const StoreAdminScreen({super.key});
  @override
  State<StoreAdminScreen> createState() => _StoreAdminScreenState();
}

class _StoreAdminScreenState extends State<StoreAdminScreen> {
  final _key = GlobalKey<LoaderState<List>>();

  Future<void> _create() async {
    String? id;
    final ok = await showFormSheet(context, title: context.L('أداة جديدة', 'New tool'), saveLabel: context.L('التالي: الملفات والسعر', 'Next: files and price'), initial: {'kind': 'skill', 'seats': 1}, fields: _toolFields(context), onSave: (v) async => id = (await _api.post('/api/v1/admin/tools', v))['id'] as String);
    if (!ok || id == null || !mounted) return;
    await go(context, ToolEditor(toolId: id!));
    _key.currentState?.reload();
  }

  Future<void> _reorder(List<Map> l, int a, int b) async {
    final x = l.removeAt(a); l.insert(b, x);
    try { await _api.post('/api/v1/admin/reorder/tools', {'ids': [for (final t in l) t['id']]}); } catch (e) { if (mounted) showErr(context, e); }
    _key.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) => AdminPage(
        title: context.L('المتجر', 'Store'),
        fab: FloatingActionButton.extended(onPressed: _create, backgroundColor: context.cs.primary, foregroundColor: Colors.white, icon: const Icon(Icons.add_rounded), label: Text(context.L('أداة جديدة', 'New tool'))),
        body: Loader<List>(
          key: _key,
          load: () async => (await _api.get('/api/v1/admin/tools')) as List,
          builder: (context, all, reload) {
            final list = all.cast<Map>().toList();
            if (list.isEmpty) return emptyList(context.L('المتجر فارغ. أضف أول أداة.', 'The store is empty. Add the first tool.'));
            return ReorderableListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 100), buildDefaultDragHandles: false, itemCount: list.length,
              onReorderItem: (a, b) => _reorder([...list], a, b),
              itemBuilder: (context, i) {
                final t = list[i], prices = (t['prices'] as List? ?? const []).cast<Map>(), deleted = t['deletedAt'] != null;
                return Opacity(key: ValueKey(t['id']), opacity: deleted ? 0.5 : 1, child: GlassCard(
                  margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(12),
                  onTap: () async { await go(context, ToolEditor(toolId: t['id'] as String)); reload(); },
                  child: Row(children: [
                    ClipRRect(borderRadius: BorderRadius.circular(14), child: Container(width: 78, height: 78, color: context.cs.primary.withValues(alpha: 0.08), child: t['cover'] == null ? Icon(Icons.handyman_outlined, color: context.cs.primary) : NetPicture(AdminState.I.media(t['cover'] as String, w: 480)))),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(t['titleAr'] as String, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.titleMedium),
                      Text(prices.isEmpty ? context.L('بدون سعر', 'No price') : [for (final p in prices) money(p['price'] as int, p['currency'] as String, ar: context.st.ar)].join(' • '), style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: prices.isEmpty ? context.pal.notice : context.cs.primary)),
                      Text('${t['sales']} ${context.L('عملية بيع', 'sales')}', style: TextStyle(color: context.pal.muted, fontSize: 12.5)),
                    ])),
                    Column(children: [
                      StatusChip(deleted ? 'cancelled' : t['status'] as String),
                      if (!deleted) ReorderableDragStartListener(index: i, child: Padding(padding: const EdgeInsets.all(8), child: Icon(Icons.drag_handle_rounded, color: context.pal.muted))),
                    ]),
                  ]),
                ));
              },
            );
          },
        ),
      );
}

class ToolEditor extends StatefulWidget {
  const ToolEditor({super.key, required this.toolId});
  final String toolId;
  @override
  State<ToolEditor> createState() => _ToolEditorState();
}

class _ToolEditorState extends State<ToolEditor> {
  final _key = GlobalKey<LoaderState<Map>>();
  String get _path => '/api/v1/admin/tools/${widget.toolId}';
  void _reload() => _key.currentState?.reload();
  @override
  void initState() { super.initState(); Uploads.I.finished.addListener(_reload); }
  @override
  void dispose() { Uploads.I.finished.removeListener(_reload); super.dispose(); }

  Future<void> _do(Future<dynamic> Function() f) async {
    try { await f(); } catch (e) { if (mounted) showErr(context, e); }
    _reload();
  }

  Future<void> _edit(Map t) async {
    final ok = await showFormSheet(context, title: context.L('تعديل الأداة', 'Edit tool'), fields: _toolFields(context), initial: t.cast<String, dynamic>(), onSave: (v) {
      final old = {for (final e in (t['features'] as List?) ?? const []) if (e is Map) e['ar']: e};
      v['features'] = [for (final e in (v['features'] as List?) ?? const []) old[e] ?? e];
      return _api.put(_path, v);
    });
    if (ok) _reload();
  }

  Future<void> _files() async {
    final l = await FilePicker.pickFiles();
    if (l.isEmpty || !mounted) return;
    for (final f in l) {
      final size = await f.length() ?? 0;
      if (size == 0) continue;
      if (size > 60 * 1048576) { if (mounted) showToast(context, context.L('أكبر حجم لملفات الأداة 60 ميجابايت', 'At most 60 MB')); continue; }
      Uploads.I.add(VideoUpload.tool(widget.toolId, 'file', f.name, f, size));
    }
  }

  Future<void> _demo() async {
    final f = await FilePicker.pickFile(type: FileType.video);
    if (f == null) return;
    final size = await f.length() ?? 0;
    if (size > 0) Uploads.I.add(VideoUpload.tool(widget.toolId, 'demo', f.name, f, size));
  }

  Future<void> _picture(Map t, [String? remove]) async {
    final g = [...((t['gallery'] as List?) ?? const []).cast<String>()];
    if (remove != null) { g.remove(remove); }
    else {
      try { final id = await pickAndUpload('cover'); if (id == null) return; g.add(id); } catch (e) { if (mounted) showErr(context, e); return; }
    }
    await _do(() => _api.put(_path, {...t, 'gallery': g}));
  }

  Future<void> _licence(Map l) async {
    final active = l['status'] == 'active';
    final to = await askChoice<String>(context, title: l['name'] as String? ?? '', message: '${l['serial']}', confirm: context.L('تطبيق', 'Apply'), initial: active ? 'locked' : 'active', options: {
      if (!active) 'active': context.L('فتح الأداة', 'Unlock'), if (active) 'locked': context.L('قفل الأداة', 'Lock'), if (l['status'] != 'revoked') 'revoked': context.L('إلغاء الترخيص', 'Revoke'), 'open': context.L('ملف الطالب', 'Student profile'),
    });
    if (to == null || !mounted) return;
    if (to == 'open') { await go(context, StudentProfile(id: l['userId'] as String)); return; }
    await _do(() => _api.post('/api/v1/admin/tool-licenses/${l['id']}', {'status': to}));
  }

  Widget _progress(VideoUpload u) => Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(u.phase == UploadPhase.failed ? (u.error ?? '') : u.phase == UploadPhase.finishing ? context.L('تجهيز…', 'Preparing…') : '${u.title} • ${(u.progress * 100).toStringAsFixed(0)}%', maxLines: 2, style: TextStyle(fontSize: 13, color: u.phase == UploadPhase.failed ? context.pal.notice : context.pal.muted))),
          if (u.phase == UploadPhase.failed) TextButton(onPressed: () => Uploads.I.retry(u), child: Text(context.L('متابعة', 'Resume'))),
          if (u.phase != UploadPhase.finishing) IconButton(visualDensity: VisualDensity.compact, tooltip: context.L('إلغاء', 'Cancel'), onPressed: () => Uploads.I.cancel(u), icon: const Icon(Icons.close_rounded, size: 18)),
        ]),
        ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(minHeight: 6, value: u.phase == UploadPhase.finishing ? null : u.progress)),
      ]));

  @override
  Widget build(BuildContext context) => AdminPage(
        title: context.L('الأداة', 'Tool'),
        body: Loader<Map>(key: _key, load: () async => (await _api.get(_path)) as Map, builder: (context, t, reload) {
          final prices = (t['prices'] as List).cast<Map>(), files = (t['files'] as List).cast<Map>(), lic = (t['licenses'] as List).cast<Map>(), gallery = ((t['gallery'] as List?) ?? const []).cast<String>();
          final live = t['status'] == 'published', deleted = t['deletedAt'] != null, skill = t['kind'] == 'skill';
          final head = context.tt.titleMedium, muted = TextStyle(color: context.pal.muted, height: 1.6, fontSize: 13);
          return ListView(padding: const EdgeInsets.fromLTRB(16, 10, 16, 32), children: [
            GlassCard(padding: EdgeInsets.zero, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (t['cover'] != null) AspectRatio(aspectRatio: 16 / 9, child: NetPicture(AdminState.I.media(t['cover'] as String, w: 960))),
              Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 0), child: Text(t['titleAr'] as String, style: context.tt.titleLarge)),
              Material(type: MaterialType.transparency, child: SwitchListTile(title: Text(live ? context.L('معروضة في المتجر', 'In the store') : context.L('غير معروضة', 'Not shown'), style: context.tt.titleSmall), value: live, onChanged: deleted ? null : (v) => _do(() => _api.put('$_path/status', {'status': v ? 'published' : 'hidden'})))),
            ])),
            const SizedBox(height: 14),
            GlassCard(padding: const EdgeInsets.symmetric(vertical: 4), child: Column(children: [
              NavRow(icon: Icons.edit_rounded, title: context.L('تعديل البيانات', 'Edit details'), sub: skill ? null : context.L('اشتراك يُسلَّم عند القبول', 'Delivered on approval'), onTap: () => _edit(t)),
              NavRow(icon: Icons.sell_outlined, title: context.L('السعر', 'Price'), sub: prices.isEmpty ? context.L('حدّد السعر قبل العرض', 'Needed before showing') : [for (final p in prices) money(p['price'] as int, p['currency'] as String, ar: context.st.ar)].join('  •  '), onTap: () async { if (await editPrices(context, title: context.L('سعر الأداة', 'Price'), path: '$_path/prices', prices: prices, display: t['displayCurrency'] as String?)) reload(); }),
              NavRow(icon: Icons.groups_outlined, title: context.L('عدد المستخدمين بشراء واحد', 'People per purchase'), sub: '${t['seats']}', onTap: () => _edit(t)),
            ])),
            if (skill) ...[
              const SizedBox(height: 14),
              GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(context.L('ملفات الأداة', 'Tool files'), style: head),
                Text(context.L('ارفع أي ملفات (zip أو pdf أو غيرها). يجمعها النظام في ملف واحد مشفّر لكل مشترٍ، وله كود خاص به.', 'Any files. The system packs them into one encrypted file per buyer, each with a code.'), style: muted),
                const SizedBox(height: 8),
                for (final f in files) Row(children: [
                  Icon(Icons.lock_outline_rounded, size: 20, color: context.cs.primary), const SizedBox(width: 10),
                  Expanded(child: Text(f['name'] as String, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w600))),
                  const SizedBox(width: 8), Text(fileSize(f['size'] as int), style: muted),
                  IconButton(tooltip: context.L('حذف', 'Delete'), icon: Icon(Icons.delete_outline_rounded, size: 20, color: context.cs.primary), onPressed: () async {
                    if (await confirmDialog(context, title: context.L('حذف الملف', 'Delete file'), message: f['name'] as String, confirm: context.L('حذف', 'Delete'), cancel: context.L('إلغاء', 'Cancel'), destructive: true)) await _do(() => _api.delete('/api/v1/admin/tool-files/${f['id']}'));
                  }),
                ]),
                ListenableBuilder(listenable: Uploads.I, builder: (_, _) => Column(children: [for (final u in Uploads.I.under('file:${widget.toolId}:')) _progress(u)])),
                const SizedBox(height: 10),
                SoftButton(label: context.L('رفع ملفات الأداة', 'Upload files'), leading: const Icon(Icons.upload_file_rounded), height: 50, onPressed: _files),
              ])),
            ],
            const SizedBox(height: 14),
            GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(context.L('فيديو تجربة الأداة', 'Demo video'), style: head),
              Text(t['demo'] == null ? context.L('يرى الطالب شكل الأداة ونتائجها قبل الشراء.', 'Students see how it works before buying.') : context.L('الفيديو معروض في صفحة الأداة.', 'Shown on the tool page.'), style: muted),
              const SizedBox(height: 10),
              ListenableBuilder(listenable: Uploads.I, builder: (context, _) {
                final u = Uploads.I.of('demo:${widget.toolId}');
                if (u != null) return _progress(u);
                return Row(children: [
                  Expanded(child: t['demo'] == null ? PrimaryButton(label: context.L('رفع الفيديو', 'Upload video'), icon: Icons.video_call_rounded, height: 50, onPressed: _demo) : SoftButton(label: context.L('استبدال الفيديو', 'Replace video'), leading: const Icon(Icons.cached_rounded), height: 50, onPressed: _demo)),
                  if (t['demo'] != null) IconButton(tooltip: context.L('حذف', 'Delete'), icon: Icon(Icons.delete_outline_rounded, color: context.cs.primary), onPressed: () => _do(() => _api.delete('$_path/demo'))),
                ]);
              }),
            ])),
            const SizedBox(height: 14),
            GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(context.L('صور من نتائج الأداة', 'Result pictures'), style: head),
              const SizedBox(height: 10),
              Wrap(spacing: 10, runSpacing: 10, children: [
                for (final g in gallery) Stack(children: [
                  ClipRRect(borderRadius: BorderRadius.circular(12), child: NetPicture(AdminState.I.media(g, w: 480), width: 96, height: 72)),
                  PositionedDirectional(end: 3, top: 3, child: GestureDetector(onTap: () => _picture(t, g), child: const CircleAvatar(radius: 11, backgroundColor: Colors.black54, child: Icon(Icons.close_rounded, size: 14, color: Colors.white)))),
                ]),
                if (gallery.length < 12) GestureDetector(onTap: () => _picture(t), child: Container(width: 96, height: 72, decoration: BoxDecoration(color: context.pal.field, borderRadius: BorderRadius.circular(12), border: Border.all(color: context.pal.border)), child: Icon(Icons.add_photo_alternate_outlined, color: context.cs.primary))),
              ]),
            ])),
            if (lic.isNotEmpty) ...[
              SectionTitle('${context.L('المشترون', 'Buyers')} (${lic.length})', padding: const EdgeInsets.fromLTRB(4, 18, 4, 10)),
              for (final l in lic) GlassCard(margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(14), onTap: () => _licence(l), child: Row(children: [
                Icon(l['status'] == 'active' ? Icons.verified_user_outlined : Icons.lock_outline_rounded, color: l['status'] == 'active' ? kSuccess : context.pal.notice), const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${l['name']}${l['parentId'] != null ? ' • ${context.L('مشارك', 'shared')}' : ''}', style: context.tt.titleSmall),
                  Text('${l['device'] ?? '—'} • ${l['serial']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: muted),
                  if (l['lockReason'] != null) Text('${l['lockReason']}', style: TextStyle(fontSize: 12.5, color: context.pal.notice)),
                ])),
                if (l['status'] != 'active') Tag(l['status'] == 'revoked' ? context.L('ملغى', 'Revoked') : context.L('مقفلة', 'Locked'), color: context.pal.notice),
              ])),
            ],
            const SizedBox(height: 14),
            SoftButton(label: deleted ? context.L('استعادة الأداة', 'Restore') : context.L('حذف الأداة', 'Delete tool'), leading: Icon(deleted ? Icons.restore_rounded : Icons.delete_outline_rounded), onPressed: () async {
              if (!await confirmDialog(context, title: deleted ? context.L('استعادة الأداة', 'Restore') : context.L('حذف الأداة', 'Delete tool'), message: deleted ? context.L('ستعود كما كانت.', 'It comes back as it was.') : context.L('تختفي من المتجر ويمكن استعادتها، وتبقى عند من اشتراها.', 'Leaves the store, can be restored; buyers keep it.'), confirm: context.L('تأكيد', 'Confirm'), cancel: context.L('إلغاء', 'Cancel'), destructive: !deleted)) return;
              await _do(() => _api.post('/api/v1/admin/tools/${widget.toolId}/${deleted ? 'restore' : 'delete'}'));
            }),
          ]);
        }),
      );
}
