// Building blocks shared by both apps: glass cards, buttons, inputs, chips, state views,
// sheets, toasts and the branded top bar.
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'ambient.dart';
import 'brand.dart';
import 'fx.dart';
import 'motion.dart';
import 'tokens.dart';

/// Milky translucent card with a hairline border and soft shadow.
class GlassCard extends StatelessWidget {
  const GlassCard({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.margin, this.onTap, this.radius, this.color, this.blur = false, this.clip = true});
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final VoidCallback? onTap;
  final double? radius;
  final Color? color;
  final bool blur;
  final bool clip;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    final r = BorderRadius.circular(radius ?? p.radius);
    Widget body = Container(
      padding: padding,
      decoration: BoxDecoration(color: color ?? p.card, borderRadius: r, border: Border.all(color: p.border), boxShadow: [BoxShadow(color: p.shadow, blurRadius: 24, offset: const Offset(0, 8))]),
      child: child,
    );
    if (clip) body = ClipRRect(borderRadius: r, child: blur ? BackdropFilter(filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18), child: body) : body);
    if (onTap != null) body = Pressable(onTap: onTap, radius: radius ?? p.radius, child: body);
    return margin == null ? body : Padding(padding: margin!, child: body);
  }
}

/// Red primary action with a loading state that morphs in place.
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({super.key, required this.label, this.onPressed, this.loading = false, this.icon, this.height = 56, this.expand = true});
  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final IconData? icon;
  final double height;
  final bool expand;
  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final enabled = onPressed != null && !loading;
    final child = AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      child: loading
          ? const SizedBox(key: ValueKey('l'), width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
          : Row(key: const ValueKey('t'), mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) ...[Icon(icon, size: 20, color: Colors.white), const SizedBox(width: 8)],
              Flexible(child: FitText(label, alignment: Alignment.center, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 17))),
            ]),
    );
    return Pressable(
      onTap: enabled ? onPressed : null,
      radius: context.pal.radius,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 250),
        height: height,
        width: expand ? double.infinity : null,
        padding: const EdgeInsets.symmetric(horizontal: 22),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: enabled || loading ? cs.primary : cs.primary.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(context.pal.radius),
          boxShadow: enabled ? [BoxShadow(color: cs.primary.withValues(alpha: 0.28), blurRadius: 18, offset: const Offset(0, 8))] : [],
        ),
        child: child,
      ),
    );
  }
}

/// Milky outlined action (e.g. "Continue with Google").
class SoftButton extends StatelessWidget {
  const SoftButton({super.key, required this.label, this.onPressed, this.leading, this.height = 56, this.expand = true, this.foreground});
  final String label;
  final VoidCallback? onPressed;
  final Widget? leading;
  final double height;
  final bool expand;
  final Color? foreground;
  @override
  Widget build(BuildContext context) {
    final p = context.pal;
    return Pressable(
      onTap: onPressed,
      radius: p.radius,
      child: Container(
        height: height,
        width: expand ? double.infinity : null,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        decoration: BoxDecoration(color: context.isDark ? const Color(0x1AFFFFFF) : const Color(0xE6FFFFFF), borderRadius: BorderRadius.circular(p.radius), border: Border.all(color: p.border)),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min, children: [
          if (leading != null) ...[leading!, const SizedBox(width: 10)],
          Flexible(child: FitText(label, alignment: Alignment.center, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16, color: foreground ?? context.cs.onSurface))),
        ]),
      ),
    );
  }
}

/// Grey filled field with a leading icon, used across forms.
class ShuelaField extends StatelessWidget {
  const ShuelaField({super.key, required this.controller, required this.hint, this.icon, this.obscure = false, this.keyboard, this.validator, this.textInputAction, this.onSubmitted, this.suffix, this.maxLines = 1, this.autofill, this.textDirection, this.maxLength, this.inputFormatters, this.enabled = true, this.focusNode});
  final TextEditingController controller;
  final String hint;
  final IconData? icon;
  final bool obscure;
  final TextInputType? keyboard;
  final String? Function(String?)? validator;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final Widget? suffix;
  final int maxLines;
  final Iterable<String>? autofill;
  final TextDirection? textDirection;
  final int? maxLength;
  final List<TextInputFormatter>? inputFormatters;
  final bool enabled;
  final FocusNode? focusNode;
  @override
  Widget build(BuildContext context) => TextFormField(
        controller: controller,
        focusNode: focusNode,
        enabled: enabled,
        obscureText: obscure,
        keyboardType: keyboard,
        validator: validator,
        textInputAction: textInputAction,
        onFieldSubmitted: onSubmitted,
        maxLines: obscure ? 1 : maxLines,
        maxLength: maxLength,
        autofillHints: autofill,
        textDirection: textDirection,
        inputFormatters: inputFormatters,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        decoration: InputDecoration(
          hint: maxLines > 1 && !obscure ? Text(hint, style: TextStyle(color: context.pal.muted)) : FitText(hint, style: TextStyle(color: context.pal.muted, fontSize: 16)),
          prefixIcon: icon == null ? null : Icon(icon, size: 22),
          suffixIcon: suffix,
          counterText: '',
        ),
      );
}

/// Horizontal pill selector (categories, filters). Selected = solid red.
class PillTabs<T> extends StatelessWidget {
  const PillTabs({super.key, required this.items, required this.selected, required this.onSelect, required this.label});
  final List<T> items;
  final T selected;
  final ValueChanged<T> onSelect;
  final String Function(T) label;
  @override
  Widget build(BuildContext context) {
    final cs = context.cs, p = context.pal;
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (context, i) {
          final it = items[i];
          final on = it == selected;
          return Pressable(
            onTap: () => onSelect(it),
            radius: 22,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 260),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 22),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on ? cs.primary : p.card,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: on ? cs.primary : p.border),
                boxShadow: on ? [BoxShadow(color: cs.primary.withValues(alpha: 0.25), blurRadius: 14, offset: const Offset(0, 6))] : [],
              ),
              child: Text(label(it), maxLines: 1, style: TextStyle(fontWeight: FontWeight.w700, color: on ? Colors.white : cs.onSurface.withValues(alpha: 0.8))),
            ),
          );
        },
      ),
    );
  }
}

/// Round white button used for back, notifications and small bar actions.
class CircleButton extends StatelessWidget {
  const CircleButton({super.key, required this.icon, this.onTap, this.tooltip, this.size = 46, this.child, this.color});
  final IconData icon;
  final VoidCallback? onTap;
  final String? tooltip;
  final double size;
  final Widget? child;
  final Color? color;
  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        radius: size / 2,
        semanticLabel: tooltip,
        child: Container(
          width: size, height: size, alignment: Alignment.center,
          decoration: BoxDecoration(shape: BoxShape.circle, color: context.isDark ? const Color(0xFF1C1C21) : Colors.white, border: Border.all(color: context.pal.border), boxShadow: [BoxShadow(color: context.pal.shadow, blurRadius: 14, offset: const Offset(0, 4))]),
          child: child ?? Icon(icon, size: size * 0.44, color: color ?? context.cs.onSurface),
        ),
      );
}

/// Top bar of every inner page: round back button at the start, title in the centre, actions at the end.
class ShuelaTopBar extends StatelessWidget implements PreferredSizeWidget {
  const ShuelaTopBar({super.key, this.title, this.actions, this.showBack = true, this.onBack});
  final String? title;
  final List<Widget>? actions;
  final bool showBack;
  final VoidCallback? onBack;
  @override
  Size get preferredSize => const Size.fromHeight(66);
  @override
  Widget build(BuildContext context) {
    final canPop = showBack && (onBack != null || Navigator.of(context).canPop());
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
        child: SizedBox(
          height: 52,
          child: NavigationToolbar(
            centerMiddle: true,
            middleSpacing: 10,
            leading: canPop ? Center(widthFactor: 1, child: CircleButton(icon: Icons.arrow_back_ios_new_rounded, tooltip: MaterialLocalizations.of(context).backButtonTooltip, onTap: onBack ?? () => Navigator.of(context).maybePop())) : null,
            middle: title == null ? null : FitText(title!, alignment: Alignment.center, style: context.tt.titleLarge?.copyWith(fontSize: 21)),
            trailing: actions == null ? null : Row(mainAxisSize: MainAxisSize.min, children: actions!),
          ),
        ),
      ),
    );
  }
}

enum StateKind { empty, error, offline, locked }

/// Calm empty / error / offline / locked view with an icon and an optional action.
/// General errors use the notice colour + icon, never the brand red.
class StateView extends StatelessWidget {
  const StateView({super.key, required this.kind, required this.message, this.actionLabel, this.onAction, this.compact = false});
  final StateKind kind;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool compact;
  @override
  Widget build(BuildContext context) {
    final icon = switch (kind) { StateKind.empty => Icons.inbox_outlined, StateKind.error => Icons.error_outline_rounded, StateKind.offline => Icons.wifi_off_rounded, StateKind.locked => Icons.lock_outline_rounded };
    final color = kind == StateKind.error ? context.pal.notice : context.pal.muted;
    return Center(
      child: Reveal(
        child: Padding(
          padding: EdgeInsets.all(compact ? 16 : 32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(width: compact ? 56 : 76, height: compact ? 56 : 76, decoration: BoxDecoration(shape: BoxShape.circle, color: color.withValues(alpha: 0.1)), child: Icon(icon, size: compact ? 28 : 36, color: color)),
            const SizedBox(height: 16),
            Text(message, textAlign: TextAlign.center, style: context.tt.bodyLarge?.copyWith(color: context.cs.onSurface.withValues(alpha: 0.75))),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 18),
              SoftButton(label: actionLabel!, onPressed: onAction, expand: false, height: 48),
            ],
          ]),
        ),
      ),
    );
  }
}

/// Glass bottom sheet with a drag handle; pulses the ambient light on open.
Future<T?> showGlassSheet<T>(BuildContext context, {required WidgetBuilder builder, bool scrollControlled = true, bool dismissible = true}) {
  AmbientScope.maybeOf(context)?.pulse(0.8);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: scrollControlled,
    isDismissible: dismissible,
    enableDrag: dismissible,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withValues(alpha: 0.28),
    builder: (ctx) {
      final p = ctx.pal;
      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
            child: Container(
              decoration: BoxDecoration(color: ctx.isDark ? const Color(0xF0101013) : const Color(0xF5F7F7FA), border: Border(top: BorderSide(color: p.border))),
              child: SafeArea(
                top: false,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const SizedBox(height: 10),
                  Container(width: 44, height: 5, decoration: BoxDecoration(color: ctx.cs.onSurface.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(3))),
                  Flexible(child: builder(ctx)),
                ]),
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Floating pill toast.
void showToast(BuildContext context, String message, {IconData? icon, bool success = false}) {
  final m = ScaffoldMessenger.maybeOf(context);
  if (m == null) return;
  m.hideCurrentSnackBar();
  m.showSnackBar(SnackBar(
    duration: const Duration(milliseconds: 2600),
    margin: const EdgeInsets.fromLTRB(20, 0, 20, 24),
    content: Row(children: [
      Icon(icon ?? (success ? Icons.check_circle_rounded : Icons.info_outline_rounded), color: success ? const Color(0xFF59D08D) : Colors.white70, size: 20),
      const SizedBox(width: 10),
      Expanded(child: Text(message, style: const TextStyle(fontWeight: FontWeight.w600, height: 1.4))),
    ]),
  ));
}

Future<bool> confirmDialog(BuildContext context, {required String title, required String message, required String confirm, required String cancel, bool destructive = false}) async {
  AmbientScope.maybeOf(context)?.pulse(0.6);
  final r = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: cancel,
    barrierColor: Colors.black.withValues(alpha: 0.3),
    transitionDuration: const Duration(milliseconds: 280),
    transitionBuilder: (c, a, _, child) => FadeTransition(opacity: a, child: ScaleTransition(scale: Tween(begin: 0.94, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutBack)), child: child)),
    pageBuilder: (ctx, _, _) => Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Material(
          color: ctx.isDark ? const Color(0xFF141418) : Colors.white,
          borderRadius: BorderRadius.circular(26),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 24, 22, 18),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(title, style: ctx.tt.titleLarge, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              Text(message, style: ctx.tt.bodyLarge, textAlign: TextAlign.center),
              const SizedBox(height: 22),
              PrimaryButton(label: confirm, onPressed: () => Navigator.of(ctx).pop(true), height: 50),
              const SizedBox(height: 8),
              TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(cancel, style: TextStyle(color: ctx.cs.onSurface.withValues(alpha: 0.7)))),
            ]),
          ),
        ),
      ),
    ),
  );
  return r ?? false;
}

/// Round avatar with graceful fallback to initials.
class Avatar extends StatelessWidget {
  const Avatar({super.key, this.url, required this.name, this.size = 52, this.headers, this.square = false});
  final bool square; // soft square instead of a circle
  final String? url;
  final String name;
  final double size;
  final Map<String, String>? headers;
  @override
  Widget build(BuildContext context) {
    final initials = name.trim().isEmpty ? '؟' : name.trim().characters.first;
    final fallback = Container(
      width: size, height: size, alignment: Alignment.center,
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(square ? size * 0.28 : size / 2), gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [kFlameEmber, kFlameRed, kFlameDeep])),
      child: Text(initials, style: TextStyle(fontWeight: FontWeight.w800, fontSize: size * 0.42, color: Colors.white, height: 1.2)),
    );
    if (url == null) return fallback;
    return ClipRRect(borderRadius: BorderRadius.circular(square ? size * 0.28 : size / 2), child: Image.network(url!, width: size, height: size, fit: BoxFit.cover, headers: headers, errorBuilder: (_, _, _) => fallback, gaplessPlayback: true));
  }
}

/// Section title row.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing, this.padding = const EdgeInsets.fromLTRB(20, 18, 20, 10)});
  final String text;
  final Widget? trailing;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => Padding(
        padding: padding,
        child: Row(children: [
          Container(width: 5, height: 22, decoration: BoxDecoration(borderRadius: BorderRadius.circular(3), gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [kFlameEmber, kFlameRed, kFlameDeep]))),
          const SizedBox(width: 10),
          Expanded(child: FitText(text, style: context.tt.titleLarge?.copyWith(fontSize: 20))),
          ?trailing,
        ]),
      );
}

/// Small tinted tag (discount, status, subscribed…).
class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.color, this.solid = false, this.icon});
  final String text;
  final Color? color;
  final bool solid;
  final IconData? icon;
  @override
  Widget build(BuildContext context) {
    final c = color ?? context.cs.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(color: solid ? c : c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (icon != null) ...[Icon(icon, size: 14, color: solid ? Colors.white : c), const SizedBox(width: 4)],
        Text(text, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: solid ? Colors.white : c)),
      ]),
    );
  }
}
