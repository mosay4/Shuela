// «أدواتي»: every tool the student owns — its file, a usage code for each AI chat, the people sharing it,
// and asking to move it to another phone or to open a locked one.
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/app_state.dart';
import '../core/native.dart';
import 'auth.dart';
import 'shell.dart';
import 'store.dart';

class MyToolsList extends StatefulWidget {
  const MyToolsList({super.key});
  @override
  State<MyToolsList> createState() => _MyToolsListState();
}

class _MyToolsListState extends State<MyToolsList> {
  List<Map>? _items;
  Object? _err;

  @override
  void initState() { super.initState(); AppState.I.liveTick.addListener(_load); AppState.I.noteTick.addListener(_load); _load(); }
  @override
  void dispose() { AppState.I.liveTick.removeListener(_load); AppState.I.noteTick.removeListener(_load); super.dispose(); }

  Future<void> _load() async {
    final app = AppState.I;
    if (!app.signedIn) return;
    final acc = app.token!.substring(0, 8);
    if (_items == null) { final c = await Api.getLocal(acc, 'tools'); if (c is List && mounted && _items == null) setState(() => _items = c.cast<Map>()); }
    try {
      final items = (((await app.api.get('/api/v1/me/tools'))['items'] as List?) ?? const []).cast<Map>();
      // Delivered subscription details stay on the server only.
      Api.putLocal(acc, 'tools', [for (final x in items) {...x, 'delivery': null}]);
      if (mounted) setState(() { _items = items; _err = null; });
    } catch (e) { if (mounted) setState(() => _err = e); }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final s = context.s;
    Widget full(Widget w) => LayoutBuilder(builder: (_, c) => SingleChildScrollView(physics: const AlwaysScrollableScrollPhysics(), child: SizedBox(height: c.maxHeight, child: Padding(padding: const EdgeInsets.only(bottom: 110), child: w))));
    if (!app.signedIn) return full(StateView(kind: StateKind.locked, message: s.t('auth.guest_gate_body'), actionLabel: s.t('auth.login_btn'), onAction: () => go(context, const LoginScreen())));
    final items = _items;
    if (items == null) return _err == null ? const Center(child: LoadingDots()) : full(StateView(kind: StateKind.offline, message: _err.toString(), actionLabel: s.t('common.retry'), onAction: _load));
    return DotsRefresh(
      onRefresh: _load,
      child: items.isEmpty
          ? full(StateView(kind: StateKind.empty, message: s.t('tools.empty'), actionLabel: s.t('tools.browse'), onAction: () => Shell.open(Shell.store)))
          : ListView(physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()), padding: const EdgeInsets.fromLTRB(20, 12, 20, 130), children: [
              for (final x in items) Padding(key: ValueKey(x['id']), padding: const EdgeInsets.only(bottom: 14), child: _ToolRow(item: x, onTap: () async { await go(context, MyToolScreen(id: x['id'] as String, first: x)); _load(); })),
            ]),
    );
  }
}

class _ToolRow extends StatelessWidget {
  const _ToolRow({required this.item, required this.onTap});
  final Map item;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final tool = item['tool'] as Map;
    final locked = item['status'] == 'locked', away = item['thisDevice'] != true;
    return GlassCard(
      onTap: onTap, padding: const EdgeInsets.all(12), color: context.isDark ? null : Colors.white,
      child: Row(children: [
        ClipRRect(borderRadius: BorderRadius.circular(16), child: SizedBox(width: 78, height: 78, child: ToolCover(tool: tool))),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.pick(tool['title']), maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.titleMedium?.copyWith(height: 1.4)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            if (locked) Tag(s.t('tools.locked'), color: context.pal.notice, icon: Icons.lock_rounded)
            else if (away) Tag(s.t('tools.other_phone'), color: context.pal.notice, icon: Icons.phonelink_lock_rounded)
            else Tag(s.t('store.owned'), color: context.pal.success, icon: Icons.check_rounded),
            if (item['shared'] == true) Tag(s.t('tools.shared'), color: context.cs.onSurface.withValues(alpha: 0.65)),
          ]),
        ])),
        Icon(Icons.chevron_right_rounded, color: context.pal.muted),
      ]),
    );
  }
}

class MyToolScreen extends StatefulWidget {
  const MyToolScreen({super.key, required this.id, required this.first});
  final String id;
  final Map first;
  @override
  State<MyToolScreen> createState() => _MyToolScreenState();
}

class _MyToolScreenState extends State<MyToolScreen> {
  late Map _x = widget.first;
  String? _busy;

  @override
  void initState() { super.initState(); AppState.I.liveTick.addListener(_load); _load(); }
  @override
  void dispose() { AppState.I.liveTick.removeListener(_load); super.dispose(); }

  Future<void> _load() async {
    try {
      final items = ((await AppState.I.api.get('/api/v1/me/tools'))['items'] as List).cast<Map>();
      if (!mounted) return;
      final x = items.where((i) => i['id'] == widget.id);
      if (x.isEmpty) { Navigator.maybePop(context); return; }
      setState(() => _x = x.first);
    } catch (_) {/* what is on screen stays */}
  }

  Future<void> _do(String what, Future<void> Function() f) async {
    if (_busy != null) return;
    setState(() => _busy = what);
    try { await f(); } catch (e) { if (mounted) showError(context, e); } finally { if (mounted) setState(() => _busy = null); }
  }

  Future<void> _download() => _do('file', () async {
        final bytes = await AppState.I.api.bytes('/api/v1/me/tools/${widget.id}/file');
        final f = File('${(await getTemporaryDirectory()).path}/shuela-${_x['serial']}.zip');
        await f.writeAsBytes(bytes, flush: true);
        final saved = await Native.saveDownload(f.path, f.uri.pathSegments.last, 'application/zip');
        if (!mounted) return;
        if (saved) { Sounds.play(Tone.success, volume: 0.35); showToast(context, context.t('tools.saved'), success: true); }
        else { await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: 'application/zip')])); }
      });

  Future<void> _code({bool only = false}) => _do(only ? 'only' : 'code', () async {
        final r = await AppState.I.api.post('/api/v1/me/tools/${widget.id}/code');
        if (!mounted) return;
        await Clipboard.setData(ClipboardData(text: only ? r['code'] as String : '${context.t('tools.message')}\n${r['code']}'));
        HapticFeedback.mediumImpact();
        if (mounted) showToast(context, context.t('tools.code_copied'), success: true);
      });

  Future<void> _ask(bool locked) async {
    final c = TextEditingController();
    final s = context.s;
    final sent = await _sheet(title: s.t(locked ? 'tools.ask_open' : 'tools.ask_move'), field: ShuelaField(controller: c, hint: s.t('tools.reason'), maxLines: 4), action: s.t('common.send'),
        send: () => AppState.I.api.post('/api/v1/me/tools/${widget.id}/request', {'reason': c.text.trim()}));
    if (sent && mounted) { showToast(context, s.t('tools.asked'), success: true); _load(); }
  }

  Future<void> _person() async {
    final c = TextEditingController();
    final s = context.s;
    final done = await _sheet(title: s.t('tools.add_person'), note: s.t('tools.person_note'), field: ShuelaField(controller: c, hint: s.t('tools.person_id'), textDirection: TextDirection.ltr), action: s.t('tools.add_person'),
        send: () => AppState.I.api.post('/api/v1/me/tools/${widget.id}/members', {'publicId': c.text.trim()}));
    if (done && mounted) { showToast(context, s.t('tools.person_added'), success: true); _load(); }
  }

  Future<bool> _sheet({required String title, String? note, required Widget field, required String action, required Future<dynamic> Function() send}) async {
    var busy = false;
    return await showGlassSheet<bool>(context, builder: (_) => StatefulBuilder(builder: (ctx, set) => SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(22, 16, 22, 22),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(title, textAlign: TextAlign.center, style: ctx.tt.titleLarge),
        if (note != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(note, textAlign: TextAlign.center, style: TextStyle(color: ctx.pal.muted))),
        const SizedBox(height: 16), field, const SizedBox(height: 16),
        PrimaryButton(label: action, loading: busy, onPressed: () async {
          set(() => busy = true);
          try { await send(); if (ctx.mounted) Navigator.pop(ctx, true); }
          catch (e) { if (ctx.mounted) { set(() => busy = false); showError(ctx, e); } }
        }),
      ]),
    ))) ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final x = _x, tool = x['tool'] as Map;
    final locked = x['status'] == 'locked', away = x['thisDevice'] != true, ok = !locked && !away;
    final service = tool['kind'] == 'service';
    final request = x['request'] as Map?;
    final waiting = request?['status'] == 'pending';
    final members = ((x['members'] as List?) ?? const []).cast<Map>();
    final seats = (x['seats'] as int?) ?? 1;
    final delivery = x['delivery'] as String?;
    final white = context.isDark ? null : Colors.white;
    return Scaffold(
      appBar: ShuelaTopBar(title: s.pick(tool['title'])),
      body: DotsRefresh(onRefresh: _load, child: ListView(
        physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
        padding: EdgeInsets.fromLTRB(20, 6, 20, 30 + MediaQuery.paddingOf(context).bottom),
        children: [
          ClipRRect(borderRadius: BorderRadius.circular(24), child: AspectRatio(aspectRatio: 16 / 9, child: ToolCover(tool: tool, w: 960))),
          const SizedBox(height: 14),
          Row(children: [
            Text('${s.t('tools.serial')}: ', style: TextStyle(color: context.pal.muted, fontWeight: FontWeight.w600)),
            Text('${x['serial']}', textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: 0.6)),
          ]),
          const SizedBox(height: 14),
          if (!ok) ...[
            GlassCard(color: context.pal.notice.withValues(alpha: 0.09), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [Icon(locked ? Icons.lock_rounded : Icons.phonelink_lock_rounded, color: context.pal.notice), const SizedBox(width: 10), Expanded(child: Text(s.t(locked ? 'tools.locked' : 'tools.other_phone'), style: context.tt.titleMedium))]),
              if (locked && (x['lockReason'] as String?)?.isNotEmpty == true) Padding(padding: const EdgeInsets.only(top: 6), child: Text(x['lockReason'] as String, style: TextStyle(color: context.pal.muted, height: 1.6))),
              const SizedBox(height: 14),
              waiting ? SoftButton(label: s.t('tools.waiting'), height: 50, leading: const Icon(Icons.hourglass_top_rounded, size: 20)) : PrimaryButton(label: s.t(locked ? 'tools.ask_open' : 'tools.ask_move'), height: 50, onPressed: () => _ask(locked)),
            ])),
            const SizedBox(height: 12),
          ],
          if (request != null && request['status'] != 'pending' && (request['note'] as String?)?.isNotEmpty == true) ...[
            GlassCard(color: white, child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.mark_chat_read_outlined, color: context.cs.primary), const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(s.t('tools.answer'), style: const TextStyle(fontWeight: FontWeight.w800)), Text(request['note'] as String, style: const TextStyle(height: 1.6))])),
            ])),
            const SizedBox(height: 12),
          ],
          if (service && delivery != null) GlassCard(color: white, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(s.t('tools.delivery'), style: context.tt.titleMedium), const SizedBox(height: 8),
            SelectableText(delivery, style: const TextStyle(height: 1.8, fontWeight: FontWeight.w600)), const SizedBox(height: 12),
            SoftButton(label: s.t('tools.copy'), height: 48, leading: const Icon(Icons.copy_rounded, size: 19), onPressed: () { Clipboard.setData(ClipboardData(text: delivery)); showToast(context, s.t('checkout.copied'), success: true); }),
          ])),
          if (!service && ok) ...[
            PrimaryButton(label: s.t('tools.download'), icon: Icons.download_rounded, loading: _busy == 'file', onPressed: _busy != null ? null : _download),
            const SizedBox(height: 10),
            SoftButton(label: s.t('tools.code'), leading: _busy == 'code' ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4)) : Icon(Icons.content_copy_rounded, size: 20, color: context.cs.primary), onPressed: _busy != null ? null : _code),
            Row(children: [
              Expanded(child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(s.t('tools.code_until'), style: TextStyle(color: context.pal.muted, fontSize: 12.5, height: 1.6)))),
              TextButton(onPressed: _busy != null ? null : () => _code(only: true), child: Text(s.t('tools.code_only'))),
            ]),
            SectionTitle(s.t('tools.how'), padding: const EdgeInsets.only(top: 14, bottom: 10)),
            GlassCard(color: white, child: Column(children: [
              for (var i = 1; i <= 3; i++) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(width: 28, height: 28, alignment: Alignment.center, decoration: BoxDecoration(color: context.cs.primary, shape: BoxShape.circle), child: Text('$i', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, height: 1.2))),
                const SizedBox(width: 12), Expanded(child: Text(s.t('tools.step$i'), style: const TextStyle(height: 1.65, fontWeight: FontWeight.w600))),
              ])),
            ])),
          ],
          if (seats > 1 && ok) ...[
            SectionTitle(s.t('tools.people'), padding: const EdgeInsets.only(top: 22, bottom: 10), trailing: Text('${members.length + 1} / $seats', textDirection: TextDirection.ltr, style: TextStyle(color: context.pal.muted, fontWeight: FontWeight.w800))),
            GlassCard(color: white, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final m in members) Padding(padding: const EdgeInsets.only(bottom: 12), child: Row(children: [
                Avatar(name: m['name'] as String? ?? '', size: 38), const SizedBox(width: 10),
                Expanded(child: Text(m['name'] as String? ?? '', style: const TextStyle(fontWeight: FontWeight.w700))),
                Text('${m['publicId']}', textDirection: TextDirection.ltr, style: TextStyle(color: context.pal.muted)),
              ])),
              if (members.length + 1 < seats) SoftButton(label: s.t('tools.add_person'), height: 48, leading: const Icon(Icons.person_add_alt_1_rounded, size: 20), onPressed: _person),
            ])),
          ],
          if (ok) ...[
            const SizedBox(height: 18),
            if (!service) Row(children: [Icon(Icons.gavel_rounded, size: 18, color: context.pal.muted), const SizedBox(width: 8), Expanded(child: Text(s.t('tools.rights'), style: TextStyle(color: context.pal.muted, fontSize: 12.5, height: 1.6)))]),
            Align(alignment: AlignmentDirectional.centerStart, child: TextButton.icon(
              onPressed: waiting ? null : () => _ask(false), icon: const Icon(Icons.phonelink_setup_rounded, size: 19), label: Text(s.t(waiting ? 'tools.waiting' : 'tools.ask_move')),
            )),
          ],
        ],
      )),
    );
  }
}
