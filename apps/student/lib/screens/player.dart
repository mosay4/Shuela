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
import '../core/downloads.dart';
import '../core/native.dart';
import 'download_ui.dart';
import 'farouq.dart';
import 'learn.dart';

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
  bool _local = false; // playing the copy saved in the app
  bool _loading = true, _controls = true, _locked = false, _fullscreen = false, _captured = false;
  String? _error;
  double _speed = 1;
  Timer? _hide, _sample, _flush, _renew, _wmMove, _capture;
  bool _saved = false, _more = false;
  ({int sec, String lessonId, String title})? _ask; // the open «explain» chat and its moment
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
      final id = _lesson['id'] as String;
      final saved = Downloads.I.ready(id, videoVersion: _lesson['videoVersion'] as int?);
      dynamic p;
      try {
        // With a saved copy the server is asked only briefly: it knows where the student stopped.
        final ask = AppState.I.api.post('/api/v1/lessons/$id/play');
        p = saved == null ? await ask : await ask.timeout(const Duration(seconds: 3));
      } on TimeoutException { p = null; } on ApiException catch (e) { if (saved == null || !e.isOffline) rethrow; }
      if (p == null && AppState.I.now >= saved!.endsAt) throw ApiException(403, 'subscription_inactive', AppState.I.strings.t('player.offline_expired'));
      _local = saved != null;
      _watermark = (p?['watermark'] ?? saved?.watermark) as String?;
      _expiresAt = (p?['expiresAt'] ?? saved?.endsAt) as int;
      p ??= {'resumeAt': AppState.I.prefs.getInt('pos.$id') ?? 0};
      final options = VideoPlayerOptions(allowBackgroundPlayback: false);
      final vc = saved != null ? VideoPlayerController.file(saved.file, videoPlayerOptions: options) : VideoPlayerController.networkUrl(Uri.parse(p['url'] as String), videoPlayerOptions: options);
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
    if (_local) return;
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
    final lesson = _lesson['id'] as String;
    AppState.I.prefs.setInt('pos.$lesson', v.position.inSeconds);
    // What was watched without internet is kept on the phone and sent with the next sync.
    await AppState.I.syncProgress({'lessonId': lesson, 'ranges': ranges, 'position': v.position.inSeconds, 'duration': v.duration.inSeconds, 'elapsedMs': elapsed});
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

  void _togglePlay() {
    final vc = _vc;
    if (vc == null || _locked) return;
    HapticFeedback.lightImpact();
    vc.value.isPlaying ? vc.pause() : vc.play();
    setState(() => _controls = true);
    _autoHide();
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
    if (_fullscreen) _setFullscreen(false);
    setState(() { _controls = true; _ask = (sec: pos, lessonId: _lesson['id'] as String, title: context.s.pick(_lesson['title'])); });
  }

  Future<void> _goto(int i) async {
    if (i < 0 || i >= widget.lessons.length) return;
    await _flushNow();
    setState(() { _index = i; _more = false; _ask = null; });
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
        // Gesture layer: a tap shows the controls; twice on the right +10 s, on the left −10 s, in the middle pause/play.
        Row(textDirection: TextDirection.ltr, children: [
          Expanded(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: _toggleControls, onDoubleTap: () => _seekBy(-10))),
          Expanded(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: _toggleControls, onDoubleTap: _togglePlay)),
          Expanded(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: _toggleControls, onDoubleTap: () => _seekBy(10))),
        ]),
        if (_seekFlash != null)
          Align(alignment: _seekFlash! < 0 ? const Alignment(-0.6, 0) : const Alignment(0.6, 0), child: IgnorePointer(child: TweenAnimationBuilder<double>(tween: Tween(begin: 0.6, end: 1), duration: const Duration(milliseconds: 300), builder: (_, x, child) => Transform.scale(scale: x, child: child), child: Container(padding: const EdgeInsets.all(14), decoration: const BoxDecoration(color: Colors.black45, shape: BoxShape.circle), child: Row(mainAxisSize: MainAxisSize.min, textDirection: TextDirection.ltr, children: [Icon(_seekFlash! < 0 ? Icons.replay_10_rounded : Icons.forward_10_rounded, color: Colors.white, size: 30)]))))),
        AnimatedOpacity(
          opacity: _controls || _locked ? 1 : 0,
          duration: const Duration(milliseconds: 250),
          child: IgnorePointer(ignoring: !_controls && !_locked, child: _locked ? _lockedOverlay(context) : _overlay(context)),
        ),
        // «اشرح لي يا فاروق ؟» sits in the video's top corner and comes and goes with the controls.
        if (vc != null && !_locked && _ask == null && AppState.I.visible('player.explain_btn'))
          PositionedDirectional(
            top: _fullscreen ? 14 : 10, end: _fullscreen ? 18 : 10,
            child: IgnorePointer(ignoring: !_controls, child: AnimatedOpacity(opacity: _controls ? 1 : 0, duration: const Duration(milliseconds: 250), child: Pressable(
              onTap: _explain,
              radius: 14,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(color: const Color(0xB3000000), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white24)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.help_outline_rounded, color: Colors.white, size: 19),
                  const SizedBox(width: 6),
                  Text(s.t('player.explain'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12.5)),
                ]),
              ),
            ))),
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
    // The shade takes no touches: taps between the buttons still reach the gesture layer below.
    return Stack(children: [
      const Positioned.fill(child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x88000000), Color(0x00000000), Color(0x00000000), Color(0xAA000000)], stops: [0, 0.25, 0.6, 1]))))),
      Column(children: [
        SizedBox(height: 48, child: Row(children: [
          if (_fullscreen) IconButton(tooltip: s.t('common.back'), onPressed: () => _setFullscreen(false), icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white)),
          PopupMenuButton<double>(
            tooltip: s.t('player.speed'),
            initialValue: _speed,
            icon: const Icon(Icons.speed_rounded, color: Colors.white),
            onSelected: (x) { setState(() => _speed = x); _vc?.setPlaybackSpeed(x); },
            itemBuilder: (_) => [for (final x in [0.75, 1.0, 1.25, 1.5, 1.75, 2.0]) PopupMenuItem(value: x, child: Text('${x}x'))],
          ),
          IconButton(tooltip: s.t('player.lock'), onPressed: () => setState(() => _locked = true), icon: const Icon(Icons.lock_open_rounded, color: Colors.white)),
          if (_fullscreen) Expanded(child: Padding(padding: const EdgeInsetsDirectional.only(end: 180), child: Text(s.pick(_lesson['title']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)))),
        ])),
        const Spacer(),
        Row(mainAxisAlignment: MainAxisAlignment.center, textDirection: TextDirection.ltr, children: [
          IconButton(iconSize: 36, onPressed: () => _seekBy(-10), icon: const Icon(Icons.replay_10_rounded, color: Colors.white)),
          const SizedBox(width: 18),
          Pressable(
            onTap: () { playing ? _vc?.pause() : _vc?.play(); _autoHide(); },
            child: Container(width: 58, height: 58, decoration: BoxDecoration(color: context.cs.primary, shape: BoxShape.circle, boxShadow: [BoxShadow(color: context.cs.primary.withValues(alpha: 0.5), blurRadius: 20)]), child: AnimatedSwitcher(duration: const Duration(milliseconds: 200), child: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded, key: ValueKey(playing), color: Colors.white, size: 34))),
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
              data: SliderTheme.of(context).copyWith(trackHeight: 3, thumbShape: FlameThumb(context.cs.primary), overlayShape: const RoundSliderOverlayShape(overlayRadius: 14), activeTrackColor: context.cs.primary, inactiveTrackColor: Colors.white24),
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
    ]);
  }

  @override
  Widget build(BuildContext context) {
    context.app; // rebuild with catalogue and language changes
    final s = context.s;
    if (_fullscreen) {
      return PopScope(canPop: false, onPopInvokedWithResult: (d, _) { if (!d) _setFullscreen(false); }, child: Scaffold(backgroundColor: Colors.black, body: _video(context)));
    }
    final ask = _ask;
    return PopScope(
      canPop: ask == null,
      onPopInvokedWithResult: (d, _) { if (!d) setState(() => _ask = null); },
      child: Scaffold(
        appBar: ShuelaTopBar(title: s.t('player.title')),
        body: LayoutBuilder(builder: (context, box) {
          // Phones lying on their side and small windows still leave room under the video.
          final w = math.min(box.maxWidth - 28, box.maxHeight * 0.5 * 16 / 9);
          return Column(children: [
            Center(child: ClipRRect(borderRadius: BorderRadius.circular(20), child: SizedBox(width: w, height: w * 9 / 16, child: _video(context)))),
            const SizedBox(height: 10),
            Expanded(child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 320),
              transitionBuilder: (c, a) => FadeTransition(opacity: a, child: SlideTransition(position: Tween(begin: const Offset(0, 0.08), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)), child: c)),
              child: ask != null
                  ? Container(
                      key: ValueKey('ask-${ask.lessonId}-${ask.sec}'),
                      decoration: BoxDecoration(color: context.isDark ? const Color(0xFF121215) : const Color(0xFFFAFAFB), borderRadius: const BorderRadius.vertical(top: Radius.circular(26)), boxShadow: const [BoxShadow(color: Color(0x1A000000), blurRadius: 20)]),
                      child: FarouqChat(
                        courseId: widget.courseId, lessonId: ask.lessonId, atSec: ask.sec, lessonTitle: ask.title, prompt: s.t('farouq.explain_prompt'),
                        onBackToMoment: (sec) { _vc?.seekTo(Duration(seconds: sec)); _vc?.play(); },
                        onClose: () => setState(() => _ask = null),
                      ),
                    )
                  : _details(context),
            )),
          ]);
        }),
      ),
    );
  }

  Widget _details(BuildContext context) {
    final app = context.app;
    final s = context.s;
    final atts = ((_lesson['attachments'] as List?) ?? const []).cast<Map>();
    final full = s.pick(_lesson['description']);
    final short = s.pick(_lesson['short']).isNotEmpty ? s.pick(_lesson['short']) : full;
    final hasMore = full.isNotEmpty && full != short;
    final next = [for (var i = _index + 1; i < widget.lessons.length; i++) i];
    Widget row(int i) {
      final l = widget.lessons[i];
      final sub = s.pick(l['short']);
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: GlassCard(
          onTap: () => _goto(i),
          color: context.isDark ? null : Colors.white,
          padding: const EdgeInsets.all(10),
          child: Row(children: [
            LessonThumb(lesson: l, courseId: widget.courseId, width: 96),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.pick(l['title']), maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.titleMedium?.copyWith(fontSize: 15, height: 1.4)),
              if (sub.isNotEmpty) Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.pal.muted, fontSize: 12.5, height: 1.5)),
            ])),
            if (l['done'] == true) Icon(Icons.check_circle_rounded, color: context.pal.success, size: 21),
          ]),
        ),
      );
    }

    return ListView(
      key: ValueKey('details-$_index'),
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 40),
      children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text(s.pick(_lesson['title']), style: context.tt.titleLarge?.copyWith(fontSize: 20, height: 1.5))),
          if (app.visible('player.save_btn')) IconButton(tooltip: _saved ? s.t('player.saved') : s.t('player.save'), onPressed: _toggleSave, icon: Icon(_saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded, color: _saved ? context.cs.primary : null)),
          if (app.visible('player.download_btn')) if (_lesson['hasVideo'] == true) LessonDownloadButton(courseId: widget.courseId, lessonId: _lesson['id'] as String),
        ]),
        if (short.isNotEmpty) Text(short, style: context.tt.bodyMedium?.copyWith(color: context.pal.muted, height: 1.7)),
        AnimatedSize(
          duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic, alignment: Alignment.topCenter,
          child: _more && hasMore ? Padding(padding: const EdgeInsets.only(top: 8), child: Text(full, style: context.tt.bodyLarge?.copyWith(height: 1.8))) : const SizedBox(width: double.infinity),
        ),
        if (hasMore)
          Align(alignment: AlignmentDirectional.centerStart, child: InkWell(
            onTap: () => setState(() => _more = !_more),
            borderRadius: BorderRadius.circular(8),
            child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(_more ? s.t('player.less') : s.t('player.more'), style: TextStyle(color: context.cs.primary, fontWeight: FontWeight.w800)),
              AnimatedRotation(turns: _more ? 0.5 : 0, duration: const Duration(milliseconds: 250), child: Icon(Icons.expand_more_rounded, color: context.cs.primary, size: 20)),
            ])),
          )),
        const SizedBox(height: 8),
        for (final a in atts) Padding(padding: const EdgeInsets.only(bottom: 10), child: GlassCard(
          onTap: () => _openAttachment(a),
          color: context.isDark ? null : Colors.white,
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Icon(a['mime'] == 'application/pdf' ? Icons.picture_as_pdf_outlined : Icons.insert_drive_file_outlined, color: context.cs.primary),
            const SizedBox(width: 12),
            Expanded(child: Text((a['title'] as String?) ?? '', style: context.tt.titleSmall)),
            const SizedBox(width: 8),
            Text(a['mime'] == 'application/pdf' ? 'PDF' : fileSize((a['size'] as int?) ?? 0), style: TextStyle(color: context.pal.muted, fontSize: 12.5, fontWeight: FontWeight.w700)),
          ]),
        )),
        if (next.isNotEmpty) ...[
          SectionTitle(s.t('player.up_next'), padding: const EdgeInsets.only(top: 10, bottom: 10)),
          for (final i in next) row(i),
        ],
        if (_index > 0) ...[
          SectionTitle(s.t('player.prev_lessons'), padding: const EdgeInsets.only(top: 10, bottom: 10)),
          for (var i = 0; i < _index; i++) row(i),
        ],
      ],
    );
  }
}

/// The end of the progress line: the Shuela flame in the line's own red.
class FlameThumb extends SliderComponentShape {
  const FlameThumb(this.color);
  final Color color;
  static const _h = 24.0;
  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(_h * kFlameAspect, _h);
  @override
  void paint(PaintingContext context, Offset center, {required Animation<double> activationAnimation, required Animation<double> enableAnimation, required bool isDiscrete, required TextPainter labelPainter, required RenderBox parentBox, required SliderThemeData sliderTheme, required TextDirection textDirection, required double value, required double textScaleFactor, required Size sizeWithOverflow}) {
    final h = _h * (1 + activationAnimation.value * 0.25), scale = h / 659;
    final c = context.canvas..save();
    // The base of the flame rests on the line.
    c.translate(center.dx - 388 * scale / 2, center.dy - h * 0.62);
    c.scale(scale);
    c.drawPath(flamePath(), Paint()..color = Colors.black38..maskFilter = const MaskFilter.blur(BlurStyle.normal, 60));
    c.drawPath(flamePath(), Paint()..color = color..isAntiAlias = true);
    c.restore();
  }
}
