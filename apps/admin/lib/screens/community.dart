// Talking with students: support conversations, everyone's reviews, and one message to all phones.
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/state.dart';
import '../ui/kit.dart';
import 'reviews.dart';
import 'students.dart';

final _api = AdminState.I.api;

class CommunityScreen extends StatelessWidget {
  const CommunityScreen({super.key});
  @override
  Widget build(BuildContext context) => TabsPage(title: context.L('التواصل', 'Community'), tabs: [
        (context.L('الرسائل', 'Messages'), const SupportInbox(), (context.st.badges['support'] ?? 0) as int),
        (context.L('التقييمات', 'Reviews'), const ReviewsList(), 0),
        (context.L('إشعار للجميع', 'Notify all'), const BroadcastTab(), 0),
      ]);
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
  String _aud = 'all';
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
      final aud = _aud == 'all' ? {'type': 'all'} : {'type': 'status', 'status': _aud};
      final n = (await _api.post('/api/v1/admin/broadcasts/preview', {'audience': aud}))['count'] as int;
      if (!mounted) return;
      final ok = await confirmDialog(context, title: context.L('إرسال الإشعار', 'Send'), message: context.L('يصل الآن إلى $n من الطلاب.', 'Reaches $n students now.'), confirm: context.L('إرسال', 'Send'), cancel: context.L('إلغاء', 'Cancel'));
      if (!ok) return;
      await _api.post('/api/v1/admin/broadcasts', {'title': title, 'body': body, 'link': null, 'imageFile': _image, 'audience': aud, 'scheduledAt': null});
      if (!mounted) return;
      _title.clear(); _body.clear();
      setState(() => _image = null);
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
          ChoiceRow<String>(value: _aud, onChanged: (v) => setState(() => _aud = v), options: {'all': context.L('كل الطلاب', 'Everyone'), 'active_any': context.L('المشتركون', 'Subscribed'), 'never_subscribed': context.L('غير المشتركين', 'Not subscribed')}),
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

class SupportInbox extends StatelessWidget {
  const SupportInbox({super.key});
  @override
  Widget build(BuildContext context) => Loader<List>(load: () async => (await _api.get('/api/v1/admin/support')) as List, builder: (context, list, reload) => list.isEmpty ? emptyList(context.L('لا توجد محادثات', 'No conversations')) : ListView(padding: const EdgeInsets.all(16), children: [
          for (final t in list.cast<Map>()) Padding(padding: const EdgeInsets.only(bottom: 8), child: GlassCard(
            onTap: () async { await go(context, SupportThreadScreen(id: t['id'] as String)); reload(); },
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              Avatar(name: (t['name'] ?? t['guestContact'] ?? '؟') as String, size: 42), const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${t['name'] ?? context.L('زائر', 'Guest')}${t['guestContact'] != null ? ' • ${t['guestContact']}' : ''}', style: context.tt.titleSmall),
                Text(t['lastBody'] as String? ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.pal.muted)),
              ])),
              if ((t['unread'] as int? ?? 0) > 0) Badge(label: Text('${t['unread']}'), backgroundColor: context.cs.primary) else StatusChip(t['status'] as String),
            ]),
          )),
      ]));
}

class SupportThreadScreen extends StatefulWidget {
  const SupportThreadScreen({super.key, required this.id});
  final String id;
  @override
  State<SupportThreadScreen> createState() => _SupportThreadScreenState();
}

class _SupportThreadScreenState extends State<SupportThreadScreen> {
  final _input = TextEditingController();
  final _key = GlobalKey<LoaderState<Map>>();
  bool _sending = false;
  Future<void> _send() async {
    if (_input.text.trim().isEmpty) return;
    setState(() => _sending = true);
    try { await _api.post('/api/v1/admin/support/${widget.id}', {'text': _input.text.trim()}); _input.clear(); Sounds.play(Tone.send, volume: 0.4); _key.currentState?.reload(); } catch (e) { if (mounted) showErr(context, e); } finally { if (mounted) setState(() => _sending = false); }
  }
  @override
  Widget build(BuildContext context) {
    return AdminPage(
      title: context.L('محادثة دعم', 'Support thread'),
      actions: [IconButton(tooltip: context.L('إغلاق المحادثة', 'Close thread'), onPressed: () async { try { await _api.post('/api/v1/admin/support/${widget.id}/close', {'closed': true}); if (context.mounted) Navigator.maybePop(context); } catch (e) { if (context.mounted) showErr(context, e); } }, icon: const Icon(Icons.task_alt_rounded))],
      body: Column(children: [
        Expanded(child: Loader<Map>(key: _key, load: () async => (await _api.get('/api/v1/admin/support/${widget.id}')) as Map, builder: (context, d, reload) {
          final u = d['user'] as Map?;
          final t = d['thread'] as Map;
          return ListView(padding: const EdgeInsets.all(16), children: [
            GlassCard(child: Row(children: [
              Expanded(child: Text(u != null ? '${u['name']} • ${u['publicId']} • ${u['countryCode'] ?? ''} ${u['whatsapp'] ?? ''}' : '${t['guestName']} • ${t['guestContact']}')),
              if (u != null) TextButton(onPressed: () => go(context, StudentProfile(id: u['id'] as String)), child: Text(context.L('الملف', 'Profile'))),
            ])),
            const SizedBox(height: 10),
            for (final m in ((d['messages'] as List?) ?? const []).cast<Map>()) Align(
              alignment: m['sender'] == 'admin' ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
              child: Container(
                constraints: const BoxConstraints(maxWidth: 520),
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: m['sender'] == 'admin' ? context.cs.primary : context.pal.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: context.pal.border)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (m['imageFile'] != null) PrivateImage(fileId: m['imageFile'] as String, height: 200),
                  if ((m['body'] as String?)?.isNotEmpty == true) SelectableText(m['body'] as String, style: TextStyle(color: m['sender'] == 'admin' ? Colors.white : null)),
                  Text(date(m['createdAt'] as int, ar: true, time: true), style: TextStyle(fontSize: 11, color: m['sender'] == 'admin' ? Colors.white70 : context.pal.muted)),
                ]),
              ),
            ),
          ]);
        })),
        SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(12, 6, 12, 10), child: Row(children: [
          Expanded(child: ShuelaField(controller: _input, hint: context.L('اكتب ردك', 'Write a reply'), maxLines: 4)),
          const SizedBox(width: 8),
          Pressable(onTap: _sending ? null : _send, child: Container(width: 52, height: 52, decoration: BoxDecoration(color: context.cs.primary, shape: BoxShape.circle), child: Icon(Icons.send_rounded, color: Colors.white, textDirection: Directionality.of(context)))),
        ]))),
      ]),
    );
  }
}
