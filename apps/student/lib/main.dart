import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shuela_ui/shuela_ui.dart';
import 'core/app_state.dart';
import 'core/downloads.dart';
import 'core/push.dart';
import 'screens/auth.dart';
import 'screens/splash.dart';
import 'screens/transfer.dart';

final navKey = GlobalKey<NavigatorState>();

/// The home page's context while it exists: where a tapped notification opens.
BuildContext? shellContext;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Api.init();
  await Catalog.load();
  await AppState.I.init();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  runApp(const ShuelaStudentApp());
}

class ShuelaStudentApp extends StatefulWidget {
  const ShuelaStudentApp({super.key});
  @override
  State<ShuelaStudentApp> createState() => _ShuelaStudentAppState();
}

class _ShuelaStudentAppState extends State<ShuelaStudentApp> {
  final app = AppState.I;
  late final _transfers = TransferWatch(navKey);

  @override
  void initState() {
    super.initState();
    _transfers.start();
    Downloads.I.init();
    phoneNotes.start();
    app.live.start();
    app.sessionExpired.stream.listen((code) {
      final nav = navKey.currentState;
      if (nav == null) return;
      nav.pushAndRemoveUntil(shuelaRoute(AuthGate(endedBy: code)), (_) => false);
    });
  }

  @override
  void dispose() { _transfers.stop(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: app,
      child: ListenableBuilder(
        listenable: app,
        builder: (context, _) {
          final k = app.tokens;
          final strings = app.strings;
          return MaterialApp(
            navigatorKey: navKey,
            debugShowCheckedModeBanner: false,
            title: strings.t('splash.org_name'),
            theme: buildShuelaTheme(k, Brightness.light),
            darkTheme: buildShuelaTheme(k, Brightness.dark),
            themeMode: app.themeMode,
            themeAnimationDuration: const Duration(milliseconds: 850),
            themeAnimationCurve: Curves.easeInOutCubic,
            locale: Locale(app.lang),
            supportedLocales: const [Locale('ar'), Locale('en')],
            localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
            builder: (context, child) {
              final theme = Theme.of(context);
              final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
              final dark = app.isDark; // the chosen mode, so the background sweep starts on tap
              return StringsScope(
                strings: strings,
                child: MotionPrefs(
                  reduce: reduce,
                  child: AnnotatedRegion<SystemUiOverlayStyle>(
                    value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(statusBarColor: Colors.transparent, systemNavigationBarColor: Colors.transparent),
                    child: AnimatedAmbientBackground(
                      controller: app.ambient,
                      color: theme.colorScheme.primary,
                      base: dark ? k.darkBg : k.lightBg,
                      enabled: k.ambientEnabled,
                      intensity: k.ambientIntensity * (dark ? 1.25 : 1),
                      speed: k.ambientSpeed,
                      reduceMotion: reduce,
                      child: MediaQuery(
                        data: MediaQuery.of(context).copyWith(textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.35)),
                        child: child!,
                      ),
                    ),
                  ),
                ),
              );
            },
            home: const SplashScreen(),
          );
        },
      ),
    );
  }
}
