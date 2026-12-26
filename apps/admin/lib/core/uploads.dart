// Uploads that keep going while the administrator does other things: the file goes up in pieces,
// six at a time; a dropped connection repeats only the missing pieces, and several files wait in line. Lesson videos, a tool's demo video and a tool's files.
import 'dart:async';
import 'dart:typed_data';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:shuela_ui/shuela_ui.dart';
import 'state.dart';

enum UploadPhase { waiting, sending, finishing, failed }

class VideoUpload {
  /// A lesson's video.
  VideoUpload(this.lessonId, this.title, this.file, this.size, this.reset, {bool? farouq})
      : path = '/api/v1/admin/lessons/$lessonId/uploads', extra = {'resetProgress': reset, 'farouq': ?farouq};
  /// Something of the store: `target` is demo or file.
  VideoUpload.tool(String toolId, String target, this.title, this.file, this.size)
      : lessonId = target == 'demo' ? 'demo:$toolId' : 'file:$toolId:$title', reset = false,
        path = '/api/v1/admin/tools/$toolId/uploads', extra = {'target': target, 'name': title};
  /// What it belongs to: a lesson's id, or `demo:<tool>` / `file:<tool>:<name>`.
  final String lessonId, title;
  final String path;
  final Map<String, dynamic> extra;
  final PlatformFile file;
  final int size;
  final bool reset;
  UploadPhase phase = UploadPhase.waiting;
  String? session, error;
  int chunk = 2 * 1048576;
  final Set<int> have = {};
  bool cancelled = false;
  int get count => (size / chunk).ceil();
  double get progress => size == 0 ? 0 : (have.length / count).clamp(0, 1).toDouble();
}

class Uploads extends ChangeNotifier {
  Uploads._();
  static final Uploads I = Uploads._();
  static const _lanes = 6;
  final List<VideoUpload> items = [];
  /// Rises each time a video is ready, so open pages show it.
  final finished = ValueNotifier<int>(0);
  bool _running = false;

  Api get _api => AdminState.I.api;
  VideoUpload? of(String lessonId) { for (final x in items) { if (x.lessonId == lessonId) return x; } return null; }

  List<VideoUpload> under(String prefix) => [for (final x in items) if (x.lessonId.startsWith(prefix)) x];

  void add(VideoUpload u) {
    final old = of(u.lessonId);
    if (old != null) cancel(old);
    items.add(u);
    notifyListeners();
    _pump();
  }

  void retry(VideoUpload u) { u.phase = UploadPhase.waiting; u.error = null; notifyListeners(); _pump(); }

  void cancel(VideoUpload u) {
    u.cancelled = true;
    items.remove(u);
    notifyListeners();
    final s = u.session;
    if (s != null) _api.delete('/api/v1/admin/uploads-session/$s').then<void>((_) {}, onError: (_) {});
  }

  Future<void> _pump() async {
    if (_running) return;
    _running = true;
    try {
      while (true) {
        final next = items.where((x) => x.phase == UploadPhase.waiting).firstOrNull;
        if (next == null) break;
        try {
          await _run(next);
          if (next.cancelled) continue;
          items.remove(next);
          Sounds.play(Tone.success, volume: 0.4);
          finished.value++;
        } catch (e) {
          if (next.cancelled) continue;
          next.phase = UploadPhase.failed;
          next.error = e is ApiException ? e.message : (AdminState.I.ar ? 'تعذّرت قراءة الملف من الجهاز' : 'Could not read the file');
        }
        notifyListeners();
      }
    } finally { _running = false; }
  }

  Future<void> _begin(VideoUpload u) async {
    final r = await _api.post(u.path, {'size': u.size, ...u.extra});
    u.session = r['id'] as String; u.chunk = r['chunkSize'] as int; u.have.clear();
  }

  Future<void> _run(VideoUpload u) async {
    u.phase = UploadPhase.sending; notifyListeners();
    if (u.session == null) { await _begin(u); }
    else {
      try {
        final r = await _api.get('/api/v1/admin/uploads-session/${u.session}');
        u.have..clear()..addAll((r['received'] as List).cast<int>());
      } on ApiException catch (e) { if (e.status != 404) rethrow; await _begin(u); }
    }
    for (var round = 0; round < 3 && !u.cancelled; round++) {
      if (u.have.length < u.count) await _send(u);
      if (u.cancelled) return;
      u.phase = UploadPhase.finishing; notifyListeners();
      final r = await _finish(u);
      if (r == null) return;
      u.have..clear()..addAll(r);
      u.phase = UploadPhase.sending; notifyListeners();
    }
    if (!u.cancelled) throw ApiException(0, 'incomplete', AdminState.I.ar ? 'لم يكتمل الرفع، أعد المحاولة' : 'Not complete, try again');
  }

  /// Null = the video is in place; otherwise the pieces the server already has.
  Future<List<int>?> _finish(VideoUpload u) async {
    try {
      final r = await _api.post('/api/v1/admin/uploads-session/${u.session}/finish', {}, const Duration(minutes: 15));
      return r['done'] == true ? null : (r['received'] as List).cast<int>();
    } on ApiException catch (e) {
      if (!e.isOffline) rethrow;
    }
    // The connection dropped while the server was preparing the file: it closes the session when done.
    for (var i = 0; i < 60 && !u.cancelled; i++) {
      await Future<void>.delayed(const Duration(seconds: 5));
      try { await _api.get('/api/v1/admin/uploads-session/${u.session}'); }
      on ApiException catch (e) { if (e.status == 404) return null; }
    }
    throw ApiException(0, 'offline', AdminState.I.ar ? 'انقطع الاتصال، أعد المحاولة' : 'Connection lost, try again');
  }

  Future<void> _send(VideoUpload u) async {
    final active = <Future<void>>{};
    Object? failure;
    var index = 0;
    final buf = BytesBuilder(copy: false);

    Future<void> put(int i, Uint8List bytes) async {
      if (u.have.contains(i)) return;
      while (active.length >= _lanes && failure == null) { await Future.any(active); }
      if (failure != null || u.cancelled) return;
      late final Future<void> f;
      f = _piece(u, i, bytes).then<void>((_) { u.have.add(i); notifyListeners(); }, onError: (Object e) { failure ??= e; }).whenComplete(() { active.remove(f); });
      active.add(f);
    }

    await for (final part in u.file.readAsByteStream()) {
      if (u.cancelled || failure != null) break;
      buf.add(part);
      if (buf.length < u.chunk) continue;
      final all = buf.takeBytes();
      var at = 0;
      for (; all.length - at >= u.chunk; at += u.chunk) { await put(index++, Uint8List.sublistView(all, at, at + u.chunk)); }
      if (at < all.length) buf.add(Uint8List.sublistView(all, at));
    }
    if (buf.isNotEmpty && failure == null && !u.cancelled) await put(index, buf.takeBytes());
    await Future.wait(active.toList());
    if (failure != null && !u.cancelled) throw failure!;
  }

  Future<void> _piece(VideoUpload u, int i, Uint8List bytes) async {
    for (var tries = 0; ; tries++) {
      if (u.cancelled) return;
      try { await _api.putBytes('/api/v1/admin/uploads-session/${u.session}/$i', bytes); return; }
      on ApiException catch (e) {
        final again = e.isOffline || e.status == 429 || e.status >= 500;
        if (!again || tries >= 7) rethrow;
        await Future<void>.delayed(Duration(seconds: 1 << tries.clamp(0, 4)));
      }
    }
  }
}
