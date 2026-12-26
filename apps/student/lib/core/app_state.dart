// Single source of client state: session, preferences, published config (texts/theme/rules/elements),
// catalog and the signed-in student's home data. Screens read it through AppScope.
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shuela_ui/shuela_ui.dart';
import 'downloads.dart';
import 'native.dart';
import 'push.dart';

const kApiBase = String.fromEnvironment('SHUELA_API', defaultValue: 'https://148.230.115.21:19443');

class AppState extends ChangeNotifier {
  AppState._();
  static final AppState I = AppState._();

  late final Api api;
  late SharedPreferences prefs;
  String? token;
  String lang = 'ar';
  ThemeMode themeMode = ThemeMode.light; // day or night only (owner, 21-12)
  bool guest = false;

  Map<String, dynamic> catalog = const {};
  bool catalogFromCache = false;
  Map<String, dynamic>? home;
  int serverOffsetMs = 0;
  Map<String, dynamic> authConfig = const {};
  final ambient = AmbientController();

  /// Fired when the server rejects the session so the UI can return to sign-in.
  final sessionExpired = StreamController<String>.broadcast();

  /// True while an exam is on screen: nothing may cover it.
  bool inExam = false;

  /// Moves when a notification arrives, so an open notifications page shows it at once.
  final noteTick = ValueNotifier<int>(0);

  /// Moves when something published was edited: open pages load themselves again.
  final liveTick = ValueNotifier<int>(0);

  /// What the administration changes reaches this phone the moment it is saved.
  late final live = Live(
    api: () => api, path: '/api/v1/live',
    onChange: (all, mine) async {
      if (mine) { phoneNotes.check(); noteTick.value++; }
      await Future.wait([if (all) refreshCatalog().catchError((_) {}), if (mine) refreshHome().catchError((_) {})]);
      liveTick.value++;
    },
  );

  Map<String, dynamic> get config => (catalog['config'] as Map?)?.cast<String, dynamic>() ?? const {};
  Map<String, dynamic> get rules => (catalog['rules'] as Map?)?.cast<String, dynamic>() ?? const {};
  ShuelaTokens get tokens => ShuelaTokens.fromConfig((config['theme'] as Map?)?.cast<String, dynamic>());
  Strings get strings => Strings(lang, (config['texts'] as Map?)?.cast<String, dynamic>() ?? const {});
  bool get signedIn => token != null;
  int get now => DateTime.now().millisecondsSinceEpoch + serverOffsetMs;
  Map<String, dynamic>? get me => (home?['me'] as Map?)?.cast<String, dynamic>();

  List<Map<String, dynamic>> get courses => ((catalog['courses'] as List?) ?? const []).cast<Map<String, dynamic>>();
  Map<String, dynamic>? course(String id) { for (final c in courses) { if (c['id'] == id) return c; } return null; }

  List<Map<String, dynamic>> get tools => ((catalog['tools'] as List?) ?? const []).cast<Map<String, dynamic>>();
  Map<String, dynamic>? tool(String id) { for (final t in tools) { if (t['id'] == id) return t; } return null; }
  bool ownsTool(String id) => ((home?['ownedTools'] as List?) ?? const []).contains(id);
  Map<String, dynamic>? toolOrder(String id) {
    for (final o in ((home?['toolOrders'] as List?) ?? const [])) { if (o['toolId'] == id) return (o as Map).cast<String, dynamic>(); }
    return null;
  }

  /// Element overrides from the control centre (hidden / sort / label / action).
  Map<String, dynamic> element(String id) => ((config['elements'] as Map?)?[id] as Map?)?.cast<String, dynamic>() ?? const {};
  bool visible(String id) => element(id)['hidden'] != true;

  Map<String, dynamic>? subscription(String courseId) {
    for (final s in ((home?['subscriptions'] as List?) ?? const [])) { if (s['courseId'] == courseId) return (s as Map).cast<String, dynamic>(); }
    return null;
  }

  /// Under review, or a clearer receipt was asked for. An order without a receipt is not a request yet.
  Map<String, dynamic>? openOrder(String courseId) {
    for (final o in ((home?['orders'] as List?) ?? const [])) { if (o['courseId'] == courseId && o['status'] != 'awaiting_receipt') return (o as Map).cast<String, dynamic>(); }
    return null;
  }

  /// The payment for this course was refused and nothing newer followed.
  Map<String, dynamic>? rejected(String courseId) {
    for (final o in ((home?['rejected'] as List?) ?? const [])) { if (o['courseId'] == courseId) return (o as Map).cast<String, dynamic>(); }
    return null;
  }

  Future<void> init() async {
    prefs = await SharedPreferences.getInstance();
    lang = prefs.getString('lang') ?? 'ar';
    final storedTheme = prefs.getInt('theme');
    themeMode = storedTheme == ThemeMode.dark.index ? ThemeMode.dark : storedTheme == ThemeMode.light.index ? ThemeMode.light
        : (WidgetsBinding.instance.platformDispatcher.platformBrightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light);
    Sounds.enabled = prefs.getBool('sounds') ?? true;
    token = await Native.readToken();
    api = Api(baseUrl: kApiBase, token: () async => token, lang: lang, onUnauthorized: _unauthorized);
    guest = token == null && (prefs.getBool('guest') ?? false);
    // Last cached catalog first so the app opens instantly (and offline).
    try { final c = await Api.getLocal('_', 'catalog'); if (c is Map) catalog = c.cast<String, dynamic>(); } catch (_) {}
    if (token != null) { try { final h = await Api.getLocal(token!.substring(0, 8), 'home'); if (h is Map) home = h.cast<String, dynamic>(); } catch (_) {} }
  }

  /// Only a clear answer from the server ends the session. Any other 401 (a request that left before
  /// the token was read, a proxy, a restart) keeps the student signed in.
  void _unauthorized(ApiException e) {
    if (token != null && const ['session_expired', 'session_device_moved'].contains(e.code)) _expire(e.code);
  }

  void _expire(String code) {
    token = null; home = null; _links.clear(); live.restart();
    Native.writeToken(null);
    phoneNotes.forget(); Downloads.I.clear();
    sessionExpired.add(code);
    notifyListeners();
  }

  Future<void> refreshCatalog() async {
    final r = await api.cachedGet('/api/v1/catalog', 'catalog');
    catalog = (r.data as Map).cast<String, dynamic>();
    catalogFromCache = r.fromCache;
    final st = catalog['serverTime'];
    if (st is int && !r.fromCache) serverOffsetMs = st - DateTime.now().millisecondsSinceEpoch;
    if (!r.fromCache) Api.putLocal('_', 'catalog', catalog);
    notifyListeners();
    unawaited(fetchPictures(_firstPictures()));
  }

  /// The pictures of the first screens, brought before the student reaches them.
  Iterable<String> _firstPictures() => [
        media(catalog['farouqPhoto'] as String?, w: 480),
        for (final b in ((catalog['banners'] as List?) ?? const []).cast<Map>()) media(b['image'] as String?, w: 960),
        for (final c in courses) media(c['cover'] as String?, w: 480),
        for (final t in tools) media(t['cover'] as String?, w: 480),
      ];

  final Map<String, ({Future<dynamic> answer, int at})> _links = {};
  /// Asks for a lesson's stream link before it is opened, so the video starts at once.
  void prepareLesson(String id) {
    final had = _links[id];
    if (had != null && now - had.at < 8 * 60000) return;
    final f = api.post('/api/v1/lessons/$id/play?ahead=1');
    _links[id] = (answer: f, at: now);
    f.then<void>((_) {}, onError: (_) { _links.remove(id); });
  }
  /// The prepared link, used once; a fresh one when there is none or it is getting old.
  Future<dynamic> lessonLink(String id) async {
    final had = _links.remove(id);
    if (had != null && now - had.at < 8 * 60000) { try { return await had.answer; } catch (_) {} }
    return api.post('/api/v1/lessons/$id/play');
  }

  Future<void> refreshHome() async {
    if (token == null) { home = null; notifyListeners(); return; }
    try {
      final h = await api.get('/api/v1/me/home');
      home = (h as Map).cast<String, dynamic>();
      final st = home!['serverTime'];
      if (st is int) serverOffsetMs = st - DateTime.now().millisecondsSinceEpoch;
      Api.putLocal(token!.substring(0, 8), 'home', home!);
      for (final x in ((home!['subscriptions'] as List?) ?? const [])) { if (x['state'] == 'active' && x['endsAt'] is int) Downloads.I.extendCourse(x['courseId'] as String, x['endsAt'] as int); }
      syncProgress();
      final l = me?['lang'];
      if (l is String && l != lang && prefs.getString('lang') == null) await setLang(l, sync: false);
    } on ApiException catch (e) {
      if (!e.isOffline) rethrow;
    }
    notifyListeners();
  }

  /// Sends watched parts; what could not be sent waits on the phone and goes with the next one.
  Future<void> syncProgress([Map<String, dynamic>? item]) async {
    final t = token;
    if (t == null) return;
    final key = 'u:${t.substring(0, 8)}:progress';
    final wait = [...(jsonDecode(prefs.getString(key) ?? '[]') as List), ?item];
    if (wait.isEmpty) return;
    await prefs.setString(key, jsonEncode(wait.length > 60 ? wait.sublist(wait.length - 60) : wait));
    if (_syncing) return;
    _syncing = true;
    try {
      await api.post('/api/v1/progress/sync', {'items': wait.length > 60 ? wait.sublist(wait.length - 60) : wait});
      final now = (jsonDecode(prefs.getString(key) ?? '[]') as List);
      now.length > wait.length ? await prefs.setString(key, jsonEncode(now.sublist(wait.length))) : await prefs.remove(key);
    } on ApiException catch (e) {
      if (!e.isOffline && e.status < 500) await prefs.remove(key); // refused for good, not a network matter
    } catch (_) {} finally { _syncing = false; }
  }
  bool _syncing = false;

  Future<void> loadAuthConfig() async {
    try { authConfig = ((await api.get('/api/v1/auth/config')) as Map).cast<String, dynamic>(); } catch (_) {}
  }

  Future<void> signedInWith(String t) async {
    token = t; guest = false;
    await Native.writeToken(t);
    await prefs.remove('guest');
    await refreshHome();
    phoneNotes.sync(); live.restart();
    notifyListeners();
  }

  Future<void> continueAsGuest() async { guest = true; await prefs.setBool('guest', true); notifyListeners(); }

  Future<void> logout() async {
    final t = token;
    try { await api.post('/api/v1/auth/logout'); } catch (_) {}
    if (t != null) await Api.clearAccount(t.substring(0, 8));
    await Downloads.I.clear();
    phoneNotes.forget();
    token = null; home = null; guest = false; _links.clear(); live.restart();
    await prefs.remove('guest');
    await Native.writeToken(null);
    notifyListeners();
  }

  Future<void> setLang(String l, {bool sync = true}) async {
    lang = l; api.lang = l;
    await prefs.setString('lang', l);
    ambient.pulse();
    notifyListeners();
    if (sync && token != null) { try { await api.patch('/api/v1/me', {'lang': l}); } catch (_) {} }
  }

  bool get isDark => themeMode == ThemeMode.dark;
  Future<void> setTheme(ThemeMode m) async { themeMode = m; await prefs.setInt('theme', m.index); notifyListeners(); }
  Future<void> setDark(bool v) => setTheme(v ? ThemeMode.dark : ThemeMode.light);
  Future<void> setSounds(bool v) async { Sounds.enabled = v; await prefs.setBool('sounds', v); notifyListeners(); }

  Future<Map<String, dynamic>> deviceBody() async {
    final d = await Native.device();
    final who = await Native.identity();
    return {'fingerprint': who.id, 'legacyFingerprint': ?who.legacy, 'model': d.model, 'platform': d.platform};
  }

  /// Tells the server this phone's permanent identity once (students who signed in on older versions).
  Future<void> syncDevice() async {
    if (token == null || prefs.getString('deviceSynced') == token!.substring(0, 8)) return;
    try {
      await api.post('/api/v1/me/device', {'device': await deviceBody()});
      if (token != null) await prefs.setString('deviceSynced', token!.substring(0, 8));
    } catch (_) {/* next start */}
  }

  String media(String? id, {int? w}) => api.media(id, w: w);
  Map<String, String> get authHeaders => token == null ? const {} : {'authorization': 'Bearer $token'};
  String privateFile(String id) => api.url('/api/v1/files/$id');
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);
  static AppState of(BuildContext c) => c.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
  static AppState read(BuildContext c) => AppState.I;
}

extension AppX on BuildContext {
  AppState get app => AppScope.of(this);
}

/// Shows a friendly message for any API failure (never a fake success).
void showError(BuildContext context, Object e) {
  final s = context.s;
  if (e is ApiException) {
    showToast(context, e.isOffline ? s.t('common.offline') : e.message, icon: e.isOffline ? Icons.wifi_off_rounded : Icons.info_outline_rounded);
  } else {
    showToast(context, s.t('common.error'));
  }
}
