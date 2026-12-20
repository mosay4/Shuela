// Mobile/desktop: trust the system roots plus SHUELA's own CA (pinned asset) for every Dart
// HTTP client in the app, including Image.network.
import 'dart:io';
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
