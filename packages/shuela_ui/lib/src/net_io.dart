// Mobile/desktop: trust the system roots plus SHUELA's own CA (pinned asset) for every Dart
// HTTP client in the app, including Image.network.
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/services.dart';

class _ShuelaHttpOverrides extends HttpOverrides {
  _ShuelaHttpOverrides(this.ctx);
  final SecurityContext ctx;
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final c = super.createHttpClient(ctx)
      ..connectionTimeout = const Duration(seconds: 15)
      ..idleTimeout = const Duration(seconds: 30);
    return c;
  }
}

Future<void> installTrust() async {
  final pem = await rootBundle.load('packages/shuela_ui/assets/tls/shuela_ca.pem');
  final ctx = SecurityContext(withTrustedRoots: true)..setTrustedCertificatesBytes(pem.buffer.asUint8List());
  HttpOverrides.global = _ShuelaHttpOverrides(ctx);
}

bool get isWeb => false;

// ---- pictures kept on the phone ----
const _limit = 160 * 1024 * 1024;
Future<Directory>? _dir;
Future<Directory> _pictures() => _dir ??= () async {
      final d = Directory('${(await getApplicationCacheDirectory()).path}/pictures');
      await d.create(recursive: true);
      Future<void>.delayed(const Duration(seconds: 20), () => _trim(d));
      return d;
    }();

/// A stable name for an address (FNV-1a in two halves; also carries its readable end).
String _name(String url) {
  var a = 0x811c9dc5, b = 0x01000193;
  for (final c in url.codeUnits) { a = ((a ^ c) * 16777619) & 0xffffffff; b = ((b + c) * 2654435761) & 0xffffffff; }
  final tail = url.split('/').last.replaceAll(RegExp(r'[^A-Za-z0-9]'), '_');
  return '${a.toRadixString(16)}${b.toRadixString(16)}_${tail.length > 60 ? tail.substring(tail.length - 60) : tail}';
}

Future<Uint8List?> diskRead(String url) async {
  try {
    final f = File('${(await _pictures()).path}/${_name(url)}');
    if (!await f.exists()) return null;
    final b = await f.readAsBytes();
    return b.isEmpty ? null : b;
  } catch (_) { return null; }
}

int _n = 0;
Future<void> diskWrite(String url, Uint8List bytes) async {
  try {
    final path = '${(await _pictures()).path}/${_name(url)}';
    final part = File('$path.${_n++}.part');
    await part.writeAsBytes(bytes, flush: false);
    await part.rename(path);
  } catch (_) {/* shown from memory */}
}

Future<void> diskRemove(String url) async { try { await File('${(await _pictures()).path}/${_name(url)}').delete(); } catch (_) {} }

/// Oldest pictures leave first when the store grows too big.
Future<void> _trim(Directory d) async {
  try {
    final all = <(File, FileStat)>[];
    await for (final f in d.list()) { if (f is File) all.add((f, await f.stat())); }
    var size = all.fold<int>(0, (n, x) => n + x.$2.size);
    all.sort((x, y) => x.$2.modified.compareTo(y.$2.modified));
    for (final x in all) { if (size <= _limit) break; size -= x.$2.size; await x.$1.delete(); }
  } catch (_) {}
}
