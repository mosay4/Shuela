// Admin client state: session, preferences, badges (the live line tells when to look), helpers for bilingual labels.
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shuela_ui/shuela_ui.dart';
import 'push.dart';

/// Web builds served from the API host use the same origin; apps use the configured server.
const _apiDefine = String.fromEnvironment('SHUELA_API', defaultValue: 'https://148.230.115.21:19443');
String get kApiBase => kIsWeb && Uri.base.scheme.startsWith('http') && !Uri.base.host.contains('localhost') ? Uri.base.origin : _apiDefine;

class AdminState extends ChangeNotifier {
  AdminState._();
  static final AdminState I = AdminState._();

  static const _store = FlutterSecureStorage();
  late final Api api;
  late SharedPreferences prefs;
  String? token;
  Map<String, dynamic>? me;
  String lang = 'ar';
  ThemeMode themeMode = ThemeMode.light; // day or night only (owner, 21-12)
  bool hideMoney = false;
  Map<String, dynamic> badges = const {};
  /// Rises whenever anything changes on the server, so open pages show it at once.
  final liveTick = ValueNotifier<int>(0);
  late final _live = Live(api: () => api, path: '/api/v1/admin/live', when: () => signedIn, onChange: (_, _) { liveTick.value++; refreshBadges(); });
  final ambient = AmbientController();
  final expired = StreamController<void>.broadcast();
  /// Rises with every new notification, so open lists refresh.
  final noteTick = ValueNotifier<int>(0);

  bool get ar => lang == 'ar';
  bool get signedIn => token != null;
  bool get isOwner => me?['role'] == 'owner';

  Future<void> init() async {
    prefs = await SharedPreferences.getInstance();
    lang = prefs.getString('lang') ?? 'ar';
    final storedTheme = prefs.getInt('theme');
    themeMode = storedTheme == ThemeMode.dark.index ? ThemeMode.dark : storedTheme == ThemeMode.light.index ? ThemeMode.light
        : (WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light);
    hideMoney = prefs.getBool('hideMoney') ?? false;
    Sounds.enabled = prefs.getBool('sounds') ?? true;
    try { token = await _store.read(key: 'admin_session'); } catch (_) {}
    api = Api(baseUrl: kApiBase, token: () async => token, lang: lang, extraHeaders: const {'x-admin': '1'}, onUnauthorized: (_) {
      if (token != null) { token = null; me = null; _store.delete(key: 'admin_session'); expired.add(null); notifyListeners(); }
    });
  }

  Future<bool> restore() async {
    if (token == null) return false;
    try {
      final r = await api.get('/api/v1/admin/me');
      me = (r['admin'] as Map).cast<String, dynamic>();
      _startLive();
      notifyListeners();
      return true;
    } on ApiException catch (e) {
      return e.isOffline && token != null;
    }
  }

  Future<void> login(String username, String password) async {
    final r = await api.post('/api/v1/admin/auth/login', {'username': username, 'password': password});
    token = r['token'] as String;
    me = (r['admin'] as Map).cast<String, dynamic>();
    await _store.write(key: 'admin_session', value: token);
    _startLive();
    notifyListeners();
    phoneNotes.sync();
  }

  Future<void> logout() async {
    await phoneNotes.forget();
    try { await api.post('/api/v1/admin/auth/logout'); } catch (_) {}
    token = null; me = null;
    await _store.delete(key: 'admin_session');
    notifyListeners();
  }

  void _startLive() {
    refreshBadges();
    _live.start();
    _live.restart();
  }

  Future<void> refreshBadges() async {
    try {
      final b = ((await api.get('/api/v1/admin/badges')) as Map).cast<String, dynamic>();
      final before = (badges['orders'] ?? 0) + (badges['requests'] ?? 0) + (badges['support'] ?? 0);
      final after = (b['orders'] ?? 0) + (b['requests'] ?? 0) + (b['support'] ?? 0);
      if (badges.isNotEmpty && after > before) Sounds.play(Tone.notify, volume: 0.5);
      badges = b;
      final n = (b['notifications'] ?? 0) as int;
      if (n < (prefs.getInt('feedSeen') ?? 0)) await prefs.setInt('feedSeen', n);
      notifyListeners();
    } catch (_) {}
  }

  /// Notifications of the last day that were not opened on this device.
  int get newNotes => (((badges['notifications'] ?? 0) as int) - (prefs.getInt('feedSeen') ?? 0)).clamp(0, 99);
  Future<void> notesSeen() async { await prefs.setInt('feedSeen', (badges['notifications'] ?? 0) as int); notifyListeners(); }

  Future<void> setLang(String l) async { lang = l; api.lang = l; await prefs.setString('lang', l); ambient.pulse(); notifyListeners(); }
  bool get isDark => themeMode == ThemeMode.dark;
  Future<void> setTheme(ThemeMode m) async { themeMode = m; await prefs.setInt('theme', m.index); notifyListeners(); }
  Future<void> setDark(bool v) => setTheme(v ? ThemeMode.dark : ThemeMode.light);
  Future<void> setHideMoney(bool v) async { hideMoney = v; await prefs.setBool('hideMoney', v); notifyListeners(); }

  /// Private files (receipts, support images) need the admin session; fetched as bytes so it works on web too.
  Future<Uint8List> privateBytes(String fileId) => api.bytes('/api/v1/files/$fileId');
  String media(String? id, {int? w}) => api.media(id, w: w);
}

class AdminScope extends InheritedNotifier<AdminState> {
  const AdminScope({super.key, required AdminState state, required super.child}) : super(notifier: state);
  static AdminState of(BuildContext c) => c.dependOnInheritedWidgetOfExactType<AdminScope>()!.notifier!;
}

extension AdminX on BuildContext {
  AdminState get st => AdminScope.of(this);
  /// Bilingual inline label for admin screens.
  String L(String ar, String en) => AdminScope.of(this).ar ? ar : en;
}

String moneyOrHidden(int minor, String currency) => AdminState.I.hideMoney ? '•••' : money(minor, currency, ar: AdminState.I.ar);

void showErr(BuildContext context, Object e) {
  if (e is ApiException) { showToast(context, e.isOffline ? context.L('لا يوجد اتصال', 'Offline') : e.message); } else { showToast(context, context.L('حدث خطأ غير متوقع', 'Unexpected error')); }
}
