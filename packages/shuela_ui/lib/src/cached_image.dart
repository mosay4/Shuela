// Pictures that appear at once: a copy sized for the screen is asked from the server, and it stays on
// the phone, so the next opening needs no network. Published files never change under the same id.
import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'net_io.dart' if (dart.library.js_interop) 'net_web.dart' as net;

final _client = http.Client();
final Map<String, Future<Uint8List>> _loading = {};

/// Bytes of a picture: from the phone when it is there, otherwise from the server (and then kept).
Future<Uint8List> pictureBytes(String url, {Map<String, String>? headers}) => _loading[url] ??= () async {
      try {
        final saved = await net.diskRead(url);
        if (saved != null) return saved;
        final r = await _client.get(Uri.parse(url), headers: headers).timeout(const Duration(seconds: 30));
        if (r.statusCode != 200 || r.bodyBytes.isEmpty) throw http.ClientException('picture ${r.statusCode}');
        unawaited(net.diskWrite(url, r.bodyBytes));
        return r.bodyBytes;
      } finally {
        unawaited(Future.microtask(() { _loading.remove(url); }));
      }
    }();

/// Brings pictures to the phone before they are needed, a few at a time.
Future<void> fetchPictures(Iterable<String> urls) async {
  final wait = urls.where((u) => u.isNotEmpty).toSet().toList();
  Future<void> lane() async {
    while (wait.isNotEmpty) {
      final u = wait.removeAt(0);
      try { await pictureBytes(u); } catch (_) {/* shown when opened */}
    }
  }
  if (!net.isWeb) await Future.wait([lane(), lane(), lane()]);
}

@immutable
class CachedPicture extends ImageProvider<CachedPicture> {
  const CachedPicture(this.url, {this.headers});
  final String url;
  final Map<String, String>? headers;

  @override
  Future<CachedPicture> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(CachedPicture key, ImageDecoderCallback decode) => MultiFrameImageStreamCompleter(codec: _codec(decode), scale: 1, debugLabel: url);

  Future<ui.Codec> _codec(ImageDecoderCallback decode) async {
    try {
      return await decode(await ui.ImmutableBuffer.fromUint8List(await pictureBytes(url, headers: headers)));
    } catch (_) {
      // A failed or damaged picture is asked for again the next time it is shown.
      unawaited(net.diskRemove(url));
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(this));
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) => other is CachedPicture && other.url == url;
  @override
  int get hashCode => url.hashCode;
}

/// A picture from the server with a quiet fade the first time only.
class NetPicture extends StatelessWidget {
  const NetPicture(this.url, {super.key, this.fit = BoxFit.cover, this.width, this.height, this.headers, this.fallback, this.alignment = Alignment.center});
  final String url;
  final BoxFit fit;
  final double? width, height;
  final Map<String, String>? headers;
  final Widget? fallback;
  final AlignmentGeometry alignment;
  @override
  Widget build(BuildContext context) => Image(
        image: net.isWeb ? NetworkImage(url, headers: headers) : CachedPicture(url, headers: headers),
        fit: fit, width: width, height: height, alignment: alignment, gaplessPlayback: true, filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => fallback ?? SizedBox(width: width, height: height),
        frameBuilder: (_, child, frame, sync) => sync ? child : AnimatedOpacity(opacity: frame == null ? 0 : 1, duration: const Duration(milliseconds: 180), child: child),
      );
}
