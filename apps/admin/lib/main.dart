import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shuela_ui/shuela_ui.dart';
import 'core/push.dart';
import 'core/state.dart';
import 'screens/login.dart';
import 'screens/shell.dart';

final navKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Api.init();
  await Catalog.load();
  await AdminState.I.init();
  final ok = await AdminState.I.restore();
  runApp(ShuelaAdminApp(signedIn: ok));
}

class ShuelaAdminApp extends StatefulWidget {
  const ShuelaAdminApp({super.key, required this.signedIn});
  final bool signedIn;
  @override
  State<ShuelaAdminApp> createState() => _ShuelaAdminAppState();
}

class _ShuelaAdminAppState extends State<ShuelaAdminApp> {
  final st = AdminState.I;
  @override
  void initState() {
    super.initState();
    st.expired.stream.listen((_) => navKey.currentState?.pushAndRemoveUntil(shuelaRoute(const LoginScreen()), (_) => false));
    phoneNotes.start();
  }

  @override
  Widget build(BuildContext context) {
    return AdminScope(
      state: st,
      child: ListenableBuilder(
        listenable: st,
        builder: (context, _) {
          const k = ShuelaTokens();
          return MaterialApp(
            navigatorKey: navKey,
            debugShowCheckedModeBanner: false,
            title: st.ar ? 'شعلة — الإدارة' : 'SHUELA Admin',
            theme: buildShuelaTheme(k, Brightness.light),
            darkTheme: buildShuelaTheme(k, Brightness.dark),
            themeMode: st.themeMode,
            themeAnimationDuration: const Duration(milliseconds: 850),
            themeAnimationCurve: Curves.easeInOutCubic,
            locale: Locale(st.lang),
            supportedLocales: const [Locale('ar'), Locale('en')],
            localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
            builder: (context, child) {
              final theme = Theme.of(context);
              final dark = st.isDark; // the chosen mode, so the background sweep starts on tap
              return StringsScope(
                strings: Strings(st.lang, const {}),
                child: MotionPrefs(
                  reduce: MediaQuery.maybeDisableAnimationsOf(context) ?? false,
                  child: AnnotatedRegion<SystemUiOverlayStyle>(
                    value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(statusBarColor: Colors.transparent),
                    child: AnimatedAmbientBackground(controller: st.ambient, color: theme.colorScheme.primary, base: dark ? k.darkBg : k.lightBg, intensity: dark ? 1.2 : 0.9, child: child!),
                  ),
                ),
              );
            },
            home: widget.signedIn ? const AdminShell() : const LoginScreen(),
          );
        },
      ),
    );
  }
}
