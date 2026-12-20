// Design tokens (defaults = approved identity; overridable from the control centre within bounds)
// and the Material theme built from them for light and dark.
import 'package:flutter/material.dart';
import 'motion.dart';

const kRed = Color(0xFFA00102);
const kMilk = Color(0xFFF1F2F6);
const kBlack = Color(0xFF000000);
const kSuccess = Color(0xFF1E8E4E);

/// Parses #RRGGBB or #RRGGBBAA (CSS order) into a Color.
Color parseHex(String? hex, Color fallback) {
  if (hex == null || !hex.startsWith('#')) return fallback;
  final h = hex.substring(1);
  if (h.length != 6 && h.length != 8) return fallback;
  final v = int.tryParse(h, radix: 16);
  if (v == null) return fallback;
  if (h.length == 6) return Color(0xFF000000 | v);
  final rgb = v >> 8, a = v & 0xFF;
  return Color((a << 24) | rgb);
}

class ShuelaTokens {
  const ShuelaTokens({
    this.lightBg = kMilk,
    this.lightPrimary = kRed,
    this.lightText = kBlack,
    this.lightCard = const Color(0xB8FFFFFF),
    this.darkBg = kBlack,
    this.darkPrimary = kRed,
    this.darkText = const Color(0xFFF4F4F6),
    this.darkCard = const Color(0xCC16161A),
    this.success = kSuccess,
    this.radius = 18,
    this.borderOpacity = 0.08,
    this.shadowOpacity = 0.06,
    this.fontFamily = 'Almarai',
    this.ambientEnabled = true,
    this.ambientIntensity = 1.0,
    this.ambientSpeed = 1.0,
    this.pageMs = 420,
    this.splashFirstMs = 2000,
    this.splashWelcomeMs = 1800,
    this.splashLaterMs = 2000,
    this.flameSwapFirstMs = 4000,
    this.flameSwapEveryMs = 7000,
  });

  final Color lightBg, lightPrimary, lightText, lightCard, darkBg, darkPrimary, darkText, darkCard, success;
  final double radius, borderOpacity, shadowOpacity, ambientIntensity, ambientSpeed;
  final String fontFamily;
  final bool ambientEnabled;
  final int pageMs, splashFirstMs, splashWelcomeMs, splashLaterMs, flameSwapFirstMs, flameSwapEveryMs;

  factory ShuelaTokens.fromConfig(Map<String, dynamic>? t) {
    const d = ShuelaTokens();
    if (t == null) return d;
    double n(String k, double def) => (t[k] is num) ? (t[k] as num).toDouble() : def;
    int i(String k, int def) => (t[k] is num) ? (t[k] as num).round() : def;
    return ShuelaTokens(
      lightBg: parseHex(t['light.background'], d.lightBg),
      lightPrimary: parseHex(t['light.primary'], d.lightPrimary),
      lightText: parseHex(t['light.text'], d.lightText),
      lightCard: parseHex(t['light.card'], d.lightCard),
      darkBg: parseHex(t['dark.background'], d.darkBg),
      darkPrimary: parseHex(t['dark.primary'], d.darkPrimary),
      darkText: parseHex(t['dark.text'], d.darkText),
      darkCard: parseHex(t['dark.card'], d.darkCard),
      success: parseHex(t['success'], d.success),
      radius: n('radius', d.radius).clamp(4, 32),
      borderOpacity: n('cardBorderOpacity', d.borderOpacity).clamp(0, 0.4),
      shadowOpacity: n('shadowOpacity', d.shadowOpacity).clamp(0, 0.4),
      fontFamily: ['Almarai', 'IBMPlexSansArabic'].contains(t['fontFamily']) ? t['fontFamily'] as String : d.fontFamily,
      ambientEnabled: t['ambient.enabled'] is bool ? t['ambient.enabled'] as bool : true,
      ambientIntensity: n('ambient.intensity', 1).clamp(0, 2),
      ambientSpeed: n('ambient.speed', 1).clamp(0, 3),
      pageMs: i('motion.pageMs', d.pageMs).clamp(150, 900),
      splashFirstMs: i('splash.firstMs', d.splashFirstMs).clamp(800, 4000),
      splashWelcomeMs: i('splash.welcomeMs', d.splashWelcomeMs).clamp(600, 2000),
      splashLaterMs: i('splash.laterMs', d.splashLaterMs).clamp(600, 4000),
      flameSwapFirstMs: i('home.flameSwapFirstMs', d.flameSwapFirstMs).clamp(3000, 5000),
      flameSwapEveryMs: i('home.flameSwapEveryMs', d.flameSwapEveryMs).clamp(5000, 10000),
    );
  }

  String get fontRef => 'packages/shuela_ui/$fontFamily';
}

/// Extra semantic colours not covered by ColorScheme.
@immutable
class ShuelaPalette extends ThemeExtension<ShuelaPalette> {
  const ShuelaPalette({required this.card, required this.border, required this.field, required this.muted, required this.success, required this.notice, required this.shadow, required this.radius});
  final Color card, border, field, muted, success, notice, shadow;
  final double radius;
  @override
  ShuelaPalette copyWith({Color? card}) => ShuelaPalette(card: card ?? this.card, border: border, field: field, muted: muted, success: success, notice: notice, shadow: shadow, radius: radius);
  @override
  ShuelaPalette lerp(ShuelaPalette? o, double t) => o == null ? this : ShuelaPalette(
        card: Color.lerp(card, o.card, t)!, border: Color.lerp(border, o.border, t)!, field: Color.lerp(field, o.field, t)!,
        muted: Color.lerp(muted, o.muted, t)!, success: Color.lerp(success, o.success, t)!, notice: Color.lerp(notice, o.notice, t)!,
        shadow: Color.lerp(shadow, o.shadow, t)!, radius: radius + (o.radius - radius) * t);
}

extension ShuelaThemeX on BuildContext {
  ShuelaPalette get pal => Theme.of(this).extension<ShuelaPalette>()!;
  ColorScheme get cs => Theme.of(this).colorScheme;
  TextTheme get tt => Theme.of(this).textTheme;
  bool get isDark => Theme.of(this).brightness == Brightness.dark;
}

ThemeData buildShuelaTheme(ShuelaTokens k, Brightness b) {
  final dark = b == Brightness.dark;
  final primary = dark ? k.darkPrimary : k.lightPrimary;
  final text = dark ? k.darkText : k.lightText;
  final bg = dark ? k.darkBg : k.lightBg;
  final field = dark ? const Color(0xFF1C1C21) : const Color(0xFFE6E7EC);
  final muted = dark ? const Color(0xFF9A9AA3) : const Color(0xFF6B6B75);
  final scheme = ColorScheme(
    brightness: b,
    primary: primary,
    onPrimary: Colors.white,
    secondary: primary,
    onSecondary: Colors.white,
    error: dark ? const Color(0xFFE0B252) : const Color(0xFF8A5A00), // never brand red for general errors
    onError: Colors.white,
    surface: bg,
    onSurface: text,
    surfaceContainerHighest: field,
    outline: text.withValues(alpha: k.borderOpacity * 1.6),
    outlineVariant: text.withValues(alpha: k.borderOpacity),
  );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme, brightness: b, fontFamily: k.fontRef);
  final tt = base.textTheme.apply(bodyColor: text, displayColor: text, fontFamily: k.fontRef);
  final r = BorderRadius.circular(k.radius);
  return base.copyWith(
    scaffoldBackgroundColor: Colors.transparent,
    canvasColor: bg,
    splashFactory: InkSparkle.splashFactory,
    textTheme: tt.copyWith(
      headlineMedium: tt.headlineMedium?.copyWith(fontWeight: FontWeight.w800, height: 1.3),
      headlineSmall: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800, height: 1.3),
      titleLarge: tt.titleLarge?.copyWith(fontWeight: FontWeight.w800, height: 1.35),
      titleMedium: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700, height: 1.4),
      bodyLarge: tt.bodyLarge?.copyWith(height: 1.6),
      bodyMedium: tt.bodyMedium?.copyWith(height: 1.6),
    ),
    appBarTheme: AppBarTheme(backgroundColor: Colors.transparent, elevation: 0, scrolledUnderElevation: 0, foregroundColor: text, centerTitle: true, titleTextStyle: tt.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: field,
      hintStyle: TextStyle(color: muted, fontFamily: k.fontRef),
      labelStyle: TextStyle(color: muted, fontFamily: k.fontRef),
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      border: OutlineInputBorder(borderRadius: r, borderSide: BorderSide.none),
      enabledBorder: OutlineInputBorder(borderRadius: r, borderSide: BorderSide(color: text.withValues(alpha: 0.04))),
      focusedBorder: OutlineInputBorder(borderRadius: r, borderSide: BorderSide(color: primary.withValues(alpha: 0.55), width: 1.4)),
      errorBorder: OutlineInputBorder(borderRadius: r, borderSide: BorderSide(color: scheme.error.withValues(alpha: 0.6))),
      focusedErrorBorder: OutlineInputBorder(borderRadius: r, borderSide: BorderSide(color: scheme.error, width: 1.4)),
      prefixIconColor: muted,
      suffixIconColor: muted,
    ),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(
      backgroundColor: primary, foregroundColor: Colors.white, minimumSize: const Size.fromHeight(56),
      shape: RoundedRectangleBorder(borderRadius: r), textStyle: TextStyle(fontWeight: FontWeight.w800, fontSize: 17, fontFamily: k.fontRef))),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(
      foregroundColor: text, minimumSize: const Size.fromHeight(56), side: BorderSide(color: text.withValues(alpha: 0.1)),
      backgroundColor: dark ? const Color(0x22FFFFFF) : const Color(0xCCFFFFFF),
      shape: RoundedRectangleBorder(borderRadius: r), textStyle: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, fontFamily: k.fontRef))),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: primary, textStyle: TextStyle(fontWeight: FontWeight.w700, fontFamily: k.fontRef))),
    dividerTheme: DividerThemeData(color: text.withValues(alpha: 0.07), thickness: 1, space: 1),
    snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, backgroundColor: dark ? const Color(0xFF1F1F24) : const Color(0xFF16161A), contentTextStyle: TextStyle(color: Colors.white, fontFamily: k.fontRef), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
    bottomSheetTheme: const BottomSheetThemeData(backgroundColor: Colors.transparent, elevation: 0, modalBackgroundColor: Colors.transparent),
    dialogTheme: DialogThemeData(backgroundColor: dark ? const Color(0xFF141418) : Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(k.radius + 6))),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: primary, linearTrackColor: text.withValues(alpha: 0.08), circularTrackColor: text.withValues(alpha: 0.06)),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : null),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? primary : null),
    ),
    pageTransitionsTheme: PageTransitionsTheme(builders: {
      for (final p in TargetPlatform.values) p: ShuelaPageTransitionsBuilder(durationMs: k.pageMs),
    }),
    extensions: [
      ShuelaPalette(
        card: dark ? k.darkCard : k.lightCard,
        border: text.withValues(alpha: k.borderOpacity),
        field: field,
        muted: muted,
        success: k.success,
        notice: scheme.error,
        shadow: Colors.black.withValues(alpha: dark ? k.shadowOpacity * 3 : k.shadowOpacity),
        radius: k.radius,
      ),
    ],
  );
}
