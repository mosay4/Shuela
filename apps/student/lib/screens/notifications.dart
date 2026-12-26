import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/app_state.dart';
import 'pages.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});
  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  List<Map>? _items;
  Object? _err;

  @override
  void initState() { super.initState(); AppState.I.noteTick.addListener(_load); _load(); }

  @override
  void dispose() { AppState.I.noteTick.removeListener(_load); super.dispose(); }

  Future<void> _load() async {
    try {
      final r = await AppState.I.api.get('/api/v1/notifications');
      if (mounted) setState(() { _items = ((r['items'] as List?) ?? const []).cast<Map>(); _err = null; });
    } catch (e) { if (mounted) setState(() => _err = e); }
  }

  Future<void> _readAll() async {
    try {
      await AppState.I.api.post('/api/v1/notifications/read', {'all': true});
      setState(() { for (final n in _items ?? const <Map>[]) { n['readAt'] = AppState.I.now; } });
      AppState.I.refreshHome().catchError((_) {});
    } catch (e) { if (mounted) showError(context, e); }
  }

  Future<void> _open(Map n) async {
    if (n['readAt'] == null) {
      setState(() => n['readAt'] = AppState.I.now);
      AppState.I.api.post('/api/v1/notifications/read', {'ids': [n['id']]}).catchError((_) => null);
    }
    final link = n['link'] as String?;
    if (link != null && link.isNotEmpty) await openTarget(context, link);
  }

  IconData _icon(String? k) => switch (k) {
        'order' || 'payment' => Icons.receipt_long_rounded,
        'result' || 'exam' => Icons.quiz_rounded,
        'certificate' => Icons.workspace_premium_rounded,
        'expiry' || 'subscription' => Icons.timelapse_rounded,
        'device' => Icons.phonelink_lock_rounded,
        'support' => Icons.support_agent_rounded,
        'tool' => Icons.extension_rounded,
        _ => Icons.campaign_rounded,
      };

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final items = _items;
    return Scaffold(
      appBar: ShuelaTopBar(title: s.t('notifications.title'), actions: [if (items?.any((n) => n['readAt'] == null) == true) TextButton(onPressed: _readAll, child: Text(s.t('notifications.mark_all')))]),
      body: DotsRefresh(
        onRefresh: _load,
        child: items == null
            ? (_err != null ? ListView(children: [const SizedBox(height: 120), StateView(kind: StateKind.offline, message: s.t('common.offline'), actionLabel: s.t('common.retry'), onAction: _load)]) : const Center(child: LoadingDots()))
            : items.isEmpty
                ? ListView(children: [const SizedBox(height: 120), StateView(kind: StateKind.empty, message: s.t('notifications.empty'))])
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(20, 6, 20, 40),
                    itemCount: items.length,
                    itemBuilder: (context, i) {
                      final n = items[i];
                      final unread = n['readAt'] == null;
                      return Reveal(delayMs: 30 * i.clamp(0, 10), child: Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: GlassCard(
                          onTap: () => _open(n),
                          color: unread ? context.cs.primary.withValues(alpha: context.isDark ? 0.14 : 0.05) : null,
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Container(width: 44, height: 44, decoration: BoxDecoration(color: context.cs.primary.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(14)), child: Icon(_icon(n['kind'] as String?), color: context.cs.primary)),
                            const SizedBox(width: 12),
                            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Row(children: [
                                Expanded(child: Text(n['title'] as String? ?? '', style: context.tt.titleSmall?.copyWith(fontWeight: unread ? FontWeight.w800 : FontWeight.w600))),
                                if (unread) Container(width: 9, height: 9, decoration: BoxDecoration(color: context.cs.primary, shape: BoxShape.circle)),
                              ]),
                              if ((n['body'] as String?)?.isNotEmpty == true) ...[const SizedBox(height: 4), Text(n['body'] as String, style: context.tt.bodyMedium?.copyWith(color: context.pal.muted))],
                              if (n['imageFile'] != null) ...[const SizedBox(height: 8), ClipRRect(borderRadius: BorderRadius.circular(12), child: NetPicture(AppState.I.media(n['imageFile'] as String, w: 960), fit: BoxFit.contain))],
                              const SizedBox(height: 6),
                              Text(date(n['createdAt'] as int, ar: s.ar, time: true), style: TextStyle(color: context.pal.muted, fontSize: 12)),
                            ])),
                          ]),
                        ),
                      ));
                    },
                  ),
      ),
    );
  }
}
