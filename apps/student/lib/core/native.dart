// Small native bridge: screen-capture protection for lesson video, device model, and the two things
// that keep a student signed in for good: the phone's permanent identity and the saved session.
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Native {
  static const _ch = MethodChannel('shuela/native');
  static const _store = FlutterSecureStorage(aOptions: AndroidOptions(), iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device));

  /// Android: FLAG_SECURE (blocks screenshots/recording/recents preview). iOS: no-op (capture is
  /// detected through [isCaptured] and the video is hidden while a recording is active).
  static Future<void> secure(bool on) async {
    try { await _ch.invokeMethod('secure', on); } catch (_) {}
  }

  /// The screen stays lit while a lesson plays.
  static Future<void> awake(bool on) async { try { await _ch.invokeMethod('awake', on); } catch (_) {} }

  /// Puts a file into the phone's Downloads; false where the system has no such folder for apps.
  static Future<bool> saveDownload(String path, String name, String mime) async {
    try { return (await _ch.invokeMethod<bool>('saveDownload', {'path': path, 'name': name, 'mime': mime})) ?? false; } catch (_) { return false; }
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

  static Future<String?> _read(String key) async { try { return await _store.read(key: key); } catch (_) { return null; } }
  static Future<void> _write(String key, String? v) async { try { v == null ? await _store.delete(key: key) : await _store.write(key: key, value: v); } catch (_) {} }

  /// Who this phone is. Android: the id the system gives this app on this phone, unchanged by updates
  /// and reinstalls. iPhone: an id in the Keychain, which also survives a reinstall.
  /// `legacy` is the random id earlier versions used; the server swaps it once for the permanent one.
  static Future<({String id, String? legacy})> identity() async {
    final old = await _read('device_fp');
    String? sys;
    try { sys = await _ch.invokeMethod<String>('deviceId'); } catch (_) {}
    if (sys != null && sys.length >= 8) return (id: 'android-id:$sys', legacy: old);
    if (old != null && old.length >= 16) return (id: old, legacy: null);
    final r = Random.secure();
    final id = List.generate(32, (_) => r.nextInt(16).toRadixString(16)).join();
    await _write('device_fp', id);
    return (id: id, legacy: null);
  }

  // The session is kept in the Keystore/Keychain, with a second copy in the app's private storage:
  // some phones lose Keystore entries after a system update, and that must not sign the student out.
  static const _mirror = 'session_copy';
  static Future<String?> readToken() async {
    final t = await _read('session');
    if (t != null && t.isNotEmpty) return t;
    if (defaultTargetPlatform != TargetPlatform.android) return null;
    final copy = (await SharedPreferences.getInstance()).getString(_mirror);
    if (copy != null) await _write('session', copy);
    return copy;
  }

  static Future<void> writeToken(String? t) async {
    await _write('session', t);
    if (defaultTargetPlatform != TargetPlatform.android) return;
    final p = await SharedPreferences.getInstance();
    t == null ? await p.remove(_mirror) : await p.setString(_mirror, t);
  }
}
