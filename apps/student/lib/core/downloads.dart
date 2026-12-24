// Lessons kept inside the app for watching without internet. The files live in the app's private folder:
// no gallery, no file manager and no share button can reach them, they are not backed up, and they
// are removed when the student signs out or the video changes. Several parts are fetched at once and a stopped
// download continues from where it was.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shuela_ui/shuela_ui.dart';
import 'app_state.dart';

enum Saved { none, queued, running, done, failed }

class Downloads extends ChangeNotifier {
  Downloads._();
  static final Downloads I = Downloads._();
  static const _part = 2 * 1024 * 1024, _lanes = 4;

  late Directory _dir;
  Map<String, dynamic> _index = {}; // lessonId → {account, version, videoVersion, endsAt, watermark, size, done, parts}
  final List<String> _queue = [];
  final Map<String, String> _course = {};
  final Map<String, double> _progress = {};
  final Set<String> _failed = {};
  String? _current;
  bool _ready = false, _stop = false;
  String? lastError;

  String get _account => AppState.I.token?.substring(0, 8) ?? '_';

  Future<void> init() async {
    if (_ready || kIsWeb) return;
    try {
      _dir = Directory('${(await getApplicationSupportDirectory()).path}/lessons')..createSync(recursive: true);
      final f = File('${_dir.path}/index.json');
      if (f.existsSync()) _index = (jsonDecode(f.readAsStringSync()) as Map).cast<String, dynamic>();
      _ready = true;
      if (!AppState.I.signedIn) await clear();
      notifyListeners();
    } catch (e) { debugPrint('downloads: $e'); _ready = _index.isNotEmpty; }
  }

  void _write() {
    final f = File('${_dir.path}/index.json.new')..writeAsStringSync(jsonEncode(_index), flush: true);
    f.renameSync('${_dir.path}/index.json');
  }

  File _file(String id) => File('${_dir.path}/${id.replaceAll(RegExp(r'[^\w-]'), '')}.${Platform.isIOS ? 'mp4' : 'bin'}');
  Map? _row(String id) { final r = _index[id]; return r is Map && r['account'] == _account ? r : null; }

  Saved state(String id) => _row(id)?['done'] == true ? Saved.done
      : _current == id ? Saved.running
      : _queue.contains(id) ? Saved.queued
      : _failed.contains(id) ? Saved.failed : Saved.none;
  double progress(String id) => _progress[id] ?? 0;
  bool get busy => _current != null || _queue.isNotEmpty;

  /// The saved copy, when it is complete, still this video, and the subscription it was saved under still runs.
  ({File file, String watermark, int endsAt})? ready(String id, {int? videoVersion}) {
    final r = _row(id);
    if (r == null || r['done'] != true) return null;
    if (videoVersion != null && r['videoVersion'] != videoVersion) { remove(id); return null; }
    final f = _file(id);
    if (!f.existsSync()) { remove(id); return null; }
    return (file: f, watermark: (r['watermark'] ?? '') as String, endsAt: r['endsAt'] as int);
  }

  /// After a renewal the same files stay usable until the new end date.
  void extendCourse(String courseId, int endsAt) {
    var changed = false;
    for (final id in _index.keys) { final r = _row(id); if (r != null && r['courseId'] == courseId && r['endsAt'] != endsAt) { r['endsAt'] = endsAt; changed = true; } }
    if (changed && _ready) _write();
  }

  void add(String courseId, Iterable<String> ids) {
    if (!_ready) return;
    for (final id in ids) {
      _course[id] = courseId;
      if (state(id) == Saved.done || _current == id || _queue.contains(id)) continue;
      _failed.remove(id); _queue.add(id);
    }
    notifyListeners();
    _run();
  }

  void cancel(Iterable<String> ids) {
    _queue.removeWhere(ids.contains);
    if (_current != null && ids.contains(_current)) _stop = true;
    notifyListeners();
  }

  void remove(String id) {
    if (!_ready) return;
    cancel([id]);
    _index.remove(id); _failed.remove(id); _progress.remove(id);
    try { final f = _file(id); if (f.existsSync()) f.deleteSync(); } catch (_) {}
    _write();
    notifyListeners();
  }

  /// Sign-out: nothing of the student's course stays on the phone.
  Future<void> clear() async {
    if (!_ready) return;
    _queue.clear(); _stop = true; _failed.clear(); _progress.clear(); _index = {};
    try { for (final f in _dir.listSync().whereType<File>()) { f.deleteSync(); } } catch (_) {}
    notifyListeners();
  }

  Future<void> _run() async {
    if (_current != null) return;
    while (_queue.isNotEmpty) {
      final id = _queue.removeAt(0);
      _current = id; _stop = false; _progress[id] = 0;
      notifyListeners();
      var ok = false;
      for (var attempt = 0; attempt < 4 && !_stop && !ok; attempt++) {
        if (attempt > 0) await Future.delayed(Duration(seconds: 2 * attempt));
        try { await _fetch(id); ok = true; }
        on ApiException catch (e) { lastError = e.isOffline ? null : e.message; if (!e.isOffline) break; }
        on FileSystemException catch (e) { lastError = e.osError?.errorCode == 28 ? 'space' : null; if (lastError == 'space') break; }
        catch (_) { lastError = null; }
      }
      if (!ok && !_stop) _failed.add(id);
      _current = null;
      notifyListeners();
    }
  }

  Future<void> _fetch(String id) async {
    final d = (await AppState.I.api.post('/api/v1/lessons/$id/download') as Map).cast<String, dynamic>();
    final uri = Uri.parse(d['url'] as String);
    final client = HttpClient()..maxConnectionsPerHost = _lanes..connectionTimeout = const Duration(seconds: 20);
    RandomAccessFile? out;
    try {
      final size = (d['size'] as int?) ?? await _length(client, uri);
      var row = _row(id)?.cast<String, dynamic>();
      if (row == null || row['version'] != d['version'] || row['size'] != size || !_file(id).existsSync()) {
        final f = _file(id); if (f.existsSync()) f.deleteSync();
        row = {'account': _account, 'version': d['version'], 'size': size, 'parts': <int>[]};
      }
      row.addAll({'courseId': _course[id], 'videoVersion': d['videoVersion'], 'endsAt': d['endsAt'], 'watermark': d['watermark'], 'done': false});
      _index[id] = row;
      out = await _file(id).open(mode: FileMode.append);
      if (size == null) {
        await _whole(client, uri, out, id);
      } else {
        await out.truncate(math.max(await out.length(), 0) > size ? size : await out.length());
        final have = {...(row['parts'] as List).cast<int>()};
        final count = (size / _part).ceil();
        final todo = [for (var i = 0; i < count; i++) if (!have.contains(i)) i];
        var received = have.fold<int>(0, (a, i) => a + math.min(_part, size - i * _part));
        void show() { _progress[id] = received / size; notifyListeners(); }
        show();
        Future<void> writing = Future.value();
        Future<void> lane() async {
          while (todo.isNotEmpty) {
            if (_stop) throw const _Stopped();
            final i = todo.removeAt(0);
            final from = i * _part, len = math.min(_part, size - from);
            final bytes = await _range(client, uri, from, from + len - 1);
            if (bytes.length != len) throw const HttpException('short part');
            if (_stop) throw const _Stopped();
            final o = out!;
            writing = writing.then((_) async { await o.setPosition(from); await o.writeFrom(bytes); });
            await writing;
            have.add(i); received += len;
            row!['parts'] = have.toList();
            if (_index.containsKey(id)) _write();
            show();
          }
        }
        await Future.wait([for (var k = 0; k < math.min(_lanes, math.max(1, todo.length)); k++) lane()], eagerError: false);
      }
      await out.flush();
      if (_stop || !_index.containsKey(id)) throw const _Stopped();
      row..['done'] = true..remove('parts');
      _failed.remove(id);
      _write();
    } finally {
      try { await out?.close(); } catch (_) {}
      client.close(force: true);
    }
  }

  Future<int?> _length(HttpClient c, Uri uri) async {
    final q = await c.getUrl(uri);
    q.headers.set(HttpHeaders.rangeHeader, 'bytes=0-0');
    final r = await q.close();
    r.listen((_) {}, onError: (_) {}).cancel();
    return r.statusCode == 206 ? int.tryParse((r.headers.value(HttpHeaders.contentRangeHeader) ?? '').split('/').last) : null;
  }

  Future<Uint8List> _range(HttpClient c, Uri uri, int a, int b) async {
    final q = await c.getUrl(uri);
    q.headers.set(HttpHeaders.rangeHeader, 'bytes=$a-$b');
    final r = await q.close().timeout(const Duration(seconds: 30));
    if (r.statusCode != 206 && !(r.statusCode == 200 && a == 0)) throw HttpException('status ${r.statusCode}');
    final buf = BytesBuilder(copy: false);
    await for (final x in r.timeout(const Duration(seconds: 30))) { if (_stop) throw const _Stopped(); buf.add(x); }
    return buf.takeBytes();
  }

  /// A linked video whose host cannot send parts.
  Future<void> _whole(HttpClient c, Uri uri, RandomAccessFile out, String id) async {
    await out.truncate(0); await out.setPosition(0);
    final r = await (await c.getUrl(uri)).close().timeout(const Duration(seconds: 30));
    if (r.statusCode != 200 || (r.headers.contentType?.primaryType == 'text')) throw ApiException(422, 'not_a_file', AppState.I.strings.t('player.video_error'));
    var got = 0;
    await for (final x in r.timeout(const Duration(seconds: 30))) {
      if (_stop) throw const _Stopped();
      await out.writeFrom(x); got += x.length;
      if (r.contentLength > 0) { _progress[id] = got / r.contentLength; notifyListeners(); }
    }
    if (r.contentLength > 0 && got != r.contentLength) throw const HttpException('short file');
  }
}

class _Stopped implements Exception { const _Stopped(); }
