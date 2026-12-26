// ignore_for_file: deprecated_member_use — the token API is what the server's HTTP v1 sender addresses.
// Notifications in the phone's own notification centre. Firebase delivers them when the app is closed
// or in the background; while it is open the same notification is shown by the app itself. Until
// Firebase is ready on the server, an open app asks the server every few seconds instead.
import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'sounds.dart';

typedef PhoneNote = ({String id, String title, String body, String link, int at});

class PhoneNotes with WidgetsBindingObserver {
  PhoneNotes({required this.signedIn, required this.register, required this.latest, required this.onOpen, required this.onNew, this.quiet});
  final bool Function() signedIn;
  /// Sends the phone's address to the server; returns whether the server can push already.
  final Future<bool> Function(String token) register;
  /// Newest notifications from the server, newest first.
  final Future<List<PhoneNote>> Function() latest;
  final void Function(String link) onOpen;
  /// Something arrived: refresh what is on screen.
  final VoidCallback onNew;
  /// True while nothing may cover the screen (an exam).
  final bool Function()? quiet;

  static const _ch = MethodChannel('shuela/notify');
  static bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool _firebase = false, _pushing = false, _started = false, _asking = false;
  String? _token;
  Timer? _poll;
  late SharedPreferences _prefs;
  List<String> _seen = [];

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _prefs = await SharedPreferences.getInstance();
    _seen = _prefs.getStringList('notes.seen') ?? [];
    WidgetsBinding.instance.addObserver(this);
    _poll = Timer.periodic(const Duration(seconds: 60), (_) => check()) /* the live line calls check() at once; this is the safety net */;
    if (!_android) return;
    _ch.setMethodCallHandler((c) async { if (c.method == 'opened') _open(c.arguments as String?); });
    try { _open(await _ch.invokeMethod<String>('initial')); } catch (_) {}
    try {
      await Firebase.initializeApp();
      final m = FirebaseMessaging.instance;
      _firebase = true;
      m.onTokenRefresh.listen((t) { _token = t; sync(); });
      FirebaseMessaging.onMessage.listen((x) {
        final n = x.notification;
        if (n != null) _show((id: x.data['id']?.toString() ?? x.messageId ?? '', title: n.title ?? '', body: n.body ?? '', link: x.data['link']?.toString() ?? '', at: 0));
      });
      FirebaseMessaging.onMessageOpenedApp.listen((x) => _open(x.data['link']?.toString()));
      _open((await m.getInitialMessage())?.data['link']?.toString());
    } catch (e) { debugPrint('push off: $e'); }
    if (signedIn()) await sync();
  }

  void dispose() { _poll?.cancel(); WidgetsBinding.instance.removeObserver(this); }

  /// After signing in, and at every start: asks permission once and tells the server where to send.
  Future<void> sync() async {
    if (!_started || !_android || !signedIn()) return;
    if (!_asking) { _asking = true; try { await _ch.invokeMethod('permission'); } catch (_) {} }
    if (!_firebase) return;
    try {
      _token ??= await FirebaseMessaging.instance.getToken();
      if (_token != null) _pushing = await register(_token!);
    } catch (_) { _pushing = false; }
  }

  /// A signed-out phone gets a new address, so nothing meant for the last account can reach it.
  Future<void> forget() async {
    _token = null; _pushing = false;
    if (_firebase) { try { await FirebaseMessaging.instance.deleteToken(); } catch (_) {} }
    try { await _ch.invokeMethod('clear'); } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) { if (state == AppLifecycleState.resumed) { if (!_pushing) sync(); check(); } }

  bool _busy = false;
  Future<void> check() async {
    if (_busy || !signedIn() || WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused) return;
    _busy = true;
    try {
      final items = await latest();
      final since = _prefs.getInt('notes.since');
      if (items.isNotEmpty) await _prefs.setInt('notes.since', items.map((x) => x.at).reduce((a, b) => a > b ? a : b));
      if (since != null) for (final n in items.where((x) => x.at > since).toList().reversed) { await _show(n); }
    } catch (_) {/* next time */} finally { _busy = false; }
  }

  Future<void> _show(PhoneNote n) async {
    if (_seen.contains(n.id)) return;
    _seen = [..._seen.skip(_seen.length > 80 ? 20 : 0), n.id];
    _prefs.setStringList('notes.seen', _seen);
    onNew();
    if (quiet?.call() ?? false) return;
    if (_android) { try { await _ch.invokeMethod('show', {'id': n.id, 'title': n.title, 'body': n.body, 'link': n.link}); } catch (_) {} }
    else { Sounds.play(Tone.notify); }
  }

  void _open(String? link) { if (link != null && link.isNotEmpty) onOpen(link); }
}
