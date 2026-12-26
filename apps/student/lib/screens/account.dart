// «حسابي» (the side panel): profile hero (photo, name rules, student ID), quick stats, contacts, subscriptions,
// look & language (day/night switch, language globe, sounds), help pages and sign-out.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/app_state.dart';
import 'auth.dart';
import 'notifications.dart';
import 'pages.dart';
import 'shell.dart';
import 'support.dart';

class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key});

  Future<void> _photo(BuildContext context) async {
    final x = await ImagePicker().pickImage(source: ImageSource.gallery, imageQuality: 85, maxWidth: 800);
    if (x == null) return;
    try {
      await AppState.I.api.upload('/api/v1/me/avatar', await x.readAsBytes(), x.name);
      await AppState.I.refreshHome();
      if (context.mounted) showToast(context, context.t('common.done'), success: true);
    } catch (e) { if (context.mounted) showError(context, e); }
  }

  Future<void> _editName(BuildContext context) async {
    final app = AppState.I;
    final s = context.s;
    final me = app.me!;
    final locked = me['nameLocked'] == true;
    final c = TextEditingController(text: me['fullName'] as String?);
    final reason = TextEditingController();
    final ok = await showGlassSheet<bool>(context, builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
      var busy = false;
      return Padding(
        padding: const EdgeInsets.fromLTRB(22, 16, 22, 22),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(locked ? s.t('account.name_request') : s.t('account.edit_name'), style: ctx.tt.titleLarge, textAlign: TextAlign.center),
          if (locked) ...[const SizedBox(height: 8), Text(s.t('account.name_locked'), textAlign: TextAlign.center, style: TextStyle(color: ctx.pal.muted))],
          const SizedBox(height: 16),
          ShuelaField(controller: c, hint: s.t('auth.full_name'), icon: Icons.badge_outlined),
          if (locked) ...[const SizedBox(height: 10), ShuelaField(controller: reason, hint: s.ar ? 'سبب التصحيح' : 'Reason', maxLines: 3)],
          const SizedBox(height: 16),
          PrimaryButton(label: locked ? s.t('common.send') : s.t('common.save'), loading: busy, onPressed: () async {
            set(() => busy = true);
            try {
              if (locked) { await app.api.post('/api/v1/me/name-request', {'newName': c.text.trim(), 'reason': reason.text.trim()}); }
              else { await app.api.patch('/api/v1/me', {'fullName': c.text.trim()}); }
              if (ctx.mounted) Navigator.pop(ctx, true);
            } catch (e) { set(() => busy = false); if (ctx.mounted) showError(ctx, e); }
          }),
        ]),
      );
    }));
    if (ok == true) { await app.refreshHome(); if (context.mounted) showToast(context, locked ? (s.ar ? 'تم إرسال طلب التصحيح للإدارة' : 'Request sent') : s.t('common.done'), success: true); }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final s = context.s;
    final me = app.me;
    if (me == null) return const Center(child: LoadingDots());
    final subs = ((app.home?['subscriptions'] as List?) ?? const []).cast<Map>();
    final active = subs.where((x) => x['state'] == 'active').length;
    final unreadSupport = (app.home?['unreadSupport'] as int?) ?? 0;
    final unread = (app.home?['unreadNotifications'] as int?) ?? 0;
    return DotsRefresh(
      onRefresh: () => app.refreshHome(),
      child: ListView(physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()), padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 12, 16, MediaQuery.paddingOf(context).bottom + 24), children: [
        Reveal(child: _ProfileHero(me: me, onPhoto: () => _photo(context), onName: () => _editName(context))),
        const SizedBox(height: 12),
        Reveal(delayMs: 60, child: Row(children: [
          Expanded(child: _Stat(icon: Icons.play_circle_fill_rounded, value: active, label: s.t('account.active_courses'), onTap: () => Shell.open(Shell.courses))),
          const SizedBox(width: 12),
          Expanded(child: _Stat(icon: Icons.notifications_active_rounded, value: unread, label: s.t('account.notifications'), onTap: () => go(context, const NotificationsScreen()))),
        ])),
        const SizedBox(height: 12),
        Reveal(delayMs: 100, child: GlassCard(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6), child: Column(children: [
          _Info(icon: Icons.alternate_email_rounded, label: s.t('account.email_label'), value: me['email'] as String? ?? ''),
          const Divider(height: 1),
          _Info(icon: Icons.chat_rounded, label: s.t('account.whatsapp_label'), value: '${me['countryCode'] ?? ''} ${me['whatsapp'] ?? ''}'.trim()),
        ]))),
        if (subs.isNotEmpty) ...[
          SectionTitle(s.t('account.my_subs'), padding: const EdgeInsets.fromLTRB(4, 22, 4, 10)),
          GlassCard(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8), child: Column(children: [
            for (final x in subs) Padding(padding: const EdgeInsets.symmetric(vertical: 7), child: Row(children: [
              _Badge(icon: x['state'] == 'active' ? Icons.check_rounded : Icons.timelapse_rounded, color: x['state'] == 'active' ? context.pal.success : context.pal.muted),
              const SizedBox(width: 12),
              Expanded(child: Text(s.pick(app.course(x['courseId'] as String)?['title']), maxLines: 2, style: const TextStyle(fontWeight: FontWeight.w700))),
              const SizedBox(width: 8),
              Flexible(child: FitText(x['state'] == 'active' ? '${s.t('learn.remaining')} ${timeLeft(x['endsAt'] as int, app.now, ar: s.ar)}' : s.t('course.expired'), alignment: AlignmentDirectional.centerEnd, style: TextStyle(color: context.pal.muted, fontSize: 12.5))),
            ])),
          ])),
        ],
        SectionTitle(s.t('account.appearance'), padding: const EdgeInsets.fromLTRB(4, 22, 4, 10)),
        const AccountSettingsCard(),
        SectionTitle(s.t('account.help'), padding: const EdgeInsets.fromLTRB(4, 22, 4, 10)),
        GlassCard(padding: const EdgeInsets.symmetric(vertical: 6), child: Column(children: [
          _Tile(icon: Icons.extension_rounded, title: s.t('store.my_tools'), onTap: () => Shell.open(Shell.store, myTools: true)),
          _Tile(icon: Icons.notifications_rounded, title: s.t('account.notifications'), badge: unread, onTap: () => go(context, const NotificationsScreen())),
          if (app.visible('account.support')) _Tile(icon: Icons.support_agent_rounded, title: s.t('account.support'), badge: unreadSupport, onTap: () async { await go(context, const SupportScreen()); app.refreshHome().catchError((_) {}); }),
          if (app.visible('account.about')) _Tile(icon: Icons.local_fire_department_rounded, title: s.t('account.about'), onTap: () => go(context, const InfoPage(pageId: 'about'))),
          if (app.visible('account.terms')) _Tile(icon: Icons.gavel_rounded, title: s.t('account.terms'), onTap: () => go(context, const InfoPage(pageId: 'terms'))),
          if (app.visible('account.privacy')) _Tile(icon: Icons.verified_user_rounded, title: s.t('account.privacy'), onTap: () => go(context, const InfoPage(pageId: 'privacy'))),
        ])),
        const SizedBox(height: 18),
        Pressable(
          onTap: () async {
            final ok = await confirmDialog(context, title: s.t('account.logout'), message: s.t('account.logout_confirm'), confirm: s.t('account.logout'), cancel: s.t('common.cancel'));
            if (!ok) return;
            await app.logout();
            if (context.mounted) Navigator.of(context).pushAndRemoveUntil(shuelaRoute(const AuthGate()), (_) => false);
          },
          child: Container(
            height: 54,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(context.pal.radius), border: Border.all(color: context.cs.primary.withValues(alpha: 0.45), width: 1.4), color: context.cs.primary.withValues(alpha: 0.06)),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.logout_rounded, color: context.cs.primary),
              const SizedBox(width: 10),
              Text(s.t('account.logout'), style: TextStyle(color: context.cs.primary, fontWeight: FontWeight.w800, fontSize: 16)),
            ]),
          ),
        ),
        const SizedBox(height: 18),
        Center(child: Text('SHUELA 1.0.0', style: TextStyle(color: context.pal.muted, fontSize: 12))),
      ]),
    );
  }
}

/// Brand-gradient hero with the photo, name and a copyable student ID.
class _ProfileHero extends StatelessWidget {
  const _ProfileHero({required this.me, required this.onPhoto, required this.onName});
  final Map<String, dynamic> me;
  final VoidCallback onPhoto, onName;
  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final s = context.s;
    final id = '${me['publicId'] ?? ''}';
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: Container(
        decoration: const BoxDecoration(gradient: LinearGradient(begin: AlignmentDirectional.topStart, end: AlignmentDirectional.bottomEnd, colors: [kFlameEmber, kFlameRed, kFlameDeep], stops: [0, 0.45, 1])),
        child: Stack(children: [
          const PositionedDirectional(end: -26, bottom: -30, child: Opacity(opacity: 0.12, child: FlameLogo(height: 190, color: Colors.white))),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 22, 18, 20),
            child: Column(children: [
              Stack(clipBehavior: Clip.none, children: [
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white, boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.25), blurRadius: 18, offset: const Offset(0, 8))]),
                  child: Avatar(url: me['avatar'] != null ? app.media(me['avatar'] as String, w: 480) : null, name: me['fullName'] as String? ?? '', size: 92),
                ),
                PositionedDirectional(bottom: 0, end: -2, child: Pressable(onTap: onPhoto, radius: 18, child: Container(width: 34, height: 34, decoration: BoxDecoration(color: Colors.white, shape: BoxShape.circle, boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.2), blurRadius: 8)]), child: const Icon(Icons.photo_camera_rounded, size: 18, color: kFlameRed)))),
              ]),
              const SizedBox(height: 14),
              Pressable(onTap: onName, glow: false, child: Row(mainAxisSize: MainAxisSize.min, children: [
                Flexible(child: FitText(me['fullName'] as String? ?? '', alignment: Alignment.center, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800))),
                const SizedBox(width: 6),
                Icon(me['nameLocked'] == true ? Icons.lock_outline_rounded : Icons.edit_rounded, size: 18, color: Colors.white70),
              ])),
              const SizedBox(height: 10),
              Pressable(
                onTap: () { Clipboard.setData(ClipboardData(text: id)); showToast(context, s.t('account.copied'), success: true); },
                radius: 16,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(16), border: Border.all(color: Colors.white24)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text('${s.t('account.id_label')}: ', style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w600)),
                    Text(id, textDirection: TextDirection.ltr, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, letterSpacing: 1)),
                    const SizedBox(width: 8),
                    const Icon(Icons.copy_rounded, size: 15, color: Colors.white70),
                  ]),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.icon, required this.value, required this.label, this.onTap});
  final IconData icon;
  final int value;
  final String label;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => GlassCard(
        onTap: onTap,
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          _Badge(icon: icon, color: context.cs.primary, size: 42),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CountUp(value: value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, height: 1.1)),
            FitText(label, style: TextStyle(color: context.pal.muted, fontWeight: FontWeight.w600, fontSize: 13)),
          ])),
        ]),
      );
}

/// Rounded tinted square holding an icon (used by tiles, stats and rows).
class _Badge extends StatelessWidget {
  const _Badge({super.key, required this.icon, required this.color, this.size = 36});
  final IconData icon;
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(size * 0.32)),
        child: Icon(icon, size: size * 0.55, color: color),
      );
}

/// Day/night switch, language globe and sounds — also shown to guests.
class AccountSettingsCard extends StatelessWidget {
  const AccountSettingsCard({super.key});
  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final s = context.s;
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _SettingRow(
          icon: app.isDark ? Icons.nightlight_round : Icons.wb_sunny_rounded,
          title: app.isDark ? s.t('account.theme_night') : s.t('account.theme_day'),
          trailing: DayNightToggle(dark: app.isDark, onChanged: app.setDark, semanticLabel: s.t('account.dark')),
        ),
        const Divider(height: 1),
        _SettingRow(
          icon: Icons.translate_rounded,
          title: s.t('account.language'),
          subtitle: app.lang == 'ar' ? 'العربية' : 'English',
          trailing: LanguageGlobe(lang: app.lang, onSwitch: (l) => app.setLang(l), semanticLabel: s.t('account.change_lang')),
        ),
        const Divider(height: 1),
        _SettingRow(
          icon: Sounds.enabled ? Icons.volume_up_rounded : Icons.volume_off_rounded,
          title: s.t('account.sounds'),
          trailing: Switch(value: Sounds.enabled, onChanged: (v) { app.setSounds(v); if (v) Sounds.play(Tone.receive); }),
        ),
      ]),
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow({required this.icon, required this.title, required this.trailing, this.subtitle});
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget trailing;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(children: [
          AnimatedSwitcher(duration: const Duration(milliseconds: 300), child: _Badge(key: ValueKey(icon), icon: icon, color: context.cs.primary)),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            FitText(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5)),
            if (subtitle != null) Text(subtitle!, style: TextStyle(color: context.pal.muted, fontSize: 12.5)),
          ])),
          trailing,
        ]),
      );
}

class _Info extends StatelessWidget {
  const _Info({required this.icon, required this.label, required this.value});
  final IconData icon;
  final String label, value;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(children: [
          _Badge(icon: icon, color: context.cs.primary),
          const SizedBox(width: 12),
          Text(label, style: TextStyle(color: context.pal.muted, fontWeight: FontWeight.w600)),
          const SizedBox(width: 10),
          Expanded(child: FitText(value, alignment: AlignmentDirectional.centerEnd, textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w700))),
        ]),
      );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.title, required this.onTap, this.badge = 0});
  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final int badge;
  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        glow: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(children: [
            _Badge(icon: icon, color: context.cs.primary),
            const SizedBox(width: 12),
            Expanded(child: FitText(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5))),
            if (badge > 0) Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), decoration: BoxDecoration(color: context.cs.primary, borderRadius: BorderRadius.circular(10)), child: Text('$badge', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12))),
            const SizedBox(width: 6),
            Icon(Icons.chevron_right_rounded, color: context.pal.muted),
          ]),
        ),
      );
}
