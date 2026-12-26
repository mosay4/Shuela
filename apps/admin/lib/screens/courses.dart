// Courses: list → editor tabs (details & prices & publishing, content with sections/lessons/videos/
// attachments and drag-to-reorder, exam bank, reviews, learner count adjustments).
import 'dart:async';
import 'dart:math' as math;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/state.dart';
import '../ui/kit.dart';
import '../core/uploads.dart';
import 'exams.dart';
import 'reviews.dart';

final _api = AdminState.I.api;

class CoursesScreen extends StatefulWidget {
  const CoursesScreen({super.key});
  @override
  State<CoursesScreen> createState() => _CoursesScreenState();
}

class _CoursesScreenState extends State<CoursesScreen> {
  final _key = GlobalKey<LoaderState<List>>();

  Future<void> _create() async {
    final ok = await showFormSheet(context, title: context.L('دورة جديدة', 'New course'), fields: _courseFields(context, const [], const []), onSave: (v) async {
      final r = await _api.post('/api/v1/admin/courses', v);
      if (mounted) await go(context, CourseEditor(courseId: r['id'] as String, initialTab: 1));
    });
    if (ok) _key.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    return AdminPage(
      title: context.L('الدورات', 'Courses'),
      actions: [IconButton(tooltip: context.L('التصنيفات والمدربون', 'Categories & instructors'), onPressed: () => go(context, const TaxonomyScreen()), icon: const Icon(Icons.category_outlined))],
      fab: FloatingActionButton.extended(onPressed: _create, backgroundColor: context.cs.primary, foregroundColor: Colors.white, icon: const Icon(Icons.add_rounded), label: Text(context.L('دورة جديدة', 'New course'))),
      body: Loader<List>(
        key: _key,
        load: () async => (await _api.get('/api/v1/admin/courses')) as List,
        builder: (context, list, reload) => list.isEmpty
            ? ListView(children: [const SizedBox(height: 80), StateView(kind: StateKind.empty, message: context.L('لا توجد دورات بعد. أضف أول دورة.', 'No courses yet.'))])
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 100),
                itemCount: list.length,
                itemBuilder: (context, i) {
                  final c = list[i] as Map;
                  final deleted = c['deletedAt'] != null;
                  return Reveal(delayMs: 30 * i.clamp(0, 10), child: Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Opacity(opacity: deleted ? 0.5 : 1, child: GlassCard(
                      onTap: () async { await go(context, CourseEditor(courseId: c['id'] as String)); reload(); },
                      padding: const EdgeInsets.all(12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                       Row(children: [
                        ClipRRect(borderRadius: BorderRadius.circular(14), child: Container(width: 96, height: 64, color: context.cs.primary.withValues(alpha: 0.1), child: c['cover'] != null ? NetPicture(AdminState.I.media(c['cover'] as String, w: 480)) : const Center(child: FlameLogo(height: 30)))),
                        const SizedBox(width: 12),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(c['titleAr'] as String? ?? '', style: context.tt.titleMedium),
                          const SizedBox(height: 4),
                          Text('${c['lessons']} ${context.L('درس', 'lessons')} • ${c['activeSubs']} ${context.L('مشترك نشط', 'active')} • ${c['beneficiaries']} ${context.L('مستفيد', 'learners')}', style: TextStyle(color: context.pal.muted, fontSize: 12.5)),
                        ])),
                        StatusChip(deleted ? 'cancelled' : c['status'] as String),
                       ]),
                       const SizedBox(height: 10),
                       // Reviews of this course, one tap away (owner, 21-12).
                       Pressable(
                         radius: 12,
                         onTap: () async { await go(context, CourseEditor(courseId: c['id'] as String, initialTab: 3)); reload(); },
                         child: Container(
                           padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                           decoration: BoxDecoration(color: context.cs.primary.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(12)),
                           child: Row(children: [
                             Icon(Icons.star_outline_rounded, size: 19, color: context.cs.primary),
                             const SizedBox(width: 8),
                             Expanded(child: Text('${context.L('التقييمات', 'Reviews')} (${c['reviews'] ?? 0})', style: const TextStyle(fontWeight: FontWeight.w700))),
                             if (c['rating'] != null) ...[Icon(Icons.star_rounded, size: 19, color: context.cs.primary), const SizedBox(width: 3), Text('${c['rating']}', style: const TextStyle(fontWeight: FontWeight.w800))],
                             const SizedBox(width: 6),
                             Icon(Icons.chevron_right_rounded, size: 20, color: context.pal.muted),
                           ]),
                         ),
                       ),
                      ]),
                    )),
                  ));
                },
              ),
      ),
    );
  }
}

List<FieldSpec> _courseFields(BuildContext context, List cats, List instructors) => [
      FieldSpec('titleAr', context.L('اسم الدورة', 'Course name'), required: true),
      FieldSpec('cover', context.L('صورة الدورة', 'Course picture'), kind: FieldKind.image, uploadKind: 'cover'),
      FieldSpec('cardAr', context.L('وصف قصير (يظهر في الرئيسية)', 'Short text (home)'), kind: FieldKind.multiline),
      FieldSpec('summaryAr', context.L('الوصف الكامل', 'Full description'), kind: FieldKind.multiline),
      FieldSpec('level', context.L('المستوى', 'Level'), kind: FieldKind.select, options: {'beginner': context.L('مبتدئ', 'Beginner'), 'intermediate': context.L('متوسط', 'Intermediate'), 'advanced': context.L('متقدم', 'Advanced')}),
      FieldSpec('durationDays', context.L('مدة الاشتراك', 'Subscription length'), kind: FieldKind.number, choices: {null: context.L('الافتراضي', 'Default'), 30: context.L('شهر', 'A month'), 60: context.L('شهران', '2 months'), 90: context.L('3 أشهر', '3 months'), 365: context.L('سنة', 'A year')}),
      if (instructors.isNotEmpty) FieldSpec('instructorId', context.L('المدرب', 'Instructor'), kind: FieldKind.select, options: {for (final c in instructors) c['id'] as String: c['nameAr'] as String? ?? ''}),
      if (cats.isNotEmpty) FieldSpec('categoryId', context.L('التصنيف', 'Category'), kind: FieldKind.select, options: {for (final c in cats) c['id'] as String: c['nameAr'] as String? ?? c['name_ar'] as String? ?? ''}),
      FieldSpec('outcomes', context.L('ماذا سيتعلم (سطر لكل نقطة)', 'Outcomes (one per line)'), kind: FieldKind.list, more: true),
      FieldSpec('features', context.L('مزايا الاشتراك (سطر لكل ميزة)', 'Features (one per line)'), kind: FieldKind.list, more: true),
      FieldSpec('icon', context.L('أيقونة الدورة', 'Course icon'), kind: FieldKind.image, uploadKind: 'thumb', more: true),
      FieldSpec('titleEn', context.L('الاسم بالإنجليزية', 'Name (English)'), more: true),
      FieldSpec('cardEn', context.L('الوصف القصير بالإنجليزية', 'Short text (English)'), kind: FieldKind.multiline, more: true),
      FieldSpec('summaryEn', context.L('الوصف الكامل بالإنجليزية', 'Full description (English)'), kind: FieldKind.multiline, more: true),
    ];

class CourseEditor extends StatefulWidget {
  const CourseEditor({super.key, required this.courseId, this.initialTab = 0});
  final String courseId;
  final int initialTab;
  @override
  State<CourseEditor> createState() => _CourseEditorState();
}

class _CourseEditorState extends State<CourseEditor> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 4, vsync: this, initialIndex: widget.initialTab);
  Map<String, dynamic>? _c;
  Object? _err;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    try {
      final r = await _api.get('/api/v1/admin/courses/${widget.courseId}');
      if (mounted) setState(() { _c = (r as Map).cast<String, dynamic>(); _err = null; });
    } catch (e) { if (mounted) setState(() => _err = e); }
  }

  @override
  Widget build(BuildContext context) {
    final c = _c;
    return AdminPage(
      title: c?['titleAr'] as String? ?? '…',
      body: c == null
          ? (_err != null ? StateView(kind: StateKind.error, message: '$_err', actionLabel: context.L('إعادة المحاولة', 'Retry'), onAction: _load) : const Center(child: LoadingDots()))
          : Column(children: [
              TabBar(controller: _tabs, labelPadding: EdgeInsets.zero, dividerColor: Colors.transparent, indicatorColor: context.cs.primary, labelColor: context.cs.primary, tabs: [
                Tab(text: context.L('البيانات', 'Details')),
                Tab(text: context.L('المحتوى', 'Content')),
                Tab(text: context.L('الاختبار', 'Exam')),
                Tab(text: context.L('التقييمات', 'Reviews')),
              ]),
              Expanded(child: TabBarView(controller: _tabs, children: [
                _DetailsTab(c: c, reload: _load),
                _ContentTab(c: c, reload: _load),
                _ExamTab(courseId: widget.courseId),
                ReviewsList(courseId: widget.courseId),
              ])),
            ]),
    );
  }
}

class _DetailsTab extends StatelessWidget {
  const _DetailsTab({required this.c, required this.reload});
  final Map<String, dynamic> c;
  final Future<void> Function() reload;

  Future<void> _edit(BuildContext context) async {
    final cats = (await _api.get('/api/v1/admin/categories')) as List;
    final ins = (await _api.get('/api/v1/admin/instructors')) as List;
    if (!context.mounted) return;
    final ok = await showFormSheet(context, title: context.L('تعديل الدورة', 'Edit course'), fields: _courseFields(context, cats, ins), initial: c, onSave: (v) {
      // Lines left as they were keep their English text.
      for (final k in ['outcomes', 'features']) {
        final old = {for (final e in (c[k] as List?) ?? const []) if (e is Map) e['ar']: e};
        v[k] = [for (final e in (v[k] as List?) ?? const []) old[e] ?? e];
      }
      return _api.put('/api/v1/admin/courses/${c['id']}', v);
    });
    if (ok) reload();
  }

  Future<void> _prices(BuildContext context) async {
    if (await editPrices(context, title: context.L('أسعار الدورة', 'Prices'), path: '/api/v1/admin/courses/${c['id']}/prices', prices: (c['prices'] as List?) ?? const [], display: c['displayCurrency'] as String?, renew: true)) reload();
  }

  Future<void> _status(BuildContext context, String status) async {
    if (status == 'published') {
      final bare = [for (final l in lessonsOf(c)) if (l['videoRef'] == null) l['titleAr'] as String];
      if (lessonsOf(c).isEmpty || bare.isNotEmpty) {
        final ok = await confirmDialog(context, title: context.L('نشر الدورة', 'Publish the course'), message: lessonsOf(c).isEmpty ? context.L('لا يوجد في الدورة أي درس بعد. هل تنشرها الآن؟', 'The course has no lessons yet. Publish anyway?') : '${context.L('دروس بدون فيديو', 'Lessons without a video')}: ${bare.take(5).join('، ')}${bare.length > 5 ? '…' : ''}', confirm: context.L('نشر', 'Publish'), cancel: context.L('رجوع', 'Back'));
        if (!ok) return;
      }
    }
    try {
      await _api.put('/api/v1/admin/courses/${c['id']}/status', {'status': status});
      if (context.mounted) showToast(context, context.L('تم التحديث', 'Updated'), success: true);
      reload();
    } catch (e) { if (context.mounted) showErr(context, e); }
  }

  Future<void> _beneficiaries(BuildContext context) async {
    final n = await askChoice<int>(context, title: context.L('عدد المستفيدين المعروض', 'Learner count shown'), message: context.L('المعروض الآن ${c['beneficiaries'] ?? ''}', 'Now ${c['beneficiaries'] ?? ''}'), confirm: context.L('تطبيق', 'Apply'), initial: 50, options: const {10: '+10', 50: '+50', 100: '+100', 500: '+500', -10: '−10', -50: '−50', -100: '−100'});
    if (n == null) return;
    try { await _api.post('/api/v1/admin/courses/${c['id']}/beneficiaries', {'delta': n, 'reason': 'تعديل من الإدارة'}); reload(); } catch (e) { if (context.mounted) showErr(context, e); }
  }

  @override
  Widget build(BuildContext context) {
    final prices = ((c['prices'] as List?) ?? const []).cast<Map>();
    final status = c['status'] as String;
    final deleted = c['deletedAt'] != null;
    Future<void> remove() async {
      final ok = await confirmDialog(context, title: deleted ? context.L('استعادة الدورة', 'Restore') : context.L('حذف الدورة', 'Delete course'), message: deleted ? context.L('ستعود الدورة كما كانت.', 'The course will be restored.') : context.L('تختفي عن الطلاب، ويمكن استعادتها لاحقًا. لا تتأثر اشتراكات الطلاب الحالية.', 'Hidden, can be restored; existing subscriptions are kept.'), confirm: context.L('تأكيد', 'Confirm'), cancel: context.L('إلغاء', 'Cancel'), destructive: !deleted);
      if (!ok) return;
      try { await _api.post('/api/v1/admin/courses/${c['id']}/${deleted ? 'restore' : 'delete'}'); reload(); } catch (e) { if (context.mounted) showErr(context, e); }
    }
    final cover = c['cover'] as String?;
    return ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 40), children: [
      GlassCard(padding: EdgeInsets.zero, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (cover != null) AspectRatio(aspectRatio: 16 / 9, child: NetPicture(AdminState.I.media(cover, w: 960))),
        Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 4), child: Text(c['titleAr'] as String, style: context.tt.titleLarge)),
        if ((c['cardAr'] as String?)?.isNotEmpty == true) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(c['cardAr'] as String, style: TextStyle(color: context.pal.muted, height: 1.6))),
        const SizedBox(height: 8),
        Material(type: MaterialType.transparency, child: SwitchListTile(
          title: Text(status == 'published' ? context.L('منشورة للطلاب', 'Published') : context.L('غير منشورة', 'Not published'), style: context.tt.titleSmall),
          subtitle: c['publishAt'] == null || status == 'published' ? null : Text('${context.L('تُنشر تلقائيًا', 'Goes live')} ${date(c['publishAt'] as int, ar: true, time: true)}'),
          value: status == 'published', onChanged: deleted ? null : (v) => _status(context, v ? 'published' : 'hidden'),
        )),
      ])),
      const SizedBox(height: 14),
      PrimaryButton(label: context.L('رفع الفيديو', 'Upload video'), icon: Icons.video_call_rounded, onPressed: () => pickLessonAndUpload(context, c, reload)),
      const SizedBox(height: 14),
      GlassCard(padding: const EdgeInsets.symmetric(vertical: 4), child: Column(children: [
        NavRow(icon: Icons.edit_rounded, title: context.L('تعديل البيانات', 'Edit details'), onTap: () => _edit(context)),
        NavRow(icon: Icons.sell_outlined, title: context.L('السعر', 'Price'), sub: prices.isEmpty ? context.L('حدّد السعر قبل النشر', 'Needed before publishing') : [for (final p in prices) money(p['price'] as int, p['currency'] as String, ar: true)].join('  •  '), onTap: () => _prices(context)),
        NavRow(icon: Icons.groups_outlined, title: context.L('عدد المستفيدين المعروض', 'Learner count shown'), sub: '${c['beneficiaries'] ?? 0}', onTap: () => _beneficiaries(context)),
        NavRow(icon: deleted ? Icons.restore_rounded : Icons.delete_outline_rounded, title: deleted ? context.L('استعادة الدورة', 'Restore') : context.L('حذف الدورة', 'Delete course'), trailing: const SizedBox(), onTap: remove),
      ])),
    ]);
  }
}

class _ContentTab extends StatefulWidget {
  const _ContentTab({required this.c, required this.reload});
  final Map<String, dynamic> c;
  final Future<void> Function() reload;
  @override
  State<_ContentTab> createState() => _ContentTabState();
}

class _ContentTabState extends State<_ContentTab> {
  Map<String, dynamic> get c => widget.c;
  Future<void> Function() get reload => widget.reload;
  String get _id => c['id'] as String;
  Timer? _learning;
  void _ready() { if (mounted) reload(); }

  /// While Farouq is studying a video, the page looks again by itself.
  void _watch() {
    _learning?.cancel();
    final busy = [for (final s in (c['sections'] as List?) ?? const []) ...((s as Map)['lessons'] as List? ?? const [])].any((l) => const ['queued', 'running'].contains((l as Map)['analysis']));
    if (busy) _learning = Timer(const Duration(seconds: 25), () { if (mounted) reload(); });
  }
  @override
  void initState() { super.initState(); Uploads.I.finished.addListener(_ready); _watch(); }
  @override
  void didUpdateWidget(_ContentTab old) { super.didUpdateWidget(old); _watch(); }
  @override
  void dispose() { _learning?.cancel(); Uploads.I.finished.removeListener(_ready); super.dispose(); }

  Future<void> _section(BuildContext context, [Map? s]) async {
    final ok = await showFormSheet(context, title: s == null ? context.L('محور جديد', 'New section') : context.L('تعديل المحور', 'Edit section'), initial: s?.cast<String, dynamic>(), fields: [
      FieldSpec('titleAr', context.L('اسم المحور', 'Section name'), required: true),
      FieldSpec('titleEn', context.L('الاسم بالإنجليزية', 'Name (English)'), more: true),
    ], onSave: (v) => s == null ? _api.post('/api/v1/admin/courses/$_id/sections', v) : _api.put('/api/v1/admin/courses/$_id/sections/${s['id']}', v));
    if (ok) reload();
  }

  Future<void> _lesson(BuildContext context, String sectionId, [Map? l]) async {
    String? fresh; var title = '';
    final ok = await showFormSheet(context, title: l == null ? context.L('درس جديد', 'New lesson') : context.L('تعديل الدرس', 'Edit lesson'), initial: {'isRequired': true, ...?l?.cast<String, dynamic>(), 'sectionId': sectionId}, fields: [
      FieldSpec('titleAr', context.L('اسم الدرس', 'Lesson name'), required: true),
      FieldSpec('thumb', context.L('صورة الدرس', 'Lesson picture'), kind: FieldKind.image, uploadKind: 'thumb'),
      FieldSpec('shortAr', context.L('شرح مختصر', 'Short text'), kind: FieldKind.multiline),
      FieldSpec('isRequired', context.L('مطلوب لفتح الاختبار', 'Required for the exam'), kind: FieldKind.toggle),
      FieldSpec('descriptionAr', context.L('التفاصيل الكاملة', 'Full details'), kind: FieldKind.multiline, more: true),
      FieldSpec('transcript', context.L('ملاحظات عن الدرس لفاروق', 'Notes for Farouq'), kind: FieldKind.multiline, more: true),
      if (l != null) FieldSpec('newVideoUrl', context.L('رابط فيديو خارجي بدل الرفع', 'External video link instead of uploading'), ltr: true, hint: 'https://', more: true),
      FieldSpec('titleEn', context.L('الاسم بالإنجليزية', 'Name (English)'), more: true),
      FieldSpec('shortEn', context.L('الشرح المختصر بالإنجليزية', 'Short text (English)'), kind: FieldKind.multiline, more: true),
      FieldSpec('descriptionEn', context.L('التفاصيل بالإنجليزية', 'Full details (English)'), kind: FieldKind.multiline, more: true),
    ], saveLabel: l == null ? context.L('التالي: الفيديو', 'Next: the video') : null, onSave: (v) async {
      v['isRequired'] = v['isRequired'] == true || v['isRequired'] == 1;
      final url = (v.remove('newVideoUrl') as String?)?.trim() ?? '';
      if (l == null) { title = v['titleAr'] as String; fresh = (await _api.post('/api/v1/admin/courses/$_id/lessons', v))['id'] as String?; } else { await _api.put('/api/v1/admin/courses/$_id/lessons/${l['id']}', v); if (url.isNotEmpty) await _api.put('/api/v1/admin/lessons/${l['id']}/video-url', {'url': url, 'resetProgress': false}); }
    });
    if (!ok) return;
    await reload();
    // A new lesson goes straight to its video.
    if (l == null && fresh != null && context.mounted) await uploadVideo(context, {'id': fresh, 'titleAr': title}, reload);
  }

  Future<void> _reorder(BuildContext context, String table, List ids) async {
    try { await _api.post('/api/v1/admin/reorder/$table', {'ids': ids}); reload(); } catch (e) { if (context.mounted) showErr(context, e); }
  }

  @override
  Widget build(BuildContext context) {
    final sections = ((c['sections'] as List?) ?? const []).cast<Map>().where((s) => s['deletedAt'] == null).toList();
    return ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 40), children: [
      PrimaryButton(label: context.L('رفع الفيديو', 'Upload video'), icon: Icons.video_call_rounded, onPressed: () => pickLessonAndUpload(context, c, reload)),
      const SizedBox(height: 14),
      ReorderableListView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        buildDefaultDragHandles: false,
        onReorderItem: (a, b) { final l = [...sections]; final x = l.removeAt(a); l.insert(b, x); _reorder(context, 'sections', [for (final s in l) s['id']]); },
        children: [
          for (var i = 0; i < sections.length; i++)
            Padding(
              key: ValueKey(sections[i]['id']),
              padding: const EdgeInsets.only(bottom: 12),
              child: _SectionCard(index: i, s: sections[i], courseId: _id, onEdit: () => _section(context, sections[i]), onAddLesson: () => _lesson(context, sections[i]['id'] as String), onEditLesson: (l) => _lesson(context, sections[i]['id'] as String, l), reload: reload, onReorderLessons: (ids) => _reorder(context, 'lessons', ids)),
            ),
        ],
      ),
      SoftButton(label: context.L('إضافة محور', 'Add section'), leading: const Icon(Icons.add_rounded), onPressed: () => _section(context)),
    ]);
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.index, required this.s, required this.courseId, required this.onEdit, required this.onAddLesson, required this.onEditLesson, required this.reload, required this.onReorderLessons});
  final int index;
  final Map s;
  final String courseId;
  final VoidCallback onEdit, onAddLesson;
  final void Function(Map l) onEditLesson;
  final Future<void> Function() reload;
  final void Function(List ids) onReorderLessons;

  @override
  Widget build(BuildContext context) {
    final lessons = ((s['lessons'] as List?) ?? const []).cast<Map>().where((l) => l['deletedAt'] == null).toList();
    return GlassCard(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          ReorderableDragStartListener(index: index, child: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.drag_indicator_rounded))),
          Expanded(child: Text('${index + 1}. ${s['titleAr']}', style: context.tt.titleMedium)),
          IconButton(onPressed: onEdit, icon: const Icon(Icons.edit_outlined, size: 20)),
          IconButton(onPressed: () async {
            final ok = await confirmDialog(context, title: context.L('حذف المحور', 'Delete section'), message: context.L('يختفي المحور ودروسه عن الطلاب.', 'Hidden from students with its lessons.'), confirm: context.L('حذف', 'Delete'), cancel: context.L('إلغاء', 'Cancel'));
            if (ok) { try { await _api.post('/api/v1/admin/sections/${s['id']}/delete'); reload(); } catch (e) { if (context.mounted) showErr(context, e); } }
          }, icon: const Icon(Icons.delete_outline_rounded, size: 20)),
        ]),
        ReorderableListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          onReorderItem: (a, b) { final l = [...lessons]; final x = l.removeAt(a); l.insert(b, x); onReorderLessons([for (final e in l) e['id']]); },
          children: [
            for (var j = 0; j < lessons.length; j++)
              Container(
                key: ValueKey(lessons[j]['id']),
                margin: const EdgeInsets.only(top: 8),
                decoration: BoxDecoration(color: context.pal.field.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(14)),
                child: _LessonCard(index: j, l: lessons[j], courseId: courseId, onEdit: () => onEditLesson(lessons[j]), reload: reload),
              ),
          ],
        ),
        const SizedBox(height: 8),
        TextButton.icon(onPressed: onAddLesson, icon: const Icon(Icons.add_rounded), label: Text(context.L('إضافة درس', 'Add lesson'))),
      ]),
    );
  }
}

/// Asks whether to reset progress when replacing a video that learners already watched.
Future<bool?> _askReset(BuildContext context, Map l) async {
  if (l['videoRef'] == null) return false;
  final imp = await _api.get('/api/v1/admin/lessons/${l['id']}/impact');
  if (!context.mounted) return null;
  if ((imp['learners'] as int) == 0) return false;
  return showGlassSheet<bool>(context, builder: (ctx) => Padding(
    padding: const EdgeInsets.fromLTRB(22, 14, 22, 22),
    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(ctx.L('استبدال فيديو له متعلمون', 'Replacing a watched video'), style: ctx.tt.titleLarge, textAlign: TextAlign.center),
      const SizedBox(height: 10),
      Text(ctx.L('شاهد هذا الدرس ${imp['learners']} طالبًا وأكمله ${imp['completed']}. هل تريد إعادة ضبط تقدمهم في هذا الدرس فقط؟', '${imp['learners']} learners, ${imp['completed']} completed. Reset their progress for this lesson only?'), textAlign: TextAlign.center),
      const SizedBox(height: 16),
      PrimaryButton(label: ctx.L('الإبقاء على التقدم', 'Keep progress'), onPressed: () => Navigator.pop(ctx, false)),
      const SizedBox(height: 8),
      SoftButton(label: ctx.L('إعادة ضبط تقدم هذا الدرس', 'Reset this lesson'), onPressed: () => Navigator.pop(ctx, true)),
    ]),
  ));
}

List<Map> lessonsOf(Map c) => [for (final s in ((c['sections'] as List?) ?? const []).cast<Map>()) if (s['deletedAt'] == null) ...((s['lessons'] as List?) ?? const []).cast<Map>().where((l) => l['deletedAt'] == null)];

/// One lesson: what it is, its video with a clear button, then its files, the store's tools and Farouq.
class _LessonCard extends StatelessWidget {
  const _LessonCard({required this.index, required this.l, required this.courseId, required this.onEdit, required this.reload});
  final int index;
  final Map l;
  final String courseId;
  final VoidCallback onEdit;
  final Future<void> Function() reload;

  Future<void> _farouq(BuildContext context) async {
    await showGlassSheet<void>(context, builder: (_) => _FarouqSheet(lessonId: l['id'] as String));
    reload();
  }

  @override
  Widget build(BuildContext context) {
    final files = [for (final a in (l['attachments'] as List?) ?? const []) if (a['deletedAt'] == null) a].length;
    final tools = ((l['tools'] as List?) ?? const []).length;
    final has = l['videoRef'] != null && l['videoKind'] != 'none';
    Widget chip(IconData icon, String label, VoidCallback onTap, {bool on = false}) => Pressable(
          glow: false, radius: 12, onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            decoration: BoxDecoration(color: on ? context.cs.primary.withValues(alpha: 0.09) : context.pal.card, borderRadius: BorderRadius.circular(12), border: Border.all(color: on ? context.cs.primary.withValues(alpha: 0.3) : context.pal.border)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 17, color: on ? context.cs.primary : context.pal.muted), const SizedBox(width: 6), Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700))]),
          ),
        );
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(4, 8, 8, 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          ReorderableDragStartListener(index: index, child: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.drag_handle_rounded))),
          ClipRRect(borderRadius: BorderRadius.circular(9), child: Container(width: 64, height: 40, color: context.cs.primary.withValues(alpha: 0.1), child: l['thumb'] == null ? Icon(Icons.image_outlined, size: 19, color: context.pal.muted) : NetPicture(AdminState.I.media(l['thumb'] as String, w: 160)))),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(l['titleAr'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
            _LessonState(l: l, reload: reload),
          ])),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'edit') return onEdit();
              final ok = await confirmDialog(context, title: context.L('حذف الدرس', 'Delete lesson'), message: context.L('يُخفى الدرس عن الطلاب. يبقى تقدمهم محفوظًا.', 'Hidden from students; progress kept.'), confirm: context.L('حذف', 'Delete'), cancel: context.L('إلغاء', 'Cancel'));
              if (ok) { try { await _api.post('/api/v1/admin/lessons/${l['id']}/delete'); reload(); } catch (e) { if (context.mounted) showErr(context, e); } }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'edit', child: Text(context.L('تعديل', 'Edit'))),
              PopupMenuItem(value: 'delete', child: Text(context.L('حذف', 'Delete'))),
            ],
          ),
        ]),
        const SizedBox(height: 8),
        Padding(padding: const EdgeInsetsDirectional.only(start: 8), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ListenableBuilder(listenable: Uploads.I, builder: (context, _) => Uploads.I.of(l['id'] as String) != null
              ? const SizedBox()
              : has
                  ? SoftButton(label: context.L('استبدال الفيديو', 'Replace video'), height: 42, leading: const Icon(Icons.cached_rounded, size: 20), onPressed: () => uploadVideo(context, l, reload))
                  : PrimaryButton(label: context.L('رفع الفيديو', 'Upload video'), height: 44, icon: Icons.video_call_rounded, onPressed: () => uploadVideo(context, l, reload))),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            chip(Icons.attach_file_rounded, files == 0 ? context.L('الملفات', 'Files') : '${context.L('الملفات', 'Files')} ($files)', () async { await showGlassSheet<void>(context, builder: (_) => _AttachmentsSheet(lessonId: l['id'] as String, title: l['titleAr'] as String? ?? '', courseId: courseId)); reload(); }, on: files > 0),
            chip(Icons.storefront_rounded, tools == 0 ? context.L('أدوات المتجر', 'Store tools') : '${context.L('أدوات المتجر', 'Store tools')} ($tools)', () async { if (await showGlassSheet<bool>(context, builder: (_) => _LessonToolsSheet(lessonId: l['id'] as String, chosen: ((l['tools'] as List?) ?? const []).cast<String>())) == true) reload(); }, on: tools > 0),
            if (has) chip(Icons.hearing_rounded, context.L('فاروق', 'Farouq'), () => _farouq(context), on: l['farouqOn'] == 1 || l['farouqOn'] == true),
          ]),
        ])),
      ]),
    );
  }
}

/// Which of the store's tools the student sees under this lesson.
class _LessonToolsSheet extends StatefulWidget {
  const _LessonToolsSheet({required this.lessonId, required this.chosen});
  final String lessonId;
  final List<String> chosen;
  @override
  State<_LessonToolsSheet> createState() => _LessonToolsSheetState();
}

class _LessonToolsSheetState extends State<_LessonToolsSheet> {
  late final _on = [...widget.chosen];
  bool _busy = false;
  late final Future<List<Map>> _tools = _api.get('/api/v1/admin/tools').then((r) => [for (final t in (r as List).cast<Map>()) if (t['deletedAt'] == null) t]);

  Future<void> _save() async {
    setState(() => _busy = true);
    try { await _api.put('/api/v1/admin/lessons/${widget.lessonId}/tools', {'ids': _on}); if (mounted) Navigator.pop(context, true); }
    catch (e) { if (mounted) { setState(() => _busy = false); showErr(context, e); } }
  }

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: Padding(padding: const EdgeInsets.fromLTRB(20, 14, 20, 18), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(context.L('الأدوات تحت هذا الدرس', 'Tools under this lesson'), style: context.tt.titleLarge, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          Flexible(child: FutureBuilder(future: _tools, builder: (context, snap) {
            if (snap.hasError) return Text(context.L('تعذّر التحميل', 'Could not load'), textAlign: TextAlign.center);
            if (!snap.hasData) return const Padding(padding: EdgeInsets.all(24), child: Center(child: LoadingDots()));
            if (snap.data!.isEmpty) return Padding(padding: const EdgeInsets.all(20), child: Text(context.L('المتجر فارغ. أضف أداة من قسم «المتجر» أولًا.', 'The store is empty. Add a tool there first.'), textAlign: TextAlign.center, style: TextStyle(color: context.pal.muted)));
            return ListView(shrinkWrap: true, children: [for (final t in snap.data!) CheckboxListTile(
              value: _on.contains(t['id']), activeColor: context.cs.primary, contentPadding: EdgeInsets.zero,
              title: Text(t['titleAr'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: t['status'] == 'published' ? null : Text(context.L('لا تظهر حتى تُنشر', 'Hidden until published'), style: TextStyle(fontSize: 12, color: context.pal.notice)),
              onChanged: (v) => setState(() => v == true ? _on.add(t['id'] as String) : _on.remove(t['id'])),
            )]);
          })),
          const SizedBox(height: 12),
          PrimaryButton(label: context.L('حفظ', 'Save'), loading: _busy, onPressed: _save),
        ])),
      );
}

/// Farouq and this video: whether he listens to it, and what he keeps of it.
class _FarouqSheet extends StatefulWidget {
  const _FarouqSheet({required this.lessonId});
  final String lessonId;
  @override
  State<_FarouqSheet> createState() => _FarouqSheetState();
}

class _FarouqSheetState extends State<_FarouqSheet> {
  Map? _d;
  Object? _err;
  bool _busy = false;
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    try { final d = await _api.get('/api/v1/admin/lessons/${widget.lessonId}/knowledge') as Map; if (mounted) setState(() { _d = d; _err = null; }); }
    catch (e) { if (mounted) setState(() => _err = e); }
  }
  Future<void> _run(Future<dynamic> Function() f) async {
    setState(() => _busy = true);
    try { await f(); } catch (e) { if (mounted) showErr(context, e); }
    await _load();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final d = _d, text = (d?['text'] as String?)?.trim() ?? '';
    final state = switch (d?['status']) {
      'done' => context.L('استمع فاروق إلى الفيديو كاملًا، وهذا ما حفظه منه:', 'Farouq heard all of it. This is what he keeps:'),
      'queued' || 'running' => context.L('فاروق يستمع إلى الفيديو الآن…', 'Farouq is listening now…'),
      'failed' => context.L('تعذّر على فاروق فهم الفيديو', 'Farouq could not read the video'),
      _ => context.L('فاروق لا يعرف محتوى هذا الفيديو', 'Farouq does not know this video'),
    };
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
      child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 14, 20, 20), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(context.L('فاروق وهذا الدرس', 'Farouq and this lesson'), style: context.tt.titleLarge, textAlign: TextAlign.center),
        const SizedBox(height: 10),
        if (d == null) Padding(padding: const EdgeInsets.all(24), child: Center(child: _err == null ? const LoadingDots() : Text('$_err')))
        else ...[
          SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(context.L('يستمع إلى الفيديو ويجيب عن أي نقطة فيه', 'Listens to the video and answers about it'), style: context.tt.titleSmall), value: d['farouqOn'] == true, onChanged: _busy ? null : (v) => _run(() => _api.put('/api/v1/admin/lessons/${widget.lessonId}/farouq', {'on': v}))),
          if (d['farouqOn'] == true) ...[
            Text(state, style: TextStyle(color: context.pal.muted, height: 1.6)),
            if (d['status'] == 'done' && text.isNotEmpty) Container(margin: const EdgeInsets.only(top: 10), padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: context.pal.field, borderRadius: BorderRadius.circular(14)), child: SelectableText(text, style: const TextStyle(height: 1.8))),
            if (const ['done', 'failed', 'none'].contains(d['status'])) Padding(padding: const EdgeInsets.only(top: 12), child: SoftButton(label: context.L('يستمع إليه من جديد', 'Listen again'), leading: const Icon(Icons.replay_rounded), onPressed: _busy ? null : () => _run(() => _api.post('/api/v1/admin/lessons/${widget.lessonId}/analyse')))),
          ],
        ],
      ])),
    );
  }
}

/// «رفع الفيديو» for the whole course: a new lesson from the video itself, or any lesson already there.
Future<void> pickLessonAndUpload(BuildContext context, Map c, Future<void> Function() reload) async {
  final lessons = lessonsOf(c);
  final pick = lessons.isEmpty ? 'new' : await showGlassSheet<Object>(context, builder: (ctx) => ConstrainedBox(
    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.8),
    child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 14, 16, 18), children: [
      Text(ctx.L('الفيديو لأي درس؟', 'Which lesson?'), style: ctx.tt.titleLarge, textAlign: TextAlign.center),
      const SizedBox(height: 10),
      NavRow(icon: Icons.add_rounded, title: ctx.L('درس جديد', 'A new lesson'), onTap: () => Navigator.pop(ctx, 'new')),
      for (final l in lessons) NavRow(
        icon: l['videoRef'] == null ? Icons.video_call_rounded : Icons.play_circle_outline_rounded, title: l['titleAr'] as String,
        sub: l['videoRef'] == null ? ctx.L('بدون فيديو', 'No video') : '${clock((l['durationSec'] as int?) ?? 0)} • ${ctx.L('استبدال الفيديو', 'Replace')}',
        onTap: () => Navigator.pop(ctx, l),
      ),
    ]),
  ));
  if (pick == null || !context.mounted) return;
  if (pick is Map) return uploadVideo(context, pick, reload);
  final f = await _pickVideo(context);
  if (f == null || !context.mounted) return;
  final title = await askText(context, title: context.L('اسم الدرس', 'Lesson name'), initial: f.$1.name.replaceFirst(RegExp(r'\.[^.]+$'), '').replaceAll('_', ' '), confirm: context.L('التالي', 'Next'));
  if (title == null || !context.mounted) return;
  final farouq = await _askFarouq(context, true);
  if (farouq == null) return;
  try {
    final sections = [for (final s in ((c['sections'] as List?) ?? const []).cast<Map>()) if (s['deletedAt'] == null) s];
    final section = sections.isEmpty ? (await _api.post('/api/v1/admin/courses/${c['id']}/sections', {'titleAr': 'الدروس'}))['id'] : sections.last['id'];
    final id = (await _api.post('/api/v1/admin/courses/${c['id']}/lessons', {'titleAr': title, 'sectionId': section, 'isRequired': true}))['id'] as String;
    Uploads.I.add(VideoUpload(id, title, f.$1, f.$2, false, farouq: farouq));
    await reload();
    if (context.mounted) showToast(context, context.L('بدأ الرفع، ويمكنك متابعة عملك', 'Uploading, you can go on working'), success: true);
  } catch (e) { if (context.mounted) showErr(context, e); }
}

Future<(PlatformFile, int)?> _pickVideo(BuildContext context) async {
  final f = await FilePicker.pickFile(type: FileType.video);
  if (f == null) return null;
  final size = await f.length() ?? 0;
  if (size > 0) return (f, size);
  if (context.mounted) showToast(context, context.L('تعذّرت قراءة الفيديو', 'Could not read the video'));
  return null;
}

Future<bool?> _askFarouq(BuildContext context, bool on) => askChoice<bool>(context,
    title: context.L('فاروق والفيديو', 'Farouq and the video'),
    message: context.L('يستمع فاروق إلى الفيديو كاملًا ويحفظ ما قيل فيه، فيجيب الطالب عن أي نقطة.', 'Farouq hears the whole video and keeps what was said, to answer about any point.'),
    options: {true: context.L('نعم، يستمع إليه', 'Yes, listen'), false: context.L('لا', 'No')}, initial: on, confirm: context.L('بدء الرفع', 'Start uploading'));

Future<void> uploadVideo(BuildContext context, Map l, [Future<void> Function()? reload]) async {
  bool? reset;
  try { reset = await _askReset(context, l); } catch (e) { if (context.mounted) showErr(context, e); return; }
  if (reset == null || !context.mounted) return;
  final f = await _pickVideo(context);
  if (f == null || !context.mounted) return;
  final farouq = await _askFarouq(context, l['farouqOn'] == null || l['farouqOn'] == 1 || l['farouqOn'] == true);
  if (farouq == null) return;
  Uploads.I.add(VideoUpload(l['id'] as String, l['titleAr'] as String? ?? '', f.$1, f.$2, reset, farouq: farouq));
  if (context.mounted) showToast(context, context.L('بدأ الرفع، ويمكنك متابعة عملك', 'Uploading, you can go on working'), success: true);
}

/// Under the lesson's name: the running upload, or its length and what Farouq knows of it.
class _LessonState extends StatelessWidget {
  const _LessonState({required this.l, required this.reload});
  final Map l;
  final Future<void> Function() reload;

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: Uploads.I, builder: (context, _) {
        final u = Uploads.I.of(l['id'] as String);
        final small = TextStyle(color: context.pal.muted, fontSize: 12.5);
        if (u != null) {
          final mb = (u.size / 1048576).toStringAsFixed(0);
          return Padding(padding: const EdgeInsets.only(top: 6), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(minHeight: 6, value: u.phase == UploadPhase.finishing ? null : u.progress)),
            Row(children: [
              Expanded(child: Text(switch (u.phase) {
                UploadPhase.waiting => context.L('في الانتظار', 'Waiting'),
                UploadPhase.sending => '${(u.progress * 100).toStringAsFixed(0)}% ${context.L('من', 'of')} $mb MB',
                UploadPhase.finishing => context.L('تجهيز الفيديو…', 'Preparing…'),
                UploadPhase.failed => u.error ?? '',
              }, maxLines: 2, style: u.phase == UploadPhase.failed ? small.copyWith(color: context.pal.notice) : small)),
              if (u.phase == UploadPhase.failed) TextButton(style: TextButton.styleFrom(visualDensity: VisualDensity.compact), onPressed: () => Uploads.I.retry(u), child: Text(context.L('متابعة', 'Resume'))),
              if (u.phase != UploadPhase.finishing) IconButton(visualDensity: VisualDensity.compact, tooltip: context.L('إلغاء', 'Cancel'), onPressed: () => Uploads.I.cancel(u), icon: const Icon(Icons.close_rounded, size: 18)),
            ]),
          ]));
        }
        if (l['videoKind'] == 'none' || l['videoRef'] == null) return Text(context.L('بدون فيديو', 'No video'), style: small.copyWith(color: context.pal.notice));
        final length = clock((l['durationSec'] as int?) ?? 0);
        return switch (l['analysis']) {
          'done' => Text('$length • ${context.L('فاروق يعرف هذا الدرس', 'Farouq knows this lesson')}', style: small),
          'queued' || 'running' => Text('$length • ${context.L('فاروق يدرس الفيديو…', 'Farouq is studying it…')}', style: small),
          'failed' => InkWell(onTap: () async { try { await _api.post('/api/v1/admin/lessons/${l['id']}/analyse'); await reload(); } catch (e) { if (context.mounted) showErr(context, e); } }, child: Text('$length • ${context.L('لم يفهمه فاروق — اضغط للإعادة', "Farouq couldn't read it — tap to retry")}', style: small.copyWith(color: context.pal.notice))),
          _ => Text(length, style: small),
        };
      });
}

Future<void> addAttachment(BuildContext context, Map l) async {
  final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['pdf', 'png', 'jpg', 'jpeg', 'webp', 'docx', 'xlsx', 'pptx', 'zip']);
  if (f == null || !context.mounted) return;
  try {
    await _api.upload('/api/v1/admin/lessons/${l['id']}/attachments', await f.readAsBytes(), f.name, query: {'title': f.name.replaceFirst(RegExp(r'\.[^.]+$'), ''), 'download': '0'});
    if (context.mounted) showToast(context, context.L('تمت إضافة المرفق', 'Attachment added'), success: true);
  } catch (e) { if (context.mounted) showErr(context, e); }
}

/// Files of one lesson: add, allow or stop downloading, delete.
class _AttachmentsSheet extends StatefulWidget {
  const _AttachmentsSheet({required this.lessonId, required this.title, required this.courseId});
  final String lessonId, title, courseId;
  @override
  State<_AttachmentsSheet> createState() => _AttachmentsSheetState();
}

class _AttachmentsSheetState extends State<_AttachmentsSheet> {
  List<Map>? _items;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    try {
      final c = await _api.get('/api/v1/admin/courses/${widget.courseId}');
      final all = [for (final s in (c['sections'] as List).cast<Map>()) ...(s['lessons'] as List).cast<Map>()];
      final l = all.firstWhere((x) => x['id'] == widget.lessonId);
      if (mounted) setState(() => _items = (l['attachments'] as List).cast<Map>().where((a) => a['deletedAt'] == null).toList());
    } catch (e) { if (mounted) { showErr(context, e); setState(() => _items ??= const []); } }
  }

  Future<void> _run(Future<void> Function() f) async {
    try { await f(); } catch (e) { if (mounted) showErr(context, e); }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(context.L('المراجع والملفات', 'Files'), style: context.tt.titleLarge, textAlign: TextAlign.center),
          Text(widget.title, style: TextStyle(color: context.pal.muted), textAlign: TextAlign.center),
          const SizedBox(height: 14),
          if (items == null) const Padding(padding: EdgeInsets.all(24), child: Center(child: LoadingDots())),
          if (items != null && items.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 18), child: Text(context.L('لا توجد ملفات لهذا الدرس', 'No files for this lesson'), textAlign: TextAlign.center, style: TextStyle(color: context.pal.muted))),
          for (final a in items ?? const <Map>[]) GlassCard(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 6, 8),
            child: Column(children: [
              Row(children: [
                Icon(a['mime'] == 'application/pdf' ? Icons.picture_as_pdf_outlined : Icons.insert_drive_file_outlined, color: context.cs.primary),
                const SizedBox(width: 10),
                Expanded(child: Text(a['title'] as String? ?? '', style: context.tt.titleSmall)),
                Text(fileSize((a['size'] as int?) ?? 0), style: TextStyle(color: context.pal.muted, fontSize: 12)),
                IconButton(
                  tooltip: context.L('حذف', 'Delete'),
                  icon: Icon(Icons.delete_outline_rounded, color: context.cs.primary),
                  onPressed: () async {
                    final ok = await confirmDialog(context, title: context.L('حذف الملف', 'Delete file'), message: a['title'] as String? ?? '', confirm: context.L('حذف', 'Delete'), cancel: context.L('إلغاء', 'Cancel'), destructive: true);
                    if (ok) await _run(() async => _api.post('/api/v1/admin/attachments/${a['id']}/delete'));
                  },
                ),
              ]),
              SwitchListTile(
                contentPadding: const EdgeInsetsDirectional.only(end: 6), dense: true,
                title: Text(context.L('السماح للطالب بالتنزيل', 'Students can download')),
                value: a['allowDownload'] == 1 || a['allowDownload'] == true,
                onChanged: (v) => _run(() async => _api.put('/api/v1/admin/attachments/${a['id']}', {'allowDownload': v})),
              ),
            ]),
          ),
          const SizedBox(height: 4),
          PrimaryButton(label: context.L('إضافة ملف', 'Add file'), icon: Icons.upload_file_rounded, height: 50, onPressed: () => _run(() => addAttachment(context, {'id': widget.lessonId}))),
        ]),
      ),
    );
  }
}

/// Question editor: the choices keep their places (true over false, A-B-C-D) and the correct answer is
/// marked beside the choice itself.
class _QuestionForm extends StatefulWidget {
  const _QuestionForm({required this.courseId, this.q});
  final String courseId;
  final Map? q;
  @override
  State<_QuestionForm> createState() => _QuestionFormState();
}

class _QuestionFormState extends State<_QuestionForm> {
  late String _kind = widget.q?['kind'] as String? ?? 'mcq';
  late final _ar = TextEditingController(text: widget.q?['textAr'] as String?);
  late final _en = TextEditingController(text: widget.q?['textEn'] as String?);
  late final List<Map> _old = widget.q?['kind'] == 'mcq' ? ((widget.q?['choices'] as List?) ?? const []).cast<Map>() : const [];
  late final List<({String id, TextEditingController c, String en, String was})> _choices = _old.isEmpty
      ? [for (var i = 0; i < 4; i++) _blank()]
      : [for (final o in _old) (id: o['id'] as String, c: TextEditingController(text: o['ar'] as String?), en: o['en'] as String? ?? '', was: o['ar'] as String? ?? '')];
  int _made = 0;
  ({String id, TextEditingController c, String en, String was}) _blank() {
    String id;
    do { id = 'c${++_made}'; } while (_old.any((o) => o['id'] == id));
    return (id: id, c: TextEditingController(), en: '', was: '');
  }
  late String? _correct = widget.q?['correct'] as String?;
  bool _busy = false;

  @override
  void dispose() { for (final c in [_ar, _en, for (final x in _choices) x.c]) { c.dispose(); } super.dispose(); }

  Future<void> _save() async {
    final mcq = _kind == 'mcq';
    if (_ar.text.trim().isEmpty) { showToast(context, context.L('اكتب نص السؤال', 'Write the question')); return; }
    final filled = _choices.where((x) => x.c.text.trim().isNotEmpty).toList();
    if (mcq && filled.length < 2) { showToast(context, context.L('اكتب اختيارين على الأقل', 'Write at least two choices')); return; }
    if (_correct == null || (mcq && !filled.any((x) => x.id == _correct))) { showToast(context, context.L('حدد الإجابة الصحيحة', 'Mark the correct answer')); return; }
    setState(() => _busy = true);
    final body = {
      'kind': _kind, 'textAr': _ar.text.trim(), 'textEn': _en.text.trim(), 'correct': _correct,
      if (mcq) 'choices': [for (final x in filled) {'id': x.id, 'ar': x.c.text.trim(), if (x.was == x.c.text.trim()) 'en': x.en}],
    };
    try {
      if (widget.q == null) { await _api.post('/api/v1/admin/courses/${widget.courseId}/exam/questions', body); } else { await _api.put('/api/v1/admin/exam/questions/${widget.q!['id']}', body); }
      if (mounted) Navigator.pop(context, true);
    } catch (e) { if (mounted) { setState(() => _busy = false); showErr(context, e); } }
  }

  @override
  Widget build(BuildContext context) {
    final red = context.cs.primary;
    Widget mark(String id, Widget badge, Widget body) {
      final on = _correct == id;
      return Padding(padding: const EdgeInsets.only(bottom: 10), child: Row(children: [
        Expanded(child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), color: on ? kSuccess.withValues(alpha: 0.08) : null, border: Border.all(color: on ? kSuccess : context.pal.border, width: 1.4)),
          child: Row(children: [badge, const SizedBox(width: 10), Expanded(child: body)]),
        )),
        IconButton(tooltip: context.L('الإجابة الصحيحة', 'Correct answer'), onPressed: () => setState(() => _correct = id), icon: Icon(on ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, color: on ? kSuccess : context.pal.muted, size: 28)),
      ]));
    }
    Widget letter(String t) => Container(width: 30, height: 30, alignment: Alignment.center, decoration: BoxDecoration(shape: BoxShape.circle, color: red.withValues(alpha: 0.1)), child: Text(t, style: TextStyle(color: red, fontWeight: FontWeight.w800, height: 1.2)));
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.q == null ? context.L('سؤال جديد', 'New question') : context.L('تعديل السؤال', 'Edit question'), style: context.tt.titleLarge, textAlign: TextAlign.center),
          const SizedBox(height: 14),
          SegmentedButton<String>(
            segments: [ButtonSegment(value: 'tf', label: Text(context.L('صح / خطأ', 'True / False'))), ButtonSegment(value: 'mcq', label: Text(context.L('اختيارات', 'Choices')))],
            selected: {_kind}, showSelectedIcon: false,
            onSelectionChanged: (v) => setState(() { _kind = v.first; _correct = null; }),
          ),
          const SizedBox(height: 14),
          TextField(controller: _ar, minLines: 2, maxLines: 5, decoration: InputDecoration(labelText: context.L('السؤال', 'Question'), alignLabelWithHint: true)),
          if (_en.text.isNotEmpty) ...[const SizedBox(height: 12), TextField(controller: _en, minLines: 1, maxLines: 4, decoration: InputDecoration(labelText: context.L('النص بالإنجليزية', 'English text')))],
          const SizedBox(height: 16),
          Text(context.L('اضغط الدائرة بجانب الإجابة الصحيحة', 'Tap the circle beside the correct answer'), style: context.tt.titleSmall),
          const SizedBox(height: 10),
          if (_kind == 'tf') ...[
            mark('t', const Icon(Icons.check_rounded, color: kSuccess), Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(context.L('صح', 'True'), style: const TextStyle(fontWeight: FontWeight.w700)))),
            mark('f', Icon(Icons.close_rounded, color: red), Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(context.L('خطأ', 'False'), style: const TextStyle(fontWeight: FontWeight.w700)))),
          ] else ...[
            for (var i = 0; i < _choices.length; i++) KeyedSubtree(key: ValueKey(_choices[i].id), child: mark(_choices[i].id, letter('ABCDEF'[i]), Row(children: [
              Expanded(child: TextField(controller: _choices[i].c, minLines: 1, maxLines: 3, decoration: InputDecoration(hintText: '${context.L('الاختيار', 'Choice')} ${i + 1}', isDense: true, filled: false, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none))),
              if (_choices.length > 2) InkWell(onTap: () => setState(() { final x = _choices.removeAt(i); if (_correct == x.id) _correct = null; }), child: Padding(padding: const EdgeInsets.all(4), child: Icon(Icons.close_rounded, size: 18, color: context.pal.muted))),
            ]))),
            if (_choices.length < 6) TextButton.icon(onPressed: () => setState(() => _choices.add(_blank())), icon: const Icon(Icons.add_rounded), label: Text(context.L('اختيار آخر', 'Another choice'))),
          ],
          const SizedBox(height: 8),
          PrimaryButton(label: context.L('حفظ', 'Save'), loading: _busy, onPressed: _save),
        ]),
      ),
    );
  }
}

class _ExamTab extends StatelessWidget {
  const _ExamTab({required this.courseId});
  final String courseId;

  String _answer(BuildContext context, Map q) {
    if (q['kind'] == 'tf') return q['correct'] == 't' ? context.L('صح', 'True') : context.L('خطأ', 'False');
    final l = ((q['choices'] as List?) ?? const []).cast<Map>();
    final i = l.indexWhere((x) => x['id'] == q['correct']);
    return i < 0 ? '—' : '${'ABCDEF'[math.min(i, 5)]}. ${l[i]['ar']}';
  }

  Future<void> _q(BuildContext context, Future<void> Function() reload, [Map? q]) async {
    final ok = await showGlassSheet<bool>(context, builder: (_) => _QuestionForm(courseId: courseId, q: q)) == true;
    if (ok) reload();
  }

  @override
  Widget build(BuildContext context) {
    return Loader<Map>(
      load: () async => (await _api.get('/api/v1/admin/courses/$courseId/exam')) as Map,
      builder: (context, d, reload) {
        final s = (d['status'] as Map?) ?? const {};
        final qs = ((d['questions'] as List?) ?? const []).cast<Map>();
        return ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 60), children: [
          GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: Text('${context.L('عدد الأسئلة', 'Questions')}: ${s['count']}', style: context.tt.titleMedium)),
              IconButton(tooltip: context.L('إعدادات الاختبار', 'Exam settings'), icon: Icon(Icons.tune_rounded, color: context.cs.primary), onPressed: () => showExamSettings(context)),
            ]),
            if (s['changed'] == true && s['complete'] == true) ...[
              Text((s['publishedVersion'] as int) == 0 ? context.L('الاختبار جاهز ولم يُنشر للطلاب بعد', 'Ready, not published yet') : context.L('لديك تعديلات لم تصل إلى الطلاب', 'Students do not have your changes yet'), style: TextStyle(color: context.pal.notice, fontWeight: FontWeight.w700)),
              const SizedBox(height: 12),
              PrimaryButton(label: context.L('نشر للطلاب', 'Publish'), height: 50, onPressed: () async {
                try { await _api.post('/api/v1/admin/courses/$courseId/exam/publish'); Sounds.play(Tone.success, volume: 0.4); reload(); } catch (e) { if (context.mounted) showErr(context, e); }
              }),
            ] else if ((s['publishedVersion'] as int) > 0) Row(children: [const Icon(Icons.check_circle_rounded, color: kSuccess, size: 19), const SizedBox(width: 8), Text(context.L('منشور للطلاب', 'Published'), style: const TextStyle(color: kSuccess, fontWeight: FontWeight.w700))])
            else Text(context.L('أضف الأسئلة ثم انشرها', 'Add questions, then publish'), style: TextStyle(color: context.pal.muted)),
          ])),
          const SizedBox(height: 12),
          for (final q in qs) Padding(padding: const EdgeInsets.only(bottom: 8), child: GlassCard(
            onTap: () => _q(context, reload, q),
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              SizedBox(width: 30, child: Text('${qs.indexOf(q) + 1}', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: context.cs.primary))),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(q['textAr'] as String, maxLines: 2, overflow: TextOverflow.ellipsis),
                Text('${context.L('الصحيحة', 'Correct')}: ${_answer(context, q)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: kSuccess, fontSize: 12.5, fontWeight: FontWeight.w700)),
              ])),
              IconButton(onPressed: () async {
                final ok = await confirmDialog(context, title: context.L('حذف السؤال', 'Delete question'), message: context.L('لا يؤثر على المحاولات السابقة.', 'Past attempts are not affected.'), confirm: context.L('حذف', 'Delete'), cancel: context.L('إلغاء', 'Cancel'));
                if (ok) { try { await _api.delete('/api/v1/admin/exam/questions/${q['id']}'); reload(); } catch (e) { if (context.mounted) showErr(context, e); } }
              }, icon: const Icon(Icons.delete_outline_rounded, size: 20)),
            ]),
          )),
          SoftButton(label: context.L('إضافة سؤال', 'Add question'), leading: const Icon(Icons.add_rounded), onPressed: () => _q(context, reload)),
        ]);
      },
    );
  }
}

/// Categories and instructors management.
class TaxonomyScreen extends StatelessWidget {
  const TaxonomyScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: AdminPage(
        title: context.L('التصنيفات والمدربون', 'Categories & instructors'),
        body: Column(children: [
          TabBar(indicatorColor: context.cs.primary, labelColor: context.cs.primary, tabs: [Tab(text: context.L('التصنيفات', 'Categories')), Tab(text: context.L('المدربون', 'Instructors'))]),
          Expanded(child: TabBarView(children: [
            _SimpleList(path: '/api/v1/admin/categories', table: 'categories', title: (m) => m['nameAr'] as String? ?? '', fields: (ctx) => [FieldSpec('nameAr', ctx.L('الاسم بالعربية', 'Name (Arabic)'), required: true), FieldSpec('nameEn', ctx.L('الاسم بالإنجليزية', 'Name (English)'), more: true), FieldSpec('hidden', ctx.L('مخفي', 'Hidden'), kind: FieldKind.toggle)]),
            _SimpleList(path: '/api/v1/admin/instructors', table: 'instructors', title: (m) => m['nameAr'] as String? ?? '', fields: (ctx) => [FieldSpec('nameAr', ctx.L('الاسم بالعربية', 'Name (Arabic)'), required: true), FieldSpec('nameEn', ctx.L('الاسم بالإنجليزية', 'Name (English)'), more: true), FieldSpec('bioAr', ctx.L('نبذة', 'Bio'), kind: FieldKind.multiline), FieldSpec('bioEn', ctx.L('نبذة بالإنجليزية', 'Bio (English)'), kind: FieldKind.multiline, more: true), FieldSpec('photo', ctx.L('الصورة', 'Photo'), kind: FieldKind.image, uploadKind: 'instructor')]),
          ])),
        ]),
      ),
    );
  }
}

class _SimpleList extends StatelessWidget {
  const _SimpleList({required this.path, required this.table, required this.title, required this.fields});
  final String path, table;
  final String Function(Map m) title;
  final List<FieldSpec> Function(BuildContext) fields;
  @override
  Widget build(BuildContext context) {
    return Loader<List>(
      load: () async => (await _api.get(path)) as List,
      builder: (context, list, reload) => ListView(padding: const EdgeInsets.all(16), children: [
        for (final m in list.cast<Map>()) Padding(padding: const EdgeInsets.only(bottom: 8), child: Opacity(opacity: m['deletedAt'] != null ? 0.45 : 1, child: GlassCard(
          onTap: () async { if (await showFormSheet(context, title: title(m), fields: fields(context), initial: m.cast<String, dynamic>(), onSave: (v) => _api.put('$path/${m['id']}', v))) reload(); },
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Expanded(child: Text(title(m), style: context.tt.titleSmall)),
            if (m['hidden'] == 1 || m['hidden'] == true) const StatusChip('hidden'),
            IconButton(onPressed: () async { try { await _api.post('/api/v1/admin/$table/${m['id']}/${m['deletedAt'] != null ? 'restore' : 'delete'}'); reload(); } catch (e) { if (context.mounted) showErr(context, e); } }, icon: Icon(m['deletedAt'] != null ? Icons.restore_rounded : Icons.delete_outline_rounded, size: 20)),
          ]),
        ))),
        SoftButton(label: context.L('إضافة', 'Add'), leading: const Icon(Icons.add_rounded), onPressed: () async { if (await showFormSheet(context, title: context.L('إضافة', 'Add'), fields: fields(context), onSave: (v) => _api.post(path, v))) reload(); }),
      ]),
    );
  }
}
