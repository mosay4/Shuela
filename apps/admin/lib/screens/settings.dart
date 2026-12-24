// Settings in one short list: Farouq, banners, texts and colours, phone notifications, the rest under
// «متقدم», then this device's look and the account.
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/state.dart';
import '../ui/kit.dart';
import 'control.dart';
import 'login.dart';

final _api = AdminState.I.api;

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final st = context.st;
    Widget card(List<Widget> rows) => GlassCard(margin: const EdgeInsets.only(bottom: 14), padding: const EdgeInsets.symmetric(vertical: 4), child: Column(children: rows));
    return AdminPage(
      title: context.L('الإعدادات', 'Settings'),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, 40), children: [
        card([
          NavRow(icon: Icons.record_voice_over_rounded, title: context.L('فاروق', 'Farouq'), sub: context.L('صورته ورسائله', 'His picture and words'), onTap: () => go(context, const FarouqScreen())),
          NavRow(icon: Icons.view_carousel_outlined, title: context.L('البانرات', 'Banners'), onTap: () => go(context, const BannersScreen())),
          NavRow(icon: Icons.palette_outlined, title: context.L('نصوص التطبيق وألوانه', 'App texts and colours'), onTap: () => go(context, const ControlCentreScreen())),
          NavRow(icon: Icons.notifications_active_outlined, title: context.L('إشعارات الهواتف', 'Phone notifications'), onTap: () => go(context, const PushScreen())),
          NavRow(icon: Icons.settings_outlined, title: context.L('متقدم', 'Advanced'), onTap: () => go(context, const AdvancedScreen())),
        ]),
        card([
          NavRow(icon: st.isDark ? Icons.nightlight_round : Icons.wb_sunny_rounded, title: st.isDark ? context.L('وضع الليل', 'Night mode') : context.L('وضع النهار', 'Day mode'), trailing: DayNightToggle(dark: st.isDark, onChanged: st.setDark)),
          NavRow(icon: Icons.translate_rounded, title: context.L('اللغة', 'Language'), trailing: LanguageGlobe(lang: st.lang, onSwitch: (l) => st.setLang(l))),
          NavRow(icon: Sounds.enabled ? Icons.volume_up_rounded : Icons.volume_off_rounded, title: context.L('أصوات التنبيه', 'Alert sounds'), trailing: Switch(value: Sounds.enabled, onChanged: (v) { Sounds.enabled = v; st.prefs.setBool('sounds', v); (context as Element).markNeedsBuild(); if (v) Sounds.play(Tone.notify); })),
        ]),
        card([
          NavRow(icon: Icons.password_rounded, title: context.L('تغيير كلمة المرور', 'Change password'), onTap: () => showFormSheet(context, title: context.L('تغيير كلمة المرور', 'Change password'), fields: [FieldSpec('currentPassword', context.L('الحالية', 'Current'), kind: FieldKind.password, required: true), FieldSpec('newPassword', context.L('الجديدة (10 أحرف على الأقل)', 'New (10+ chars)'), kind: FieldKind.password, required: true)], onSave: (v) => _api.post('/api/v1/admin/auth/password', v))),
          NavRow(icon: Icons.logout_rounded, title: context.L('تسجيل الخروج', 'Sign out'), trailing: const SizedBox(), onTap: () async {
            final nav = Navigator.of(context);
            await st.logout();
            nav.pushAndRemoveUntil(shuelaRoute(const LoginScreen()), (_) => false);
          }),
        ]),
      ]),
    );
  }
}

/// Farouq as students see him: picture, the words that pop out of him, and how often.
class FarouqScreen extends StatefulWidget {
  const FarouqScreen({super.key});
  @override
  State<FarouqScreen> createState() => _FarouqScreenState();
}

class _FarouqScreenState extends State<FarouqScreen> {
  String? _photo;
  bool _on = true, _busy = false, _uploading = false;
  int _every = 30, _show = 5;
  final List<TextEditingController> _texts = [];
  Object? _err;
  bool _ready = false;

  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() { for (final c in _texts) { c.dispose(); } super.dispose(); }

  Future<void> _load() async {
    try {
      final r = await Future.wait([_api.get('/api/v1/admin/settings/farouq_photo'), _api.get('/api/v1/admin/settings/farouq_popup')]);
      if (!mounted) return;
      final p = r[1]['value'] as Map;
      setState(() {
        _photo = r[0]['value'] is String ? r[0]['value'] as String : null;
        _on = p['enabled'] != false; _every = p['everySec'] as int; _show = p['showSec'] as int;
        _texts.addAll([for (final t in p['texts'] as List) TextEditingController(text: '$t')]);
        _ready = true; _err = null;
      });
    } catch (e) { if (mounted) setState(() => _err = e); }
  }

  Future<void> _pick() async {
    setState(() => _uploading = true);
    try {
      final id = await pickAndUpload('farouq');
      if (id == null) return;
      await _api.put('/api/v1/admin/settings/farouq_photo', {'value': id});
      if (mounted) { setState(() => _photo = id); showToast(context, context.L('تغيّرت صورة فاروق', 'Picture changed'), success: true); }
    } catch (e) { if (mounted) showErr(context, e); } finally { if (mounted) setState(() => _uploading = false); }
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await _api.put('/api/v1/admin/settings/farouq_popup', {'value': {'enabled': _on, 'texts': [for (final c in _texts) if (c.text.trim().isNotEmpty) c.text.trim()], 'everySec': _every, 'showSec': _show}});
      if (mounted) { Sounds.play(Tone.success, volume: 0.35); showToast(context, context.L('تم الحفظ', 'Saved'), success: true); }
    } catch (e) { if (mounted) showErr(context, e); } finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) => AdminPage(
        title: context.L('فاروق', 'Farouq'),
        body: !_ready
            ? (_err != null ? StateView(kind: StateKind.error, message: '$_err', actionLabel: context.L('إعادة المحاولة', 'Retry'), onAction: _load) : const Center(child: LoadingDots()))
            : ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, 40), children: [
                GlassCard(child: Column(children: [
                  Container(
                    width: 104, height: 104, padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: context.cs.primary, width: 2.5)),
                    child: ClipOval(child: _photo == null ? ColoredBox(color: context.cs.primary.withValues(alpha: 0.08), child: const Center(child: FlameLogo(height: 52))) : Image.network(AdminState.I.media(_photo), fit: BoxFit.cover, errorBuilder: (_, _, _) => const Center(child: FlameLogo(height: 52)))),
                  ),
                  const SizedBox(height: 14),
                  _uploading ? const LoadingDots() : SoftButton(label: context.L('تغيير الصورة', 'Change picture'), height: 46, expand: false, leading: const Icon(Icons.photo_camera_outlined, size: 20), onPressed: _pick),
                ])),
                const SizedBox(height: 14),
                GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [Expanded(child: Text(context.L('رسائل تخرج من فاروق', 'Farouq speaks'), style: context.tt.titleMedium)), Switch(value: _on, onChanged: (v) => setState(() => _on = v))]),
                  if (_on) ...[
                    const SizedBox(height: 6),
                    for (var i = 0; i < _texts.length; i++) Padding(padding: const EdgeInsets.only(bottom: 10), child: TextField(controller: _texts[i], maxLength: 90, minLines: 1, maxLines: 3, decoration: InputDecoration(counterText: '', hintText: context.L('ماذا يقول؟', 'What does he say?'), suffixIcon: _texts.length < 2 ? null : IconButton(icon: const Icon(Icons.close_rounded, size: 20), onPressed: () => setState(() => _texts.removeAt(i)))))),
                    if (_texts.length < 6) TextButton.icon(onPressed: () => setState(() => _texts.add(TextEditingController())), icon: const Icon(Icons.add_rounded), label: Text(context.L('رسالة أخرى', 'Another message'))),
                    const SizedBox(height: 8),
                    ChoiceRow<int>(label: context.L('تظهر كل', 'Every'), value: _every, onChanged: (v) => setState(() => _every = v), options: {15: context.L('15 ثانية', '15 s'), 30: context.L('30 ثانية', '30 s'), 60: context.L('دقيقة', '1 min'), 300: context.L('5 دقائق', '5 min'), 900: context.L('15 دقيقة', '15 min'), if (!const [15, 30, 60, 300, 900].contains(_every)) _every: '$_every ${context.L('ثانية', 's')}'}),
                    const SizedBox(height: 14),
                    ChoiceRow<int>(label: context.L('وتبقى', 'Stays'), value: _show, onChanged: (v) => setState(() => _show = v), options: {3: context.L('3 ثوانٍ', '3 s'), 5: context.L('5 ثوانٍ', '5 s'), 8: context.L('8 ثوانٍ', '8 s'), 12: context.L('12 ثانية', '12 s'), if (!const [3, 5, 8, 12].contains(_show)) _show: '$_show ${context.L('ثانية', 's')}'}),
                  ],
                  const SizedBox(height: 18),
                  PrimaryButton(label: context.L('حفظ', 'Save'), loading: _busy, onPressed: _save),
                ])),
              ]),
      );
}

class BannersScreen extends StatelessWidget {
  const BannersScreen({super.key});

  Future<void> _edit(BuildContext context, Future<void> Function() reload, [Map? b]) async {
    final courses = ((await _api.get('/api/v1/admin/courses')) as List).cast<Map>().where((x) => x['deletedAt'] == null);
    if (!context.mounted) return;
    final target = b?['target'] as String? ?? '';
    final options = {'': context.L('لا شيء', 'Nothing'), for (final c in courses) 'course:${c['id']}': c['titleAr'] as String, 'my_courses': context.L('دوراتي', 'My courses'), 'page:about': context.L('عن المؤسسة', 'About')};
    if (!options.containsKey(target)) options[target] = target;
    final ok = await showFormSheet(context, title: b == null ? context.L('بانر جديد', 'New banner') : context.L('تعديل البانر', 'Edit banner'), initial: b == null ? {'active': true, 'durationMs': 5000, 'target': ''} : {...b.cast<String, dynamic>(), 'target': target}, fields: [
      FieldSpec('image', context.L('الصورة (عريضة)', 'Picture (wide)'), kind: FieldKind.image, uploadKind: 'banner', required: true),
      FieldSpec('target', context.L('عند الضغط يفتح', 'Opens'), kind: FieldKind.select, options: options),
      FieldSpec('durationMs', context.L('مدة الظهور', 'Shown for'), kind: FieldKind.number, more: true, choices: {3000: context.L('3 ثوانٍ', '3 s'), 5000: context.L('5 ثوانٍ', '5 s'), 8000: context.L('8 ثوانٍ', '8 s')}),
      FieldSpec('title', context.L('نص فوق البانر', 'Text over it'), more: true),
    ], onSave: (v) => b == null ? _api.post('/api/v1/admin/banners', v) : _api.put('/api/v1/admin/banners/${b['id']}', v));
    if (ok) reload();
  }

  @override
  Widget build(BuildContext context) => AdminPage(
        title: context.L('البانرات', 'Banners'),
        body: Loader<List>(load: () async => (await _api.get('/api/v1/admin/banners')) as List, builder: (context, all, reload) {
          final list = all.cast<Map>().where((b) => b['deletedAt'] == null);
          return ListView(padding: const EdgeInsets.all(16), children: [
            for (final b in list) GlassCard(
              margin: const EdgeInsets.only(bottom: 12), padding: EdgeInsets.zero,
              onTap: () => _edit(context, reload, b),
              child: Column(children: [
                AspectRatio(aspectRatio: ((b['aspect'] as num?) ?? 3.2).toDouble(), child: Image.network(AdminState.I.media(b['image'] as String?), fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox())),
                Padding(padding: const EdgeInsetsDirectional.fromSTEB(14, 4, 6, 4), child: Row(children: [
                  Expanded(child: Text(b['active'] == 1 ? context.L('ظاهر للطلاب', 'Shown') : context.L('مخفي', 'Hidden'), style: TextStyle(fontWeight: FontWeight.w700, color: b['active'] == 1 ? null : context.pal.muted))),
                  Switch(value: b['active'] == 1, onChanged: (v) async { try { await _api.put('/api/v1/admin/banners/${b['id']}', {...b, 'active': v}); reload(); } catch (e) { if (context.mounted) showErr(context, e); } }),
                  IconButton(tooltip: context.L('حذف', 'Delete'), icon: Icon(Icons.delete_outline_rounded, color: context.cs.primary), onPressed: () async {
                    if (!await confirmDialog(context, title: context.L('حذف البانر', 'Delete banner'), message: context.L('لن يظهر للطلاب.', 'Students will not see it.'), confirm: context.L('حذف', 'Delete'), cancel: context.L('إلغاء', 'Cancel'), destructive: true)) return;
                    try { await _api.post('/api/v1/admin/banners/${b['id']}/delete'); reload(); } catch (e) { if (context.mounted) showErr(context, e); }
                  }),
                ])),
              ]),
            ),
            SoftButton(label: context.L('إضافة بانر', 'Add a banner'), leading: const Icon(Icons.add_photo_alternate_outlined), onPressed: () => _edit(context, reload)),
          ]);
        }),
      );
}

/// Is the server able to reach phones? One file from Firebase, and a real test on this phone.
class PushScreen extends StatefulWidget {
  const PushScreen({super.key});
  @override
  State<PushScreen> createState() => _PushScreenState();
}

class _PushScreenState extends State<PushScreen> {
  bool _busy = false;
  Future<void> _run(Future<String?> Function() f, Future<void> Function() reload) async {
    setState(() => _busy = true);
    try { final m = await f(); if (m != null && mounted) showToast(context, m, success: true); await reload(); }
    catch (e) { if (mounted) showErr(context, e); } finally { if (mounted) setState(() => _busy = false); }
  }

  Future<String?> _file() async {
    final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['json']);
    if (f == null) return null;
    dynamic j;
    try { j = jsonDecode(utf8.decode(await f.readAsBytes())); } catch (_) {}
    if (j is! Map) throw ApiException(400, 'json', AdminState.I.ar ? 'هذا ليس ملف Firebase' : 'Not a Firebase file');
    final r = await _api.post('/api/v1/admin/firebase-file', j);
    final ar = AdminState.I.ar;
    return r['kind'] == 'push' ? (ar ? 'الإشعارات جاهزة' : 'Notifications are ready') : (ar ? 'تم تفعيل الدخول عبر Google' : 'Google sign-in is on');
  }

  @override
  Widget build(BuildContext context) => AdminPage(
        title: context.L('إشعارات الهواتف', 'Phone notifications'),
        body: Loader<Map>(load: () async => (await _api.get('/api/v1/admin/push')) as Map, builder: (context, d, reload) {
          final ready = d['ready'] == true;
          Widget line(bool ok, String t, String sub) => Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Row(children: [
                Icon(ok ? Icons.check_circle_rounded : Icons.error_outline_rounded, color: ok ? kSuccess : context.pal.notice, size: 28), const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(t, style: context.tt.titleSmall), Text(sub, style: TextStyle(color: context.pal.muted, fontSize: 12.5, height: 1.5))])),
              ]));
          return ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, 40), children: [
            GlassCard(child: Column(children: [
              line(ready, ready ? context.L('الإشعارات تعمل', 'Notifications work') : context.L('الإشعارات الفورية متوقفة', 'Instant notifications are off'),
                  ready ? '${d['students']} ${context.L('هاتف طالب', 'student phones')} • ${d['admins']} ${context.L('هاتف إدارة', 'admin phones')}' : context.L('في Firebase افتح «إعدادات المشروع» ثم «حسابات الخدمة» ثم «إنشاء مفتاح خاص جديد»، وارفع الملف هنا', 'In Firebase: Project settings, Service accounts, Generate new private key. Upload it here')),
              const Divider(height: 20),
              line(d['google'] == true, d['google'] == true ? context.L('الدخول عبر Google يعمل', 'Google sign-in works') : context.L('الدخول عبر Google متوقف', 'Google sign-in is off'),
                  d['google'] == true ? context.L('مفعّل للطلاب', 'On for students') : context.L('فعّل Google من Authentication في Firebase، ثم ارفع google-services.json الجديد هنا', 'Enable Google in Firebase Authentication, then upload the new google-services.json here')),
            ])),
            const SizedBox(height: 16),
            PrimaryButton(label: context.L('رفع ملف Firebase', 'Upload a Firebase file'), icon: Icons.upload_file_rounded, loading: _busy, onPressed: () => _run(_file, reload)),
            if (ready) ...[
              const SizedBox(height: 10),
              SoftButton(label: context.L('تجربة على هذا الهاتف', 'Test on this phone'), leading: const Icon(Icons.notifications_active_outlined), onPressed: _busy ? null : () => _run(() async { await _api.post('/api/v1/admin/push/test'); return AdminState.I.ar ? 'أُرسل، تحقق من إشعارات الهاتف' : 'Sent, look at your notifications'; }, reload)),
            ],
          ]);
        }),
      );
}

class AdvancedScreen extends StatelessWidget {
  const AdvancedScreen({super.key});
  @override
  Widget build(BuildContext context) => AdminPage(
        title: context.L('متقدم', 'Advanced'),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, 40), children: [
          GlassCard(padding: const EdgeInsets.symmetric(vertical: 4), child: Column(children: [
            NavRow(icon: Icons.psychology_outlined, title: context.L('ذكاء فاروق', "Farouq's AI"), onTap: () => go(context, const FarouqAiScreen())),
            NavRow(icon: Icons.mail_outline_rounded, title: context.L('البريد والدخول عبر Google', 'Mail & Google sign-in'), onTap: () => go(context, const IntegrationsScreen())),
            NavRow(icon: Icons.admin_panel_settings_outlined, title: context.L('المسؤولون', 'Admins'), onTap: () => go(context, const AdminsScreen())),
            NavRow(icon: Icons.backup_outlined, title: context.L('النسخ الاحتياطي', 'Backups'), onTap: () => go(context, const BackupsScreen())),
            NavRow(icon: Icons.history_rounded, title: context.L('سجل العمليات', 'Activity log'), onTap: () => go(context, const AuditScreen())),
          ])),
        ]),
      );
}

/// Generic settings editor for one key (farouq / mail / google). Secrets are write-only and masked.
class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.keyName, required this.title, required this.fields, this.toBody, this.fromValue});
  final String keyName, title;
  final List<FieldSpec> fields;
  final dynamic Function(Map<String, dynamic>)? toBody;
  final Map<String, dynamic> Function(Map<String, dynamic>)? fromValue;
  @override
  Widget build(BuildContext context) {
    return Loader<Map>(load: () async => (await _api.get('/api/v1/admin/settings/$keyName')) as Map, builder: (context, d, reload) {
      final raw = d['value'];
      final val = raw is Map ? raw.cast<String, dynamic>() : <String, dynamic>{'fileId': raw, 'enabled': raw != null};
      final shown = fromValue?.call(val) ?? val;
      return ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
        GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [Expanded(child: Text(title, style: context.tt.titleMedium)), Tag(val['enabled'] == true ? context.L('مفعّل', 'Enabled') : context.L('متوقف', 'Disabled'), color: val['enabled'] == true ? kSuccess : context.pal.muted)]),
          const SizedBox(height: 8),
          for (final f in fields) if (f.kind != FieldKind.image) Row2(f.label, f.kind == FieldKind.toggle ? (shown[f.key] == true ? '✓' : '—') : '${shown[f.key] ?? '—'}', ltr: f.ltr),
          if (d['updatedAt'] != null) Text('${context.L('آخر تحديث', 'Updated')}: ${date(d['updatedAt'] as int, ar: true, time: true)}', style: TextStyle(color: context.pal.muted, fontSize: 12)),
          const SizedBox(height: 10),
          SoftButton(label: context.L('تعديل', 'Edit'), leading: const Icon(Icons.edit_rounded), height: 48, onPressed: () async {
            if (await showFormSheet(context, title: title, fields: fields, initial: shown, onSave: (v) => _api.put('/api/v1/admin/settings/$keyName', {'value': toBody?.call(v) ?? v}))) reload();
          }),
        ])),
      ]);
    });
  }
}

class FarouqAiScreen extends StatelessWidget {
  const FarouqAiScreen({super.key});
  @override
  Widget build(BuildContext context) => AdminPage(
        title: context.L('ذكاء فاروق', "Farouq's AI"),
        body: ListView(children: [
          _SettingsCard(keyName: 'farouq', title: context.L('نموذج الذكاء الاصطناعي', 'AI model'), fields: [
            FieldSpec('enabled', context.L('تفعيل فاروق', 'Enable Farouq'), kind: FieldKind.toggle),
            FieldSpec('kind', context.L('المزوّد', 'Provider'), kind: FieldKind.select, options: {'anthropic': 'Anthropic (Claude)', 'openai': context.L('متوافق مع OpenAI (مثل DeepSeek)', 'OpenAI-compatible (e.g. DeepSeek)')}),
            FieldSpec('model', context.L('اسم النموذج', 'Model'), ltr: true, hint: 'claude-sonnet-5-5'),
            FieldSpec('baseUrl', context.L('عنوان الخدمة (للمتوافق مع OpenAI)', 'Base URL (OpenAI-compatible)'), ltr: true),
            FieldSpec('apiKey', context.L('مفتاح API (لا يُعرض بعد الحفظ)', 'API key (write-only)'), kind: FieldKind.password, ltr: true),
            FieldSpec('displayName', context.L('الاسم الظاهر', 'Display name'), hint: 'فاروق'),
            FieldSpec('persona', context.L('الشخصية والأسلوب', 'Persona & tone'), kind: FieldKind.multiline),
            FieldSpec('instructions', context.L('تعليمات إضافية', 'Extra instructions'), kind: FieldKind.multiline),
          ]),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Loader<List>(load: () async => (await _api.get('/api/v1/admin/farouq/usage')) as List, builder: (context, list, reload) => ListView(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), children: [
            GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(context.L('الاستهلاك', 'Usage'), style: context.tt.titleMedium),
              if (list.isEmpty) Text(context.L('لا يوجد استهلاك بعد', 'No usage yet'), style: TextStyle(color: context.pal.muted)),
              for (final u in list.cast<Map>()) Row2('${u['name'] ?? ''}', '${u['messages'] ?? 0} ${context.L('رسالة', 'msgs')} • \$${(((u['costMicros'] as num?) ?? 0) / 1e6).toStringAsFixed(3)}'),
            ])),
          ]))),
        ]),
      );
}

class IntegrationsScreen extends StatelessWidget {
  const IntegrationsScreen({super.key});
  @override
  Widget build(BuildContext context) => AdminPage(
        title: context.L('البريد والدخول عبر Google', 'Mail & Google'),
        body: ListView(children: [
          _SettingsCard(keyName: 'mail', title: context.L('مزوّد البريد (لرموز التحقق)', 'Mail provider (verification codes)'), fields: [
            FieldSpec('enabled', context.L('تفعيل', 'Enabled'), kind: FieldKind.toggle),
            FieldSpec('endpoint', context.L('عنوان واجهة الإرسال (HTTP)', 'HTTP send endpoint'), ltr: true),
            FieldSpec('apiKey', context.L('مفتاح API', 'API key'), kind: FieldKind.password, ltr: true),
            FieldSpec('from', context.L('المرسل', 'From'), ltr: true),
            FieldSpec('name', context.L('اسم المرسل', 'Sender name')),
          ]),
          _SettingsCard(keyName: 'google', title: context.L('الدخول عبر Google', 'Google sign-in'),
            fromValue: (v) => {...v, 'clientIdsText': ((v['clientIds'] as List?) ?? const []).join('\n')},
            toBody: (v) => {'enabled': v['enabled'] == true, 'serverClientId': v['serverClientId'], 'clientIds': ((v['clientIdsText'] as String?) ?? '').split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList()},
            fields: [
              FieldSpec('enabled', context.L('تفعيل', 'Enabled'), kind: FieldKind.toggle),
              FieldSpec('serverClientId', context.L('Web client ID (للتطبيق)', 'Web client ID (app)'), ltr: true),
              FieldSpec('clientIdsText', context.L('معرّفات العملاء المقبولة (سطر لكل معرّف)', 'Accepted client IDs (one per line)'), kind: FieldKind.multiline, ltr: true),
            ]),
          Padding(padding: const EdgeInsets.all(16), child: GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(context.L('صندوق البريد الصادر', 'Mail outbox'), style: context.tt.titleMedium),
            const SizedBox(height: 6),
            Text(context.L('عند عدم إعداد مزوّد، تُحفظ الرسائل هنا ولا تُرسل (لا إرسال وهمي).', 'Without a provider, messages are kept here and not sent.'), style: TextStyle(color: context.pal.muted, fontSize: 13)),
            const SizedBox(height: 8),
            SoftButton(label: context.L('عرض', 'View'), height: 46, onPressed: () => go(context, AdminPage(title: context.L('البريد الصادر', 'Outbox'), body: Loader<List>(load: () async => (await _api.get('/api/v1/admin/mail-outbox')) as List, builder: (context, l, r) => ListView(padding: const EdgeInsets.all(16), children: [
              if (l.isEmpty) StateView(kind: StateKind.empty, message: context.L('فارغ', 'Empty')),
              for (final m in l.cast<Map>()) Padding(padding: const EdgeInsets.only(bottom: 8), child: GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${m['toEmail']} • ${m['status']}', textDirection: TextDirection.ltr), Text('${m['subject']}', style: context.tt.titleSmall), Text(date(m['createdAt'] as int, ar: true, time: true), style: TextStyle(color: context.pal.muted, fontSize: 12))]))),
            ]))))),
          ]))),
        ]),
      );
}

class AuditScreen extends StatelessWidget {
  const AuditScreen({super.key});
  @override
  Widget build(BuildContext context) => AdminPage(
        title: context.L('سجل العمليات', 'Activity log'),
        body: Loader<List>(load: () async => (await _api.get('/api/v1/admin/audit')) as List, builder: (context, list, reload) => ListView(padding: const EdgeInsets.all(16), children: [
          for (final a in list.cast<Map>()) Padding(padding: const EdgeInsets.only(bottom: 6), child: GlassCard(padding: const EdgeInsets.all(12), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(a['actorType'] == 'admin' ? Icons.shield_outlined : a['actorType'] == 'user' ? Icons.person_outline_rounded : Icons.settings_outlined, size: 18, color: context.pal.muted),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${a['action']} • ${a['entity']}', style: const TextStyle(fontWeight: FontWeight.w700), textDirection: TextDirection.ltr),
              Text('${a['admin'] ?? a['user'] ?? context.L('النظام', 'system')} • ${date(a['at'] as int, ar: true, time: true)}', style: TextStyle(color: context.pal.muted, fontSize: 12)),
              if (a['data'] != null) Text(_short(a['data']), maxLines: 2, overflow: TextOverflow.ellipsis, textDirection: TextDirection.ltr, style: TextStyle(color: context.pal.muted, fontSize: 11.5, fontFamily: 'monospace')),
            ])),
          ]))),
        ])),
      );
  static String _short(dynamic d) { try { return d is String ? d : jsonEncode(d); } catch (_) { return '$d'; } }
}

class AdminsScreen extends StatelessWidget {
  const AdminsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final key = GlobalKey<LoaderState<List>>();
    return AdminPage(
      title: context.L('المسؤولون', 'Admins'),
      fab: AdminState.I.isOwner ? FloatingActionButton(backgroundColor: context.cs.primary, foregroundColor: Colors.white, onPressed: () async { if (await showFormSheet(context, title: context.L('مسؤول جديد', 'New admin'), fields: [FieldSpec('username', context.L('اسم المستخدم', 'Username'), required: true, ltr: true), FieldSpec('displayName', context.L('الاسم الظاهر', 'Display name'), required: true), FieldSpec('password', context.L('كلمة المرور (10 أحرف على الأقل)', 'Password (10+)'), kind: FieldKind.password, required: true)], onSave: (v) => _api.post('/api/v1/admin/admins', v))) key.currentState?.reload(); }, child: const Icon(Icons.person_add_alt_rounded)) : null,
      body: Loader<List>(key: key, load: () async => (await _api.get('/api/v1/admin/admins')) as List, builder: (context, list, reload) => ListView(padding: const EdgeInsets.all(16), children: [
        for (final a in list.cast<Map>()) Padding(padding: const EdgeInsets.only(bottom: 8), child: GlassCard(padding: const EdgeInsets.all(14), child: Row(children: [
          Avatar(name: a['displayName'] as String? ?? '', size: 40), const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(a['displayName'] as String? ?? '', style: context.tt.titleSmall), Text('@${a['username']}', textDirection: TextDirection.ltr, style: TextStyle(color: context.pal.muted, fontSize: 12.5))])),
          Tag(a['role'] == 'owner' ? context.L('المالك', 'Owner') : context.L('مسؤول', 'Admin')),
        ]))),
      ])),
    );
  }
}

class BackupsScreen extends StatelessWidget {
  const BackupsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final key = GlobalKey<LoaderState<List>>();
    return AdminPage(
      title: context.L('النسخ الاحتياطي', 'Backups'),
      fab: FloatingActionButton.extended(backgroundColor: context.cs.primary, foregroundColor: Colors.white, onPressed: () async {
        try { await _api.post('/api/v1/admin/system/backup'); Sounds.play(Tone.success, volume: 0.4); if (context.mounted) showToast(context, context.L('تم إنشاء نسخة احتياطية', 'Backup created'), success: true); key.currentState?.reload(); } catch (e) { if (context.mounted) showErr(context, e); }
      }, icon: const Icon(Icons.backup_rounded), label: Text(context.L('نسخة الآن', 'Back up now'))),
      body: Loader<List>(key: key, load: () async => (await _api.get('/api/v1/admin/system/backups')) as List, builder: (context, list, reload) => ListView(padding: const EdgeInsets.all(16), children: [
        GlassCard(child: Text(context.L('تُنشأ نسخة تلقائية كل ليلة الساعة 3:00 وتُحفظ آخر 14 نسخة على الخادم.', 'An automatic backup runs nightly at 03:00; the last 14 are kept.'), style: TextStyle(color: context.pal.muted))),
        const SizedBox(height: 10),
        for (final b in list.cast<Map>()) Padding(padding: const EdgeInsets.only(bottom: 8), child: GlassCard(padding: const EdgeInsets.all(14), child: Row(children: [
          const Icon(Icons.inventory_2_outlined), const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${b['file']}', textDirection: TextDirection.ltr), Text(date((b['at'] as num).toInt(), ar: true, time: true), style: TextStyle(color: context.pal.muted, fontSize: 12))])),
          Text('${(((b['size'] as num?) ?? 0) / 1048576).toStringAsFixed(1)} MB', style: TextStyle(color: context.pal.muted)),
        ]))),
      ])),
    );
  }
}
