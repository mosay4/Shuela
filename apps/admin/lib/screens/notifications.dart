// Everything that reaches the students' phones from the administration: one message now, and messages
// the server repeats by itself every few days.
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/state.dart';
import '../ui/kit.dart';
import 'settings.dart';

final _api = AdminState.I.api;

Map<String, String> _audiences(BuildContext context) => {'all': context.L('كل الطلاب', 'Everyone'), 'active_any': context.L('المشتركون', 'Subscribed'), 'never_subscribed': context.L('غير المشتركين', 'Not subscribed')};
Map<String, dynamic> _audience(String v) => v == 'all' ? {'type': 'all'} : {'type': 'status', 'status': v};

class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});
  @override
  Widget build(BuildContext context) => TabsPage(
        title: context.L('الإشعارات', 'Notifications'),
        actions: [IconButton(tooltip: context.L('إشعارات الهواتف', 'Phone notifications'), onPressed: () => go(context, const PushScreen()), icon: const Icon(Icons.phonelink_ring_outlined))],
        tabs: [
          (context.L('إرسال الآن', 'Send now'), const BroadcastTab(), 0),
          (context.L('رسائل متكررة', 'Repeating'), const RepeatingTab(), 0),
        ],
      );
}

/// What a tap on the notification opens in the student's app.
class LinkField extends StatefulWidget {
  const LinkField({super.key, required this.value, required this.onChanged});
  final String value;
  final ValueChanged<String> onChanged;
  @override
  State<LinkField> createState() => _LinkFieldState();
}

class _LinkFieldState extends State<LinkField> {
  List<(String, String)> _items = const [];
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    try {
      final r = await Future.wait([_api.get('/api/v1/admin/courses'), _api.get('/api/v1/admin/tools')]);
      bool shown(Map x) => x['deletedAt'] == null && x['status'] == 'published';
      if (mounted) setState(() => _items = [for (final x in (r[0] as List).cast<Map>()) if (shown(x)) ('course:${x['id']}', x['titleAr'] as String), for (final x in (r[1] as List).cast<Map>()) if (shown(x)) ('tool:${x['id']}', x['titleAr'] as String)]);
    } catch (_) {}
  }
  @override
  Widget build(BuildContext context) {
    final all = [('', context.L('التطبيق فقط', 'Just the app')), ('store', context.L('المتجر', 'The store')), ..._items];
    if (!all.any((x) => x.$1 == widget.value)) all.add((widget.value, '…'));
    return DropdownButtonFormField<String>(
      key: ValueKey('${all.length}${widget.value}'),
      initialValue: widget.value, isExpanded: true, borderRadius: BorderRadius.circular(16),
      decoration: InputDecoration(labelText: context.L('عند الضغط على الإشعار يفتح', 'A tap opens')),
      items: [for (final x in all) DropdownMenuItem(value: x.$1, child: Text(x.$2, overflow: TextOverflow.ellipsis))],
      onChanged: (v) => widget.onChanged(v ?? ''),
    );
  }
}

/// Messages the server sends again and again, each with its own period.
class RepeatingTab extends StatelessWidget {
  const RepeatingTab({super.key});

  Future<void> _edit(BuildContext context, Future<void> Function() reload, [Map? m]) async {
    final ok = await showGlassSheet<bool>(context, builder: (_) => _RepeatingForm(m: m));
    if (ok == true) reload();
  }

  @override
  Widget build(BuildContext context) => Loader<List>(
        load: () async => (await _api.get('/api/v1/admin/auto-messages')) as List,
        builder: (context, list, reload) => ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 24), children: [
          Text(context.L('رسالة يرسلها النظام تلقائيًا لكل الطلاب في كل فترة تحددها.', 'The system sends it by itself every period you choose.'), style: TextStyle(color: context.pal.muted, height: 1.6)),
          const SizedBox(height: 12),
          PrimaryButton(label: context.L('رسالة متكررة جديدة', 'New repeating message'), icon: Icons.add_rounded, height: 50, onPressed: () => _edit(context, reload)),
          const SizedBox(height: 14),
          for (final m in list.cast<Map>()) GlassCard(
            margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 6, 8),
            onTap: () => _edit(context, reload, m),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(m['title'] as String, style: context.tt.titleSmall)),
                Switch(value: m['active'] == true, onChanged: (v) async { try { await _api.put('/api/v1/admin/auto-messages/${m['id']}', {...m, 'active': v}); reload(); } catch (e) { if (context.mounted) showErr(context, e); } }),
              ]),
              Text(m['body'] as String, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.pal.muted)),
              const SizedBox(height: 6),
              Row(children: [
                Icon(Icons.repeat_rounded, size: 17, color: context.cs.primary), const SizedBox(width: 6),
                Expanded(child: Text(m['active'] == true ? '${everyLabel(context, m['everyDays'] as int)} • ${context.L('القادمة', 'next')} ${date(m['nextAt'] as int, ar: context.st.ar, time: true)}' : context.L('متوقفة', 'Paused'), style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700))),
                IconButton(visualDensity: VisualDensity.compact, tooltip: context.L('حذف', 'Delete'), icon: Icon(Icons.delete_outline_rounded, size: 20, color: context.cs.primary), onPressed: () async {
                  if (!await confirmDialog(context, title: context.L('حذف الرسالة', 'Delete message'), message: context.L('لن تُرسل بعد الآن.', 'It will not be sent any more.'), confirm: context.L('حذف', 'Delete'), cancel: context.L('إلغاء', 'Cancel'), destructive: true)) return;
                  try { await _api.delete('/api/v1/admin/auto-messages/${m['id']}'); reload(); } catch (e) { if (context.mounted) showErr(context, e); }
                }),
              ]),
              if (((m['sentTimes'] ?? 0) as int) > 0) Text('${context.L('أُرسلت', 'Sent')} ${m['sentTimes']} ${context.L('مرة، آخرها إلى', 'times, last to')} ${m['lastCount'] ?? 0} ${context.L('طالب', 'students')}', style: TextStyle(fontSize: 12, color: context.pal.muted)),
            ]),
          ),
        ]),
      );
}

Map<int, String> _periods(BuildContext context) => {1: context.L('كل يوم', 'Every day'), 2: context.L('كل يومين', 'Every 2 days'), 3: context.L('كل 3 أيام', 'Every 3 days'), 7: context.L('كل أسبوع', 'Every week'), 14: context.L('كل أسبوعين', 'Every 2 weeks'), 30: context.L('كل شهر', 'Every month')};
String everyLabel(BuildContext context, int d) => _periods(context)[d] ?? context.L('كل $d يومًا', 'Every $d days');

class _RepeatingForm extends StatefulWidget {
  const _RepeatingForm({this.m});
  final Map? m;
  @override
  State<_RepeatingForm> createState() => _RepeatingFormState();
}

class _RepeatingFormState extends State<_RepeatingForm> {
  late final _title = TextEditingController(text: widget.m?['title'] as String?), _body = TextEditingController(text: widget.m?['body'] as String?);
  late String _aud = () { final a = widget.m?['audience'] as Map?; return a?['type'] == 'status' ? a!['status'] as String : 'all'; }();
  late String _link = widget.m?['link'] as String? ?? '';
  late String? _image = widget.m?['image'] as String?;
  late int _every = widget.m?['everyDays'] as int? ?? 7;
  late int _hour = widget.m == null ? 18 : DateTime.fromMillisecondsSinceEpoch(widget.m!['nextAt'] as int).hour;
  bool _busy = false;
  @override
  void dispose() { _title.dispose(); _body.dispose(); super.dispose(); }

  /// The first time: the next moment that hour comes. An edited message keeps its day.
  int get _next {
    final now = DateTime.now(), old = widget.m == null ? now : DateTime.fromMillisecondsSinceEpoch(widget.m!['nextAt'] as int);
    final same = widget.m != null && widget.m!['everyDays'] == _every;
    var d = same ? DateTime(old.year, old.month, old.day, _hour) : DateTime(now.year, now.month, now.day, _hour);
    while (!d.isAfter(now)) { d = d.add(Duration(days: same ? _every : 1)); }
    return d.millisecondsSinceEpoch;
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty || _body.text.trim().isEmpty) { showToast(context, context.L('اكتب العنوان والرسالة', 'Write the title and the message')); return; }
    setState(() => _busy = true);
    final body = {'title': _title.text.trim(), 'body': _body.text.trim(), 'link': _link.isEmpty ? null : _link, 'image': _image, 'audience': _audience(_aud), 'everyDays': _every, 'nextAt': _next, 'active': widget.m?['active'] ?? true};
    try {
      if (widget.m == null) { await _api.post('/api/v1/admin/auto-messages', body); } else { await _api.put('/api/v1/admin/auto-messages/${widget.m!['id']}', body); }
      if (mounted) { Sounds.play(Tone.success, volume: 0.35); Navigator.pop(context, true); }
    } catch (e) { if (mounted) { setState(() => _busy = false); showErr(context, e); } }
  }

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
        child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(22, 14, 22, 22), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(context.L('رسالة متكررة', 'Repeating message'), style: context.tt.titleLarge, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          TextField(controller: _title, maxLength: 120, decoration: InputDecoration(labelText: context.L('عنوان الإشعار', 'Title'), counterText: '')),
          const SizedBox(height: 12),
          TextField(controller: _body, minLines: 3, maxLines: 6, maxLength: 1000, decoration: InputDecoration(labelText: context.L('الرسالة', 'Message'), counterText: '', alignLabelWithHint: true)),
          const SizedBox(height: 16),
          ChoiceRow<int>(label: context.L('تتكرر', 'Repeats'), value: _every, onChanged: (v) => setState(() => _every = v), options: {..._periods(context), if (!_periods(context).containsKey(_every)) _every: everyLabel(context, _every)}),
          const SizedBox(height: 16),
          ChoiceRow<int>(label: context.L('الساعة', 'At'), value: _hour, onChanged: (v) => setState(() => _hour = v), options: {for (final h in {9, 12, 16, 18, 20, 21, _hour}.toList()..sort()) h: '${h % 12 == 0 ? 12 : h % 12} ${h < 12 ? context.L('صباحًا', 'am') : context.L('مساءً', 'pm')}'}),
          const SizedBox(height: 16),
          ChoiceRow<String>(label: context.L('تصل إلى', 'Reaches'), value: _aud, onChanged: (v) => setState(() => _aud = v), options: _audiences(context)),
          const SizedBox(height: 16),
          LinkField(value: _link, onChanged: (v) => setState(() => _link = v)),
          const SizedBox(height: 14),
          ImageField(label: context.L('صورة (اختياري)', 'Picture (optional)'), fileId: _image, kind: 'notification', onChanged: (id) => setState(() => _image = id)),
          const SizedBox(height: 18),
          PrimaryButton(label: context.L('حفظ', 'Save'), loading: _busy, onPressed: _save),
        ])),
      );
}

/// Write it, choose who, send. It reaches the phone's notification centre at once.
class BroadcastTab extends StatefulWidget {
  const BroadcastTab({super.key});
  @override
  State<BroadcastTab> createState() => _BroadcastTabState();
}

class _BroadcastTabState extends State<BroadcastTab> with AutomaticKeepAliveClientMixin {
  final _title = TextEditingController(), _body = TextEditingController();
  final _key = GlobalKey<LoaderState<List>>();
  String _aud = 'all', _link = '';
  String? _image;
  bool _busy = false;
  @override
  bool get wantKeepAlive => true;
  @override
  void dispose() { _title.dispose(); _body.dispose(); super.dispose(); }

  Future<void> _send() async {
    final title = _title.text.trim(), body = _body.text.trim();
    if (title.isEmpty || body.isEmpty) { showToast(context, context.L('اكتب العنوان والرسالة', 'Write the title and the message')); return; }
    setState(() => _busy = true);
    try {
      final aud = _audience(_aud);
      final n = (await _api.post('/api/v1/admin/broadcasts/preview', {'audience': aud}))['count'] as int;
      if (!mounted) return;
      final ok = await confirmDialog(context, title: context.L('إرسال الإشعار', 'Send'), message: context.L('يصل الآن إلى $n من الطلاب.', 'Reaches $n students now.'), confirm: context.L('إرسال', 'Send'), cancel: context.L('إلغاء', 'Cancel'));
      if (!ok) return;
      await _api.post('/api/v1/admin/broadcasts', {'title': title, 'body': body, 'link': _link.isEmpty ? null : _link, 'imageFile': _image, 'audience': aud, 'scheduledAt': null});
      if (!mounted) return;
      _title.clear(); _body.clear();
      setState(() { _image = null; _link = ''; });
      Sounds.play(Tone.send, volume: 0.5);
      showToast(context, context.L('أُرسل الإشعار', 'Sent'), success: true);
      _key.currentState?.reload();
    } catch (e) { if (mounted) showErr(context, e); } finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Loader<List>(
      key: _key,
      load: () async => (await _api.get('/api/v1/admin/broadcasts')) as List,
      builder: (context, list, reload) => ListView(padding: const EdgeInsets.all(16), children: [
        GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(controller: _title, maxLength: 120, decoration: InputDecoration(labelText: context.L('عنوان الإشعار', 'Title'), counterText: '')),
          const SizedBox(height: 12),
          TextField(controller: _body, minLines: 3, maxLines: 6, maxLength: 1000, decoration: InputDecoration(labelText: context.L('الرسالة', 'Message'), counterText: '', alignLabelWithHint: true)),
          const SizedBox(height: 14),
          ChoiceRow<String>(value: _aud, onChanged: (v) => setState(() => _aud = v), label: context.L('يصل إلى', 'Reaches'), options: _audiences(context)),
          const SizedBox(height: 14),
          LinkField(value: _link, onChanged: (v) => setState(() => _link = v)),
          const SizedBox(height: 14),
          ImageField(label: context.L('صورة (اختياري)', 'Picture (optional)'), fileId: _image, kind: 'notification', onChanged: (id) => setState(() => _image = id)),
          const SizedBox(height: 16),
          PrimaryButton(label: context.L('إرسال', 'Send'), icon: Icons.send_rounded, loading: _busy, onPressed: _send),
        ])),
        if (list.isNotEmpty) SectionTitle(context.L('الإشعارات السابقة', 'Sent before'), padding: const EdgeInsets.fromLTRB(4, 18, 4, 10)),
        for (final b in list.cast<Map>()) GlassCard(margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(b['title'] as String, style: context.tt.titleSmall),
          Text(b['body'] as String, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.pal.muted)),
          const SizedBox(height: 4),
          Row(children: [
            Expanded(child: Text('${b['sentCount'] ?? 0} ${context.L('مستلم', 'recipients')} • ${date((b['scheduledAt'] ?? b['createdAt']) as int, ar: true, time: true)}', style: TextStyle(fontSize: 12, color: context.pal.muted))),
            if (b['status'] == 'scheduled') TextButton(onPressed: () async { try { await _api.post('/api/v1/admin/broadcasts/${b['id']}/cancel'); reload(); } catch (e) { if (context.mounted) showErr(context, e); } }, child: Text(context.L('إلغاء الموعد', 'Cancel'))),
          ]),
        ])),
      ]),
    );
  }
}
