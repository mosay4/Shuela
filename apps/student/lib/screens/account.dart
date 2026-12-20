// «حسابي»: profile (photo, name rules, contacts), subscriptions, settings (language, theme, motion,
// sounds), support, institution pages and sign-out.
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/app_state.dart';
import 'auth.dart';
import 'notifications.dart';
import 'pages.dart';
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
    if (me == null) return const Center(child: CircularProgressIndicator());
    final subs = ((app.home?['subscriptions'] as List?) ?? const []).cast<Map>();
    final unreadSupport = (app.home?['unreadSupport'] as int?) ?? 0;
    return RefreshIndicator(
      onRefresh: () => app.refreshHome(),
      child: ListView(physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()), padding: EdgeInsets.fromLTRB(20, MediaQuery.paddingOf(context).top + 16, 20, 130), children: [
        Reveal(child: Column(children: [
          Stack(children: [
            Avatar(url: me['avatar'] != null ? app.media(me['avatar'] as String) : null, name: me['fullName'] as String? ?? '', size: 98),
            PositionedDirectional(bottom: 0, end: 0, child: Pressable(onTap: () => _photo(context), child: Container(width: 34, height: 34, decoration: BoxDecoration(color: context.cs.primary, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)), child: const Icon(Icons.photo_camera_rounded, size: 17, color: Colors.white)))),
          ]),
          const SizedBox(height: 12),
          Pressable(onTap: () => _editName(context), glow: false, child: Row(mainAxisSize: MainAxisSize.min, children: [
            Flexible(child: Text(me['fullName'] as String? ?? '', textAlign: TextAlign.center, style: context.tt.titleLarge)),
            const SizedBox(width: 6),
            Icon(me['nameLocked'] == true ? Icons.lock_outline_rounded : Icons.edit_rounded, size: 18, color: context.pal.muted),
          ])),
          const SizedBox(height: 4),
          Text('${s.t('account.id_label')}: ${me['publicId']}', style: TextStyle(color: context.pal.muted, fontWeight: FontWeight.w700, letterSpacing: 0.5)),
        ])),
        const SizedBox(height: 20),
        GlassCard(child: Column(children: [
          _Info(icon: Icons.mail_outline_rounded, label: s.t('account.email_label'), value: me['email'] as String? ?? ''),
          _Info(icon: Icons.phone_iphone_rounded, label: s.t('account.whatsapp_label'), value: '${me['countryCode'] ?? ''} ${me['whatsapp'] ?? ''}'.trim()),
        ])),
        if (subs.isNotEmpty) ...[
          SectionTitle(s.t('account.my_subs'), padding: const EdgeInsets.fromLTRB(4, 20, 4, 8)),
          GlassCard(child: Column(children: [
            for (final x in subs) Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Row(children: [
              Icon(x['state'] == 'active' ? Icons.check_circle_rounded : Icons.timelapse_rounded, color: x['state'] == 'active' ? context.pal.success : context.pal.muted, size: 20),
              const SizedBox(width: 10),
              Expanded(child: Text(s.pick(app.course(x['courseId'] as String)?['title']), style: const TextStyle(fontWeight: FontWeight.w700))),
              Text(x['state'] == 'active' ? '${s.t('account.active_until')} ${date(x['endsAt'] as int, ar: s.ar)}' : s.t('course.expired'), style: TextStyle(color: context.pal.muted, fontSize: 12.5)),
            ])),
          ])),
        ],
        SectionTitle(s.t('account.settings'), padding: const EdgeInsets.fromLTRB(4, 20, 4, 8)),
        const AccountSettingsCard(),
        const SizedBox(height: 14),
        GlassCard(padding: const EdgeInsets.symmetric(vertical: 6), child: Column(children: [
          _Tile(icon: Icons.notifications_none_rounded, title: s.t('account.notifications'), onTap: () => go(context, const NotificationsScreen())),
          if (app.visible('account.support')) _Tile(icon: Icons.support_agent_rounded, title: s.t('account.support'), badge: unreadSupport, onTap: () async { await go(context, const SupportScreen()); app.refreshHome().catchError((_) {}); }),
          if (app.visible('account.about')) _Tile(icon: Icons.info_outline_rounded, title: s.t('account.about'), onTap: () => go(context, const InfoPage(pageId: 'about'))),
          if (app.visible('account.terms')) _Tile(icon: Icons.description_outlined, title: s.t('account.terms'), onTap: () => go(context, const InfoPage(pageId: 'terms'))),
          if (app.visible('account.privacy')) _Tile(icon: Icons.privacy_tip_outlined, title: s.t('account.privacy'), onTap: () => go(context, const InfoPage(pageId: 'privacy'))),
        ])),
        const SizedBox(height: 14),
        GlassCard(padding: const EdgeInsets.symmetric(vertical: 6), child: _Tile(icon: Icons.logout_rounded, title: s.t('account.logout'), color: context.cs.primary, onTap: () async {
          final ok = await confirmDialog(context, title: s.t('account.logout'), message: s.t('account.logout_confirm'), confirm: s.t('account.logout'), cancel: s.t('common.cancel'));
          if (!ok) return;
          await app.logout();
          if (context.mounted) Navigator.of(context).pushAndRemoveUntil(shuelaRoute(const AuthGate()), (_) => false);
        })),
        const SizedBox(height: 18),
        Center(child: Text('SHUELA 1.0.0', style: TextStyle(color: context.pal.muted, fontSize: 12))),
      ]),
    );
  }
}

/// Language / theme / motion / sounds — also shown to guests.
class AccountSettingsCard extends StatelessWidget {
  const AccountSettingsCard({super.key});
  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final s = context.s;
    return GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(s.t('account.language'), style: context.tt.titleSmall),
      const SizedBox(height: 8),
      SegmentedButton<String>(showSelectedIcon: false, segments: [ButtonSegment(value: 'ar', label: Text(s.t('account.arabic'))), ButtonSegment(value: 'en', label: Text(s.t('account.english')))], selected: {app.lang}, onSelectionChanged: (v) => app.setLang(v.first)),
      const SizedBox(height: 14),
      Text(s.t('account.dark'), style: context.tt.titleSmall),
      const SizedBox(height: 8),
      SegmentedButton<ThemeMode>(showSelectedIcon: false, segments: [
        ButtonSegment(value: ThemeMode.system, label: Text(s.t('account.theme_system')), icon: const Icon(Icons.brightness_auto_rounded, size: 18)),
        ButtonSegment(value: ThemeMode.light, label: Text(s.t('account.theme_light')), icon: const Icon(Icons.light_mode_rounded, size: 18)),
        ButtonSegment(value: ThemeMode.dark, label: Text(s.t('account.theme_dark')), icon: const Icon(Icons.dark_mode_rounded, size: 18)),
      ], selected: {app.themeMode}, onSelectionChanged: (v) => app.setTheme(v.first)),
      const SizedBox(height: 6),
      SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(s.t('account.reduce_motion'), style: context.tt.titleSmall), value: app.reduceMotionPref, onChanged: app.setReduceMotion),
      SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(s.t('account.sounds'), style: context.tt.titleSmall), value: Sounds.enabled, onChanged: (v) { app.setSounds(v); if (v) Sounds.play(Tone.receive); }),
    ]));
  }
}

class _Info extends StatelessWidget {
  const _Info({required this.icon, required this.label, required this.value});
  final IconData icon;
  final String label, value;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Icon(icon, size: 20, color: context.pal.muted),
          const SizedBox(width: 10),
          Text(label, style: TextStyle(color: context.pal.muted)),
          const SizedBox(width: 10),
          Expanded(child: Text(value, textAlign: TextAlign.end, textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w700))),
        ]),
      );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.title, required this.onTap, this.badge = 0, this.color});
  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final int badge;
  final Color? color;
  @override
  Widget build(BuildContext context) => Pressable(
        onTap: onTap,
        glow: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(children: [
            Icon(icon, color: color),
            const SizedBox(width: 14),
            Expanded(child: Text(title, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5, color: color))),
            if (badge > 0) Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), decoration: BoxDecoration(color: context.cs.primary, borderRadius: BorderRadius.circular(10)), child: Text('$badge', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12))),
            const SizedBox(width: 6),
            Icon(Icons.chevron_right_rounded, color: context.pal.muted),
          ]),
        ),
      );
}
