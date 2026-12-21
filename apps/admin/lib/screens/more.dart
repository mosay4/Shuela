// «المزيد»: every remaining management area, each a real screen backed by the API.
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/state.dart';
import '../ui/kit.dart';
import 'control.dart';
import 'courses.dart';
import 'exams.dart';
import 'login.dart';
import 'orders.dart';
import 'students.dart';

final _api = AdminState.I.api;

/// Every management area beside the main tabs; used by this list and by the home shortcuts.
List<(String, List<(IconData, String, Widget, int)>)> adminSections(BuildContext context) {
  final st = context.st;
  return [
      (context.L('المالية والمبيعات', 'Finance & sales'), [
        (Icons.query_stats_rounded, context.L('التقارير المالية', 'Finance'), const FinanceScreen(), 0),
        (Icons.local_offer_outlined, context.L('الكوبونات', 'Coupons'), const CouponsScreen(), 0),
        (Icons.account_balance_rounded, context.L('طرق الدفع', 'Payment methods'), const MethodsScreen(), 0),
      ]),
      (context.L('التواصل', 'Communication'), [
        (Icons.support_agent_rounded, context.L('الدعم الفني', 'Support inbox'), const SupportInboxScreen(), (st.badges['support'] ?? 0) as int),
        (Icons.campaign_outlined, context.L('الإشعارات الجماعية', 'Broadcasts'), const BroadcastsScreen(), 0),
        (Icons.view_carousel_outlined, context.L('البانرات', 'Banners'), const BannersScreen(), 0),
        (Icons.notifications_active_outlined, context.L('تنبيهات الإدارة', 'Admin alerts'), const AdminFeedScreen(), (st.badges['notifications'] ?? 0) as int),
      ]),
      (context.L('التعليم', 'Learning'), [
        (Icons.fact_check_outlined, context.L('نتائج الاختبارات', 'Exam results'), const ExamsScreen(), (st.badges['exams'] ?? 0) as int),
        (Icons.category_outlined, context.L('المدربون والتصنيفات', 'Instructors & categories'), const TaxonomyScreen(), 0),
        (Icons.workspace_premium_outlined, context.L('الشهادات والقالب', 'Certificates & template'), const CertificatesAdminScreen(), 0),
        (Icons.smart_toy_outlined, context.L('فاروق', 'Farouq'), const FarouqSettingsScreen(), 0),
      ]),
      (context.L('النظام', 'System'), [
        (Icons.tune_rounded, context.L('مركز التحكم بالتطبيق', 'App control centre'), const ControlCentreScreen(), 0),
        (Icons.mail_outline_rounded, context.L('البريد والدخول عبر Google', 'Mail & Google sign-in'), const IntegrationsScreen(), 0),
        (Icons.history_rounded, context.L('سجل التدقيق', 'Audit log'), const AuditScreen(), 0),
        (Icons.admin_panel_settings_outlined, context.L('المسؤولون', 'Admins'), const AdminsScreen(), 0),
        (Icons.backup_outlined, context.L('النسخ الاحتياطي', 'Backups'), const BackupsScreen(), 0),
      ]),
    ];
}

class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final st = context.st;
    final groups = adminSections(context);
    return AdminPage(
      title: context.L('المزيد', 'More'),
      showBack: false,
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 100), children: [
        for (final g in groups) ...[
          SectionTitle(g.$1, padding: const EdgeInsets.fromLTRB(4, 18, 4, 10)),
          GlassCard(padding: const EdgeInsets.symmetric(vertical: 4), child: Column(children: [
            for (final it in g.$2) Pressable(
              glow: false,
              onTap: () async { await go(context, it.$3); st.refreshBadges(); },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(children: [
                  Container(width: 36, height: 36, decoration: BoxDecoration(color: context.cs.primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)), child: Icon(it.$1, size: 20, color: context.cs.primary)),
                  const SizedBox(width: 12),
                  Expanded(child: FitText(it.$2, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
                  if (it.$4 > 0) Badge(label: Text('${it.$4}'), backgroundColor: context.cs.primary),
                  const SizedBox(width: 6),
                  Icon(Icons.chevron_right_rounded, color: context.pal.muted),
                ]),
              ),
            ),
          ])),
        ],
        SectionTitle(context.L('الحساب والمظهر', 'Account & appearance'), padding: const EdgeInsets.fromLTRB(4, 18, 4, 10)),
        GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _SettingRow(icon: st.isDark ? Icons.nightlight_round : Icons.wb_sunny_rounded, title: st.isDark ? context.L('وضع الليل', 'Night mode') : context.L('وضع النهار', 'Day mode'), trailing: DayNightToggle(dark: st.isDark, onChanged: st.setDark)),
          _SettingRow(icon: Icons.translate_rounded, title: context.L('اللغة', 'Language'), subtitle: st.ar ? 'العربية' : 'English', trailing: LanguageGlobe(lang: st.lang, onSwitch: (l) => st.setLang(l))),
          _SettingRow(icon: Sounds.enabled ? Icons.volume_up_rounded : Icons.volume_off_rounded, title: context.L('أصوات التنبيه', 'Alert sounds'), trailing: Switch(value: Sounds.enabled, onChanged: (v) { Sounds.enabled = v; st.prefs.setBool('sounds', v); (context as Element).markNeedsBuild(); if (v) Sounds.play(Tone.notify); })),
          const Divider(),
          ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.password_rounded), title: Text(context.L('تغيير كلمة المرور', 'Change password')), onTap: () => showFormSheet(context, title: context.L('تغيير كلمة المرور', 'Change password'), fields: [FieldSpec('currentPassword', context.L('الحالية', 'Current'), kind: FieldKind.password, required: true), FieldSpec('newPassword', context.L('الجديدة (10 أحرف على الأقل)', 'New (10+ chars)'), kind: FieldKind.password, required: true)], onSave: (v) => _api.post('/api/v1/admin/auth/password', v))),
          ListTile(contentPadding: EdgeInsets.zero, leading: Icon(Icons.logout_rounded, color: context.cs.primary), title: Text(context.L('تسجيل الخروج', 'Sign out'), style: TextStyle(color: context.cs.primary, fontWeight: FontWeight.w700)), onTap: () async {
            await st.logout();
            if (context.mounted) Navigator.of(context).pushAndRemoveUntil(shuelaRoute(const LoginScreen()), (_) => false);
          }),
        ])),
        const SizedBox(height: 14),
        Center(child: Text('${st.me?['displayName'] ?? ''} • ${st.me?['role'] ?? ''} • SHUELA Admin 1.0.0', style: TextStyle(color: context.pal.muted, fontSize: 12))),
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
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          Container(width: 36, height: 36, decoration: BoxDecoration(color: context.cs.primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)), child: Icon(icon, size: 20, color: context.cs.primary)),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            FitText(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            if (subtitle != null) Text(subtitle!, style: TextStyle(color: context.pal.muted, fontSize: 12.5)),
          ])),
          trailing,
        ]),
      );
}

/// Admin feed (new orders, requests, support…) — each item opens its target.
class AdminFeedScreen extends StatelessWidget {
  const AdminFeedScreen({super.key});
  Future<void> _open(BuildContext context, String? link) async {
    if (link == null) return;
    final p = link.split('/');
    switch (p.first) {
      case 'orders': if (p.length > 1) await go(context, OrderDetail(id: p[1]));
      case 'support': if (p.length > 1) await go(context, SupportThreadScreen(id: p[1]));
      case 'exams': await go(context, p.length > 1 ? ExamResultScreen(id: p[1]) : const ExamsScreen());
      case 'courses': if (p.length > 1) await go(context, CourseEditor(courseId: p[1], initialTab: p.length > 2 && p[2] == 'reviews' ? 3 : 0));
      case 'requests': await go(context, const RequestsScreen());
      case 'students': if (p.length > 1) await go(context, StudentProfile(id: p[1]));
    }
  }
  @override
  Widget build(BuildContext context) => AdminPage(
        title: context.L('تنبيهات الإدارة', 'Admin alerts'),
        body: Loader<List>(
          load: () async => (await _api.get('/api/v1/admin/feed')) as List,
          builder: (context, list, reload) => list.isEmpty ? ListView(children: [const SizedBox(height: 60), StateView(kind: StateKind.empty, message: context.L('لا توجد تنبيهات', 'No alerts'))]) : ListView(padding: const EdgeInsets.all(16), children: [
            for (final n in list.cast<Map>()) Padding(padding: const EdgeInsets.only(bottom: 8), child: GlassCard(onTap: () => _open(context, n['link'] as String?), padding: const EdgeInsets.all(14), child: Row(children: [
              Icon(switch (n['kind']) { 'order' => Icons.receipt_long_rounded, 'support' => Icons.support_agent_rounded, 'device_request' => Icons.phonelink_lock_rounded, 'exam' => Icons.fact_check_outlined, 'review' => Icons.reviews_outlined, _ => Icons.notifications_none_rounded }, color: context.cs.primary),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(n['title'] as String? ?? '', style: context.tt.titleSmall), if (n['body'] != null) Text(n['body'] as String, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.pal.muted))])),
              Text(date(n['createdAt'] as int, ar: true, time: true), style: TextStyle(fontSize: 11, color: context.pal.muted)),
            ]))),
          ]),
        ),
      );
}

class FinanceScreen extends StatefulWidget {
  const FinanceScreen({super.key});
  @override
  State<FinanceScreen> createState() => _FinanceScreenState();
}

class _FinanceScreenState extends State<FinanceScreen> {
  int _days = 30;
  final _key = GlobalKey<LoaderState<Map>>();
  int get _from => DateTime.now().subtract(Duration(days: _days)).millisecondsSinceEpoch;

  Future<void> _csv() async {
    try {
      final bytes = await _api.bytes('/api/v1/admin/finance/ledger.csv?from=$_from&to=${DateTime.now().millisecondsSinceEpoch}');
      await SharePlus.instance.share(ShareParams(files: [XFile.fromData(bytes, name: 'shuela-ledger.csv', mimeType: 'text/csv')], fileNameOverrides: const ['shuela-ledger.csv']));
    } catch (e) { if (mounted) showErr(context, e); }
  }

  @override
  Widget build(BuildContext context) {
    return AdminPage(
      title: context.L('التقارير المالية', 'Finance'),
      actions: [IconButton(tooltip: context.L('تصدير CSV', 'Export CSV'), onPressed: _csv, icon: const Icon(Icons.file_download_outlined))],
      fab: FloatingActionButton.extended(backgroundColor: context.cs.primary, foregroundColor: Colors.white, onPressed: () async {
        if (await showFormSheet(context, title: context.L('تسجيل مصروف', 'Add expense'), fields: [
          FieldSpec('amount', context.L('المبلغ', 'Amount'), kind: FieldKind.money, required: true),
          FieldSpec('currency', context.L('العملة', 'Currency'), kind: FieldKind.select, options: const {'YER': 'YER', 'SAR': 'SAR', 'USD': 'USD'}, required: true),
          FieldSpec('category', context.L('البند', 'Category'), kind: FieldKind.select, required: true, options: {'hosting': context.L('استضافة', 'Hosting'), 'farouq': context.L('فاروق / ذكاء', 'Farouq / AI'), 'marketing': context.L('تسويق', 'Marketing'), 'salaries': context.L('رواتب', 'Salaries'), 'other': context.L('أخرى', 'Other')}),
          FieldSpec('note', context.L('ملاحظة', 'Note')),
        ], onSave: (v) => _api.post('/api/v1/admin/finance/expenses', v))) { _key.currentState?.reload(); }
      }, icon: const Icon(Icons.add_rounded), label: Text(context.L('مصروف', 'Expense'))),
      body: Column(children: [
        PillTabs<int>(items: const [7, 30, 90, 365], selected: _days, label: (d) => context.L('$d يوم', '$d days'), onSelect: (d) { setState(() => _days = d); _key.currentState?.reload(); }),
        Expanded(child: Loader<Map>(
          key: _key,
          load: () async => (await _api.get('/api/v1/admin/finance', query: {'from': '$_from', 'to': '${DateTime.now().millisecondsSinceEpoch}', 'bucket': _days > 90 ? 'month' : 'day'})) as Map,
          builder: (context, f, reload) {
            final net = ((f['net'] as Map?) ?? const {}).cast<String, dynamic>();
            List<Map> l(String k) => ((f[k] as List?) ?? const []).cast<Map>();
            final series = l('series');
            return ListView(padding: const EdgeInsets.fromLTRB(20, 10, 20, 100), children: [
              TileGrid(children: [
                for (final e in net.entries) Kpi(label: '${context.L('الصافي', 'Net')} ${e.key}', value: 0, money: moneyOrHidden((e.value as num).toInt(), e.key), icon: Icons.account_balance_wallet_rounded, color: kSuccess),
                for (final r in l('revenue')) Kpi(label: '${r['kind'] == 'cash' ? context.L('نقدي', 'Cash') : context.L('تحويلات', 'Transfers')} (${r['count']})', value: 0, money: moneyOrHidden(r['amount'] as int, r['currency'] as String), icon: Icons.payments_outlined),
                Kpi(label: context.L('تكلفة فاروق', 'Farouq cost'), value: 0, money: AdminState.I.hideMoney ? '•••' : '\$${((f['farouqCostUsd'] as num?) ?? 0).toStringAsFixed(2)}', icon: Icons.smart_toy_outlined),
              ]),
              const SizedBox(height: 12),
              GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(context.L('الإيراد عبر الزمن', 'Revenue over time'), style: context.tt.titleMedium),
                const SizedBox(height: 12),
                AdminState.I.hideMoney ? const SizedBox(height: 60) : LineChartView(points: [for (final s in series) (s['amount'] as num) / 100]),
              ])),
              for (final (k, t) in [('byCourse', context.L('حسب الدورة', 'By course')), ('byMethod', context.L('حسب طريقة الدفع', 'By method')), ('discounts', context.L('الخصومات', 'Discounts')), ('expenses', context.L('المصروفات', 'Expenses')), ('orderStates', context.L('حالات الطلبات', 'Order states'))])
                if (l(k).isNotEmpty) ...[
                  const SizedBox(height: 12),
                  GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(t, style: context.tt.titleMedium),
                    for (final r in l(k)) Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Row(children: [
                      Expanded(child: Text('${r['course'] ?? r['method'] ?? r['category'] ?? r['status'] ?? r['code'] ?? ''}${r['count'] != null ? ' (${r['count']})' : ''}')),
                      if (r['amount'] != null && r['currency'] != null) Text(moneyOrHidden((r['amount'] as num).toInt(), r['currency'] as String), style: const TextStyle(fontWeight: FontWeight.w800)),
                    ])),
                  ])),
                ],
            ]);
          },
        )),
      ]),
    );
  }
}

class CouponsScreen extends StatelessWidget {
  const CouponsScreen({super.key});
  List<FieldSpec> _f(BuildContext context, List courses) => [
        FieldSpec('code', context.L('الرمز', 'Code'), required: true, ltr: true),
        FieldSpec('kind', context.L('النوع', 'Type'), kind: FieldKind.select, required: true, options: {'percent': context.L('نسبة %', 'Percent %'), 'fixed': context.L('مبلغ ثابت', 'Fixed amount')}),
        FieldSpec('value', context.L('القيمة (نسبة أو مبلغ بالوحدة الصغرى)', 'Value (percent, or minor units)'), kind: FieldKind.number, required: true),
        FieldSpec('currency', context.L('العملة (للمبلغ الثابت)', 'Currency (fixed only)'), kind: FieldKind.select, options: const {'YER': 'YER', 'SAR': 'SAR', 'USD': 'USD'}),
        FieldSpec('courseId', context.L('دورة محددة (اختياري)', 'Specific course (optional)'), kind: FieldKind.select, options: {for (final c in courses) c['id'] as String: c['titleAr'] as String}),
        FieldSpec('maxUses', context.L('الحد الأقصى للاستخدام', 'Max uses'), kind: FieldKind.number),
        FieldSpec('maxPerUser', context.L('لكل طالب', 'Per student'), kind: FieldKind.number),
        FieldSpec('startsAt', context.L('يبدأ', 'Starts'), kind: FieldKind.date),
        FieldSpec('endsAt', context.L('ينتهي', 'Ends'), kind: FieldKind.date),
        FieldSpec('stackable', context.L('يُجمع مع خصم الدورة', 'Stacks with course discount'), kind: FieldKind.toggle),
        FieldSpec('active', context.L('فعّال', 'Active'), kind: FieldKind.toggle),
      ];
  @override
  Widget build(BuildContext context) {
    final key = GlobalKey<LoaderState<List>>();
    return AdminPage(
      title: context.L('الكوبونات', 'Coupons'),
      fab: FloatingActionButton(backgroundColor: context.cs.primary, foregroundColor: Colors.white, onPressed: () async {
        final courses = (await _api.get('/api/v1/admin/courses')) as List;
        if (context.mounted && await showFormSheet(context, title: context.L('كوبون جديد', 'New coupon'), fields: _f(context, courses), initial: {'kind': 'percent', 'active': true}, onSave: (v) => _api.post('/api/v1/admin/coupons', v))) key.currentState?.reload();
      }, child: const Icon(Icons.add_rounded)),
      body: Loader<List>(key: key, load: () async => (await _api.get('/api/v1/admin/coupons')) as List, builder: (context, list, reload) => list.isEmpty ? ListView(children: [const SizedBox(height: 60), StateView(kind: StateKind.empty, message: context.L('لا توجد كوبونات', 'No coupons'))]) : ListView(padding: const EdgeInsets.all(16), children: [
        for (final c in list.cast<Map>()) Padding(padding: const EdgeInsets.only(bottom: 8), child: GlassCard(
          onTap: () async { final courses = (await _api.get('/api/v1/admin/courses')) as List; if (context.mounted && await showFormSheet(context, title: c['code'] as String, fields: _f(context, courses), initial: c.cast<String, dynamic>(), onSave: (v) => _api.put('/api/v1/admin/coupons/${c['id']}', v))) reload(); },
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Text(c['code'] as String, textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1)),
            const SizedBox(width: 10),
            Tag(c['kind'] == 'percent' ? '${c['value']}%' : money(c['value'] as int, c['currency'] as String? ?? 'USD', ar: true)),
            const Spacer(),
            Text('${c['used'] ?? 0}/${c['maxUses'] ?? '∞'}', style: TextStyle(color: context.pal.muted)),
            const SizedBox(width: 8),
            StatusChip(c['active'] == 1 || c['active'] == true ? 'active' : 'cancelled'),
          ]),
        )),
      ])),
    );
  }
}

class MethodsScreen extends StatelessWidget {
  const MethodsScreen({super.key});
  List<FieldSpec> _f(BuildContext context) => [
        FieldSpec('nameAr', context.L('الاسم (مثل: بنك الكريمي)', 'Name (Arabic)'), required: true),
        FieldSpec('nameEn', context.L('الاسم بالإنجليزية', 'Name (English)')),
        FieldSpec('beneficiary', context.L('اسم المستفيد', 'Beneficiary'), required: true),
        FieldSpec('account', context.L('رقم الحساب / المحفظة', 'Account / wallet'), required: true, ltr: true),
        FieldSpec('currencies', context.L('العملات (سطر لكل عملة: YER / SAR / USD)', 'Currencies (one per line)'), kind: FieldKind.list, required: true),
        FieldSpec('instructionsAr', context.L('تعليمات للطالب', 'Instructions (Arabic)'), kind: FieldKind.multiline),
        FieldSpec('instructionsEn', context.L('تعليمات بالإنجليزية', 'Instructions (English)'), kind: FieldKind.multiline),
        FieldSpec('active', context.L('فعّالة', 'Active'), kind: FieldKind.toggle),
      ];
  Map<String, dynamic> _init(Map m) => {...m.cast<String, dynamic>(), 'nameAr': (m['name'] as Map?)?['ar'], 'nameEn': (m['name'] as Map?)?['en'], 'instructionsAr': (m['instructions'] as Map?)?['ar'], 'instructionsEn': (m['instructions'] as Map?)?['en']};
  @override
  Widget build(BuildContext context) {
    final key = GlobalKey<LoaderState<Map>>();
    return AdminPage(
      title: context.L('طرق الدفع', 'Payment methods'),
      fab: FloatingActionButton(backgroundColor: context.cs.primary, foregroundColor: Colors.white, onPressed: () async { if (await showFormSheet(context, title: context.L('طريقة جديدة', 'New method'), fields: _f(context), initial: {'active': true, 'currencies': ['YER']}, onSave: (v) => _api.post('/api/v1/admin/payment-methods', v))) key.currentState?.reload(); }, child: const Icon(Icons.add_rounded)),
      body: Loader<Map>(key: key, load: () async => (await _api.get('/api/v1/admin/payment-methods')) as Map, builder: (context, d, reload) {
        final list = ((d['items'] as List?) ?? const []).cast<Map>();
        return list.isEmpty ? ListView(children: [const SizedBox(height: 60), StateView(kind: StateKind.empty, message: context.L('أضف طريقة دفع ليتمكن الطلاب من الاشتراك', 'Add a method so students can subscribe'))]) : ListView(padding: const EdgeInsets.all(16), children: [
          for (final m in list) Padding(padding: const EdgeInsets.only(bottom: 8), child: GlassCard(
            onTap: () async { if (await showFormSheet(context, title: (m['name'] as Map)['ar'] as String, fields: _f(context), initial: _init(m), onSave: (v) => _api.put('/api/v1/admin/payment-methods/${m['id']}', v))) reload(); },
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              Icon(Icons.account_balance_rounded, color: context.cs.primary), const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text((m['name'] as Map)['ar'] as String, style: context.tt.titleSmall), Text('${m['beneficiary']} • ${m['account']}', style: TextStyle(color: context.pal.muted, fontSize: 12.5))])),
              Text(((m['currencies'] as List?) ?? const []).join(' · ')), const SizedBox(width: 8),
              StatusChip(m['active'] == true ? 'active' : 'cancelled'),
            ]),
          )),
        ]);
      }),
    );
  }
}

class BannersScreen extends StatelessWidget {
  const BannersScreen({super.key});
  List<FieldSpec> _f(BuildContext context) => [
        FieldSpec('image', context.L('الصورة (عرض:ارتفاع ≈ 3.2:1)', 'Image (≈ 3.2:1)'), kind: FieldKind.image, uploadKind: 'banner', required: true),
        FieldSpec('title', context.L('نص فوق البانر (اختياري)', 'Overlay text (optional)')),
        FieldSpec('target', context.L('الوجهة: course:ID أو category:ID أو page:about أو my_courses', 'Target: course:ID, category:ID, page:about, my_courses'), ltr: true),
        FieldSpec('durationMs', context.L('مدة العرض بالملّي ثانية', 'Duration (ms)'), kind: FieldKind.number),
        FieldSpec('active', context.L('فعّال', 'Active'), kind: FieldKind.toggle),
      ];
  @override
  Widget build(BuildContext context) {
    final key = GlobalKey<LoaderState<List>>();
    return AdminPage(
      title: context.L('البانرات', 'Banners'),
      fab: FloatingActionButton(backgroundColor: context.cs.primary, foregroundColor: Colors.white, onPressed: () async { if (await showFormSheet(context, title: context.L('بانر جديد', 'New banner'), fields: _f(context), initial: {'active': true, 'durationMs': 5000}, onSave: (v) => _api.post('/api/v1/admin/banners', v))) key.currentState?.reload(); }, child: const Icon(Icons.add_rounded)),
      body: Loader<List>(key: key, load: () async => (await _api.get('/api/v1/admin/banners')) as List, builder: (context, list, reload) => list.isEmpty ? ListView(children: [const SizedBox(height: 60), StateView(kind: StateKind.empty, message: context.L('لا توجد بانرات', 'No banners'))]) : ListView(padding: const EdgeInsets.all(16), children: [
        for (final b in list.cast<Map>()) Padding(padding: const EdgeInsets.only(bottom: 10), child: Opacity(opacity: b['deletedAt'] != null ? 0.4 : 1, child: GlassCard(
          padding: EdgeInsets.zero,
          onTap: () async { if (await showFormSheet(context, title: context.L('تعديل البانر', 'Edit banner'), fields: _f(context), initial: b.cast<String, dynamic>(), onSave: (v) => _api.put('/api/v1/admin/banners/${b['id']}', v))) reload(); },
          child: Column(children: [
            AspectRatio(aspectRatio: ((b['aspect'] as num?) ?? 3.2).toDouble(), child: Image.network(AdminState.I.media(b['image'] as String?), fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox())),
            Padding(padding: const EdgeInsets.all(10), child: Row(children: [
              Expanded(child: Text('${b['title'] ?? ''}  ${b['target'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis)),
              StatusChip(b['active'] == 1 ? 'active' : 'hidden'),
              IconButton(onPressed: () async { try { await _api.post('/api/v1/admin/banners/${b['id']}/${b['deletedAt'] != null ? 'restore' : 'delete'}'); reload(); } catch (e) { if (context.mounted) showErr(context, e); } }, icon: Icon(b['deletedAt'] != null ? Icons.restore_rounded : Icons.delete_outline_rounded)),
            ])),
          ]),
        ))),
      ])),
    );
  }
}

class BroadcastsScreen extends StatelessWidget {
  const BroadcastsScreen({super.key});

  Future<void> _new(BuildContext context, VoidCallback reload) async {
    final courses = (await _api.get('/api/v1/admin/courses')) as List;
    if (!context.mounted) return;
    await showFormSheet(context, title: context.L('إشعار جديد', 'New broadcast'), saveLabel: context.L('معاينة ثم إرسال', 'Preview & send'), initial: {'aud': 'all', 'courseStatus': 'any'}, fields: [
      FieldSpec('title', context.L('العنوان', 'Title'), required: true),
      FieldSpec('body', context.L('النص', 'Body'), kind: FieldKind.multiline, required: true),
      FieldSpec('aud', context.L('الجمهور', 'Audience'), kind: FieldKind.select, options: {'all': context.L('كل الطلاب', 'All students'), 'active_any': context.L('المشتركون حاليًا', 'Currently subscribed'), 'expired_any': context.L('المنتهية اشتراكاتهم', 'Expired'), 'never_subscribed': context.L('لم يشتركوا أبدًا', 'Never subscribed'), 'course': context.L('طلاب دورة محددة', 'A specific course')}),
      FieldSpec('courseId', context.L('الدورة (عند اختيار دورة محددة)', 'Course (if specific)'), kind: FieldKind.select, options: {for (final c in courses) c['id'] as String: c['titleAr'] as String}),
      FieldSpec('courseStatus', context.L('حالة الاشتراك في الدورة', 'Subscription state'), kind: FieldKind.select, options: {'any': context.L('الكل', 'Any'), 'active': context.L('نشط', 'Active'), 'expired': context.L('منتهي', 'Expired')}),
      FieldSpec('link', context.L('رابط داخلي (اختياري) مثل course:ID', 'Internal link (optional)'), ltr: true),
      FieldSpec('imageFile', context.L('صورة (اختياري)', 'Image (optional)'), kind: FieldKind.image, uploadKind: 'notification'),
      FieldSpec('scheduledAt', context.L('جدولة (اختياري)', 'Schedule (optional)'), kind: FieldKind.date),
    ], onSave: (v) async {
      final aud = v['aud'] == 'all' ? {'type': 'all'} : v['aud'] == 'course' ? {'type': 'course', 'courseId': v['courseId'], 'status': v['courseStatus']} : {'type': 'status', 'status': v['aud']};
      final prev = await _api.post('/api/v1/admin/broadcasts/preview', {'audience': aud});
      if (!context.mounted) return;
      final ok = await confirmDialog(context, title: context.L('تأكيد الإرسال', 'Confirm'), message: context.L('سيصل الإشعار إلى ${prev['count']} طالب${v['scheduledAt'] != null ? ' في الموعد المحدد' : ' الآن'}.', 'Reaches ${prev['count']} students${v['scheduledAt'] != null ? ' at the scheduled time' : ' now'}.'), confirm: context.L('إرسال', 'Send'), cancel: context.L('إلغاء', 'Cancel'));
      if (!ok) throw ApiException(0, 'cancelled', AdminState.I.lang == 'ar' ? 'أُلغي الإرسال' : 'Cancelled');
      await _api.post('/api/v1/admin/broadcasts', {'title': v['title'], 'body': v['body'], 'link': (v['link'] as String?)?.isEmpty == true ? null : v['link'], 'imageFile': v['imageFile'], 'audience': aud, 'scheduledAt': v['scheduledAt']});
    });
    reload();
  }

  @override
  Widget build(BuildContext context) {
    final key = GlobalKey<LoaderState<List>>();
    return AdminPage(
      title: context.L('الإشعارات الجماعية', 'Broadcasts'),
      fab: FloatingActionButton.extended(backgroundColor: context.cs.primary, foregroundColor: Colors.white, onPressed: () => _new(context, () => key.currentState?.reload()), icon: const Icon(Icons.send_rounded), label: Text(context.L('إشعار جديد', 'New'))),
      body: Loader<List>(key: key, load: () async => (await _api.get('/api/v1/admin/broadcasts')) as List, builder: (context, list, reload) => list.isEmpty ? ListView(children: [const SizedBox(height: 60), StateView(kind: StateKind.empty, message: context.L('لم تُرسل إشعارات بعد', 'No broadcasts yet'))]) : ListView(padding: const EdgeInsets.all(16), children: [
        for (final b in list.cast<Map>()) Padding(padding: const EdgeInsets.only(bottom: 8), child: GlassCard(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Expanded(child: Text(b['title'] as String, style: context.tt.titleSmall)), StatusChip(b['status'] == 'sent' ? 'approved' : b['status'] as String)]),
          Text(b['body'] as String, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.pal.muted)),
          const SizedBox(height: 4),
          Row(children: [
            Text('${b['sentCount'] ?? 0} ${context.L('مستلم', 'recipients')} • ${b['scheduledAt'] != null ? date(b['scheduledAt'] as int, ar: true, time: true) : date(b['createdAt'] as int, ar: true, time: true)}', style: TextStyle(fontSize: 12, color: context.pal.muted)),
            const Spacer(),
            if (b['status'] == 'scheduled') TextButton(onPressed: () async { try { await _api.post('/api/v1/admin/broadcasts/${b['id']}/cancel'); reload(); } catch (e) { if (context.mounted) showErr(context, e); } }, child: Text(context.L('إلغاء الجدولة', 'Cancel'))),
          ]),
        ]))),
      ])),
    );
  }
}

class SupportInboxScreen extends StatelessWidget {
  const SupportInboxScreen({super.key});
  @override
  Widget build(BuildContext context) => AdminPage(
        title: context.L('الدعم الفني', 'Support'),
        body: Loader<List>(load: () async => (await _api.get('/api/v1/admin/support')) as List, builder: (context, list, reload) => list.isEmpty ? ListView(children: [const SizedBox(height: 60), StateView(kind: StateKind.empty, message: context.L('لا توجد محادثات', 'No conversations'))]) : ListView(padding: const EdgeInsets.all(16), children: [
          for (final t in list.cast<Map>()) Padding(padding: const EdgeInsets.only(bottom: 8), child: GlassCard(
            onTap: () async { await go(context, SupportThreadScreen(id: t['id'] as String)); reload(); },
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              Avatar(name: (t['name'] ?? t['guestContact'] ?? '؟') as String, size: 42), const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${t['name'] ?? context.L('زائر', 'Guest')}${t['guestContact'] != null ? ' • ${t['guestContact']}' : ''}', style: context.tt.titleSmall),
                Text(t['lastBody'] as String? ?? '', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.pal.muted)),
              ])),
              if ((t['unread'] as int? ?? 0) > 0) Badge(label: Text('${t['unread']}'), backgroundColor: context.cs.primary) else StatusChip(t['status'] as String),
            ]),
          )),
        ])),
      );
}

class SupportThreadScreen extends StatefulWidget {
  const SupportThreadScreen({super.key, required this.id});
  final String id;
  @override
  State<SupportThreadScreen> createState() => _SupportThreadScreenState();
}

class _SupportThreadScreenState extends State<SupportThreadScreen> {
  final _input = TextEditingController();
  final _key = GlobalKey<LoaderState<Map>>();
  bool _sending = false;
  Future<void> _send() async {
    if (_input.text.trim().isEmpty) return;
    setState(() => _sending = true);
    try { await _api.post('/api/v1/admin/support/${widget.id}', {'text': _input.text.trim()}); _input.clear(); Sounds.play(Tone.send, volume: 0.4); _key.currentState?.reload(); } catch (e) { if (mounted) showErr(context, e); } finally { if (mounted) setState(() => _sending = false); }
  }
  @override
  Widget build(BuildContext context) {
    return AdminPage(
      title: context.L('محادثة دعم', 'Support thread'),
      actions: [IconButton(tooltip: context.L('إغلاق المحادثة', 'Close thread'), onPressed: () async { try { await _api.post('/api/v1/admin/support/${widget.id}/close', {'closed': true}); if (context.mounted) Navigator.maybePop(context); } catch (e) { if (context.mounted) showErr(context, e); } }, icon: const Icon(Icons.task_alt_rounded))],
      body: Column(children: [
        Expanded(child: Loader<Map>(key: _key, load: () async => (await _api.get('/api/v1/admin/support/${widget.id}')) as Map, builder: (context, d, reload) {
          final u = d['user'] as Map?;
          final t = d['thread'] as Map;
          return ListView(padding: const EdgeInsets.all(16), children: [
            GlassCard(child: Row(children: [
              Expanded(child: Text(u != null ? '${u['name']} • ${u['publicId']} • ${u['countryCode'] ?? ''} ${u['whatsapp'] ?? ''}' : '${t['guestName']} • ${t['guestContact']}')),
              if (u != null) TextButton(onPressed: () => go(context, StudentProfile(id: u['id'] as String)), child: Text(context.L('الملف', 'Profile'))),
            ])),
            const SizedBox(height: 10),
            for (final m in ((d['messages'] as List?) ?? const []).cast<Map>()) Align(
              alignment: m['sender'] == 'admin' ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
              child: Container(
                constraints: const BoxConstraints(maxWidth: 520),
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: m['sender'] == 'admin' ? context.cs.primary : context.pal.card, borderRadius: BorderRadius.circular(16), border: Border.all(color: context.pal.border)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  if (m['imageFile'] != null) PrivateImage(fileId: m['imageFile'] as String, height: 200),
                  if ((m['body'] as String?)?.isNotEmpty == true) SelectableText(m['body'] as String, style: TextStyle(color: m['sender'] == 'admin' ? Colors.white : null)),
                  Text(date(m['createdAt'] as int, ar: true, time: true), style: TextStyle(fontSize: 11, color: m['sender'] == 'admin' ? Colors.white70 : context.pal.muted)),
                ]),
              ),
            ),
          ]);
        })),
        SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(12, 6, 12, 10), child: Row(children: [
          Expanded(child: ShuelaField(controller: _input, hint: context.L('اكتب ردك', 'Write a reply'), maxLines: 4)),
          const SizedBox(width: 8),
          Pressable(onTap: _sending ? null : _send, child: Container(width: 52, height: 52, decoration: BoxDecoration(color: context.cs.primary, shape: BoxShape.circle), child: Icon(Icons.send_rounded, color: Colors.white, textDirection: Directionality.of(context)))),
        ]))),
      ]),
    );
  }
}

class CertificatesAdminScreen extends StatelessWidget {
  const CertificatesAdminScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return AdminPage(
      title: context.L('الشهادات', 'Certificates'),
      actions: [TextButton.icon(onPressed: () async {
        final t = (await _api.get('/api/v1/admin/cert-templates/default')) as Map;
        if (!context.mounted) return;
        await showFormSheet(context, title: context.L('قالب الشهادة', 'Certificate template'), initial: {'imageFile': t['imageFile']}, fields: [FieldSpec('imageFile', context.L('خلفية الشهادة (A4 أفقي)', 'Background (A4 landscape)'), kind: FieldKind.image, uploadKind: 'cert_template')], onSave: (v) => _api.put('/api/v1/admin/cert-templates/default', {'imageFile': v['imageFile'], 'layout': t['layout']}));
      }, icon: const Icon(Icons.design_services_outlined), label: Text(context.L('القالب', 'Template')))],
      body: Loader<List>(load: () async => (await _api.get('/api/v1/admin/certificates')) as List, builder: (context, list, reload) => list.isEmpty ? ListView(children: [const SizedBox(height: 60), StateView(kind: StateKind.empty, message: context.L('لم تصدر شهادات بعد', 'No certificates yet'))]) : ListView(padding: const EdgeInsets.all(16), children: [
        for (final c in list.cast<Map>()) Padding(padding: const EdgeInsets.only(bottom: 8), child: GlassCard(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Expanded(child: Text('${c['holder']}', style: context.tt.titleSmall)), StatusChip(c['status'] as String)]),
          Text('${c['course']} • ${c['scorePct']}% • ${c['serial']} • ${c['code']}', style: TextStyle(color: context.pal.muted, fontSize: 12.5)),
          if (c['revokeReason'] != null) Text('${context.L('سبب الإلغاء', 'Revoked')}: ${c['revokeReason']}', style: TextStyle(color: context.pal.notice)),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            if (c['status'] == 'valid') TextButton(onPressed: () async { final r = await askText(context, title: context.L('سبب إلغاء الشهادة', 'Revoke reason')); if (r == null) return; try { await _api.post('/api/v1/admin/certificates/${c['code']}/revoke', {'reason': r}); reload(); } catch (e) { if (context.mounted) showErr(context, e); } }, child: Text(context.L('إلغاء', 'Revoke'))),
            TextButton(onPressed: () async { final n = await askText(context, title: context.L('إعادة إصدار باسم', 'Reissue with name'), initial: c['holder'] as String?); if (n == null) return; try { await _api.post('/api/v1/admin/certificates/${c['code']}/reissue', {'holderName': n}); reload(); } catch (e) { if (context.mounted) showErr(context, e); } }, child: Text(context.L('إعادة إصدار', 'Reissue'))),
          ]),
        ]))),
      ])),
    );
  }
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

class FarouqSettingsScreen extends StatelessWidget {
  const FarouqSettingsScreen({super.key});
  @override
  Widget build(BuildContext context) => AdminPage(
        title: context.L('فاروق', 'Farouq'),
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
          _SettingsCard(keyName: 'farouq_photo', title: context.L('صورة فاروق', 'Farouq photo'), toBody: (v) => v['fileId'], fields: [FieldSpec('fileId', context.L('الصورة', 'Photo'), kind: FieldKind.image, uploadKind: 'farouq')]),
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
        title: context.L('سجل التدقيق', 'Audit log'),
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
