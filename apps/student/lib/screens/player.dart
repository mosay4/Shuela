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
import 'home.dart';
import 'learn.dart';
import 'store.dart';

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key, required this.courseId, required this.lessons, required this.startLessonId});
  final String courseId;
  final List<Map> lessons;
  final String startLessonId;
  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> with WidgetsBindingObserver {
  late List<Map> _all = widget.lessons;
  late int _index = math.max(0, _all.indexWhere((l) => l['id'] == widget.startLessonId));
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

  Map get _lesson => _all[_index];
  String? _url, _hdUrl; // the light copy and the original
  bool _hd = false, _ended = false;
  int _opening = 0;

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
    AppState.I.liveTick.addListener(_refresh);
    _open();
  }

  /// The administration added or replaced a video while this page is open: it appears by itself.
  Future<void> _refresh() async {
    try {
      final d = await AppState.I.api.get('/api/v1/learn/${widget.courseId}') as Map;
      if (!mounted) return;
      final all = [for (final x in (d['sections'] as List)) ...((x['lessons'] as List?) ?? const []).cast<Map>()];
      final at = all.indexWhere((l) => l['id'] == _lesson['id']);
      if (at < 0) return;
      final old = _lesson;
      setState(() { _all = all; _index = at; });
      final arrived = old['hasVideo'] != true && _lesson['hasVideo'] == true;
      final replaced = old['videoVersion'] != _lesson['videoVersion'] && !(_vc?.value.isPlaying ?? false);
      if (arrived || replaced) _open();
    } catch (_) {/* the page stays as it is */}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s != AppLifecycleState.resumed) { _vc?.pause(); _flushNow(); }
  }

  Future<void> _open({int? at}) async {
    final turn = ++_opening; // a newer choice of lesson cancels this one
    _flushNow();
    final old = _vc;
    old?.removeListener(_onTick);
    setState(() { _loading = true; _ended = false; _error = null; _vc = null; _saved = _lesson['saved'] == true; });
    unawaited(old?.dispose());
    _ranges.clear(); _rangeStart = null; _lastPos = -1;
    if (_lesson['hasVideo'] != true) { setState(() { _loading = false; _error = context.t('learn.video_soon'); }); return; }
    VideoPlayerController? vc;
    try {
      final id = _lesson['id'] as String;
      final saved = Downloads.I.ready(id, videoVersion: _lesson['videoVersion'] as int?);
      dynamic p;
      try {
        // With a saved copy the server is asked only briefly: it knows where the student stopped.
        final ask = AppState.I.lessonLink(id);
        p = saved == null ? await ask : await ask.timeout(const Duration(seconds: 2));
      } on TimeoutException { p = null; } on ApiException catch (e) { if (saved == null || !e.isOffline) rethrow; }
      if (turn != _opening || !mounted) return;
      if (p == null && AppState.I.now >= saved!.endsAt) throw ApiException(403, 'subscription_inactive', AppState.I.strings.t('player.offline_expired'));
      _local = saved != null;
      _watermark = (p?['watermark'] ?? saved?.watermark) as String?;
      _expiresAt = (p?['expiresAt'] ?? saved?.endsAt) as int;
      _url = p?['url'] as String?; _hdUrl = p?['hdUrl'] as String?;
      p ??= {'resumeAt': AppState.I.prefs.getInt('pos.$id') ?? 0};
      final options = VideoPlayerOptions(allowBackgroundPlayback: false);
      vc = saved != null ? VideoPlayerController.file(saved.file, videoPlayerOptions: options) : VideoPlayerController.networkUrl(Uri.parse(_hd ? _hdUrl ?? _url! : _url!), videoPlayerOptions: options);
      await vc.initialize();
      final resume = at ?? (p['resumeAt'] as int? ?? 0);
      final dur = vc.value.duration.inSeconds;
      if (resume > 3 && resume < dur - 5) await vc.seekTo(Duration(seconds: resume));
      if (_speed != 1) await vc.setPlaybackSpeed(_speed);
      if (turn != _opening || !mounted) { unawaited(vc.dispose()); return; }
      vc.addListener(_onTick);
      setState(() { _vc = vc; _loading = false; });
      await vc.play();
      _wall..reset()..start();
      _armTimers();
      _autoHide();
      // The next lesson's link is ready before it is asked for.
      if (_index + 1 < _all.length && _all[_index + 1]['hasVideo'] == true) AppState.I.prepareLesson(_all[_index + 1]['id'] as String);
    } catch (e) {
      if (vc != null && _vc != vc) unawaited(vc.dispose());
      if (mounted && turn == _opening) setState(() { _loading = false; _error = e is ApiException ? e.message : context.t('player.video_error'); });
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
      _url = p['url'] as String; _hdUrl = p['hdUrl'] as String?;
      final next = VideoPlayerController.networkUrl(Uri.parse(_hd ? _hdUrl ?? _url! : _url!));
      await next.initialize();
      if (!mounted || _vc != vc) { unawaited(next.dispose()); return; }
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

  /// Only what changes the page itself is rebuilt here; the line and the clock listen to the video directly.
  void _onTick() {
    final v = _vc?.value;
    if (v == null || !mounted) return;
    if (v.hasError && _error == null) {
      // A link that ended or a network that dropped: one quiet reopening at the same second.
      final at = v.position.inSeconds;
      if (_retried != _lesson['id']) { _retried = _lesson['id'] as String; _open(at: at); return; }
      setState(() => _error = context.t('player.video_error'));
    }
    if (v.isPlaying != _playing) { _playing = v.isPlaying; Native.awake(_playing); setState(() {}); }
    if (v.isCompleted != _ended) { setState(() { _ended = v.isCompleted; if (_ended) _controls = true; }); if (_ended) { _samplePos(); _flushNow(); } }
  }
  String? _retried;
  bool _playing = false;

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

  Future<void> _settings() async {
    final s = context.s;
    final vc = _vc;
    await showGlassSheet<void>(context, builder: (_) => StatefulBuilder(builder: (ctx, set) {
      Widget chip(String label, bool on, VoidCallback tap) => Pressable(onTap: () { tap(); set(() {}); }, radius: 14, child: AnimatedContainer(
        duration: const Duration(milliseconds: 200), padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(color: on ? ctx.cs.primary : ctx.pal.field, borderRadius: BorderRadius.circular(14)),
        child: Text(label, style: TextStyle(fontWeight: FontWeight.w800, color: on ? Colors.white : ctx.cs.onSurface))));
      return SingleChildScrollView(padding: const EdgeInsets.fromLTRB(22, 14, 22, 22), child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(s.t('player.settings'), style: ctx.tt.titleLarge),
        const SizedBox(height: 16),
        Text(s.t('player.speed'), style: TextStyle(color: ctx.pal.muted, fontWeight: FontWeight.w700)), const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [for (final x in [0.75, 1.0, 1.25, 1.5, 1.75, 2.0]) chip(x == 1 ? s.t('player.normal') : '${x}x', _speed == x, () { setState(() => _speed = x); vc?.setPlaybackSpeed(x); })]),
        if (_hdUrl != null && !_local) ...[
          const SizedBox(height: 18),
          Text(s.t('player.quality'), style: TextStyle(color: ctx.pal.muted, fontWeight: FontWeight.w700)), const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [for (final hd in [false, true]) chip(s.t(hd ? 'player.quality_hd' : 'player.quality_auto'), _hd == hd, () { if (_hd == hd) return; _hd = hd; _open(at: _vc?.value.position.inSeconds); })]),
        ],
        const SizedBox(height: 18),
        SoftButton(label: s.t('player.lock'), height: 48, leading: const Icon(Icons.lock_outline_rounded, size: 20), onPressed: () { Navigator.pop(ctx); setState(() => _locked = true); }),
      ]));
    }));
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
    if (i < 0 || i >= _all.length) return;
    unawaited(_flushNow());
    _retried = null;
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
    AppState.I.liveTick.removeListener(_refresh);
    Native.secure(false); Native.awake(false);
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
        // Until the first frame, the lesson's own picture: the page never opens on a black box.
        if (vc == null && _error == null) Opacity(opacity: 0.55, child: LessonPicture(lesson: _lesson, courseId: widget.courseId)),
        if (_loading) const Center(child: SizedBox(width: 46, height: 46, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 3)))
        else if (vc != null) IgnorePointer(child: ValueListenableBuilder(valueListenable: vc, builder: (_, x, _) => x.isBuffering && !x.isCompleted && x.isPlaying ? const Center(child: SizedBox(width: 62, height: 62, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 3))) : const SizedBox.shrink())),
        if (_error != null) Center(child: Padding(padding: const EdgeInsets.all(20), child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(_lesson['hasVideo'] == true ? Icons.error_outline_rounded : Icons.movie_creation_outlined, color: Colors.white70, size: 40),
          const SizedBox(height: 10),
          Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
          if (_lesson['hasVideo'] == true) TextButton(onPressed: () { _retried = null; _open(at: v?.position.inSeconds); }, child: Text(s.t('common.retry'), style: const TextStyle(color: Colors.white))),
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
        // The thin line stays at the very bottom when the controls are away.
        if (vc != null && !_controls && !_fullscreen) Align(alignment: Alignment.bottomCenter, child: IgnorePointer(child: SizedBox(height: 3, child: _Line(vc: vc, color: context.cs.primary)))),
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
    final vc = _vc;
    final red = context.cs.primary;
    final side = _fullscreen ? 18.0 : 4.0;
    Widget jump(IconData icon, int to, String label) => IconButton(
          iconSize: 40, tooltip: label, onPressed: to < 0 || to >= _all.length ? null : () => _goto(to),
          icon: Icon(icon, color: to < 0 || to >= _all.length ? Colors.white30 : Colors.white));
    // The shade takes no touches: taps between the buttons still reach the gesture layer below.
    return Stack(children: [
      const Positioned.fill(child: IgnorePointer(child: ColoredBox(color: Color(0x66000000)))),
      Positioned(top: _fullscreen ? 8 : 0, left: side, right: side, child: Row(children: [
        IconButton(tooltip: s.t('common.back'), iconSize: 32, onPressed: () => _fullscreen ? _setFullscreen(false) : Navigator.maybePop(context), icon: const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white)),
        Expanded(child: _fullscreen ? Text(s.pick(_lesson['title']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)) : const SizedBox()),
        if (vc != null && _ask == null && AppState.I.visible('player.explain_btn')) Pressable(onTap: _explain, radius: 14, child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(color: const Color(0x80000000), borderRadius: BorderRadius.circular(14), border: Border.all(color: Colors.white24)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            ClipOval(child: FarouqAvatar(photo: AppState.I.catalog['farouqPhoto'] as String?, size: 22)), const SizedBox(width: 7),
            Text(s.t('player.explain'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12.5)),
          ]),
        )),
        IconButton(tooltip: s.t('player.settings'), onPressed: _settings, icon: const Icon(Icons.settings_outlined, color: Colors.white)),
      ])),
      if (!_loading && _error == null) Center(child: Row(mainAxisSize: MainAxisSize.min, textDirection: TextDirection.ltr, children: [
        jump(Icons.skip_previous_rounded, _index - 1, s.t('player.prev')),
        const SizedBox(width: 26),
        Pressable(
          onTap: () { if (_ended) { vc?.seekTo(Duration.zero); vc?.play(); } else { _playing ? vc?.pause() : vc?.play(); } _autoHide(); },
          glow: false, semanticLabel: s.t(_ended ? 'player.replay' : 'player.title'),
          child: Container(width: 66, height: 66, decoration: const BoxDecoration(color: Color(0x73000000), shape: BoxShape.circle), child: AnimatedSwitcher(duration: const Duration(milliseconds: 160), child: Icon(_ended ? Icons.replay_rounded : _playing ? Icons.pause_rounded : Icons.play_arrow_rounded, key: ValueKey((_ended, _playing)), color: Colors.white, size: 46))),
        ),
        const SizedBox(width: 26),
        jump(Icons.skip_next_rounded, _index + 1, s.t('player.next')),
      ])),
      if (vc != null) Positioned(left: side, right: side, bottom: _fullscreen ? 10 : 0, child: ValueListenableBuilder(valueListenable: vc, builder: (context, v, _) {
        final dur = v.duration.inMilliseconds;
        return Column(mainAxisSize: MainAxisSize.min, children: [
          Row(textDirection: TextDirection.ltr, children: [
            const SizedBox(width: 10),
            Text(clock(v.position.inSeconds), style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
            Text('  /  ${clock(v.duration.inSeconds)}', textDirection: TextDirection.ltr, style: const TextStyle(color: Colors.white70, fontSize: 13, fontFeatures: [FontFeature.tabularFigures()])),
            if (_speed != 1) Text('   ${_speed}x', style: const TextStyle(color: Colors.white70, fontSize: 13)),
            const Spacer(),
            IconButton(tooltip: s.t('player.title'), onPressed: () => _setFullscreen(!_fullscreen), icon: Icon(_fullscreen ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded, color: Colors.white, size: 28)),
          ]),
          SizedBox(height: 26, child: Directionality(textDirection: TextDirection.ltr, child: SliderTheme(
            data: SliderTheme.of(context).copyWith(trackHeight: 3.2, trackShape: const RectangularSliderTrackShape(), thumbShape: FlameThumb(red), overlayShape: const RoundSliderOverlayShape(overlayRadius: 13), activeTrackColor: red, secondaryActiveTrackColor: Colors.white60, inactiveTrackColor: Colors.white30),
            child: Slider(
              value: dur == 0 ? 0 : (v.position.inMilliseconds / dur).clamp(0.0, 1.0),
              secondaryTrackValue: dur == 0 || v.buffered.isEmpty ? null : (v.buffered.last.end.inMilliseconds / dur).clamp(0.0, 1.0),
              onChanged: (x) { vc.seekTo(v.duration * x); _autoHide(); },
            ),
          ))),
        ]);
      })),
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
        backgroundColor: context.isDark ? const Color(0xFF0C0C0E) : Colors.white,
        body: LayoutBuilder(builder: (context, box) {
          // The video runs edge to edge at the top; a tall one gets more room, a lying phone keeps space under it.
          final ratio = _vc?.value.isInitialized == true ? _vc!.value.aspectRatio : 16 / 9;
          final h = math.min(box.maxWidth / math.max(ratio, 1.0), box.maxHeight * 0.52);
          return Column(children: [
            Container(color: Colors.black, padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top), child: AnimatedContainer(duration: const Duration(milliseconds: 220), width: double.infinity, height: h, child: _video(context))),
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
    final tools = [for (final id in ((_lesson['tools'] as List?) ?? const [])) ?app.tool(id as String)];
    final full = s.pick(_lesson['description']);
    final short = s.pick(_lesson['short']);
    final body = [if (short.isNotEmpty) short, if (full.isNotEmpty && full != short) full].join('\n\n');
    final grey = context.isDark ? const Color(0xFF1B1B1F) : const Color(0xFFF2F2F4);
    Widget action(IconData icon, String label, VoidCallback onTap, {bool on = false}) => Padding(
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: Pressable(onTap: onTap, radius: 20, child: Container(
            height: 40, padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(color: on ? context.cs.primary.withValues(alpha: 0.12) : grey, borderRadius: BorderRadius.circular(20)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 20, color: on ? context.cs.primary : null), const SizedBox(width: 7), Text(label, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, color: on ? context.cs.primary : null))]),
          )),
        );
    Widget row(int i) {
      final l = _all[i];
      return InkWell(
        onTap: () => _goto(i),
        child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          LessonThumb(lesson: l, courseId: widget.courseId, width: 158, wide: true),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.pick(l['title']), maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.titleMedium?.copyWith(fontSize: 14.5, height: 1.45, fontWeight: FontWeight.w700)),
            const SizedBox(height: 3),
            Text(l['hasVideo'] == true ? '${s.t('player.lesson_n')} ${i + 1}' : s.t('learn.video_soon'), maxLines: 2, style: TextStyle(color: context.pal.muted, fontSize: 12.5, height: 1.5)),
          ])),
          if (l['done'] == true) Padding(padding: const EdgeInsets.only(top: 2), child: Icon(Icons.check_circle_rounded, color: context.pal.success, size: 19)),
        ])),
      );
    }
    Widget head(String text) => Padding(padding: const EdgeInsets.fromLTRB(16, 18, 16, 6), child: Text(text, style: context.tt.titleMedium?.copyWith(fontWeight: FontWeight.w800, fontSize: 16.5)));

    return ListView(
      key: ValueKey('details-${_lesson['id']}'),
      padding: EdgeInsets.only(top: 12, bottom: 24 + MediaQuery.paddingOf(context).bottom),
      children: [
        Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.pick(_lesson['title']), style: context.tt.titleLarge?.copyWith(fontSize: 19.5, height: 1.45, fontWeight: FontWeight.w800)),
          const SizedBox(height: 3),
          Text('${s.pick(app.course(widget.courseId)?['title'])} · ${s.t('player.lesson_n')} ${_index + 1} ${s.t('player.of')} ${_all.length}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.pal.muted, fontSize: 13)),
        ])),
        const SizedBox(height: 12),
        SizedBox(height: 40, child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
          if (app.visible('player.explain_btn') && _lesson['hasVideo'] == true) action(Icons.forum_outlined, s.t('player.explain'), _explain),
          if (app.visible('player.save_btn')) action(_saved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded, _saved ? s.t('player.saved') : s.t('player.save'), _toggleSave, on: _saved),
          if (app.visible('player.download_btn') && _lesson['hasVideo'] == true) Container(decoration: BoxDecoration(color: grey, borderRadius: BorderRadius.circular(20)), child: LessonDownloadButton(courseId: widget.courseId, lessonId: _lesson['id'] as String)),
        ])),
        if (body.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 0), child: GestureDetector(
          onTap: () => setState(() => _more = !_more),
          child: Container(
            width: double.infinity, padding: const EdgeInsets.all(14), decoration: BoxDecoration(color: grey, borderRadius: BorderRadius.circular(16)),
            child: AnimatedSize(duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic, alignment: Alignment.topCenter, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(body, maxLines: _more ? null : 2, overflow: _more ? null : TextOverflow.ellipsis, style: context.tt.bodyMedium?.copyWith(height: 1.75)),
              const SizedBox(height: 4),
              Text(_more ? s.t('player.less') : s.t('player.more'), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
            ])),
          ),
        )),
        if (tools.isNotEmpty) ...[
          head(s.t('player.tools')),
          for (final t in tools) Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 6), child: _LessonTool(tool: t)),
        ],
        if (atts.isNotEmpty) ...[
          head(s.t('player.files')),
          for (final a in atts) ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 16), onTap: () => _openAttachment(a),
            leading: Container(width: 42, height: 42, decoration: BoxDecoration(color: context.cs.primary.withValues(alpha: 0.09), borderRadius: BorderRadius.circular(12)), child: Icon(a['mime'] == 'application/pdf' ? Icons.picture_as_pdf_outlined : Icons.insert_drive_file_outlined, color: context.cs.primary)),
            title: Text((a['title'] as String?) ?? '', style: const TextStyle(fontWeight: FontWeight.w700)),
            trailing: Text(a['mime'] == 'application/pdf' ? 'PDF' : fileSize((a['size'] as int?) ?? 0), style: TextStyle(color: context.pal.muted, fontWeight: FontWeight.w700)),
          ),
        ],
        if (_index + 1 < _all.length) ...[head(s.t('player.up_next')), for (var i = _index + 1; i < _all.length; i++) row(i)],
        if (_index > 0) ...[head(s.t('player.prev_lessons')), for (var i = 0; i < _index; i++) row(i)],
      ],
    );
  }
}

/// A store tool attached to the lesson: bought from here, or opened when it is already owned.
class _LessonTool extends StatelessWidget {
  const _LessonTool({required this.tool});
  final Map<String, dynamic> tool;
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final price = displayPrice(tool);
    final owned = context.app.ownsTool(tool['id'] as String);
    return GlassCard(
      onTap: () => go(context, ToolScreen(toolId: tool['id'] as String)),
      color: context.isDark ? null : Colors.white, padding: const EdgeInsets.all(10),
      child: Row(children: [
        ClipRRect(borderRadius: BorderRadius.circular(14), child: SizedBox(width: 62, height: 62, child: ToolCover(tool: tool))),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.pick(tool['title']), maxLines: 2, overflow: TextOverflow.ellipsis, style: context.tt.titleSmall?.copyWith(fontWeight: FontWeight.w800, height: 1.4)),
          if (owned) Text(s.t('store.owned'), style: TextStyle(color: context.pal.success, fontWeight: FontWeight.w800))
          else if (price != null) Text(money(price.value['price'] as int, price.key, ar: s.ar), style: TextStyle(color: priceGreen(context), fontWeight: FontWeight.w800, fontSize: 15)),
        ])),
        const SizedBox(width: 8),
        Pressable(onTap: () => buyTool(context, tool), radius: 12, child: Container(height: 38, alignment: Alignment.center, padding: const EdgeInsets.symmetric(horizontal: 16), decoration: BoxDecoration(color: context.cs.primary, borderRadius: BorderRadius.circular(12)), child: Text(s.t(owned ? 'store.my_tools' : 'store.buy'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)))),
      ]),
    );
  }
}

/// Played and loaded parts as one thin line.
class _Line extends StatelessWidget {
  const _Line({required this.vc, required this.color});
  final VideoPlayerController vc;
  final Color color;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(valueListenable: vc, builder: (_, v, _) {
        final d = v.duration.inMilliseconds;
        double part(int ms) => d == 0 ? 0 : (ms / d).clamp(0.0, 1.0);
        return Directionality(textDirection: TextDirection.ltr, child: Stack(children: [
          const Positioned.fill(child: ColoredBox(color: Colors.white24)),
          if (v.buffered.isNotEmpty) FractionallySizedBox(alignment: Alignment.centerLeft, widthFactor: part(v.buffered.last.end.inMilliseconds), child: const ColoredBox(color: Colors.white54, child: SizedBox.expand())),
          FractionallySizedBox(alignment: Alignment.centerLeft, widthFactor: part(v.position.inMilliseconds), child: ColoredBox(color: color, child: const SizedBox.expand())),
        ]));
      });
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
