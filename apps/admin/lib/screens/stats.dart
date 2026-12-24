// Every number of the platform on one page: students, income, growth, top courses, last payments.
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/state.dart';
import '../ui/kit.dart';
import 'community.dart';
import 'exams.dart';
import 'orders.dart';

final _api = AdminState.I.api;

class StatsScreen extends StatelessWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final st = context.st;
    return AdminPage(
      title: context.L('بيانات المنصة', 'Platform numbers'),
      actions: [
        IconButton(tooltip: context.L('التقارير المالية', 'Finance'), onPressed: () => go(context, const FinanceScreen()), icon: const Icon(Icons.query_stats_rounded)),
        IconButton(tooltip: context.L('إخفاء المبالغ', 'Hide amounts'), onPressed: () => st.setHideMoney(!st.hideMoney), icon: AnimatedSwitcher(duration: const Duration(milliseconds: 250), child: Icon(st.hideMoney ? Icons.visibility_off_rounded : Icons.visibility_rounded, key: ValueKey(st.hideMoney)))),
      ],
      body: Loader<Map<String, dynamic>>(
        load: () async => ((await AdminState.I.api.get('/api/v1/admin/dashboard')) as Map).cast<String, dynamic>(),
        builder: (context, d, reload) {
          String sumMoney(List l) => l.isEmpty ? moneyOrHidden(0, 'USD') : l.map((e) => moneyOrHidden(e['amount'] as int, e['currency'] as String)).join(' + ');
          final charts = (d['charts'] as Map?) ?? const {};
          final growth = ((charts['growth'] as List?) ?? const []).cast<Map>();
          final daily = ((charts['daily'] as List?) ?? const []).cast<Map>();
          final top = ((charts['top'] as List?) ?? const []).cast<Map>();
          final pays = ((d['recentPayments'] as List?) ?? const []).cast<Map>();
          var cum = 0.0;
          final growthPts = [for (final g in growth) cum += (g['n'] as num).toDouble()];
          return ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 40), children: [
            Reveal(child: TileGrid(children: [
              Kpi(label: context.L('الطلاب', 'Students'), value: d['students'] as int, icon: Icons.groups_rounded),
              Kpi(label: context.L('متصلون الآن', 'Online now'), value: d['onlineNow'] as int, icon: Icons.wifi_tethering_rounded, color: kSuccess),
              Kpi(label: context.L('اشتراكات نشطة', 'Active subscriptions'), value: d['activeSubs'] as int, icon: Icons.verified_rounded),
              Kpi(label: context.L('اشتراكات منتهية', 'Expired'), value: d['expiredSubs'] as int, icon: Icons.timelapse_rounded, color: const Color(0xFF6B6B75)),
              Kpi(label: context.L('إيراد اليوم', 'Revenue today'), value: 0, money: sumMoney((d['revenueToday'] as List?) ?? const []), icon: Icons.payments_rounded, color: kSuccess),
              Kpi(label: context.L('إيراد الشهر', 'Revenue (month)'), value: 0, money: sumMoney((d['revenueMonth'] as List?) ?? const []), icon: Icons.account_balance_wallet_rounded, color: kSuccess),
              Kpi(label: context.L('طلبات بانتظار المراجعة', 'Pending orders'), value: d['pendingOrders'] as int, icon: Icons.receipt_long_rounded, onTap: () => go(context, const OrdersScreen())),
              Kpi(label: context.L('طلبات الأجهزة والأسماء', 'Device / name requests'), value: (d['pendingDevices'] as int) + (d['pendingNames'] as int), icon: Icons.phonelink_lock_rounded, onTap: () => go(context, const RequestsScreen())),
              Kpi(label: context.L('نتائج بانتظار الإرسال', 'Results waiting'), value: (d['pendingExams'] as int?) ?? 0, icon: Icons.fact_check_rounded, onTap: () => go(context, const ExamsScreen())),
              Kpi(label: context.L('شهادات صادرة', 'Certificates'), value: d['certificates'] as int, icon: Icons.workspace_premium_rounded),
              Kpi(label: context.L('رسائل دعم غير مقروءة', 'Unread support'), value: d['unreadSupport'] as int, icon: Icons.support_agent_rounded, onTap: () => go(context, const CommunityScreen())),
              Kpi(label: context.L('الدورات', 'Courses'), value: d['courses'] as int, icon: Icons.video_library_rounded),
              Kpi(label: context.L('تكلفة فاروق (الشهر)', 'Farouq cost (month)'), value: 0, money: AdminState.I.hideMoney ? '•••' : '\$${((d['farouqCostMonthUsd'] as num?) ?? 0).toStringAsFixed(2)}', icon: Icons.smart_toy_outlined),
            ])),
            const SizedBox(height: 16),
            Reveal(delayMs: 80, child: GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(context.L('نمو الطلاب', 'Student growth'), style: context.tt.titleMedium),
              const SizedBox(height: 14),
              LineChartView(points: growthPts),
            ]))),
            const SizedBox(height: 12),
            Reveal(delayMs: 120, child: GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(context.L('الإيراد اليومي', 'Daily revenue'), style: context.tt.titleMedium),
              const SizedBox(height: 14),
              AdminState.I.hideMoney
                  ? SizedBox(height: 120, child: Center(child: Icon(Icons.visibility_off_rounded, color: context.pal.muted)))
                  : BarChartView(values: [for (final x in daily.take(14)) (x['amount'] as num) / 100], labels: [for (final x in daily.take(14)) x['currency'] as String]),
            ]))),
            if (top.isNotEmpty) ...[
              const SizedBox(height: 12),
              GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(context.L('الأعلى مبيعًا', 'Top courses'), style: context.tt.titleMedium),
                const SizedBox(height: 8),
                for (final t in top) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [Expanded(child: Text(t['title'] as String)), Tag('${t['sales']}', icon: Icons.trending_up_rounded)])),
              ])),
            ],
            const SizedBox(height: 12),
            GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(context.L('آخر المدفوعات', 'Recent payments'), style: context.tt.titleMedium),
              const SizedBox(height: 8),
              if (pays.isEmpty) Text(context.L('لا توجد مدفوعات بعد', 'No payments yet'), style: TextStyle(color: context.pal.muted)),
              for (final p in pays) Padding(padding: const EdgeInsets.symmetric(vertical: 5), child: Row(children: [
                const Icon(Icons.south_west_rounded, color: kSuccess, size: 18), const SizedBox(width: 8),
                Expanded(child: Text('${p['name']} — ${p['course']}', maxLines: 1, overflow: TextOverflow.ellipsis)),
                Text(moneyOrHidden(p['amount'] as int, p['currency'] as String), style: const TextStyle(fontWeight: FontWeight.w800)),
              ])),
            ])),
          ]);
        },
      ),
    );
  }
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
