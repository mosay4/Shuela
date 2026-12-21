// Farouq — the learning advisor. One private conversation per course the student joined, plus a
// general one (courses, prices, what suits them). Text, pictures and voice (speech to text).
// Disabled until the administration configures a model; locked during an exam.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shuela_ui/shuela_ui.dart';
import 'package:speech_to_text/speech_to_text.dart';
import '../core/app_state.dart';
import 'pages.dart';

const kGeneralChat = 'general';

/// Farouq's picture in a square with soft corners.
class FarouqAvatar extends StatelessWidget {
  const FarouqAvatar({super.key, this.photo, this.size = 48});
  final String? photo;
  final double size;
  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: size, height: size,
      decoration: BoxDecoration(gradient: LinearGradient(colors: [context.cs.primary, const Color(0xFF5A0000)], begin: Alignment.topLeft, end: Alignment.bottomRight)),
      child: Center(child: FlameLogo(height: size * 0.55, color: Colors.white)),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.3),
      child: photo == null ? fallback : Image.network(AppState.I.media(photo), width: size, height: size, fit: BoxFit.cover, gaplessPlayback: true, errorBuilder: (_, _, _) => fallback),
    );
  }
}

/// From the home button and the floating Farouq: general advice, and each active course beside it.
Future<void> openFarouqHome(BuildContext context) async {
  if (!AppState.I.signedIn) { showToast(context, context.t('auth.guest_gate_body')); await openTarget(context, 'open_login'); return; }
  await openFarouq(context, kGeneralChat);
}

Future<void> openFarouq(BuildContext context, String courseId) => showGlassSheet(context, builder: (ctx) => SizedBox(
  height: MediaQuery.sizeOf(context).height * 0.88,
  child: _FarouqHub(initial: courseId),
));

class _FarouqHub extends StatefulWidget {
  const _FarouqHub({required this.initial});
  final String initial;
  @override
  State<_FarouqHub> createState() => _FarouqHubState();
}

class _FarouqHubState extends State<_FarouqHub> {
  late String _id = widget.initial;
  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final s = context.s;
    final ids = [kGeneralChat, for (final x in ((app.home?['subscriptions'] as List?) ?? const []).cast<Map>()) if (x['state'] == 'active' && app.course(x['courseId'] as String) != null) x['courseId'] as String];
    return FarouqChat(
      key: ValueKey(_id),
      courseId: _id,
      header: ids.length < 2 ? null : Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: PillTabs<String>(items: ids, selected: _id, onSelect: (v) => setState(() => _id = v), label: (id) => id == kGeneralChat ? s.t('farouq.general') : s.pick(app.course(id)?['title'])),
      ),
    );
  }
}

class FarouqChat extends StatefulWidget {
  const FarouqChat({super.key, required this.courseId, this.lessonId, this.atSec, this.lessonTitle, this.prompt, this.onBackToMoment, this.header, this.onClose});
  final String courseId;
  /// `prompt` is sent by itself as soon as the chat opens («اشرح لي هذه النقطة»).
  final String? lessonId, lessonTitle, prompt;
  final int? atSec;
  final void Function(int sec)? onBackToMoment;
  final Widget? header;
  final VoidCallback? onClose;
  @override
  State<FarouqChat> createState() => _FarouqChatState();
}

class _FarouqChatState extends State<FarouqChat> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _tts = FlutterTts();
  final _speech = SpeechToText();
  List<Map<String, dynamic>> _items = [];
  Map<String, dynamic>? _status;
  String? _lock;
  bool _loading = true, _typing = false, _listening = false, _spoken = false, _picking = false;
  String? _speaking;
  Uint8List? _image;
  String _imageName = 'image.jpg';

  String get _base => '/api/v1/farouq/${widget.courseId}';

  @override
  void initState() {
    super.initState();
    _tts.setCompletionHandler(() { if (mounted) setState(() => _speaking = null); });
    _load();
  }

  @override
  void dispose() { _tts.stop(); _speech.cancel(); _input.dispose(); _scroll.dispose(); super.dispose(); }

  Future<void> _load() async {
    final api = AppState.I.api;
    try {
      final r = await Future.wait([api.get('$_base/status'), api.get('$_base/messages')]);
      if (!mounted) return;
      setState(() {
        _status = (r[0] as Map).cast<String, dynamic>();
        _items = ((r[1]['items'] as List?) ?? const []).map((e) => (e as Map).cast<String, dynamic>()).toList();
        _lock = (r[1]['lock'] ?? r[0]['lock']) as String?;
        _loading = false;
      });
      _toEnd();
      if (widget.prompt != null && _canType) { _input.text = widget.prompt!; _send(); }
    } catch (e) {
      if (mounted) { setState(() => _loading = false); showError(context, e); }
    }
  }

  bool get _canType => _status?['enabled'] == true && _lock == null;

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) { if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 350), curve: Curves.easeOutCubic); });

  Future<void> _send() async {
    final text = _input.text.trim();
    final image = _image;
    if ((text.isEmpty && image == null) || _typing) return;
    if (_listening) await _speech.stop();
    final voice = _spoken;
    final ctx = widget.lessonId != null ? {'lessonId': widget.lessonId, 'second': widget.atSec ?? 0} : null;
    final local = <String, dynamic>{'id': 'local', 'role': 'user', 'content': text, 'kind': image != null ? 'image' : voice ? 'voice' : 'text', 'bytes': image, 'context': ctx, 'createdAt': AppState.I.now};
    setState(() { _items.add(local); _typing = true; _listening = false; _spoken = false; _image = null; _input.clear(); });
    Sounds.play(Tone.send, volume: 0.5);
    _toEnd();
    try {
      String? file;
      if (image != null) file = (await AppState.I.api.upload('$_base/attachments', image, _imageName))['fileId'] as String;
      final r = await AppState.I.api.post('$_base/messages', {'text': text, 'kind': local['kind'], 'attachmentFile': ?file, 'context': ?ctx});
      if (!mounted) return;
      local['id'] = r['userMessageId'];
      setState(() { _items.add((r['message'] as Map).cast<String, dynamic>()); _typing = false; });
      Sounds.play(Tone.receive, volume: 0.55);
      _toEnd();
    } catch (e) {
      if (!mounted) return;
      setState(() { _typing = false; _items.remove(local); _input.text = text; _image = image; _spoken = voice; });
      if (e is ApiException && e.code == 'farouq_limit') { showToast(context, context.t('farouq.limit_reached')); } else { showError(context, e); }
    }
  }

  Future<void> _pick(ImageSource source) async {
    if (_picking) return;
    _picking = true;
    try {
      final x = await ImagePicker().pickImage(source: source, imageQuality: 82, maxWidth: 1600, maxHeight: 1600);
      if (x == null) return;
      final b = await x.readAsBytes();
      if (mounted) setState(() { _image = b; _imageName = x.name; });
    } catch (_) {
      if (mounted) showToast(context, context.t('common.error'));
    } finally { _picking = false; }
  }

  /// Speech becomes text in the box, so the student sees what will be sent and can fix it first.
  Future<void> _mic() async {
    if (_listening) { await _speech.stop(); if (mounted) setState(() => _listening = false); return; }
    final s = context.s;
    await _tts.stop();
    bool ok;
    try {
      ok = await _speech.initialize(
        onStatus: (st) { if (mounted && _listening && (st == 'done' || st == 'notListening')) setState(() => _listening = false); },
        onError: (_) { if (mounted) setState(() => _listening = false); },
      );
    } catch (_) { ok = false; }
    if (!mounted) return;
    if (!ok) { showToast(context, s.t('farouq.mic_unavailable'), icon: Icons.mic_off_rounded); return; }
    final before = _input.text.trim();
    setState(() { _speaking = null; _listening = true; });
    String? locale;
    try {
      final all = await _speech.locales();
      final want = s.ar ? 'ar' : 'en';
      final sys = await _speech.systemLocale();
      locale = sys != null && sys.localeId.startsWith(want) ? sys.localeId : all.where((l) => l.localeId.startsWith(want)).map((l) => l.localeId).firstOrNull;
    } catch (_) {}
    try {
      await _speech.listen(
        listenOptions: SpeechListenOptions(localeId: locale, partialResults: true, cancelOnError: true, listenMode: ListenMode.dictation, listenFor: const Duration(seconds: 60), pauseFor: const Duration(seconds: 4)),
        onResult: (r) {
          if (!mounted || r.recognizedWords.isEmpty) return;
          setState(() {
            _spoken = true;
            _input.text = [if (before.isNotEmpty) before, r.recognizedWords].join(' ');
            _input.selection = TextSelection.collapsed(offset: _input.text.length);
          });
        },
      );
    } catch (_) { if (mounted) { setState(() => _listening = false); showToast(context, s.t('farouq.mic_unavailable'), icon: Icons.mic_off_rounded); } }
  }

  Future<void> _read(Map<String, dynamic> m) async {
    final id = m['id'] as String;
    await _tts.stop();
    if (_speaking == id) { setState(() => _speaking = null); return; }
    setState(() => _speaking = id);
    final text = (m['content'] as String).replaceAll(RegExp(r'[*#`_>]'), '');
    await _tts.setLanguage(RegExp(r'[\u0600-\u06FF]').hasMatch(text) ? 'ar' : 'en-US');
    await _tts.speak(text);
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
        await Clipboard.setData(ClipboardData(text: (m['content'] as String?) ?? ''));
        if (mounted) showToast(context, s.t('checkout.copied'), success: true);
      case 'read':
        if (_speaking != m['id']) await _read(m);
      case 'pin':
        final to = m['pinned'] != true;
        setState(() => m['pinned'] = to);
        try { await AppState.I.api.post('$_base/messages/${m['id']}/pin', {'pinned': to}); } catch (e) { if (mounted) { setState(() => m['pinned'] = !to); showError(context, e); } }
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
      await AppState.I.api.delete('$_base/${memory ? 'memory' : 'messages'}');
      if (!mounted) return;
      if (!memory) setState(() => _items.clear());
      showToast(context, memory ? s.t('farouq.memory_deleted') : s.t('farouq.history_deleted'), success: true);
    } catch (e) { if (mounted) showError(context, e); }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final enabled = _status?['enabled'] == true;
    final general = widget.courseId == kGeneralChat;
    final lockMsg = switch (_lock) { 'exam_in_progress' => s.t('farouq.locked_exam'), 'expired' || 'not_subscribed' => s.t('farouq.locked_expired'), _ => null };
    final pinned = _items.where((m) => m['pinned'] == true).toList();
    return Column(children: [
      Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(18, 10, 10, 8),
        child: Row(children: [
          FarouqAvatar(photo: _status?['photo'] as String? ?? AppState.I.catalog['farouqPhoto'] as String?, size: 48),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.t('farouq.title'), style: context.tt.titleMedium?.copyWith(fontSize: 18, fontWeight: FontWeight.w800, height: 1.3)),
            AnimatedSwitcher(duration: const Duration(milliseconds: 250), child: Text(_typing ? s.t('farouq.typing') : s.t('farouq.subtitle'), key: ValueKey(_typing), style: TextStyle(color: _typing ? context.cs.primary : context.pal.muted, fontSize: 13, fontWeight: FontWeight.w600))),
          ])),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_horiz_rounded),
            onSelected: (v) => _wipe(v == 'memory'),
            itemBuilder: (_) => [PopupMenuItem(value: 'memory', child: Text(s.t('farouq.delete_memory'))), PopupMenuItem(value: 'history', child: Text(s.t('farouq.delete_history')))],
          ),
          if (widget.onClose != null) IconButton(tooltip: s.t('common.close'), onPressed: widget.onClose, icon: const Icon(Icons.close_rounded)),
        ]),
      ),
      ?widget.header,
      if (widget.lessonId != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Pressable(
            onTap: widget.onBackToMoment == null ? null : () => widget.onBackToMoment!(widget.atSec ?? 0),
            semanticLabel: s.t('farouq.back_to_moment'),
            radius: 14,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(color: context.cs.primary.withValues(alpha: context.isDark ? 0.22 : 0.07), borderRadius: BorderRadius.circular(14)),
              child: Row(children: [
                Expanded(child: Text(widget.lessonTitle ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5))),
                const SizedBox(width: 10),
                Text(clock(widget.atSec ?? 0), style: TextStyle(color: context.cs.primary, fontWeight: FontWeight.w800, fontFeatures: const [FontFeature.tabularFigures()])),
                const SizedBox(width: 4),
                Icon(Icons.play_arrow_rounded, color: context.cs.primary, size: 20),
              ]),
            ),
          ),
        ),
      if (pinned.isNotEmpty)
        SizedBox(height: 44, child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.fromLTRB(16, 2, 16, 4), children: [
          for (final p in pinned) Padding(padding: const EdgeInsetsDirectional.only(end: 8), child: ActionChip(avatar: const Icon(Icons.push_pin_rounded, size: 16), label: Text(((p['content'] as String?) ?? '').split('\n').first, maxLines: 1, overflow: TextOverflow.ellipsis), onPressed: () => _menu(p))),
        ])),
      Expanded(
        child: _loading
            ? const Center(child: LoadingDots())
            : !enabled
                ? SingleChildScrollView(child: StateView(kind: StateKind.locked, message: s.t('farouq.disabled')))
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                    itemCount: _items.length + (_typing ? 1 : 0) + (_items.isEmpty ? 1 : 0),
                    itemBuilder: (context, i) {
                      if (_items.isEmpty && i == 0) return Padding(padding: const EdgeInsets.fromLTRB(20, 26, 20, 0), child: Text(general ? s.t('farouq.general_hello') : s.t('farouq.course_hello'), textAlign: TextAlign.center, style: TextStyle(color: context.pal.muted, height: 1.7)));
                      final idx = _items.isEmpty ? i - 1 : i;
                      if (idx >= _items.length) return const _TypingBubble();
                      final m = _items[idx];
                      return Reveal(key: ValueKey(m['id']), offset: 10, durationMs: 320, child: _Bubble(m: m, speaking: _speaking == m['id'], onListen: () => _read(m), onLongPress: () => _menu(m)));
                    },
                  ),
      ),
      if (lockMsg != null && enabled) Padding(padding: const EdgeInsets.fromLTRB(18, 0, 18, 8), child: Text(lockMsg, textAlign: TextAlign.center, style: TextStyle(color: context.pal.notice, fontWeight: FontWeight.w700))),
      _composer(context),
    ]);
  }

  Widget _composer(BuildContext context) {
    final s = context.s;
    final on = _canType;
    Widget tool(IconData i, String tip, VoidCallback f, {bool hot = false}) => IconButton(
          tooltip: tip, visualDensity: VisualDensity.compact, constraints: const BoxConstraints(minWidth: 40, minHeight: 44), padding: EdgeInsets.zero,
          onPressed: on ? f : null, icon: Icon(i, size: 23, color: hot ? context.cs.primary : on ? context.pal.muted : null));
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (_listening) Padding(padding: const EdgeInsets.fromLTRB(8, 0, 8, 8), child: Row(children: [Icon(Icons.graphic_eq_rounded, color: context.cs.primary, size: 20), const SizedBox(width: 8), Text(s.t('farouq.listening'), style: TextStyle(color: context.cs.primary, fontWeight: FontWeight.w700))])),
        if (_image != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Stack(clipBehavior: Clip.none, children: [
              ClipRRect(borderRadius: BorderRadius.circular(14), child: Image.memory(_image!, width: 84, height: 84, fit: BoxFit.cover)),
              PositionedDirectional(top: -6, end: -6, child: GestureDetector(onTap: () => setState(() => _image = null), child: Container(width: 26, height: 26, decoration: const BoxDecoration(color: Colors.black87, shape: BoxShape.circle), child: const Icon(Icons.close_rounded, color: Colors.white, size: 16)))),
            ]),
          ),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(
            child: Container(
              padding: const EdgeInsetsDirectional.only(start: 16, end: 4),
              decoration: BoxDecoration(color: context.isDark ? const Color(0xFF1C1C21) : Colors.white, borderRadius: BorderRadius.circular(26), border: Border.all(color: _listening ? context.cs.primary : context.pal.border)),
              child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Expanded(child: TextField(
                  controller: _input,
                  enabled: on,
                  minLines: 1, maxLines: 4,
                  maxLength: (AppState.I.rules['farouq.maxChars'] as int?) ?? 2000,
                  style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600),
                  onChanged: (v) { if (v.trim().isEmpty) _spoken = false; },
                  decoration: InputDecoration(hintText: '${s.t('farouq.input')}…', counterText: '', filled: false, isDense: true, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, disabledBorder: InputBorder.none, contentPadding: const EdgeInsets.symmetric(vertical: 15)),
                )),
                tool(Icons.image_outlined, s.t('farouq.photo'), () => _pick(ImageSource.gallery)),
                tool(Icons.photo_camera_outlined, s.t('farouq.camera'), () => _pick(ImageSource.camera)),
                tool(_listening ? Icons.stop_circle_rounded : Icons.mic_none_rounded, s.t('farouq.mic'), _mic, hot: _listening),
              ]),
            ),
          ),
          const SizedBox(width: 8),
          Pressable(
            onTap: on && !_typing ? _send : null,
            radius: 26,
            semanticLabel: s.t('common.send'),
            child: AnimatedContainer(duration: const Duration(milliseconds: 200), width: 50, height: 50, decoration: BoxDecoration(color: context.cs.primary.withValues(alpha: on && !_typing ? 1 : 0.35), shape: BoxShape.circle), child: const Icon(Icons.send_rounded, color: Colors.white, size: 22)),
          ),
        ]),
      ]),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.m, required this.speaking, required this.onLongPress, required this.onListen});
  final Map<String, dynamic> m;
  final bool speaking;
  final VoidCallback onLongPress, onListen;
  @override
  Widget build(BuildContext context) {
    final app = AppState.I;
    final s = context.s;
    final mine = m['role'] == 'user';
    final red = context.cs.primary;
    final fg = mine ? Colors.white : context.cs.onSurface;
    final sec = (m['context'] as Map?)?['second'] as num?;
    final text = m['content'] as String? ?? '';
    final file = m['attachmentFile'] as String?;
    final bytes = m['bytes'] as Uint8List?;
    ImageProvider? pic;
    if (bytes != null) { pic = MemoryImage(bytes); } else if (file != null) { pic = NetworkImage(app.privateFile(file), headers: app.authHeaders); }
    return Align(
      // Sent messages at the start (right in Arabic), Farouq's at the end — as in the approved board.
      alignment: mine ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
      child: GestureDetector(
        onLongPress: () { HapticFeedback.mediumImpact(); onLongPress(); },
        child: Container(
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * (mine ? 0.76 : 0.86)),
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: BoxDecoration(
            color: mine ? red : (context.isDark ? const Color(0xFF1C1C21) : Colors.white),
            border: mine ? null : Border.all(color: speaking ? red : context.pal.border),
            borderRadius: BorderRadiusDirectional.only(topStart: Radius.circular(mine ? 5 : 20), topEnd: Radius.circular(mine ? 20 : 5), bottomStart: const Radius.circular(20), bottomEnd: const Radius.circular(20)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            if (pic != null)
              Padding(
                padding: EdgeInsets.only(bottom: text.isEmpty ? 0 : 8),
                child: GestureDetector(
                  onTap: () => showDialog<void>(context: context, builder: (ctx) => GestureDetector(onTap: () => Navigator.pop(ctx), child: InteractiveViewer(child: Center(child: Image(image: pic!))))),
                  child: ClipRRect(borderRadius: BorderRadius.circular(14), child: Image(image: pic, width: 210, height: 160, fit: BoxFit.cover, errorBuilder: (_, _, _) => Container(width: 210, height: 90, color: Colors.black12, child: Icon(Icons.image_not_supported_outlined, color: fg)))),
                ),
              ),
            if (mine && (sec != null || m['kind'] == 'voice'))
              Padding(padding: const EdgeInsets.only(bottom: 2), child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (m['kind'] == 'voice') ...[const Icon(Icons.mic_rounded, size: 15, color: Colors.white70), const SizedBox(width: 4), Text(s.t('farouq.voice_note'), style: const TextStyle(fontSize: 12, color: Colors.white70, fontWeight: FontWeight.w700)), if (sec != null) const SizedBox(width: 10)],
                if (sec != null) Text(clock(sec.toInt()), style: const TextStyle(fontSize: 12, color: Colors.white70, fontWeight: FontWeight.w700)),
              ])),
            if (text.isNotEmpty) Text(text, style: TextStyle(color: fg, height: 1.7, fontSize: 15)),
            if (!mine)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: InkWell(
                  onTap: onListen,
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(speaking ? Icons.stop_circle_outlined : Icons.volume_up_rounded, size: 18, color: red),
                    const SizedBox(width: 6),
                    Text(speaking ? s.t('farouq.stop') : s.t('farouq.listen'), style: TextStyle(color: red, fontWeight: FontWeight.w800, fontSize: 13)),
                  ])),
                ),
              ),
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
        alignment: AlignmentDirectional.centerEnd,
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
