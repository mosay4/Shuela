// Web: the browser manages TLS.
import 'dart:typed_data';

Future<void> installTrust() async {}
bool get isWeb => true;

// The browser keeps pictures itself.
Future<Uint8List?> diskRead(String url) async => null;
Future<void> diskWrite(String url, Uint8List bytes) async {}
Future<void> diskRemove(String url) async {}
