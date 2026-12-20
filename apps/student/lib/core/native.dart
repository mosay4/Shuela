// Small native bridge: screen-capture protection for lesson video, device model, stable install id.
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class Native {
  static const _ch = MethodChannel('shuela/native');
  static const _store = FlutterSecureStorage(aOptions: AndroidOptions(), iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device));

  /// Android: FLAG_SECURE (blocks screenshots/recording/recents preview). iOS: no-op (capture is
  /// detected through [isCaptured] and the video is hidden while a recording is active).
  static Future<void> secure(bool on) async {
    try { await _ch.invokeMethod('secure', on); } catch (_) {}
  }

  static Future<bool> isCaptured() async {
    try { return (await _ch.invokeMethod<bool>('isCaptured')) ?? false; } catch (_) { return false; }
  }

  static Future<({String model, String platform})> device() async {
    String model = 'device';
    try { model = (await _ch.invokeMethod<String>('model')) ?? model; } catch (_) {}
    final platform = defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';
    return (model: model, platform: platform);
  }

  /// Random per-install identifier (never hardware identifiers). Kept in Keychain/Keystore.
  static Future<String> fingerprint() async {
    var id = await _store.read(key: 'device_fp');
    if (id == null || id.length < 16) {
      final r = Random.secure();
      id = List.generate(32, (_) => r.nextInt(16).toRadixString(16)).join();
      await _store.write(key: 'device_fp', value: id);
    }
    return id;
  }

  static Future<String?> readToken() => _store.read(key: 'session');
  static Future<void> writeToken(String? t) => t == null ? _store.delete(key: 'session') : _store.write(key: 'session', value: t);
}
