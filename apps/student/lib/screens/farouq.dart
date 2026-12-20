// Farouq — the per-course AI learning advisor. Conversation, memory and limits are isolated per
// (student, course). Disabled until the administration configures a model; locked during an exam.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/app_state.dart';
import 'shell.dart';

class FarouqAvatar extends StatelessWidget {
  const FarouqAvatar({super.key, this.photo, this.size = 48});
  final String? photo;
  final double size;
  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: size, height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [context.cs.primary, const Color(0xFF5A0000)], begin: Alignment.topLeft, end: Alignment.bottomRight)),
      child: Center(child: FlameLogo(height: size * 0.55, color: Colors.white)),
    );
    if (photo == null) return fallback;
    return ClipOval(child: Image.network(AppState.I.media(photo), width: size, height: size, fit: BoxFit.cover, errorBuilder: (_, _, _) => fallback));
  }
}

/// From the home card: pick one of the student's active courses (Farouq is per course).
Future<void> openFarouqPicker(BuildContext context) async {
  final app = AppState.I;
  final s = context.s;
  if (!app.signedIn) { showToast(context, s.t('home.login_needed')); return; }
  final subs = ((app.home?['subscriptions'] as List?) ?? const []).cast<Map>().where((x) => x['state'] == 'active').toList();
  if (subs.isEmpty) {
    showToast(context, s.t('home.farouq_need_sub'));
    ShellController.of(context)?.selectTab(0);
    return;
  }
  if (subs.length == 1) { await openFarouq(context, subs.first['courseId'] as String); return; }
  final id = await showGlassSheet<String>(context, builder: (ctx) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(s.t('home.choose_course'), style: ctx.tt.titleLarge, textAlign: TextAlign.center),
      const SizedBox(height: 14),
      for (final x in subs) Padding(padding: const EdgeInsets.only(bottom: 8), child: GlassCard(onTap: () => Navigator.pop(ctx, x['courseId']), child: Row(children: [const Icon(Icons.play_circle_outline_rounded), const SizedBox(width: 12), Expanded(child: Text(s.pick(app.course(x['courseId'] as String)?['title']), style: ctx.tt.titleMedium))]))),
    ]),
  ));
  if (id != null && context.mounted) await openFarouq(context, id);
}

Future<void> openFarouq(BuildContext context, String courseId, {String? lessonId, int? atSec, String? lessonTitle, String? prompt, void Function(int sec)? onBackToMoment}) {
  return showGlassSheet(context, builder: (_) => SizedBox(
    height: MediaQuery.sizeOf(context).height * 0.86,
    child: FarouqChat(courseId: courseId, lessonId: lessonId, atSec: atSec, lessonTitle: lessonTitle, prompt: prompt, onBackToMoment: onBackToMoment),
  ));
}

class FarouqChat extends StatefulWidget {
  const FarouqChat({super.key, required this.courseId, this.lessonId, this.atSec, this.lessonTitle, this.prompt, this.onBackToMoment});
  final String courseId;
  final String? lessonId, lessonTitle, prompt;
  final int? atSec;
  final void Function(int sec)? onBackToMoment;
  @override
  State<FarouqChat> createState() => _FarouqChatState();
}

class _FarouqChatState extends State<FarouqChat> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _tts = FlutterTts();
  List<Map<String, dynamic>> _items = [];
  Map<String, dynamic>? _status;
  String? _lock;
  bool _loading = true, _typing = false;
  String? _speaking;

  @override
  void initState() {
    super.initState();
    if (widget.prompt != null) _input.text = widget.prompt!;
    _load();
  }

  @override
  void dispose() { _tts.stop(); super.dispose(); }

  Future<void> _load() async {
    final api = AppState.I.api;
    try {
      final r = await Future.wait([api.get('/api/v1/farouq/${widget.courseId}/status'), api.get('/api/v1/farouq/${widget.courseId}/messages')]);
      if (!mounted) return;
      setState(() {
        _status = (r[0] as Map).cast<String, dynamic>();
        _items = ((r[1]['items'] as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();
        _lock = (r[1]['lock'] ?? r[0]['lock']) as String?;
        _loading = false;
      });
      _toEnd();
    } catch (e) {
      if (mounted) { setState(() => _loading = false); showError(context, e); }
    }
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) { if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic); });

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _typing) return;
    final ctx = widget.lessonId != null ? {'lessonId': widget.lessonId, 'second': widget.atSec ?? 0} : null;
    final local = {'id': 'local', 'role': 'user', 'content': text, 'context': ctx, 'createdAt': AppState.I.now};
    setState(() { _items.add(local); _typing = true; _input.clear(); });
    Sounds.play(Tone.send, volume: 0.4);
    _toEnd();
    try {
      final r = await AppState.I.api.post('/api/v1/farouq/${widget.courseId}/messages', {'text': text, 'context': ?ctx});
      if (!mounted) return;
      local['id'] = r['userMessageId'];
      setState(() { _items.add((r['message'] as Map).cast<String, dynamic>()); _typing = false; });
      Sounds.play(Tone.receive, volume: 0.45);
      _toEnd();
    } catch (e) {
      if (!mounted) return;
      setState(() { _typing = false; _items.remove(local); _input.text = text; });
      if (e is ApiException && e.code == 'farouq_limit') { showToast(context, context.t('farouq.limit_reached')); } else { showError(context, e); }
    }
  }

  Future<void> _menu(Map<String, dynamic> m) async {
    final s = context.s;
    final mine = m['role'] == 'user';
    final act = await showGlassSheet<String>(context, builder: (ctx) => Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(leading: const Icon(Icons.copy_rounded), title: Text(s.t('farouq.copy')), onTap: () => Navigator.pop(ctx, 'copy')),
        if (!mine) ListTile(leading: const Icon(Icons.volume_up_rounded), title: Text(s.t('farouq.read_aloud')), onTap: () => Navigator.pop(ctx, 'read')),
        if (m['id'] != 'local') ListTile(leading: Icon(m['pinned'] == true ? Icons.push_pin_outlined : Icons.push_pin_rounded), title: Text(m['pinned'] == true ? s.t('farouq.unpin') : s.t('farouq.pin')), onTap: () => Navigator.pop(ctx, 'pin')),
        ListTile(leading: const Icon(Icons.reply_rounded), title: Text(s.t('farouq.reply')), onTap: () => Navigator.pop(ctx, 'reply')),
      ]),
    ));
    if (!mounted || act == null) return;
    switch (act) {
      case 'copy':
        await Clipboard.setData(ClipboardData(text: m['content'] as String));
        if (mounted) showToast(context, s.t('checkout.copied'), success: true);
      case 'read':
        setState(() => _speaking = m['id'] as String);
        await _tts.setLanguage(s.ar ? 'ar' : 'en-US');
        _tts.setCompletionHandler(() { if (mounted) setState(() => _speaking = null); });
        await _tts.speak(m['content'] as String);
      case 'pin':
        final to = m['pinned'] != true;
        setState(() => m['pinned'] = to);
        try { await AppState.I.api.post('/api/v1/farouq/${widget.courseId}/messages/${m['id']}/pin', {'pinned': to}); } catch (e) { if (mounted) { setState(() => m['pinned'] = !to); showError(context, e); } }
      case 'reply':
        final quote = (m['content'] as String).split('\n').first;
        _input.text = '«${quote.length > 80 ? '${quote.substring(0, 80)}…' : quote}»\n';
        _input.selection = TextSelection.collapsed(offset: _input.text.length);
    }
  }

  Future<void> _wipe(bool memory) async {
    final s = context.s;
    final ok = await confirmDialog(context, title: memory ? s.t('farouq.delete_memory') : s.t('farouq.delete_history'), message: memory ? s.t('farouq.memory_explain') : s.t('farouq.history_explain'), confirm: s.t('common.delete'), cancel: s.t('common.cancel'), destructive: true);
    if (!ok) return;
    try {
      await AppState.I.api.delete('/api/v1/farouq/${widget.courseId}/${memory ? 'memory' : 'messages'}');
      if (!mounted) return;
      if (!memory) setState(() => _items.clear());
      showToast(context, memory ? s.t('farouq.memory_deleted') : s.t('farouq.history_deleted'), success: true);
    } catch (e) { if (mounted) showError(context, e); }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final enabled = _status?['enabled'] == true;
    final lockMsg = switch (_lock) { 'exam_in_progress' => s.t('farouq.locked_exam'), 'expired' || 'not_subscribed' => s.t('farouq.locked_expired'), _ => null };
    final pinned = _items.where((m) => m['pinned'] == true).toList();
    final canType = enabled && lockMsg == null;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 12, 8, 8),
        child: Row(children: [
          FarouqAvatar(photo: _status?['photo'] as String?, size: 46),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.t('farouq.title'), style: context.tt.titleLarge),
            AnimatedSwitcher(duration: const Duration(milliseconds: 250), child: Text(_typing ? s.t('farouq.typing') : s.t('farouq.subtitle'), key: ValueKey(_typing), style: TextStyle(color: _typing ? context.cs.primary : context.pal.muted, fontSize: 13, fontWeight: FontWeight.w600))),
          ])),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert_rounded),
            onSelected: (v) => _wipe(v == 'memory'),
            itemBuilder: (_) => [PopupMenuItem(value: 'memory', child: Text(s.t('farouq.delete_memory'))), PopupMenuItem(value: 'history', child: Text(s.t('farouq.delete_history')))],
          ),
        ]),
      ),
      if (widget.lessonId != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: GlassCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(children: [
              Icon(Icons.play_circle_outline_rounded, color: context.cs.primary, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text('${widget.lessonTitle ?? ''} • ${clock(widget.atSec ?? 0)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
              if (widget.onBackToMoment != null) TextButton(onPressed: () { Navigator.pop(context); widget.onBackToMoment!(widget.atSec ?? 0); }, child: Text(s.t('farouq.back_to_moment'))),
            ]),
          ),
        ),
      if (pinned.isNotEmpty)
        SizedBox(height: 44, child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(18, 8, 18, 0), children: [
          for (final p in pinned) Padding(padding: const EdgeInsetsDirectional.only(end: 8), child: ActionChip(avatar: const Icon(Icons.push_pin_rounded, size: 16), label: Text((p['content'] as String).split('\n').first, maxLines: 1, overflow: TextOverflow.ellipsis), onPressed: () => _menu(p))),
        ])),
      Expanded(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : !enabled
                ? StateView(kind: StateKind.locked, message: s.t('farouq.disabled'))
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    itemCount: _items.length + (_typing ? 1 : 0) + (_items.isEmpty ? 1 : 0),
                    itemBuilder: (context, i) {
                      if (_items.isEmpty && i == 0) return Padding(padding: const EdgeInsets.only(top: 30), child: Text(s.ar ? 'اسألني عن أي جزء من الدورة، وسأشرحه لك بأسلوب بسيط ومن محتوى الدروس نفسها.' : 'Ask me about any part of the course and I will explain it from the lessons themselves.', textAlign: TextAlign.center, style: TextStyle(color: context.pal.muted, height: 1.7)));
                      final idx = _items.isEmpty ? i - 1 : i;
                      if (idx >= _items.length) return const _TypingBubble();
                      final m = _items[idx];
                      return Reveal(key: ValueKey(m['id']), offset: 10, durationMs: 320, child: _Bubble(m: m, speaking: _speaking == m['id'], onLongPress: () => _menu(m)));
                    },
                  ),
      ),
      if (lockMsg != null && enabled) Padding(padding: const EdgeInsets.fromLTRB(18, 0, 18, 8), child: Text(lockMsg, textAlign: TextAlign.center, style: TextStyle(color: context.pal.notice, fontWeight: FontWeight.w700))),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(child: ShuelaField(controller: _input, hint: s.t('farouq.input'), maxLines: 5, enabled: canType, maxLength: (AppState.I.rules['farouq.maxChars'] as int?) ?? 2000)),
          const SizedBox(width: 8),
          Pressable(onTap: canType ? _send : null, child: AnimatedContainer(duration: const Duration(milliseconds: 200), width: 54, height: 54, decoration: BoxDecoration(color: canType ? context.cs.primary : context.cs.primary.withValues(alpha: 0.3), shape: BoxShape.circle), child: Icon(Icons.send_rounded, color: Colors.white, textDirection: Directionality.of(context)))),
        ]),
      ),
    ]);
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.m, required this.speaking, required this.onLongPress});
  final Map<String, dynamic> m;
  final bool speaking;
  final VoidCallback onLongPress;
  @override
  Widget build(BuildContext context) {
    final mine = m['role'] == 'user';
    final red = context.cs.primary;
    final ctx = m['context'] as Map?;
    return Align(
      alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: GestureDetector(
        onLongPress: () { HapticFeedback.mediumImpact(); onLongPress(); },
        child: Container(
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.8),
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: BoxDecoration(
            color: mine ? red : context.pal.card,
            border: mine ? null : Border.all(color: speaking ? red : context.pal.border),
            borderRadius: BorderRadiusDirectional.only(topStart: const Radius.circular(18), topEnd: const Radius.circular(18), bottomStart: Radius.circular(mine ? 18 : 4), bottomEnd: Radius.circular(mine ? 4 : 18)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            if (ctx?['second'] != null) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('⏱ ${clock((ctx!['second'] as num).toInt())}', style: TextStyle(fontSize: 12, color: mine ? Colors.white70 : context.pal.muted, fontWeight: FontWeight.w700))),
            SelectableText(m['content'] as String? ?? '', style: TextStyle(color: mine ? Colors.white : context.cs.onSurface, height: 1.65, fontSize: 15)),
            if (m['pinned'] == true) Padding(padding: const EdgeInsets.only(top: 4), child: Icon(Icons.push_pin_rounded, size: 14, color: mine ? Colors.white70 : red)),
          ]),
        ),
      ),
    );
  }
}

class _TypingBubble extends StatefulWidget {
  const _TypingBubble();
  @override
  State<_TypingBubble> createState() => _TypingBubbleState();
}

class _TypingBubbleState extends State<_TypingBubble> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat();
  @override
  void dispose() { _c.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Align(
        alignment: AlignmentDirectional.centerStart,
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: BoxDecoration(color: context.pal.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: context.pal.border)),
          child: AnimatedBuilder(animation: _c, builder: (_, _) => Row(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < 3; i++) Container(
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: 8, height: 8,
              decoration: BoxDecoration(shape: BoxShape.circle, color: context.cs.primary.withValues(alpha: 0.3 + 0.7 * (((_c.value * 3 - i) % 3) < 1 ? 1 - ((_c.value * 3 - i) % 1) : 0))),
            ),
          ])),
        ),
      );
}
