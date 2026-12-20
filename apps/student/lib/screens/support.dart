// Support chat with the administration (text + image). Guests (e.g. a blocked device) get a
// limited thread identified by a private token kept on this device.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/app_state.dart';

class SupportScreen extends StatefulWidget {
  const SupportScreen({super.key});
  @override
  State<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends State<SupportScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final _gName = TextEditingController(), _gContact = TextEditingController();
  List<Map> _msgs = [];
  bool _loading = true, _sending = false;
  String? _guestToken;
  Timer? _poll;

  bool get _guest => !AppState.I.signedIn;

  @override
  void initState() {
    super.initState();
    _guestToken = AppState.I.prefs.getString('guestSupport');
    _load();
    _poll = Timer.periodic(const Duration(seconds: 12), (_) => _load(silent: true));
  }

  @override
  void dispose() { _poll?.cancel(); super.dispose(); }

  Future<void> _load({bool silent = false}) async {
    final api = AppState.I.api;
    try {
      dynamic r;
      if (_guest) {
        if (_guestToken == null) { setState(() => _loading = false); return; }
        r = await Api(baseUrl: api.baseUrl, token: () async => null, lang: api.lang, extraHeaders: {'x-guest-token': _guestToken!}).get('/api/v1/support/guest');
      } else {
        r = await api.get('/api/v1/support');
      }
      final msgs = ((r['messages'] as List?) ?? const []).cast<Map>();
      if (!mounted) return;
      final grew = msgs.length > _msgs.length;
      if (grew && silent && msgs.isNotEmpty && msgs.last['sender'] != 'user') Sounds.play(Tone.receive, volume: 0.45);
      setState(() { _msgs = msgs; _loading = false; });
      if (grew) _toEnd();
    } catch (e) {
      if (e is ApiException && e.status == 404 && _guest) { AppState.I.prefs.remove('guestSupport'); _guestToken = null; }
      if (mounted) setState(() => _loading = false);
    }
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) { if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 300), curve: Curves.easeOut); });

  Future<void> _send() async {
    final t = _input.text.trim();
    if (t.isEmpty || _sending) return;
    setState(() => _sending = true);
    final api = AppState.I.api;
    try {
      if (_guest) {
        if (_guestToken == null) {
          if (_gName.text.trim().isEmpty || _gContact.text.trim().isEmpty) { showToast(context, context.t('support.guest_contact')); setState(() => _sending = false); return; }
          final r = await api.post('/api/v1/support/guest', {'name': _gName.text.trim(), 'contact': _gContact.text.trim(), 'text': t});
          _guestToken = r['guestToken'] as String;
          await AppState.I.prefs.setString('guestSupport', _guestToken!);
        } else {
          await Api(baseUrl: api.baseUrl, token: () async => null, lang: api.lang, extraHeaders: {'x-guest-token': _guestToken!}).post('/api/v1/support/guest/messages', {'text': t});
        }
      } else {
        await api.post('/api/v1/support', {'text': t});
      }
      _input.clear();
      Sounds.play(Tone.send, volume: 0.4);
      await _load();
    } catch (e) { if (mounted) showError(context, e); } finally { if (mounted) setState(() => _sending = false); }
  }

  Future<void> _image() async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85, maxWidth: 2000);
    if (x == null) return;
    setState(() => _sending = true);
    try {
      await AppState.I.api.upload('/api/v1/support', await x.readAsBytes(), x.name);
      Sounds.play(Tone.send, volume: 0.4);
      await _load();
    } catch (e) { if (mounted) showError(context, e); } finally { if (mounted) setState(() => _sending = false); }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return Scaffold(
      appBar: ShuelaTopBar(title: s.t('support.title')),
      body: Column(children: [
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  children: [
                    Center(child: Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: Column(children: [
                      Container(width: 70, height: 70, decoration: BoxDecoration(shape: BoxShape.circle, color: context.cs.primary.withValues(alpha: 0.1)), child: Icon(Icons.support_agent_rounded, size: 34, color: context.cs.primary)),
                      const SizedBox(height: 10),
                      Text(s.t('support.empty'), style: context.tt.titleMedium),
                    ]))),
                    if (_guest && _guestToken == null) ...[
                      ShuelaField(controller: _gName, hint: s.t('support.guest_name'), icon: Icons.person_outline_rounded),
                      const SizedBox(height: 10),
                      ShuelaField(controller: _gContact, hint: s.t('support.guest_contact'), icon: Icons.alternate_email_rounded, textDirection: TextDirection.ltr),
                      const SizedBox(height: 10),
                    ],
                    for (final m in _msgs) Reveal(key: ValueKey(m['id']), offset: 8, durationMs: 300, child: _SupportBubble(m: m)),
                  ],
                ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              if (!_guest) IconButton(onPressed: _sending ? null : _image, icon: const Icon(Icons.image_outlined)),
              Expanded(child: ShuelaField(controller: _input, hint: s.t('support.input'), maxLines: 4, maxLength: 2000)),
              const SizedBox(width: 8),
              Pressable(onTap: _sending ? null : _send, child: Container(width: 52, height: 52, decoration: BoxDecoration(color: context.cs.primary, shape: BoxShape.circle), child: _sending ? const Padding(padding: EdgeInsets.all(15), child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Icon(Icons.send_rounded, color: Colors.white, textDirection: Directionality.of(context)))),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _SupportBubble extends StatelessWidget {
  const _SupportBubble({required this.m});
  final Map m;
  @override
  Widget build(BuildContext context) {
    final mine = m['sender'] == 'user';
    final app = AppState.I;
    return Align(
      alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: mine ? context.cs.primary : context.pal.card, borderRadius: BorderRadius.circular(16), border: mine ? null : Border.all(color: context.pal.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          if (m['imageFile'] != null) ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.network(app.privateFile(m['imageFile'] as String), headers: app.authHeaders, width: 220, fit: BoxFit.cover, errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined))),
          if ((m['body'] as String?)?.isNotEmpty == true) SelectableText(m['body'] as String, style: TextStyle(color: mine ? Colors.white : null, height: 1.6)),
          const SizedBox(height: 4),
          Text(date(m['createdAt'] as int, ar: true, time: true), style: TextStyle(fontSize: 11, color: mine ? Colors.white70 : context.pal.muted)),
        ]),
      ),
    );
  }
}
