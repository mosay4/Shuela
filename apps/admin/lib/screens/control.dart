// Control centre: edit the app's texts, identity & motion tokens, rules, element visibility, home
// order and info pages as a DRAFT (optimistic revision), validate, review the diff, publish now or
// schedule, and roll back to any version. Students receive the published version on next launch.
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/state.dart';
import '../ui/kit.dart';

final _api = AdminState.I.api;
const _homeSections = ['home.banners', 'home.categories', 'home.courses', 'home.farouq'];

class ControlCentreScreen extends StatefulWidget {
  const ControlCentreScreen({super.key});
  @override
  State<ControlCentreScreen> createState() => _ControlCentreScreenState();
}

class _ControlCentreScreenState extends State<ControlCentreScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 6, vsync: this);
  Map<String, dynamic>? _cat;
  Map<String, dynamic> _doc = {};
  int _revision = 0;
  int _published = 0;
  bool _dirty = false, _saving = false;
  Object? _err;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    try {
      final r = await Future.wait([_api.get('/api/v1/admin/control/catalog'), _api.get('/api/v1/admin/control/draft')]);
      if (!mounted) return;
      setState(() {
        _cat = (r[0] as Map).cast<String, dynamic>();
        final d = (r[1] as Map).cast<String, dynamic>();
        _doc = (jsonDecode(jsonEncode(d['data'] ?? {})) as Map).cast<String, dynamic>();
        _revision = (d['revision'] as int?) ?? 0;
        _published = (d['publishedVersion'] as int?) ?? 0;
        _dirty = false; _err = null;
      });
    } catch (e) { if (mounted) setState(() => _err = e); }
  }

  Map<String, dynamic> _sub(String k) => (_doc[k] as Map?)?.cast<String, dynamic>() ?? (_doc[k] = <String, dynamic>{});
  void _touch() => setState(() => _dirty = true);

  Future<bool> _save() async {
    setState(() => _saving = true);
    try {
      final r = await _api.put('/api/v1/admin/control/draft', {'data': _doc, 'revision': _revision});
      _revision = r['revision'] as int;
      final errors = ((r['errors'] as List?) ?? const []).cast<String>();
      if (mounted) {
        setState(() => _dirty = false);
        if (errors.isEmpty) { showToast(context, context.L('حُفظت المسودة', 'Draft saved'), success: true); } else { _showErrors(errors); }
      }
      return errors.isEmpty;
    } on ApiException catch (e) {
      if (e.code == 'draft_conflict' && mounted) {
        showToast(context, e.message);
        await _load();
      } else if (mounted) { showErr(context, e); }
      return false;
    } finally { if (mounted) setState(() => _saving = false); }
  }

  void _showErrors(List<String> errors) {
    showGlassSheet(context, builder: (ctx) => Padding(
      padding: const EdgeInsets.fromLTRB(22, 14, 22, 22),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(ctx.L('إعدادات غير صالحة', 'Invalid settings'), style: ctx.tt.titleLarge, textAlign: TextAlign.center),
        const SizedBox(height: 10),
        for (final e in errors) Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text('• $e', textDirection: TextDirection.ltr, style: TextStyle(color: ctx.pal.notice))),
      ]),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final cat = _cat;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (did, _) async {
        if (did) return;
        final leave = await confirmDialog(context, title: context.L('تغييرات غير محفوظة', 'Unsaved changes'), message: context.L('هل تريد المغادرة دون حفظ المسودة؟', 'Leave without saving the draft?'), confirm: context.L('مغادرة', 'Leave'), cancel: context.L('البقاء', 'Stay'));
        if (leave && context.mounted) { setState(() => _dirty = false); Navigator.pop(context); }
      },
      child: Scaffold(
        appBar: ShuelaTopBar(title: context.L('مركز التحكم', 'Control centre'), actions: [
          AnimatedSwitcher(duration: const Duration(milliseconds: 250), child: _dirty ? Tag(context.L('غير محفوظ', 'Unsaved'), color: context.pal.notice, key: const ValueKey('d')) : Tag('${context.L('منشور', 'Live')} v$_published', color: kSuccess, key: const ValueKey('c'))),
          const SizedBox(width: 6),
          IconButton(tooltip: context.L('حفظ المسودة', 'Save draft'), onPressed: _dirty && !_saving ? _save : null, icon: _saving ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.save_rounded)),
        ]),
        body: cat == null
            ? (_err != null ? StateView(kind: StateKind.error, message: '$_err', actionLabel: context.L('إعادة المحاولة', 'Retry'), onAction: _load) : const Center(child: CircularProgressIndicator()))
            : Column(children: [
                TabBar(controller: _tabs, isScrollable: true, tabAlignment: TabAlignment.start, indicatorColor: context.cs.primary, labelColor: context.cs.primary, tabs: [
                  Tab(text: context.L('النصوص', 'Texts')), Tab(text: context.L('الهوية والحركة', 'Identity & motion')), Tab(text: context.L('القواعد', 'Rules')),
                  Tab(text: context.L('العناصر والترتيب', 'Elements & order')), Tab(text: context.L('الصفحات', 'Pages')), Tab(text: context.L('المراجعة والنشر', 'Review & publish')),
                ]),
                Expanded(child: TabBarView(controller: _tabs, children: [
                  _TextsTab(cat: cat, texts: _sub('texts'), onChanged: _touch),
                  _ThemeTab(cat: cat, theme: _sub('theme'), onChanged: _touch),
                  _RulesTab(cat: cat, rules: _sub('rules'), onChanged: _touch),
                  _ElementsTab(cat: cat, doc: _doc, onChanged: _touch),
                  _PagesTab(pages: _sub('pages'), onChanged: _touch),
                  _PublishTab(revision: () => _revision, dirty: () => _dirty, save: _save, reload: _load),
                ])),
              ]),
      ),
    );
  }
}

class _TextsTab extends StatefulWidget {
  const _TextsTab({required this.cat, required this.texts, required this.onChanged});
  final Map<String, dynamic> cat;
  final Map<String, dynamic> texts;
  final VoidCallback onChanged;
  @override
  State<_TextsTab> createState() => _TextsTabState();
}

class _TextsTabState extends State<_TextsTab> with AutomaticKeepAliveClientMixin {
  String _q = '';
  @override
  bool get wantKeepAlive => true;

  String? _get(String lang, String key) => (widget.texts[lang] as Map?)?[key] as String?;
  void _set(String lang, String key, String v) {
    final m = (widget.texts[lang] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
    final def = ((widget.cat['texts'] as Map)[key] as Map)[lang];
    if (v.isEmpty || v == def) { m.remove(key); } else { m[key] = v; }
    widget.texts[lang] = m;
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final all = (widget.cat['texts'] as Map).cast<String, dynamic>();
    final screens = ((widget.cat['screens'] as List?) ?? const []).cast<Map>();
    final q = _q.trim().toLowerCase();
    final matches = all.entries.where((e) => q.isEmpty || e.key.toLowerCase().contains(q) || '${e.value['ar']}'.contains(q) || '${e.value['en']}'.toLowerCase().contains(q) || (_get('ar', e.key) ?? '').contains(q)).toList();
    final byScreen = <String, List<MapEntry<String, dynamic>>>{};
    for (final e in matches) { byScreen.putIfAbsent(e.value['screen'] as String, () => []).add(e); }
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 60), children: [
      ShuelaField(controller: TextEditingController(text: _q)..selection = TextSelection.collapsed(offset: _q.length), hint: context.L('ابحث في ${all.length} نصًا', 'Search ${all.length} texts'), icon: Icons.search_rounded, textInputAction: TextInputAction.search, onSubmitted: (v) => setState(() => _q = v)),
      const SizedBox(height: 10),
      for (final entry in byScreen.entries)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: GlassCard(padding: EdgeInsets.zero, child: ExpansionTile(
            initiallyExpanded: q.isNotEmpty,
            shape: const Border(), collapsedShape: const Border(),
            title: Text(() { for (final s in screens) { if (s['id'] == entry.key) return context.L(s['ar'] as String, s['en'] as String); } return entry.key; }(), style: context.tt.titleMedium),
            subtitle: Text('${entry.value.length} ${context.L('نص', 'texts')} • ${entry.value.where((e) => _get('ar', e.key) != null || _get('en', e.key) != null).length} ${context.L('معدّل', 'edited')}', style: TextStyle(color: context.pal.muted, fontSize: 12)),
            childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            children: [
              for (final e in entry.value) _TextRow(k: e.key, def: (e.value as Map).cast<String, dynamic>(), ar: _get('ar', e.key), en: _get('en', e.key), onChanged: _set),
            ],
          )),
        ),
    ]);
  }
}

class _TextRow extends StatelessWidget {
  const _TextRow({required this.k, required this.def, required this.ar, required this.en, required this.onChanged});
  final String k;
  final Map<String, dynamic> def;
  final String? ar, en;
  final void Function(String lang, String key, String v) onChanged;
  @override
  Widget build(BuildContext context) {
    final max = (def['max'] as int?) ?? 160;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(k, textDirection: TextDirection.ltr, style: TextStyle(color: context.pal.muted, fontSize: 11.5, fontFamily: 'monospace')),
          const Spacer(),
          if (ar != null || en != null) InkWell(onTap: () { onChanged('ar', k, ''); onChanged('en', k, ''); }, child: Text(context.L('استعادة الافتراضي', 'Reset'), style: TextStyle(color: context.cs.primary, fontSize: 12, fontWeight: FontWeight.w700))),
        ]),
        const SizedBox(height: 4),
        TextFormField(initialValue: ar ?? def['ar'] as String, maxLength: max, maxLines: null, decoration: const InputDecoration(prefixText: 'ع  ', counterText: '', isDense: true), onChanged: (v) => onChanged('ar', k, v)),
        const SizedBox(height: 6),
        TextFormField(initialValue: en ?? def['en'] as String, maxLength: max, maxLines: null, textDirection: TextDirection.ltr, decoration: const InputDecoration(prefixText: 'EN  ', counterText: '', isDense: true), onChanged: (v) => onChanged('en', k, v)),
      ]),
    );
  }
}

class _ThemeTab extends StatefulWidget {
  const _ThemeTab({required this.cat, required this.theme, required this.onChanged});
  final Map<String, dynamic> cat;
  final Map<String, dynamic> theme;
  final VoidCallback onChanged;
  @override
  State<_ThemeTab> createState() => _ThemeTabState();
}

class _ThemeTabState extends State<_ThemeTab> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  String _label(String k) => switch (k) {
        'light.background' => context.L('خلفية الوضع النهاري', 'Light background'),
        'light.primary' => context.L('اللون الأساسي (نهاري)', 'Primary (light)'),
        'light.text' => context.L('لون النص (نهاري)', 'Text (light)'),
        'light.card' => context.L('لون البطاقات (نهاري)', 'Cards (light)'),
        'dark.background' => context.L('خلفية الوضع الليلي', 'Dark background'),
        'dark.primary' => context.L('اللون الأساسي (ليلي)', 'Primary (dark)'),
        'dark.text' => context.L('لون النص (ليلي)', 'Text (dark)'),
        'dark.card' => context.L('لون البطاقات (ليلي)', 'Cards (dark)'),
        'success' => context.L('لون النجاح والإكمال', 'Success'),
        'radius' => context.L('استدارة الزوايا', 'Corner radius'),
        'cardBorderOpacity' => context.L('شفافية حدود البطاقات', 'Card border opacity'),
        'shadowOpacity' => context.L('شفافية الظل', 'Shadow opacity'),
        'fontFamily' => context.L('الخط', 'Font'),
        'ambient.enabled' => context.L('الخلفية الحيّة', 'Ambient background'),
        'ambient.intensity' => context.L('شدة الإضاءة الحيّة', 'Ambient intensity'),
        'ambient.speed' => context.L('سرعة الحركة الحيّة', 'Ambient speed'),
        'motion.pageMs' => context.L('مدة انتقال الصفحات (ms)', 'Page transition (ms)'),
        'splash.firstMs' => context.L('الافتتاحية أول مرة (ms)', 'First splash (ms)'),
        'splash.welcomeMs' => context.L('شاشة «أهلاً بك» (ms)', 'Welcome screen (ms)'),
        'splash.laterMs' => context.L('الافتتاحية لاحقًا (ms)', 'Later splash (ms)'),
        'home.flameSwapFirstMs' => context.L('أول ظهور لزر متابعة التعلم (ms)', 'Continue pill first (ms)'),
        'home.flameSwapEveryMs' => context.L('تبديل الشعلة/الزر كل (ms)', 'Flame/pill swap every (ms)'),
        _ => k,
      };

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final defs = (widget.cat['theme'] as Map).cast<String, dynamic>();
    final fonts = ((widget.cat['fonts'] as List?) ?? const ['Almarai']).cast<String>();
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 60), children: [
      GlassCard(child: Text(context.L('الهوية المعتمدة هي القيم الافتراضية. أي تعديل يبقى ضمن حدود آمنة ويمكن التراجع عنه بنسخة سابقة.', 'Approved identity is the default. Changes stay within safe bounds and can be rolled back.'), style: TextStyle(color: context.pal.muted))),
      const SizedBox(height: 10),
      for (final e in defs.entries) Padding(padding: const EdgeInsets.only(bottom: 8), child: GlassCard(padding: const EdgeInsets.fromLTRB(14, 8, 14, 8), child: _tokenEditor(e.key, e.value, fonts))),
    ]);
  }

  Widget _tokenEditor(String k, dynamic def, List<String> fonts) {
    final cur = widget.theme[k] ?? def;
    void set(dynamic v) { setState(() { if (v == def) { widget.theme.remove(k); } else { widget.theme[k] = v; } }); widget.onChanged(); }
    if (def is bool) return SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(_label(k)), value: cur == true, onChanged: set);
    if (k == 'fontFamily') {
      return Row(children: [Expanded(child: Text(_label(k))), DropdownButton<String>(value: cur as String, items: [for (final f in fonts) DropdownMenuItem(value: f, child: Text(f, style: TextStyle(fontFamily: 'packages/shuela_ui/$f')))], onChanged: (v) => set(v))]);
    }
    if (def is String && def.startsWith('#')) {
      final color = parseHex(cur as String, Colors.transparent);
      return Row(children: [
        Container(width: 36, height: 36, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(10), border: Border.all(color: context.pal.border))),
        const SizedBox(width: 12),
        Expanded(child: Text(_label(k))),
        SizedBox(width: 130, child: TextFormField(initialValue: cur, textDirection: TextDirection.ltr, decoration: const InputDecoration(isDense: true), onChanged: (v) { if (RegExp(r'^#([0-9a-fA-F]{6}|[0-9a-fA-F]{8})$').hasMatch(v)) set(v.toUpperCase()); })),
        if (widget.theme.containsKey(k)) IconButton(tooltip: context.L('الافتراضي', 'Default'), onPressed: () => set(def), icon: const Icon(Icons.restart_alt_rounded, size: 20)),
      ]);
    }
    if (def is num) {
      final (double lo, double hi) = switch (k) { 'radius' => (4, 32), 'cardBorderOpacity' || 'shadowOpacity' => (0, 0.4), 'ambient.intensity' => (0, 2), 'ambient.speed' => (0, 3), 'motion.pageMs' => (150, 900), 'splash.firstMs' || 'splash.laterMs' => (800, 4000), 'splash.welcomeMs' => (600, 2000), 'home.flameSwapFirstMs' => (3000, 5000), 'home.flameSwapEveryMs' => (5000, 10000), _ => (0, 100) };
      final isInt = def is int;
      final v = (cur as num).toDouble().clamp(lo, hi);
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Expanded(child: Text(_label(k))), Text(isInt ? '${v.round()}' : v.toStringAsFixed(2), style: const TextStyle(fontWeight: FontWeight.w800)), if (widget.theme.containsKey(k)) IconButton(onPressed: () => set(def), icon: const Icon(Icons.restart_alt_rounded, size: 20))]),
        Slider(value: v, min: lo, max: hi, divisions: isInt ? ((hi - lo) / (hi - lo > 100 ? 50 : 1)).round().clamp(1, 200) : 40, onChanged: (x) => set(isInt ? x.round() : double.parse(x.toStringAsFixed(2)))),
      ]);
    }
    return Text('$k: $cur');
  }
}

class _RulesTab extends StatefulWidget {
  const _RulesTab({required this.cat, required this.rules, required this.onChanged});
  final Map<String, dynamic> cat;
  final Map<String, dynamic> rules;
  final VoidCallback onChanged;
  @override
  State<_RulesTab> createState() => _RulesTabState();
}

class _RulesTabState extends State<_RulesTab> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  @override
  Widget build(BuildContext context) {
    super.build(context);
    final defs = (widget.cat['rules'] as Map).cast<String, dynamic>();
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 60), children: [
      GlassCard(child: Text(context.L('القواعد تُطبّق على الخادم أيضًا. التعديل لا يغيّر محاولات اختبار جارية؛ كل محاولة تحتفظ بسياستها.', 'Rules are enforced by the server too. Running exam attempts keep their frozen policy.'), style: TextStyle(color: context.pal.muted))),
      const SizedBox(height: 10),
      for (final e in defs.entries) Padding(padding: const EdgeInsets.only(bottom: 8), child: GlassCard(padding: const EdgeInsets.all(14), child: Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(context.L(e.value['ar'] as String, e.value['en'] as String), style: const TextStyle(fontWeight: FontWeight.w700)),
          Text('${context.L('الافتراضي', 'Default')}: ${e.value['default']}  •  ${e.value['min']}–${e.value['max']}', style: TextStyle(color: context.pal.muted, fontSize: 12)),
        ])),
        SizedBox(width: 120, child: TextFormField(
          initialValue: widget.rules[e.key] == null ? '' : (widget.rules[e.key] is List ? (widget.rules[e.key] as List).join(',') : '${widget.rules[e.key]}'),
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(isDense: true, hintText: e.value['default'] is List ? (e.value['default'] as List).join(',') : '${e.value['default']}'),
          onChanged: (v) {
            final t = v.trim();
            if (t.isEmpty) { widget.rules.remove(e.key); } else if (e.value['type'] == 'intList') { widget.rules[e.key] = t.split(',').map((x) => int.tryParse(x.trim())).whereType<int>().toList(); } else { final n = num.tryParse(t); if (n != null) widget.rules[e.key] = e.value['type'] == 'int' ? n.round() : n; }
            widget.onChanged();
          },
        )),
      ]))),
    ]);
  }
}

class _ElementsTab extends StatefulWidget {
  const _ElementsTab({required this.cat, required this.doc, required this.onChanged});
  final Map<String, dynamic> cat;
  final Map<String, dynamic> doc;
  final VoidCallback onChanged;
  @override
  State<_ElementsTab> createState() => _ElementsTabState();
}

class _ElementsTabState extends State<_ElementsTab> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  @override
  Widget build(BuildContext context) {
    super.build(context);
    final els = ((widget.cat['elements'] as List?) ?? const []).cast<Map>();
    final elements = (widget.doc['elements'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
    final order = ((widget.doc['homeOrder'] as List?)?.cast<String>() ?? _homeSections).toList();
    String label(String id) { for (final e in els) { if (e['id'] == id) return context.L((e['label'] as Map)['ar'] as String, (e['label'] as Map)['en'] as String); } return id; }
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 60), children: [
      Text(context.L('ترتيب أقسام الرئيسية (اسحب لإعادة الترتيب)', 'Home section order (drag)'), style: context.tt.titleMedium),
      const SizedBox(height: 8),
      ReorderableListView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        onReorderItem: (a, b) { setState(() { final x = order.removeAt(a); order.insert(b, x); widget.doc['homeOrder'] = order; }); widget.onChanged(); },
        children: [for (final id in order) Card(key: ValueKey(id), margin: const EdgeInsets.only(bottom: 6), child: ListTile(leading: const Icon(Icons.drag_indicator_rounded), title: Text(label(id))))],
      ),
      const SizedBox(height: 16),
      Text(context.L('إظهار العناصر وإخفاؤها', 'Show / hide elements'), style: context.tt.titleMedium),
      const SizedBox(height: 4),
      Text(context.L('العناصر الإلزامية (مثل قائمة الدورات ومخارج الاستخدام) لا يمكن إخفاؤها.', 'Required elements (courses, exits) cannot be hidden.'), style: TextStyle(color: context.pal.muted, fontSize: 12.5)),
      const SizedBox(height: 8),
      for (final e in els) GlassCard(margin: const EdgeInsets.only(bottom: 6), padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2), child: SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(context.L((e['label'] as Map)['ar'] as String, (e['label'] as Map)['en'] as String)),
        subtitle: Text('${e['id']}', textDirection: TextDirection.ltr, style: TextStyle(fontSize: 11.5, color: context.pal.muted)),
        value: (elements[e['id']] as Map?)?['hidden'] != true,
        onChanged: e['canHide'] == true ? (show) {
          setState(() {
            final m = (elements[e['id']] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
            if (show) { m.remove('hidden'); } else { m['hidden'] = true; }
            if (m.isEmpty) { elements.remove(e['id']); } else { elements[e['id'] as String] = m; }
            widget.doc['elements'] = elements;
          });
          widget.onChanged();
        } : null,
      )),
    ]);
  }
}

class _PagesTab extends StatefulWidget {
  const _PagesTab({required this.pages, required this.onChanged});
  final Map<String, dynamic> pages;
  final VoidCallback onChanged;
  @override
  State<_PagesTab> createState() => _PagesTabState();
}

class _PagesTabState extends State<_PagesTab> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  @override
  Widget build(BuildContext context) {
    super.build(context);
    final ids = {'about': context.L('عن المؤسسة', 'About'), 'terms': context.L('الشروط والأحكام', 'Terms'), 'privacy': context.L('سياسة الخصوصية', 'Privacy')};
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 60), children: [
      for (final e in ids.entries) Builder(builder: (context) {
        final p = (widget.pages[e.key] as Map?)?.cast<String, dynamic>();
        final title = (p?['title'] as Map?) ?? const {};
        final block = ((p?['blocks'] as List?)?.cast<Map>().where((b) => b['kind'] == 'text').firstOrNull) ?? const {};
        void upd({String? tAr, String? tEn, String? bAr, String? bEn}) {
          final np = <String, dynamic>{
            'title': {'ar': tAr ?? title['ar'] ?? e.value, 'en': tEn ?? title['en'] ?? ''},
            'blocks': [{'kind': 'text', 'ar': bAr ?? block['ar'] ?? '', 'en': bEn ?? block['en'] ?? ''}],
          };
          widget.pages[e.key] = np;
          widget.onChanged();
        }
        return GlassCard(margin: const EdgeInsets.only(bottom: 12), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [Expanded(child: Text(e.value, style: context.tt.titleMedium)), if (p != null) TextButton(onPressed: () { setState(() => widget.pages.remove(e.key)); widget.onChanged(); }, child: Text(context.L('استخدام النص الافتراضي', 'Use default')))]),
          const SizedBox(height: 8),
          TextFormField(initialValue: title['ar'] as String? ?? e.value, decoration: InputDecoration(labelText: context.L('العنوان', 'Title'), isDense: true), onChanged: (v) => upd(tAr: v)),
          const SizedBox(height: 8),
          TextFormField(initialValue: block['ar'] as String? ?? '', minLines: 4, maxLines: 12, decoration: InputDecoration(labelText: context.L('النص بالعربية', 'Arabic text')), onChanged: (v) => upd(bAr: v)),
          const SizedBox(height: 8),
          TextFormField(initialValue: block['en'] as String? ?? '', minLines: 3, maxLines: 12, textDirection: TextDirection.ltr, decoration: InputDecoration(labelText: context.L('النص بالإنجليزية', 'English text')), onChanged: (v) => upd(bEn: v)),
        ]));
      }),
    ]);
  }
}

class _PublishTab extends StatefulWidget {
  const _PublishTab({required this.revision, required this.dirty, required this.save, required this.reload});
  final int Function() revision;
  final bool Function() dirty;
  final Future<bool> Function() save;
  final Future<void> Function() reload;
  @override
  State<_PublishTab> createState() => _PublishTabState();
}

class _PublishTabState extends State<_PublishTab> {
  List<Map>? _changes;
  final _vKey = GlobalKey<LoaderState<List>>();
  bool _busy = false;

  Future<void> _diff() async {
    if (widget.dirty() && !await widget.save()) return;
    try {
      final r = await _api.post('/api/v1/admin/control/diff');
      if (mounted) setState(() => _changes = ((r['changes'] as List?) ?? const []).cast<Map>());
    } catch (e) { if (mounted) showErr(context, e); }
  }

  Future<void> _publish({int? at}) async {
    if (widget.dirty() && !await widget.save()) return;
    if (!mounted) return;
    final note = await askText(context, title: context.L('ملاحظة النسخة', 'Version note'), hint: context.L('ما الذي تغيّر؟', 'What changed?'), required: false, confirm: at == null ? context.L('نشر الآن', 'Publish now') : context.L('جدولة', 'Schedule'));
    if (note == null) return;
    setState(() => _busy = true);
    try {
      final r = await _api.post('/api/v1/admin/control/publish', {'revision': widget.revision(), 'publishAt': at, 'note': note.isEmpty ? null : note});
      if (!mounted) return;
      Sounds.play(Tone.success, volume: 0.45);
      showToast(context, r['scheduled'] == true ? context.L('تمت جدولة النسخة ${r['version']}', 'Version ${r['version']} scheduled') : context.L('نُشرت النسخة ${r['version']} — تصل للطلاب عند فتح التطبيق', 'Version ${r['version']} is live'), success: true);
      setState(() => _changes = null);
      await widget.reload();
      _vKey.currentState?.reload();
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'config_invalid' && e.details is List) { showToast(context, e.message); } else { showErr(context, e); }
    } finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 60), children: [
      GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(context.L('١) راجع الفروق  ٢) انشر أو جدول  ٣) يمكنك التراجع لأي نسخة', '1) Review diff 2) Publish or schedule 3) Roll back any time'), style: context.tt.titleSmall),
        const SizedBox(height: 12),
        SoftButton(label: context.L('عرض الفروق عن النسخة المنشورة', 'Show diff vs live'), leading: const Icon(Icons.difference_outlined), height: 48, onPressed: _diff),
        if (_changes != null) ...[
          const SizedBox(height: 10),
          if (_changes!.isEmpty) Text(context.L('لا توجد فروق — المسودة مطابقة للنسخة المنشورة.', 'No differences.'), style: TextStyle(color: context.pal.muted)),
          for (final c in _changes!.take(200)) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${c['path']}', textDirection: TextDirection.ltr, style: const TextStyle(fontFamily: 'monospace', fontSize: 12, fontWeight: FontWeight.w700)),
            Text('− ${jsonEncode(c['from'])}', textDirection: TextDirection.ltr, style: TextStyle(color: context.pal.notice, fontSize: 12.5)),
            Text('+ ${jsonEncode(c['to'])}', textDirection: TextDirection.ltr, style: const TextStyle(color: kSuccess, fontSize: 12.5)),
          ])),
        ],
        const SizedBox(height: 12),
        PrimaryButton(label: context.L('نشر الآن', 'Publish now'), icon: Icons.rocket_launch_rounded, loading: _busy, onPressed: () => _publish()),
        const SizedBox(height: 8),
        SoftButton(label: context.L('جدولة النشر', 'Schedule'), leading: const Icon(Icons.schedule_rounded), height: 50, onPressed: () async {
          final d = await showDatePicker(context: context, firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 180)));
          if (d == null || !context.mounted) return;
          final t = await showTimePicker(context: context, initialTime: TimeOfDay.now());
          if (t == null) return;
          _publish(at: DateTime(d.year, d.month, d.day, t.hour, t.minute).millisecondsSinceEpoch);
        }),
      ])),
      const SizedBox(height: 14),
      Text(context.L('النسخ', 'Versions'), style: context.tt.titleMedium),
      const SizedBox(height: 8),
      SizedBox(height: 520, child: Loader<List>(key: _vKey, load: () async => (await _api.get('/api/v1/admin/control/versions')) as List, builder: (context, list, reload) => list.isEmpty ? ListView(children: [StateView(kind: StateKind.empty, message: context.L('لم تُنشر أي نسخة بعد — يعمل التطبيق بالقيم الافتراضية المعتمدة.', 'Nothing published yet — the app uses the approved defaults.'), compact: true)]) : ListView(children: [
        for (final v in list.cast<Map>()) Padding(padding: const EdgeInsets.only(bottom: 8), child: GlassCard(padding: const EdgeInsets.all(12), child: Row(children: [
          Text('v${v['version']}', style: const TextStyle(fontWeight: FontWeight.w800)), const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${v['note'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(date((v['published_at'] ?? v['publish_at'] ?? v['created_at']) as int, ar: true, time: true), style: TextStyle(color: context.pal.muted, fontSize: 12)),
          ])),
          StatusChip(v['status'] as String),
          if (v['status'] == 'scheduled') TextButton(onPressed: () async { try { await _api.post('/api/v1/admin/control/versions/${v['version']}/cancel'); reload(); } catch (e) { if (context.mounted) showErr(context, e); } }, child: Text(context.L('إلغاء', 'Cancel')))
          else if (v['status'] != 'cancelled') TextButton(onPressed: () async {
            final ok = await confirmDialog(context, title: context.L('التراجع إلى v${v['version']}', 'Roll back to v${v['version']}'), message: context.L('ستُنشر نسخة جديدة بمحتوى هذه النسخة.', 'A new version with this content will be published.'), confirm: context.L('تراجع', 'Roll back'), cancel: context.L('إلغاء', 'Cancel'));
            if (!ok) return;
            try { await _api.post('/api/v1/admin/control/versions/${v['version']}/rollback'); Sounds.play(Tone.success, volume: 0.4); reload(); widget.reload(); } catch (e) { if (context.mounted) showErr(context, e); }
          }, child: Text(context.L('تراجع', 'Roll back'))),
        ]))),
      ]))),
    ]);
  }
}
