// Secure lesson player. Short-lived stream links are renewed in place before they expire; watched
// ranges are measured on-device and synced (the server merges and budgets them against wall-clock).
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shuela_ui/shuela_ui.dart';
import 'package:video_player/video_player.dart';
import '../core/app_state.dart';
import '../core/native.dart';
import 'farouq.dart';

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key, required this.courseId, required this.lessons, required this.startLessonId});
  final String courseId;
  final List<Map> lessons;
  final String startLessonId;
  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> with WidgetsBindingObserver {
  late int _index = math.max(0, widget.lessons.indexWhere((l) => l['id'] == widget.startLessonId));
  VideoPlayerController? _vc;
  String? _watermark;
  int _expiresAt = 0;
  bool _loading = true, _controls = true, _locked = false, _fullscreen = false, _captured = false;
  String? _error;
  double _speed = 1;
  Timer? _hide, _sample, _flush, _renew, _wmMove, _capture;
  bool _saved = false;
  Alignment _wmAlign = const Alignment(0.6, -0.6);
  int? _seekFlash; // -10 / +10 indicator

  // Watched-range tracking (seconds).
  final List<List<int>> _ranges = [];
  int? _rangeStart;
  int _lastPos = -1;
  final Stopwatch _wall = Stopwatch();

  Map get _lesson => widget.lessons[_index];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Native.secure(true);
    _capture = Timer.periodic(const Duration(seconds: 2), (_) async {
      final c = await Native.isCaptured();
      if (c != _captured && mounted) { setState(() => _captured = c); if (c) _vc?.pause(); }
    });
    _wmMove = Timer.periodic(const Duration(seconds: 9), (_) {
      if (!mounted) return;
      final r = math.Random();
      setState(() => _wmAlign = Alignment(r.nextDouble() * 1.6 - 0.8, r.nextDouble() * 1.6 - 0.8));
    });
    _open();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s != AppLifecycleState.resumed) { _vc?.pause(); _flushNow(); }
  }

  Future<void> _open({int? at}) async {
    _flushNow();
    final old = _vc;
    setState(() { _loading = true; _error = null; _vc = null; _saved = _lesson['saved'] == true; });
    await old?.dispose();
    _ranges.clear(); _rangeStart = null; _lastPos = -1;
    if (_lesson['hasVideo'] != true) { setState(() { _loading = false; _error = context.t('player.no_video'); }); return; }
    try {
      final p = await AppState.I.api.post('/api/v1/lessons/${_lesson['id']}/play');
      _watermark = p['watermark'] as String?;
      _expiresAt = p['expiresAt'] as int;
      final vc = VideoPlayerController.networkUrl(Uri.parse(p['url'] as String), videoPlayerOptions: VideoPlayerOptions(allowBackgroundPlayback: false));
      await vc.initialize();
      final resume = at ?? (p['resumeAt'] as int? ?? 0);
      final dur = vc.value.duration.inSeconds;
      if (resume > 3 && resume < dur - 5) await vc.seekTo(Duration(seconds: resume));
      await vc.setPlaybackSpeed(_speed);
      vc.addListener(_onTick);
      if (!mounted) { vc.dispose(); return; }
      setState(() { _vc = vc; _loading = false; });
      await vc.play();
      _wall..reset()..start();
      _armTimers();
      _autoHide();
    } catch (e) {
      if (mounted) setState(() { _loading = false; _error = e is ApiException ? e.message : context.t('player.video_error'); });
    }
  }

  void _armTimers() {
    _sample?.cancel(); _flush?.cancel(); _renew?.cancel();
    _sample = Timer.periodic(const Duration(seconds: 1), (_) => _samplePos());
    _flush = Timer.periodic(const Duration(seconds: 20), (_) => _flushNow());
    final ms = _expiresAt - AppState.I.now - 90 * 1000;
    _renew = Timer(Duration(milliseconds: math.max(5000, ms)), _renewLink);
  }

  /// Swaps to a fresh stream link at the same position without visible interruption.
  Future<void> _renewLink() async {
    final vc = _vc;
    if (vc == null || !mounted) return;
    try {
      final p = await AppState.I.api.post('/api/v1/lessons/${_lesson['id']}/play');
      final next = VideoPlayerController.networkUrl(Uri.parse(p['url'] as String));
      await next.initialize();
      final pos = vc.value.position;
      final playing = vc.value.isPlaying;
      await next.seekTo(pos);
      await next.setPlaybackSpeed(_speed);
      next.addListener(_onTick);
      if (!mounted) { next.dispose(); return; }
      _expiresAt = p['expiresAt'] as int;
      setState(() => _vc = next);
      if (playing) await next.play();
      vc.removeListener(_onTick);
      await vc.dispose();
      _armTimers();
    } catch (_) {
      _renew = Timer(const Duration(seconds: 20), _renewLink);
    }
  }

  void _onTick() {
    final v = _vc?.value;
    if (v == null) return;
    if (v.hasError && mounted && _error == null) setState(() => _error = context.t('player.video_error'));
    if (v.isCompleted) { _samplePos(); _flushNow(); }
    if (mounted) setState(() {});
  }

  void _samplePos() {
    final v = _vc?.value;
    if (v == null || !v.isInitialized) return;
    final pos = v.position.inSeconds;
    if (v.isPlaying) {
      if (!_wall.isRunning) _wall.start();
      if (_rangeStart == null || _lastPos < 0 || pos < _lastPos || pos - _lastPos > 4) {
        _closeRange();
        _rangeStart = pos;
      }
      _lastPos = pos;
    } else {
      _wall.stop();
      _closeRange();
    }
  }

  void _closeRange() {
    if (_rangeStart != null && _lastPos > _rangeStart!) _ranges.add([_rangeStart!, _lastPos + 1]);
    _rangeStart = null;
  }

  Future<void> _flushNow() async {
    final v = _vc?.value;
    if (v == null || !v.isInitialized) return;
    final open = _rangeStart != null && _lastPos > _rangeStart! ? [[_rangeStart!, _lastPos + 1]] : const <List<int>>[];
    final ranges = [..._ranges, ...open];
    final elapsed = _wall.elapsedMilliseconds;
    if (ranges.isEmpty && elapsed < 1000) return;
    _ranges.clear();
    if (_rangeStart != null) _rangeStart = _lastPos;
    _wall.reset();
    if (v.isPlaying) _wall.start();
    try {
      await AppState.I.api.post('/api/v1/progress/sync', {'items': [{'lessonId': _lesson['id'], 'ranges': ranges, 'position': v.position.inSeconds, 'duration': v.duration.inSeconds, 'elapsedMs': elapsed}]});
    } catch (_) {
      _ranges.insertAll(0, ranges); // retried on the next flush
    }
  }

  void _autoHide() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 3), () { if (mounted && (_vc?.value.isPlaying ?? false)) setState(() => _controls = false); });
  }

  void _toggleControls() { setState(() => _controls = !_controls); if (_controls) _autoHide(); }

  Future<void> _seekBy(int sec) async {
    final vc = _vc;
    if (vc == null || _locked) return;
    final d = vc.value.duration;
    var t = vc.value.position + Duration(seconds: sec);
    if (t < Duration.zero) t = Duration.zero;
    if (t > d) t = d;
    await vc.seekTo(t);
    HapticFeedback.lightImpact();
    setState(() => _seekFlash = sec);
    Future.delayed(const Duration(milliseconds: 650), () { if (mounted) setState(() => _seekFlash = null); });
  }

  Future<void> _setFullscreen(bool on) async {
    setState(() => _fullscreen = on);
    if (on) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      await SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    } else {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    }
  }

  Future<void> _toggleSave() async {
    setState(() => _saved = !_saved);
    try {
      final r = await AppState.I.api.post('/api/v1/lessons/${_lesson['id']}/save');
      if (mounted) setState(() => _saved = r['saved'] == true);
      _lesson['saved'] = _saved;
      if (mounted) showToast(context, _saved ? context.t('player.saved') : context.t('common.done'), icon: _saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded);
    } catch (e) {
      if (mounted) { setState(() => _saved = !_saved); showError(context, e); }
    }
  }

  Future<void> _openAttachment(Map a) async {
    try {
      showToast(context, context.s.ar ? 'جارٍ فتح المرفق…' : 'Opening attachment…', icon: Icons.download_rounded);
      final bytes = await AppState.I.api.bytes('/api/v1/attachments/${a['id']}');
      final dir = await getTemporaryDirectory();
      final ext = switch (a['mime']) { 'application/pdf' => 'pdf', 'image/png' => 'png', 'image/jpeg' => 'jpg', _ => 'bin' };
      final f = File('${dir.path}/${(a['title'] as String? ?? 'file').replaceAll(RegExp(r'[^\w\u0600-\u06FF -]'), '')}.$ext');
      await f.writeAsBytes(bytes, flush: true);
      await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: a['mime'] as String?)]));
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  void _explain() {
    final pos = _vc?.value.position.inSeconds ?? 0;
    _vc?.pause();
    openFarouq(context, widget.courseId, lessonId: _lesson['id'] as String, atSec: pos, lessonTitle: context.s.pick(_lesson['title']), prompt: context.t('farouq.explain_prompt'), onBackToMoment: (sec) { _vc?.seekTo(Duration(seconds: sec)); _vc?.play(); });
  }

  Future<void> _goto(int i) async {
    if (i < 0 || i >= widget.lessons.length) return;
    await _flushNow();
    setState(() => _index = i);
    _open();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _flushNow();
    for (final t in [_hide, _sample, _flush, _renew, _wmMove, _capture]) { t?.cancel(); }
    _vc?.removeListener(_onTick);
    _vc?.dispose();
    Native.secure(false);
    if (_fullscreen) { SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge); SystemChrome.setPreferredOrientations(DeviceOrientation.values); }
    super.dispose();
  }

  Widget _video(BuildContext context) {
    final s = context.s;
    final vc = _vc;
    final v = vc?.value;
    return Container(
      color: Colors.black,
      child: Stack(fit: StackFit.expand, children: [
        if (vc != null && v!.isInitialized && !_captured) Center(child: AspectRatio(aspectRatio: v.aspectRatio, child: VideoPlayer(vc))),
        if (_captured) const Center(child: Icon(Icons.videocam_off_rounded, color: Colors.white54, size: 48)),
        if (_loading) const Center(child: CircularProgressIndicator(color: Colors.white)),
        if (_error != null) Center(child: Padding(padding: const EdgeInsets.all(20), child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.error_outline_rounded, color: Colors.white70, size: 40),
          const SizedBox(height: 10),
          Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
          if (_lesson['hasVideo'] == true) TextButton(onPressed: () => _open(at: v?.position.inSeconds), child: Text(s.t('common.retry'), style: const TextStyle(color: Colors.white))),
        ]))),
        // Moving watermark (student number) — deters screen filming.
        if (_watermark != null && vc != null)
          AnimatedAlign(
            alignment: _wmAlign,
            duration: const Duration(seconds: 8),
            curve: Curves.easeInOut,
            child: IgnorePointer(child: Text(_watermark!, style: TextStyle(color: Colors.white.withValues(alpha: 0.16), fontSize: 15, fontWeight: FontWeight.w800, letterSpacing: 2))),
          ),
        // Gesture layer: tap toggles controls; double-tap left/right seeks ±10s.
        Row(textDirection: TextDirection.ltr, children: [
          Expanded(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: _toggleControls, onDoubleTap: () => _seekBy(-10))),
          Expanded(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: _toggleControls, onDoubleTap: () => _seekBy(10))),
        ]),
        if (_seekFlash != null)
          Align(alignment: _seekFlash! < 0 ? const Alignment(-0.6, 0) : const Alignment(0.6, 0), child: IgnorePointer(child: TweenAnimationBuilder<double>(tween: Tween(begin: 0.6, end: 1), duration: const Duration(milliseconds: 300), builder: (_, x, child) => Transform.scale(scale: x, child: child), child: Container(padding: const EdgeInsets.all(14), decoration: const BoxDecoration(color: Colors.black45, shape: BoxShape.circle), child: Row(mainAxisSize: MainAxisSize.min, textDirection: TextDirection.ltr, children: [Icon(_seekFlash! < 0 ? Icons.replay_10_rounded : Icons.forward_10_rounded, color: Colors.white, size: 30)]))))),
        AnimatedOpacity(
          opacity: _controls || _locked ? 1 : 0,
          duration: const Duration(milliseconds: 250),
          child: IgnorePointer(ignoring: !_controls && !_locked, child: _locked ? _lockedOverlay(context) : _overlay(context)),
        ),
      ]),
    );
  }

  Widget _lockedOverlay(BuildContext context) => Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: GestureDetector(
            onLongPress: () { HapticFeedback.mediumImpact(); setState(() => _locked = false); _autoHide(); },
            child: Container(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10), decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(20)), child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.lock_rounded, color: Colors.white, size: 18), const SizedBox(width: 8), Text(context.t('player.unlock'), style: const TextStyle(color: Colors.white))])),
          ),
        ),
      );

  Widget _overlay(BuildContext context) {
    final s = context.s;
    final v = _vc?.value;
    final pos = v?.position ?? Duration.zero;
    final dur = v?.duration ?? Duration.zero;
    final playing = v?.isPlaying ?? false;
    return DecoratedBox(
      decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x88000000), Color(0x00000000), Color(0x00000000), Color(0xAA000000)], stops: [0, 0.25, 0.6, 1])),
      child: Column(children: [
        Row(children: [
          IconButton(onPressed: () => _fullscreen ? _setFullscreen(false) : Navigator.maybePop(context), icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white)),
          Expanded(child: Text(s.pick(_lesson['title']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800))),
          PopupMenuButton<double>(
            tooltip: s.t('player.speed'),
            initialValue: _speed,
            icon: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.speed_rounded, color: Colors.white), const SizedBox(width: 4), Text('${_speed}x', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))]),
            onSelected: (x) { setState(() => _speed = x); _vc?.setPlaybackSpeed(x); },
            itemBuilder: (_) => [for (final x in [0.75, 1.0, 1.25, 1.5, 1.75, 2.0]) PopupMenuItem(value: x, child: Text('${x}x'))],
          ),
          IconButton(tooltip: s.t('player.lock'), onPressed: () => setState(() => _locked = true), icon: const Icon(Icons.lock_open_rounded, color: Colors.white)),
        ]),
        const Spacer(),
        Row(mainAxisAlignment: MainAxisAlignment.center, textDirection: TextDirection.ltr, children: [
          IconButton(iconSize: 36, onPressed: () => _seekBy(-10), icon: const Icon(Icons.replay_10_rounded, color: Colors.white)),
          const SizedBox(width: 18),
          Pressable(
            onTap: () { playing ? _vc?.pause() : _vc?.play(); _autoHide(); },
            child: Container(width: 68, height: 68, decoration: BoxDecoration(color: context.cs.primary, shape: BoxShape.circle, boxShadow: [BoxShadow(color: context.cs.primary.withValues(alpha: 0.5), blurRadius: 20)]), child: AnimatedSwitcher(duration: const Duration(milliseconds: 200), child: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, key: ValueKey(playing), color: Colors.white, size: 40))),
          ),
          const SizedBox(width: 18),
          IconButton(iconSize: 36, onPressed: () => _seekBy(10), icon: const Icon(Icons.forward_10_rounded, color: Colors.white)),
        ]),
        const Spacer(),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
          child: Row(textDirection: TextDirection.ltr, children: [
            Text(clock(pos.inSeconds), style: const TextStyle(color: Colors.white, fontSize: 12, fontFeatures: [FontFeature.tabularFigures()])),
            Expanded(child: SliderTheme(
              data: SliderTheme.of(context).copyWith(trackHeight: 3, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7), overlayShape: const RoundSliderOverlayShape(overlayRadius: 14), activeTrackColor: context.cs.primary, inactiveTrackColor: Colors.white24, thumbColor: Colors.white),
              child: Directionality(textDirection: TextDirection.ltr, child: Slider(
                value: dur.inMilliseconds == 0 ? 0 : (pos.inMilliseconds / dur.inMilliseconds).clamp(0.0, 1.0),
                onChanged: (x) { _vc?.seekTo(dur * x); _autoHide(); },
              )),
            )),
            Text(clock(dur.inSeconds), style: const TextStyle(color: Colors.white, fontSize: 12, fontFeatures: [FontFeature.tabularFigures()])),
            IconButton(onPressed: () => _setFullscreen(!_fullscreen), icon: Icon(_fullscreen ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded, color: Colors.white)),
          ]),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final s = context.s;
    if (_fullscreen) {
      return PopScope(canPop: false, onPopInvokedWithResult: (d, _) { if (!d) _setFullscreen(false); }, child: Scaffold(backgroundColor: Colors.black, body: _video(context)));
    }
    final atts = ((_lesson['attachments'] as List?) ?? const []).cast<Map>();
    return Scaffold(
      floatingActionButton: app.visible('player.farouq_fab') ? FloatingActionButton(onPressed: _explain, backgroundColor: context.pal.card, elevation: 3, shape: const CircleBorder(), child: FarouqAvatar(photo: app.catalog['farouqPhoto'] as String?, size: 52)) : null,
      body: Column(children: [
        Container(color: Colors.black, child: SafeArea(bottom: false, child: AspectRatio(aspectRatio: 16 / 9, child: _video(context)))),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 100),
            children: [
              Text(s.pick(_lesson['title']), style: context.tt.titleLarge),
              if (s.pick(_lesson['description']).isNotEmpty) ...[const SizedBox(height: 6), Text(s.pick(_lesson['description']), style: context.tt.bodyMedium?.copyWith(color: context.pal.muted))],
              const SizedBox(height: 16),
              if (app.visible('player.explain_btn')) PrimaryButton(label: s.t('player.explain'), icon: Icons.auto_stories_rounded, onPressed: _explain),
              const SizedBox(height: 12),
              Row(children: [
                if (app.visible('player.save_btn')) Expanded(child: SoftButton(label: _saved ? s.t('player.saved') : s.t('player.save'), height: 50, foreground: _saved ? context.cs.primary : null, leading: Icon(_saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded, color: _saved ? context.cs.primary : null), onPressed: _toggleSave)),
                if (app.visible('player.save_btn') && app.visible('player.download_btn')) const SizedBox(width: 10),
                if (app.visible('player.download_btn')) Expanded(child: SoftButton(label: s.t('player.download'), height: 50, leading: const Icon(Icons.download_rounded), onPressed: () => showToast(context, s.t('player.download_unavailable')))),
              ]),
              if (atts.isNotEmpty) ...[
                SectionTitle(s.t('player.attachments'), padding: const EdgeInsets.only(top: 20, bottom: 8)),
                for (final a in atts) Padding(padding: const EdgeInsets.only(bottom: 8), child: GlassCard(onTap: () => _openAttachment(a), padding: const EdgeInsets.all(14), child: Row(children: [
                  Icon(a['mime'] == 'application/pdf' ? Icons.picture_as_pdf_rounded : Icons.insert_drive_file_rounded, color: context.cs.primary),
                  const SizedBox(width: 12),
                  Expanded(child: Text((a['title'] as String?) ?? '', style: context.tt.titleSmall)),
                  Text('${(((a['size'] as int?) ?? 0) / 1024 / 1024).toStringAsFixed(1)} MB', style: TextStyle(color: context.pal.muted, fontSize: 12)),
                ]))),
              ],
              SectionTitle(s.t('learn.section_lessons'), padding: const EdgeInsets.only(top: 20, bottom: 8)),
              for (var i = 0; i < widget.lessons.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: GlassCard(
                    onTap: i == _index ? null : () => _goto(i),
                    color: i == _index ? context.cs.primary.withValues(alpha: 0.08) : null,
                    padding: const EdgeInsets.all(12),
                    child: Row(children: [
                      FillRing(fill: ((widget.lessons[i]['fill'] as num?) ?? 0).toDouble(), done: widget.lessons[i]['done'] == true, size: 24),
                      const SizedBox(width: 12),
                      Expanded(child: Text(s.pick(widget.lessons[i]['title']), style: TextStyle(fontWeight: i == _index ? FontWeight.w800 : FontWeight.w600))),
                      if (i == _index) Icon(Icons.graphic_eq_rounded, color: context.cs.primary) else Text(clock((widget.lessons[i]['durationSec'] as int?) ?? 0), style: TextStyle(color: context.pal.muted, fontSize: 12)),
                    ]),
                  ),
                ),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: SoftButton(label: s.t('player.prev'), height: 48, leading: const Icon(Icons.arrow_back_rounded), onPressed: _index > 0 ? () => _goto(_index - 1) : null)),
                const SizedBox(width: 10),
                Expanded(child: SoftButton(label: s.t('player.next'), height: 48, leading: const Icon(Icons.arrow_forward_rounded), onPressed: _index < widget.lessons.length - 1 ? () => _goto(_index + 1) : null)),
              ]),
            ],
          ),
        ),
      ]),
    );
  }
}
