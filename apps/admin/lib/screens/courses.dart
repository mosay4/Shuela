// Courses: list → editor tabs (details & prices & publishing, content with sections/lessons/videos/
// attachments and drag-to-reorder, exam bank, reviews, learner count adjustments).
import 'dart:math' as math;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/state.dart';
import '../ui/kit.dart';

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
      if (mounted) await go(context, CourseEditor(courseId: r['id'] as String));
    });
    if (ok) _key.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    return AdminPage(
      title: context.L('الدورات', 'Courses'),
      showBack: false,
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
                        ClipRRect(borderRadius: BorderRadius.circular(14), child: Container(width: 96, height: 64, color: context.cs.primary.withValues(alpha: 0.1), child: c['cover'] != null ? Image.network(AdminState.I.media(c['cover'] as String), fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox()) : const Center(child: FlameLogo(height: 30)))),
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
                             Icon(Icons.reviews_outlined, size: 19, color: context.cs.primary),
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
      FieldSpec('titleAr', context.L('العنوان بالعربية', 'Title (Arabic)'), required: true),
      FieldSpec('titleEn', context.L('العنوان بالإنجليزية', 'Title (English)')),
      FieldSpec('cover', context.L('صورة الدورة (تظهر في المربع وصفحة التفاصيل)', 'Course picture (card and details)'), kind: FieldKind.image, uploadKind: 'cover'),
      FieldSpec('cardAr', context.L('وصف قصير تحت الصورة في الرئيسية', 'Short text under the picture (home)'), kind: FieldKind.multiline, hint: context.L('سطر أو سطران', 'One or two lines')),
      FieldSpec('cardEn', context.L('الوصف القصير بالإنجليزية', 'Short text (English)'), kind: FieldKind.multiline),
      FieldSpec('summaryAr', context.L('الوصف الكامل في صفحة التفاصيل', 'Full description (details page)'), kind: FieldKind.multiline),
      FieldSpec('summaryEn', context.L('الوصف الكامل بالإنجليزية', 'Full description (English)'), kind: FieldKind.multiline),
      FieldSpec('level', context.L('المستوى', 'Level'), kind: FieldKind.select, options: {'beginner': context.L('مبتدئ', 'Beginner'), 'intermediate': context.L('متوسط', 'Intermediate'), 'advanced': context.L('متقدم', 'Advanced')}),
      if (cats.isNotEmpty) FieldSpec('categoryId', context.L('التصنيف', 'Category'), kind: FieldKind.select, options: {for (final c in cats) c['id'] as String: c['nameAr'] as String? ?? c['name_ar'] as String? ?? ''}),
      if (instructors.isNotEmpty) FieldSpec('instructorId', context.L('المدرب', 'Instructor'), kind: FieldKind.select, options: {for (final c in instructors) c['id'] as String: c['nameAr'] as String? ?? ''}),
      FieldSpec('durationDays', context.L('مدة الاشتراك بالأيام (فارغ = الافتراضي)', 'Subscription days (empty = default)'), kind: FieldKind.number),
      FieldSpec('outcomes', context.L('ماذا سيتعلم (سطر لكل نقطة)', 'Outcomes (one per line)'), kind: FieldKind.list),
      FieldSpec('features', context.L('مزايا الاشتراك (سطر لكل ميزة)', 'Features (one per line)'), kind: FieldKind.list),
      FieldSpec('icon', context.L('أيقونة الدورة', 'Course icon'), kind: FieldKind.image, uploadKind: 'thumb'),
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
    return Scaffold(
      appBar: ShuelaTopBar(title: c?['titleAr'] as String? ?? '…'),
      body: c == null
          ? (_err != null ? StateView(kind: StateKind.error, message: '$_err', actionLabel: context.L('إعادة المحاولة', 'Retry'), onAction: _load) : const Center(child: LoadingDots()))
          : Column(children: [
              TabBar(controller: _tabs, isScrollable: true, tabAlignment: TabAlignment.start, indicatorColor: context.cs.primary, labelColor: context.cs.primary, tabs: [
                Tab(text: context.L('البيانات والسعر', 'Details & price')),
                Tab(text: context.L('المحتوى', 'Content')),
                Tab(text: context.L('الاختبار', 'Exam')),
                Tab(text: context.L('التقييمات', 'Reviews')),
              ]),
              Expanded(child: TabBarView(controller: _tabs, children: [
                _DetailsTab(c: c, reload: _load),
                _ContentTab(c: c, reload: _load),
                _ExamTab(courseId: widget.courseId),
                _ReviewsTab(courseId: widget.courseId),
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
    final prices = ((c['prices'] as List?) ?? const []).cast<Map>();
    Map? p(String cur) { for (final x in prices) { if (x['currency'] == cur) return x; } return null; }
    final names = {'USD': context.L('دولار \$', 'US dollar'), 'SAR': context.L('ريال سعودي', 'Saudi riyal'), 'YER': context.L('ريال يمني', 'Yemeni rial')};
    final init = <String, dynamic>{'displayCurrency': c['displayCurrency'] ?? (p('USD') != null || prices.isEmpty ? 'USD' : prices.first['currency'])};
    for (final cur in names.keys) {
      init['$cur.price'] = p(cur)?['price']; init['$cur.compare'] = p(cur)?['compare']; init['$cur.renew'] = p(cur)?['renew'];
    }
    final ok = await showFormSheet(context, title: context.L('الأسعار (اترك العملة فارغة لإخفائها)', 'Prices (leave a currency empty to hide it)'), initial: init, fields: [
      FieldSpec('displayCurrency', context.L('العملة التي تظهر بجانب السعر للطالب', 'Currency shown to students'), kind: FieldKind.select, options: names),
      for (final cur in names.keys) ...[
        FieldSpec('$cur.price', '${context.L('السعر', 'Price')} — ${names[cur]}', kind: FieldKind.money),
        FieldSpec('$cur.compare', '${context.L('السعر قبل الخصم', 'Before discount')} — ${names[cur]}', kind: FieldKind.money),
        FieldSpec('$cur.renew', '${context.L('سعر التجديد', 'Renewal price')} — ${names[cur]}', kind: FieldKind.money),
      ],
    ], onSave: (v) => _api.put('/api/v1/admin/courses/${c['id']}/prices', {'displayCurrency': v['displayCurrency'], 'prices': [
      for (final cur in names.keys) if (v['$cur.price'] != null) {'currency': cur, 'price': v['$cur.price'], 'compare': v['$cur.compare'], 'renew': v['$cur.renew'] ?? v['$cur.price']},
    ]}));
    if (ok) reload();
  }

  Future<void> _status(BuildContext context, String status, {int? at}) async {
    try {
      await _api.put('/api/v1/admin/courses/${c['id']}/status', {'status': status, 'publishAt': ?at});
      if (context.mounted) showToast(context, context.L('تم التحديث', 'Updated'), success: true);
      reload();
    } catch (e) { if (context.mounted) showErr(context, e); }
  }

  Future<void> _beneficiaries(BuildContext context) async {
    final ok = await showFormSheet(context, title: context.L('تعديل عدد المستفيدين', 'Adjust learner count'), fields: [
      FieldSpec('delta', context.L('الفرق (موجب أو سالب)', 'Delta (+/-)'), required: true, hint: '+50'),
      FieldSpec('reason', context.L('السبب (مطلوب للتدقيق)', 'Reason (audited)'), required: true),
    ], onSave: (v) => _api.post('/api/v1/admin/courses/${c['id']}/beneficiaries', {'delta': int.tryParse((v['delta'] as String).replaceAll('+', '')) ?? 0, 'reason': v['reason']}));
    if (ok) reload();
  }

  @override
  Widget build(BuildContext context) {
    final prices = ((c['prices'] as List?) ?? const []).cast<Map>();
    final status = c['status'] as String;
    final deleted = c['deletedAt'] != null;
    final adj = ((c['beneficiaryAdjustments'] as List?) ?? const []).cast<Map>();
    return ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 40), children: [
      GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Expanded(child: Text(c['titleAr'] as String, style: context.tt.titleLarge)), StatusChip(status)]),
        if ((c['titleEn'] as String?)?.isNotEmpty == true) Text(c['titleEn'] as String, style: TextStyle(color: context.pal.muted)),
        const SizedBox(height: 8),
        if ((c['summaryAr'] as String?)?.isNotEmpty == true) Text(c['summaryAr'] as String),
        const SizedBox(height: 12),
        SoftButton(label: context.L('تعديل البيانات', 'Edit details'), leading: const Icon(Icons.edit_rounded), height: 48, onPressed: () => _edit(context)),
      ])),
      const SizedBox(height: 12),
      GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(context.L('الأسعار', 'Prices'), style: context.tt.titleMedium),
        const SizedBox(height: 8),
        if (prices.isEmpty) Text(context.L('لم تُحدد أسعار بعد — مطلوبة قبل النشر', 'No prices yet — required before publishing'), style: TextStyle(color: context.pal.notice)),
        for (final p in prices) Row2('${p['currency']}${p['currency'] == c['displayCurrency'] ? ' — ${context.L('الظاهرة', 'shown')}' : ''}', '${money(p['price'] as int, p['currency'] as String, ar: true)}${p['compare'] != null ? '  (${context.L('قبل الخصم', 'was')} ${money(p['compare'] as int, p['currency'] as String, ar: true)})' : ''}  •  ${context.L('تجديد', 'renew')} ${money(p['renew'] as int, p['currency'] as String, ar: true)}'),
        const SizedBox(height: 10),
        SoftButton(label: context.L('تعديل الأسعار', 'Edit prices'), leading: const Icon(Icons.sell_outlined), height: 48, onPressed: () => _prices(context)),
      ])),
      const SizedBox(height: 12),
      GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(context.L('النشر', 'Publishing'), style: context.tt.titleMedium),
        if (c['publishAt'] != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('${context.L('مجدولة للنشر', 'Scheduled')}: ${date(c['publishAt'] as int, ar: true, time: true)}')),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (status != 'published') FilledButton.icon(style: FilledButton.styleFrom(minimumSize: const Size(0, 46)), onPressed: () => _status(context, 'published'), icon: const Icon(Icons.public_rounded), label: Text(context.L('نشر الآن', 'Publish now'))),
          OutlinedButton.icon(style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46)), onPressed: () async {
            final d = await showDatePicker(context: context, firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 365)));
            if (d != null && context.mounted) _status(context, 'published', at: DateTime(d.year, d.month, d.day, 9).millisecondsSinceEpoch);
          }, icon: const Icon(Icons.schedule_rounded), label: Text(context.L('جدولة', 'Schedule'))),
          if (status == 'published') OutlinedButton.icon(style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46)), onPressed: () => _status(context, 'hidden'), icon: const Icon(Icons.visibility_off_outlined), label: Text(context.L('إخفاء', 'Hide'))),
          if (status != 'draft') OutlinedButton.icon(style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46)), onPressed: () => _status(context, 'draft'), icon: const Icon(Icons.edit_note_rounded), label: Text(context.L('مسودة', 'Draft'))),
          OutlinedButton.icon(style: OutlinedButton.styleFrom(minimumSize: const Size(0, 46), foregroundColor: context.cs.primary), onPressed: () async {
            final ok = await confirmDialog(context, title: deleted ? context.L('استعادة الدورة', 'Restore') : context.L('حذف الدورة', 'Delete course'), message: deleted ? context.L('ستعود الدورة كما كانت.', 'The course will be restored.') : context.L('تُخفى الدورة ويمكن استعادتها لاحقًا. لا تتأثر اشتراكات الطلاب الحالية.', 'Soft delete: can be restored; existing subscriptions are kept.'), confirm: context.L('تأكيد', 'Confirm'), cancel: context.L('إلغاء', 'Cancel'));
            if (!ok) return;
            try { await _api.post('/api/v1/admin/courses/${c['id']}/${deleted ? 'restore' : 'delete'}'); reload(); } catch (e) { if (context.mounted) showErr(context, e); }
          }, icon: Icon(deleted ? Icons.restore_rounded : Icons.delete_outline_rounded), label: Text(deleted ? context.L('استعادة', 'Restore') : context.L('حذف', 'Delete'))),
        ]),
      ])),
      const SizedBox(height: 12),
      GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(context.L('عدد المستفيدين المعروض', 'Displayed learner count'), style: context.tt.titleMedium),
        const SizedBox(height: 6),
        Text(context.L('العدد الحقيقي + التعديلات المسجّلة. كل تعديل يُحفظ في سجل التدقيق.', 'Real count plus audited adjustments.'), style: TextStyle(color: context.pal.muted, fontSize: 13)),
        for (final a in adj) Row2('${(a['delta'] as int) > 0 ? '+' : ''}${a['delta']}', '${a['reason']} • ${date(a['createdAt'] as int, ar: true)}'),
        const SizedBox(height: 10),
        SoftButton(label: context.L('إضافة تعديل', 'Add adjustment'), leading: const Icon(Icons.exposure_rounded), height: 48, onPressed: () => _beneficiaries(context)),
      ])),
    ]);
  }
}

class _ContentTab extends StatelessWidget {
  const _ContentTab({required this.c, required this.reload});
  final Map<String, dynamic> c;
  final Future<void> Function() reload;

  String get _id => c['id'] as String;

  Future<void> _section(BuildContext context, [Map? s]) async {
    final ok = await showFormSheet(context, title: s == null ? context.L('محور جديد', 'New section') : context.L('تعديل المحور', 'Edit section'), initial: s?.cast<String, dynamic>(), fields: [
      FieldSpec('titleAr', context.L('العنوان بالعربية', 'Title (Arabic)'), required: true),
      FieldSpec('titleEn', context.L('العنوان بالإنجليزية', 'Title (English)')),
    ], onSave: (v) => s == null ? _api.post('/api/v1/admin/courses/$_id/sections', v) : _api.put('/api/v1/admin/courses/$_id/sections/${s['id']}', v));
    if (ok) reload();
  }

  Future<void> _lesson(BuildContext context, String sectionId, [Map? l]) async {
    final ok = await showFormSheet(context, title: l == null ? context.L('درس جديد', 'New lesson') : context.L('تعديل الدرس', 'Edit lesson'), initial: {...?l?.cast<String, dynamic>(), 'sectionId': sectionId}, fields: [
      FieldSpec('titleAr', context.L('العنوان بالعربية', 'Title (Arabic)'), required: true),
      FieldSpec('titleEn', context.L('العنوان بالإنجليزية', 'Title (English)')),
      FieldSpec('thumb', context.L('صورة الدرس (تظهر بجانبه في القائمة)', 'Lesson picture (beside it in the list)'), kind: FieldKind.image, uploadKind: 'thumb'),
      FieldSpec('shortAr', context.L('شرح مختصر عن الدرس', 'Short text'), kind: FieldKind.multiline, hint: context.L('سطر واحد يظهر تحت العنوان', 'One line under the title')),
      FieldSpec('shortEn', context.L('الشرح المختصر بالإنجليزية', 'Short text (English)'), kind: FieldKind.multiline),
      FieldSpec('descriptionAr', context.L('التفاصيل الكاملة (تظهر عند «عرض المزيد»)', 'Full details (“Show more”)'), kind: FieldKind.multiline),
      FieldSpec('descriptionEn', context.L('التفاصيل الكاملة بالإنجليزية', 'Full details (English)'), kind: FieldKind.multiline),
      FieldSpec('durationSec', context.L('المدة بالثواني (تُحدّث تلقائيًا عند رفع الفيديو إن أمكن)', 'Duration in seconds'), kind: FieldKind.number),
      FieldSpec('isRequired', context.L('مطلوب لفتح الاختبار', 'Required for the exam'), kind: FieldKind.toggle),
      FieldSpec('transcript', context.L('النص المفرغ للدرس [mm:ss] — يستخدمه فاروق', 'Transcript [mm:ss] — used by Farouq'), kind: FieldKind.multiline),
    ], onSave: (v) async {
      v['isRequired'] = v['isRequired'] == true || v['isRequired'] == 1;
      if (l == null) { await _api.post('/api/v1/admin/courses/$_id/lessons', v); } else { await _api.put('/api/v1/admin/courses/$_id/lessons/${l['id']}', v); }
    });
    if (ok) reload();
  }

  Future<void> _reorder(BuildContext context, String table, List ids) async {
    try { await _api.post('/api/v1/admin/reorder/$table', {'ids': ids}); reload(); } catch (e) { if (context.mounted) showErr(context, e); }
  }

  @override
  Widget build(BuildContext context) {
    final sections = ((c['sections'] as List?) ?? const []).cast<Map>().where((s) => s['deletedAt'] == null).toList();
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 60), children: [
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
            final ok = await confirmDialog(context, title: context.L('حذف المحور', 'Delete section'), message: context.L('يُخفى المحور ودروسه، ويمكن استعادته من قاعدة البيانات عند الحاجة.', 'Soft delete.'), confirm: context.L('حذف', 'Delete'), cancel: context.L('إلغاء', 'Cancel'));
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
                child: ListTile(
                  contentPadding: const EdgeInsetsDirectional.only(start: 4, end: 8),
                  leading: Row(mainAxisSize: MainAxisSize.min, children: [
                    ReorderableDragStartListener(index: j, child: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.drag_handle_rounded))),
                    ClipRRect(borderRadius: BorderRadius.circular(9), child: Container(width: 52, height: 38, color: context.cs.primary.withValues(alpha: 0.1), child: lessons[j]['thumb'] == null ? Icon(Icons.image_outlined, size: 19, color: context.pal.muted) : Image.network(AdminState.I.media(lessons[j]['thumb'] as String), fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox()))),
                  ]),
                  title: Text(lessons[j]['titleAr'] as String, style: const TextStyle(fontWeight: FontWeight.w700)),
                  subtitle: Text('${clock((lessons[j]['durationSec'] as int?) ?? 0)} • ${lessons[j]['videoKind'] == 'none' || lessons[j]['videoRef'] == null ? context.L('بدون فيديو', 'no video') : context.L('فيه فيديو', 'has video')} • ${context.L('نص', 'transcript')} ${lessons[j]['transcriptChars'] ?? 0} • ${lessons[j]['learners'] ?? 0} ${context.L('متعلّم', 'learners')}'),
                  trailing: PopupMenuButton<String>(
                    onSelected: (v) async {
                      final l = lessons[j];
                      switch (v) {
                        case 'edit': onEditLesson(l);
                        case 'video': await uploadVideo(context, l); reload();
                        case 'url': await setVideoUrl(context, l); reload();
                        case 'attach': await showGlassSheet<void>(context, builder: (_) => _AttachmentsSheet(lessonId: l['id'] as String, title: l['titleAr'] as String? ?? '', courseId: courseId)); reload();
                        case 'delete':
                          final ok = await confirmDialog(context, title: context.L('حذف الدرس', 'Delete lesson'), message: context.L('يُخفى الدرس عن الطلاب. يبقى تقدمهم محفوظًا.', 'Hidden from students; progress kept.'), confirm: context.L('حذف', 'Delete'), cancel: context.L('إلغاء', 'Cancel'));
                          if (ok) { try { await _api.post('/api/v1/admin/lessons/${l['id']}/delete'); reload(); } catch (e) { if (context.mounted) showErr(context, e); } }
                      }
                    },
                    itemBuilder: (_) => [
                      PopupMenuItem(value: 'edit', child: Text(context.L('تعديل البيانات والنص', 'Edit details & transcript'))),
                      PopupMenuItem(value: 'video', child: Text(context.L('رفع فيديو', 'Upload video'))),
                      PopupMenuItem(value: 'url', child: Text(context.L('رابط فيديو خارجي', 'External video URL'))),
                      PopupMenuItem(value: 'attach', child: Text('${context.L('المراجع والملفات', 'Files')} (${[for (final a in (lessons[j]['attachments'] as List?) ?? const []) if (a['deletedAt'] == null) a].length})')),
                      PopupMenuItem(value: 'delete', child: Text(context.L('حذف', 'Delete'))),
                    ],
                  ),
                ),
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

Future<void> uploadVideo(BuildContext context, Map l) async {
  final reset = await _askReset(context, l);
  if (reset == null || !context.mounted) return;
  final f = await FilePicker.pickFile(type: FileType.video);
  if (f == null || !context.mounted) return;
  final len = await f.length() ?? 0;
  if (!context.mounted) return;
  final progress = ValueNotifier<double>(0);
  final done = ValueNotifier<bool>(false);
  showGlassSheet(context, dismissible: false, builder: (ctx) => Padding(
    padding: const EdgeInsets.fromLTRB(22, 18, 22, 26),
    child: ValueListenableBuilder<double>(valueListenable: progress, builder: (_, p, _) => Column(mainAxisSize: MainAxisSize.min, children: [
      Text(ctx.L('جارٍ رفع الفيديو…', 'Uploading video…'), style: ctx.tt.titleMedium),
      const SizedBox(height: 14),
      ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: p, minHeight: 8)),
      const SizedBox(height: 8),
      Text('${(p * 100).toStringAsFixed(0)}% • ${(len / 1048576).toStringAsFixed(1)} MB'),
    ])),
  ));
  try {
    await _api.putStream('/api/v1/admin/lessons/${l['id']}/video', f.readAsByteStream(), len, query: {'resetProgress': reset == true ? '1' : '0'}, onProgress: (s) => progress.value = len == 0 ? 0 : s / len);
    done.value = true;
    if (context.mounted) { Navigator.of(context).pop(); Sounds.play(Tone.success, volume: 0.4); showToast(context, context.L('تم رفع الفيديو', 'Video uploaded'), success: true); }
  } catch (e) {
    if (context.mounted) { Navigator.of(context).pop(); showErr(context, e); }
  }
}

Future<void> setVideoUrl(BuildContext context, Map l) async {
  final reset = await _askReset(context, l);
  if (reset == null || !context.mounted) return;
  final url = await askText(context, title: context.L('رابط الفيديو (https)', 'Video URL (https)'), hint: 'https://…');
  if (url == null || !context.mounted) return;
  try { await _api.put('/api/v1/admin/lessons/${l['id']}/video-url', {'url': url, 'resetProgress': reset == true}); if (context.mounted) showToast(context, context.L('تم الحفظ', 'Saved'), success: true); } catch (e) { if (context.mounted) showErr(context, e); }
}

Future<void> addAttachment(BuildContext context, Map l) async {
  final title = await askText(context, title: context.L('عنوان المرفق', 'Attachment title'));
  if (title == null || !context.mounted) return;
  final allow = await confirmDialog(context, title: context.L('السماح بالتنزيل؟', 'Allow download?'), message: context.L('إن سمحت، يمكن للطالب حفظ الملف ومشاركته.', 'Students can save and share the file.'), confirm: context.L('السماح', 'Allow'), cancel: context.L('عرض فقط', 'View only'));
  final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['pdf', 'png', 'jpg', 'jpeg', 'webp', 'docx', 'xlsx', 'pptx', 'zip']);
  if (f == null || !context.mounted) return;
  try {
    await _api.upload('/api/v1/admin/lessons/${l['id']}/attachments', await f.readAsBytes(), f.name, query: {'title': title, 'download': allow ? '1' : '0'});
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
  late final _choices = [for (var i = 0; i < 4; i++) TextEditingController(text: i < _old.length ? _old[i]['ar'] as String? : null)];
  late String? _correct = widget.q?['correct'] as String?;
  bool _busy = false;

  String _id(int i) => i < _old.length ? _old[i]['id'] as String : 'c${i + 1}';

  @override
  void dispose() { for (final c in [_ar, _en, ..._choices]) { c.dispose(); } super.dispose(); }

  Future<void> _save() async {
    final mcq = _kind == 'mcq';
    if (_ar.text.trim().isEmpty) { showToast(context, context.L('اكتب نص السؤال', 'Write the question')); return; }
    if (mcq && _choices.any((c) => c.text.trim().isEmpty)) { showToast(context, context.L('اكتب الاختيارات الأربعة', 'Write all four choices')); return; }
    if (_correct == null) { showToast(context, context.L('حدد الإجابة الصحيحة', 'Mark the correct answer')); return; }
    setState(() => _busy = true);
    final body = {
      'kind': _kind, 'textAr': _ar.text.trim(), 'textEn': _en.text.trim(), 'correct': _correct,
      if (mcq) 'choices': [for (var i = 0; i < 4; i++) {'id': _id(i), 'ar': _choices[i].text.trim(), if (i < _old.length && _old[i]['ar'] == _choices[i].text.trim()) 'en': _old[i]['en'] ?? ''}],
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
            segments: [ButtonSegment(value: 'tf', label: Text(context.L('صح / خطأ', 'True / False'))), ButtonSegment(value: 'mcq', label: Text(context.L('اختيار A B C D', 'Choices A B C D')))],
            selected: {_kind}, showSelectedIcon: false,
            onSelectionChanged: (v) => setState(() { _kind = v.first; _correct = null; }),
          ),
          const SizedBox(height: 14),
          TextField(controller: _ar, minLines: 2, maxLines: 5, decoration: InputDecoration(labelText: context.L('نص السؤال *', 'Question *'))),
          const SizedBox(height: 12),
          TextField(controller: _en, minLines: 1, maxLines: 4, decoration: InputDecoration(labelText: context.L('النص بالإنجليزية (اختياري)', 'English text (optional)'))),
          const SizedBox(height: 16),
          Text(context.L('الاختيارات — اضغط الدائرة لتحديد الإجابة الصحيحة', 'Choices — tap the circle to mark the correct one'), style: context.tt.titleSmall),
          const SizedBox(height: 10),
          if (_kind == 'tf') ...[
            mark('t', const Icon(Icons.check_rounded, color: kSuccess), Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(context.L('صح', 'True'), style: const TextStyle(fontWeight: FontWeight.w700)))),
            mark('f', Icon(Icons.close_rounded, color: red), Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(context.L('خطأ', 'False'), style: const TextStyle(fontWeight: FontWeight.w700)))),
          ] else
            for (var i = 0; i < 4; i++) mark(_id(i), letter('ABCD'[i]), TextField(controller: _choices[i], minLines: 1, maxLines: 3, decoration: InputDecoration(hintText: '${context.L('الاختيار', 'Choice')} ${'ABCD'[i]}', isDense: true, filled: false, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none))),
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
              Expanded(child: Text('${context.L('صح/خطأ', 'T/F')}: ${s['tf']}/${s['needTf']}   •   ${context.L('اختيار', 'MCQ')}: ${s['mcq']}/${s['needMcq']}', style: context.tt.titleMedium)),
              Tag(s['complete'] == true ? context.L('مكتمل', 'Complete') : context.L('غير مكتمل', 'Incomplete'), color: s['complete'] == true ? kSuccess : context.pal.notice),
            ]),
            const SizedBox(height: 6),
            Text(s['publishedVersion'] != null ? '${context.L('النسخة المنشورة', 'Published version')}: ${s['publishedVersion']} • ${date(s['publishedAt'] as int, ar: true, time: true)}' : context.L('لم يُنشر الاختبار بعد. المحاولات الجارية تحتفظ بنسختها.', 'Not published yet. Running attempts keep their own version.'), style: TextStyle(color: context.pal.muted)),
            const SizedBox(height: 10),
            Text(context.L('بعد إضافة سؤال أو تعديله اضغط «نشر نسخة الاختبار» ليصل التعديل إلى الطلاب.', 'After changing questions, publish the exam so students get the change.'), style: TextStyle(color: context.pal.muted, fontSize: 12.5)),
            const SizedBox(height: 10),
            PrimaryButton(label: context.L('نشر نسخة الاختبار', 'Publish exam version'), height: 48, onPressed: s['complete'] == true ? () async {
              try { await _api.post('/api/v1/admin/courses/$courseId/exam/publish'); Sounds.play(Tone.success, volume: 0.4); reload(); } catch (e) { if (context.mounted) showErr(context, e); }
            } : null),
          ])),
          const SizedBox(height: 12),
          for (final q in qs) Padding(padding: const EdgeInsets.only(bottom: 8), child: GlassCard(
            onTap: () => _q(context, reload, q),
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              Tag(q['kind'] == 'tf' ? context.L('صح/خطأ', 'T/F') : context.L('اختيار', 'MCQ'), color: context.pal.muted),
              const SizedBox(width: 10),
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

/// Reviews as a small chat: the student's stars and words, the reply under them, and an answer box.
class _ReviewsTab extends StatelessWidget {
  const _ReviewsTab({required this.courseId});
  final String courseId;

  Future<void> _put(BuildContext context, Map r, Map<String, dynamic> body, Future<void> Function() reload) async {
    try { await _api.put('/api/v1/admin/reviews/${r['id']}', {'reply': r['reply'], 'status': r['status'], ...body}); await reload(); } catch (e) { if (context.mounted) showErr(context, e); }
  }

  @override
  Widget build(BuildContext context) {
    final red = context.cs.primary;
    return Loader<List>(
      load: () async => (await _api.get('/api/v1/admin/courses/$courseId/reviews')) as List,
      builder: (context, list, reload) {
        if (list.isEmpty) return ListView(children: [const SizedBox(height: 60), StateView(kind: StateKind.empty, message: context.L('لا توجد تقييمات بعد', 'No reviews yet'))]);
        final rs = list.cast<Map>();
        final shown = rs.where((r) => r['status'] != 'hidden').toList();
        final avg = shown.isEmpty ? 0.0 : shown.fold<int>(0, (a, r) => a + (r['stars'] as int)) / shown.length;
        return ListView(padding: const EdgeInsets.all(16), children: [
          GlassCard(child: Row(children: [
            Column(children: [
              Text(avg.toStringAsFixed(1), style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, height: 1.2)),
              Icon(Icons.star_rounded, color: red),
              Text('${rs.length} ${context.L('تقييم', 'reviews')}', style: TextStyle(color: context.pal.muted, fontSize: 12.5)),
            ]),
            const SizedBox(width: 18),
            Expanded(child: Column(children: [
              for (var n = 5; n >= 1; n--) Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Row(children: [
                SizedBox(width: 14, child: Text('$n', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5))),
                const SizedBox(width: 6),
                Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(minHeight: 6, value: rs.where((r) => r['stars'] == n).length / rs.length))),
                SizedBox(width: 28, child: Text('${rs.where((r) => r['stars'] == n).length}', textAlign: TextAlign.end, style: TextStyle(color: context.pal.muted, fontSize: 12.5))),
              ])),
            ])),
          ])),
          const SizedBox(height: 12),
          for (final r in rs) Padding(key: ValueKey(r['id']), padding: const EdgeInsets.only(bottom: 12), child: Opacity(opacity: r['status'] == 'hidden' ? 0.6 : 1, child: GlassCard(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Avatar(name: '${r['name']}', size: 38),
              const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${r['name']}', style: context.tt.titleSmall),
                Text('${date(r['createdAt'] as int, ar: context.st.ar)}${r['status'] == 'hidden' ? ' • ${context.L('مخفي عن الطلاب', 'hidden')}' : ''}', style: TextStyle(color: context.pal.muted, fontSize: 11.5)),
              ])),
              for (var i = 1; i <= 5; i++) Icon(i <= (r['stars'] as int) ? Icons.star_rounded : Icons.star_outline_rounded, size: 18, color: red),
            ]),
            if ((r['body'] as String?)?.isNotEmpty == true) Padding(padding: const EdgeInsets.only(top: 10), child: Text(r['body'] as String, style: const TextStyle(height: 1.6))),
            if ((r['reply'] as String?)?.isNotEmpty == true) Container(
              margin: const EdgeInsetsDirectional.only(top: 10, start: 24),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: red.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(14)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(context.L('ردكم', 'Your reply'), style: TextStyle(color: red, fontWeight: FontWeight.w800, fontSize: 12.5)), Text(r['reply'] as String, style: const TextStyle(height: 1.6))]),
            ),
            const SizedBox(height: 6),
            Wrap(alignment: WrapAlignment.end, spacing: 2, children: [
              TextButton.icon(
                onPressed: () async {
                  final t = await askText(context, title: context.L('الرد على التقييم', 'Reply'), initial: r['reply'] as String?, required: false, confirm: context.L('إرسال الرد', 'Send'));
                  if (t != null && context.mounted) await _put(context, r, {'reply': t}, reload);
                },
                icon: const Icon(Icons.reply_rounded, size: 18), label: Text((r['reply'] as String?)?.isNotEmpty == true ? context.L('تعديل الرد', 'Edit reply') : context.L('رد', 'Reply'))),
              TextButton.icon(onPressed: () => _put(context, r, {'status': r['status'] == 'hidden' ? 'visible' : 'hidden'}, reload), icon: Icon(r['status'] == 'hidden' ? Icons.visibility_outlined : Icons.visibility_off_outlined, size: 18), label: Text(r['status'] == 'hidden' ? context.L('إظهار', 'Show') : context.L('إخفاء', 'Hide'))),
              TextButton.icon(
                onPressed: () async {
                  final ok = await confirmDialog(context, title: context.L('حذف التقييم', 'Delete review'), message: context.L('يُحذف تقييم ${r['name']} نهائيًا مع الرد عليه. إن أردت إبعاده فقط فاستخدم «إخفاء».', 'Permanently deletes this review and its reply. Use “Hide” to only take it off.'), confirm: context.L('حذف', 'Delete'), cancel: context.L('إلغاء', 'Cancel'), destructive: true);
                  if (!ok) return;
                  try { await _api.delete('/api/v1/admin/reviews/${r['id']}'); await reload(); } catch (e) { if (context.mounted) showErr(context, e); }
                },
                icon: const Icon(Icons.delete_outline_rounded, size: 18), label: Text(context.L('حذف', 'Delete'))),
            ]),
          ])))),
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
            _SimpleList(path: '/api/v1/admin/categories', table: 'categories', title: (m) => m['nameAr'] as String? ?? '', fields: (ctx) => [FieldSpec('nameAr', ctx.L('الاسم بالعربية', 'Name (Arabic)'), required: true), FieldSpec('nameEn', ctx.L('الاسم بالإنجليزية', 'Name (English)')), FieldSpec('hidden', ctx.L('مخفي', 'Hidden'), kind: FieldKind.toggle)]),
            _SimpleList(path: '/api/v1/admin/instructors', table: 'instructors', title: (m) => m['nameAr'] as String? ?? '', fields: (ctx) => [FieldSpec('nameAr', ctx.L('الاسم بالعربية', 'Name (Arabic)'), required: true), FieldSpec('nameEn', ctx.L('الاسم بالإنجليزية', 'Name (English)')), FieldSpec('bioAr', ctx.L('نبذة', 'Bio'), kind: FieldKind.multiline), FieldSpec('bioEn', ctx.L('نبذة بالإنجليزية', 'Bio (English)'), kind: FieldKind.multiline), FieldSpec('photo', ctx.L('الصورة', 'Photo'), kind: FieldKind.image, uploadKind: 'instructor')]),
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
