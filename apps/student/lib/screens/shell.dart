// Bottom navigation: الرئيسية / دوراتي / (فاروق، مرفوعًا في الوسط) / شهاداتي / حسابي with a sliding glass indicator.
// Tabs keep their state; switching fades the old tab out completely before the new one appears.
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/app_state.dart';
import '../core/push.dart';
import '../main.dart';
import 'account.dart';
import 'auth.dart';
import 'certificates.dart';
import 'farouq_nav.dart';
import 'home.dart';
import 'my_courses.dart';

class ShellController extends InheritedWidget {
  const ShellController({super.key, required this.selectTab, required super.child});
  final void Function(int tab) selectTab;
  static ShellController? of(BuildContext c) => c.getInheritedWidgetOfExactType<ShellController>();
  @override
  bool updateShouldNotify(ShellController old) => false;
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  int _tab = 0;
  final _homeKey = GlobalKey<HomeScreenState>();
  late final _pages = <Widget>[HomeScreen(key: _homeKey), const MyCoursesScreen(), const CertificatesScreen(), const AccountScreen()];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppState.I.syncDevice();
    openWaitingLink();
  }

  @override
  void dispose() { WidgetsBinding.instance.removeObserver(this); shellContext = null; super.dispose(); }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) { AppState.I.refreshHome().catchError((_) {}); AppState.I.refreshCatalog().catchError((_) {}); }
  }

  void _select(int i) {
    if (i == _tab) { if (i == 0) _homeKey.currentState?.scrollToTop(); }
    setState(() => _tab = i);
    AppState.I.ambient.pulse(0.6);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final items = [
      (Icons.home_rounded, Icons.home_outlined, s.t('nav.home')),
      (Icons.play_circle_rounded, Icons.play_circle_outline_rounded, s.t('nav.my_courses')),
      (Icons.workspace_premium_rounded, Icons.workspace_premium_outlined, s.t('nav.certificates')),
      (Icons.person_rounded, Icons.person_outline_rounded, s.t('nav.account')),
    ];
    return ShellController(
      selectTab: _select,
      child: PopScope(
        canPop: _tab == 0,
        onPopInvokedWithResult: (didPop, _) { if (!didPop) _select(0); },
        child: Scaffold(
          extendBody: true,
          body: Stack(fit: StackFit.expand, children: [
            Builder(builder: (context) { shellContext = context; return const SizedBox.shrink(); }),
            Positioned.fill(child: FadeThroughStack(
              index: _tab,
              children: [for (var i = 0; i < _pages.length; i++) i == 0 || context.app.signedIn ? _pages[i] : _GuestGate(index: i)],
            )),
            // The bar reports its full height to the page, so this sits right above Farouq.
            Builder(builder: (context) => Positioned(left: 40, right: 40, bottom: MediaQuery.paddingOf(context).bottom + 4, child: const Center(child: FarouqSays()))),
          ]),
          bottomNavigationBar: _NavBar(items: items, index: _tab, onTap: _select),
        ),
      ),
    );
  }
}

class _NavBar extends StatelessWidget {
  const _NavBar({required this.items, required this.index, required this.onTap});
  final List<(IconData, IconData, String)> items;
  final int index;
  final ValueChanged<int> onTap;
  static const _raise = 24.0;
  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final bottom = MediaQuery.paddingOf(context).bottom;
    // Five places: the middle one belongs to Farouq.
    int slot(int i) => i < 2 ? i : i + 1;
    Widget item(int i) => Expanded(
          child: Pressable(
            onTap: () => onTap(i),
            glow: false,
            semanticLabel: items[i].$3,
            child: SizedBox(
              height: 70,
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                AnimatedSwitcher(duration: const Duration(milliseconds: 250), transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c), child: Icon(i == index ? items[i].$1 : items[i].$2, key: ValueKey(i == index), color: i == index ? cs.primary : context.pal.muted, size: 26)),
                const SizedBox(height: 3),
                AnimatedDefaultTextStyle(duration: const Duration(milliseconds: 250), style: TextStyle(fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily, fontSize: 12, fontWeight: i == index ? FontWeight.w800 : FontWeight.w600, color: i == index ? cs.primary : context.pal.muted), child: Text(items[i].$3, maxLines: 1)),
              ]),
            ),
          ),
        );
    return Padding(
      padding: EdgeInsets.fromLTRB(14, 0, 14, bottom > 0 ? bottom : 12),
      child: SizedBox(
        height: 70 + _raise,
        child: Stack(alignment: Alignment.topCenter, children: [
          Positioned(
            left: 0, right: 0, bottom: 0, height: 70,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(26),
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 20, sigmaY: 20),
                child: Container(
                  decoration: BoxDecoration(color: context.isDark ? const Color(0xD9121215) : const Color(0xE6FFFFFF), borderRadius: BorderRadius.circular(26), border: Border.all(color: context.pal.border)),
                  child: LayoutBuilder(builder: (context, c) {
                    final w = c.maxWidth / 5;
                    final rtl = Directionality.of(context) == TextDirection.rtl;
                    final pos = (rtl ? 4 - slot(index) : slot(index)) * w;
                    return Stack(children: [
                      AnimatedPositioned(
                        duration: const Duration(milliseconds: 380),
                        curve: Curves.easeOutBack,
                        left: pos + w * 0.1,
                        top: 9,
                        width: w * 0.8,
                        height: 52,
                        child: Container(decoration: BoxDecoration(color: cs.primary.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(18))),
                      ),
                      Row(children: [
                        item(0), item(1),
                        Expanded(child: Align(alignment: Alignment.bottomCenter, child: Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(context.t('farouq.title'), maxLines: 1, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: cs.primary))))),
                        item(2), item(3),
                      ]),
                    ]);
                  }),
                ),
              ),
            ),
          ),
          const FarouqNavButton(),
        ]),
      ),
    );
  }
}

/// Guests can browse home; personal tabs explain why and offer sign-in.
class _GuestGate extends StatelessWidget {
  const _GuestGate({required this.index});
  final int index;
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final icon = [Icons.home_rounded, Icons.play_circle_outline_rounded, Icons.workspace_premium_outlined, Icons.person_outline_rounded][index];
    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Reveal(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (index == 3) ...[const ShuelaWordmark(fontSize: 40), const SizedBox(height: 14), Text(s.t('account.guest_welcome'), textAlign: TextAlign.center, style: context.tt.titleMedium), const SizedBox(height: 26)]
              else ...[Container(width: 90, height: 90, decoration: BoxDecoration(shape: BoxShape.circle, color: context.cs.primary.withValues(alpha: 0.08)), child: Icon(icon, size: 42, color: context.cs.primary)), const SizedBox(height: 18), Text(s.t('auth.guest_gate_title'), style: context.tt.titleLarge), const SizedBox(height: 8), Text(s.t('auth.guest_gate_body'), textAlign: TextAlign.center, style: context.tt.bodyLarge?.copyWith(color: context.pal.muted)), const SizedBox(height: 24)],
              PrimaryButton(label: s.t('auth.login_btn'), onPressed: () => go(context, const LoginScreen())),
              const SizedBox(height: 10),
              SoftButton(label: s.t('auth.create_account'), onPressed: () => go(context, const RegisterScreen())),
              if (index == 3) ...[const SizedBox(height: 18), _GuestSettings()],
            ]),
          ),
        ),
      ),
    );
  }
}

class _GuestSettings extends StatelessWidget {
  @override
  Widget build(BuildContext context) => const AccountSettingsCard();
}
