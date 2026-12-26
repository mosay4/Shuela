// Talking with students: support conversations and everyone's reviews.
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
      ]);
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
