// HTTP client for the SHUELA API: auth header, language, typed errors, ETag + offline cache,
// request de-duplication and multipart uploads.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'net_io.dart' if (dart.library.js_interop) 'net_web.dart' as net;

class ApiException implements Exception {
  ApiException(this.status, this.code, this.message, [this.details]);
  final int status;
  final String code;
  final String message;
  final dynamic details;
  bool get isOffline => status == 0;
  bool get isAuth => status == 401;
  @override
  String toString() => message;
}

typedef TokenProvider = Future<String?> Function();

class Api {
  Api({required this.baseUrl, required this.token, this.lang = 'ar', this.onUnauthorized, this.extraHeaders = const {}, http.Client? client}) : _client = client ?? http.Client();
  final String baseUrl;
  final TokenProvider token;
  String lang;
  final void Function(ApiException e)? onUnauthorized;
  final Map<String, String> extraHeaders;
  final http.Client _client;
  final Map<String, Future<dynamic>> _inflight = {};

  static Future<void> init() => net.installTrust();
  static bool get isWeb => net.isWeb;

  String media(String? fileId) => fileId == null ? '' : '$baseUrl/media/p/$fileId';
  String url(String path) => '$baseUrl$path';

  Future<Map<String, String>> headers({bool json = true}) async {
    final t = await token();
    return {
      if (json) 'content-type': 'application/json',
      'accept-language': lang,
      if (t != null) 'authorization': 'Bearer $t',
      ...extraHeaders,
    };
  }

  dynamic _decode(http.Response r) {
    final text = utf8.decode(r.bodyBytes);
    dynamic body;
    try { body = text.isEmpty ? null : jsonDecode(text); } catch (_) { body = text; }
    if (r.statusCode >= 200 && r.statusCode < 300) return body;
    final err = body is Map && body['error'] is Map ? body['error'] as Map : const {};
    final e = ApiException(r.statusCode, (err['code'] ?? 'http_${r.statusCode}').toString(), (err['message'] ?? (lang == 'ar' ? 'حدث خطأ غير متوقع' : 'Something went wrong')).toString(), err['details']);
    if (r.statusCode == 401) onUnauthorized?.call(e);
    throw e;
  }

  Future<dynamic> _send(Future<http.Response> Function() f) async {
    try {
      final r = await f().timeout(const Duration(seconds: 30));
      return _decode(r);
    } on ApiException {
      rethrow;
    } on TimeoutException {
      throw ApiException(0, 'timeout', lang == 'ar' ? 'انتهت مهلة الاتصال، تحقق من الشبكة' : 'Connection timed out');
    } catch (_) {
      throw ApiException(0, 'offline', lang == 'ar' ? 'لا يوجد اتصال بالإنترنت' : 'You are offline');
    }
  }

  /// GETs are de-duplicated: concurrent identical requests share one network call.
  /// The cleanup callback must return nothing: `whenComplete` waits on a returned Future, and
  /// `Map.remove` returns this very request's future, which made every GET wait on itself.
  Future<dynamic> get(String path, {Map<String, String>? query}) {
    final uri = Uri.parse(url(path)).replace(queryParameters: query?.isEmpty == true ? null : query);
    final key = uri.toString();
    final existing = _inflight[key];
    if (existing != null) return existing;
    final f = _send(() async => _client.get(uri, headers: await headers()));
    _inflight[key] = f;
    f.then<void>((_) {}, onError: (_) {}).whenComplete(() { _inflight.remove(key); });
    return f;
  }

  Future<dynamic> post(String path, [Object? body]) => _send(() async => _client.post(Uri.parse(url(path)), headers: await headers(), body: jsonEncode(body ?? {})));
  Future<dynamic> put(String path, [Object? body]) => _send(() async => _client.put(Uri.parse(url(path)), headers: await headers(), body: jsonEncode(body ?? {})));
  Future<dynamic> patch(String path, [Object? body]) => _send(() async => _client.patch(Uri.parse(url(path)), headers: await headers(), body: jsonEncode(body ?? {})));
  Future<dynamic> delete(String path) => _send(() async => _client.delete(Uri.parse(url(path)), headers: await headers()));

  /// multipart/form-data upload with one file field.
  Future<dynamic> upload(String path, Uint8List bytes, String filename, {String field = 'file', Map<String, String>? query, String method = 'POST'}) async {
    return _send(() async {
      final req = http.MultipartRequest(method, Uri.parse(url(path)).replace(queryParameters: query));
      req.headers.addAll(await headers(json: false));
      req.files.add(http.MultipartFile.fromBytes(field, bytes, filename: filename));
      return http.Response.fromStream(await _client.send(req));
    });
  }

  /// Raw streamed body upload (large videos).
  Future<dynamic> putStream(String path, Stream<List<int>> stream, int length, {Map<String, String>? query, void Function(int sent)? onProgress}) async {
    return _send(() async {
      final req = http.StreamedRequest('PUT', Uri.parse(url(path)).replace(queryParameters: query));
      req.headers.addAll(await headers(json: false));
      req.headers['content-type'] = 'application/octet-stream';
      req.contentLength = length;
      var sent = 0;
      stream.listen((chunk) { sent += chunk.length; onProgress?.call(sent); req.sink.add(chunk); }, onDone: () => req.sink.close(), onError: (Object e) => req.sink.addError(e), cancelOnError: true);
      return http.Response.fromStream(await _client.send(req));
    });
  }

  Future<Uint8List> bytes(String path, {Map<String, String>? extra}) async {
    final r = await _client.get(Uri.parse(url(path)), headers: {...await headers(json: false), ...?extra}).timeout(const Duration(seconds: 60));
    if (r.statusCode != 200) _decode(r);
    return r.bodyBytes;
  }

  /// GET with ETag: returns cached JSON on 304 or when offline (with `fromCache: true`).
  Future<({dynamic data, bool fromCache})> cachedGet(String path, String cacheKey) async {
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString('c:$cacheKey');
    final etag = prefs.getString('e:$cacheKey');
    try {
      final h = await headers();
      if (etag != null && cached != null) h['if-none-match'] = etag;
      final r = await _client.get(Uri.parse(url(path)), headers: h).timeout(const Duration(seconds: 20));
      if (r.statusCode == 304 && cached != null) return (data: jsonDecode(cached), fromCache: false);
      final data = _decode(r);
      await prefs.setString('c:$cacheKey', utf8.decode(r.bodyBytes));
      final et = r.headers['etag'];
      if (et != null) {
        await prefs.setString('e:$cacheKey', et);
      } else {
        await prefs.remove('e:$cacheKey');
      }
      return (data: data, fromCache: false);
    } on ApiException catch (e) {
      if (e.isOffline && cached != null) return (data: jsonDecode(cached), fromCache: true);
      rethrow;
    } catch (_) {
      if (cached != null) return (data: jsonDecode(cached), fromCache: true);
      throw ApiException(0, 'offline', lang == 'ar' ? 'لا يوجد اتصال بالإنترنت' : 'You are offline');
    }
  }

  /// Account-scoped JSON cache (cleared on sign-out) for personal screens when offline.
  static Future<void> putLocal(String account, String key, Object data) async => (await SharedPreferences.getInstance()).setString('u:$account:$key', jsonEncode(data));
  static Future<dynamic> getLocal(String account, String key) async {
    final s = (await SharedPreferences.getInstance()).getString('u:$account:$key');
    return s == null ? null : jsonDecode(s);
  }
  static Future<void> clearAccount(String account) async {
    final p = await SharedPreferences.getInstance();
    for (final k in p.getKeys().where((k) => k.startsWith('u:$account:')).toList()) { await p.remove(k); }
  }
}
