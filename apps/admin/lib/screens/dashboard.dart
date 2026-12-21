// Home: every section of the app as a shortcut on one screen, and all the numbers behind one button
// (owner, 21-12). StatsScreen: live KPIs, money eye toggle, charts, top courses, payments, activity.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/state.dart';
import '../ui/kit.dart';
import 'more.dart';
import 'exams.dart';
import 'orders.dart';
import 'shell.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final st = context.st;
    int badge(String k) => (st.badges[k] ?? 0) as int;
    final tiles = <(IconData, String, VoidCallback, int)>[
      (Icons.video_library_rounded, context.L('الدورات', 'Courses'), () => AdminShell.open(context, 1), 0),
      (Icons.receipt_long_rounded, context.L('طلبات الاشتراك', 'Orders'), () => AdminShell.open(context, 2), badge('orders')),
      (Icons.groups_rounded, context.L('الطلاب', 'Students'), () => AdminShell.open(context, 3), 0),
      (Icons.fact_check_rounded, context.L('نتائج الاختبارات', 'Exam results'), () => go(context, const ExamsScreen()), badge('exams')),
      for (final g in adminSections(context)) for (final x in g.$2) if (x.$3 is! ExamsScreen) (x.$1, x.$2, () => go(context, x.$3), x.$4),
      (Icons.phonelink_lock_rounded, context.L('طلبات الأجهزة والأسماء', 'Device & name requests'), () => go(context, const RequestsScreen()), badge('requests')),
    ];
    return AdminPage(
      title: '${context.L('مرحبًا', 'Hello')}، ${st.me?['displayName'] ?? ''}',
      showBack: false,
      body: Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
        child: Column(children: [
          PrimaryButton(label: context.L('بيانات المنصة', 'Platform numbers'), icon: Icons.insights_rounded, height: 54, onPressed: () => go(context, const StatsScreen())),
          const SizedBox(height: 12),
          // Tiles share whatever height the screen has, so everything shows without scrolling.
          Expanded(child: LayoutBuilder(builder: (context, c) {
            const gap = 9.0;
            final cols = c.maxWidth >= 900 ? 6 : c.maxWidth >= 600 ? 5 : 4;
            final rows = (tiles.length / cols).ceil();
            final h = ((c.maxHeight - gap * (rows - 1)) / rows).clamp(74.0, 124.0);
            return GridView.builder(
              padding: EdgeInsets.zero,
              itemCount: tiles.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: gap, crossAxisSpacing: gap, mainAxisExtent: h),
              itemBuilder: (context, i) => _Shortcut(tile: tiles[i], icon: math.min(40, h * 0.42)),
            );
          })),
        ]),
      ),
    );
  }
}

class _Shortcut extends StatelessWidget {
  const _Shortcut({required this.tile, required this.icon});
  final (IconData, String, VoidCallback, int) tile;
  final double icon;
  @override
  Widget build(BuildContext context) {
    final red = context.cs.primary;
    return GlassCard(
      onTap: () { tile.$3(); },
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Badge(
          isLabelVisible: tile.$4 > 0, label: Text('${tile.$4}'), backgroundColor: red,
          child: Container(width: icon, height: icon, decoration: BoxDecoration(color: red.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)), child: Icon(tile.$1, color: red, size: icon * 0.56)),
        ),
        const SizedBox(height: 5),
        Flexible(child: Text(tile.$2, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 11.5, height: 1.25))),
      ])),
    );
  }
}

class StatsScreen extends StatelessWidget {
  const StatsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final st = context.st;
    return AdminPage(
      title: context.L('بيانات المنصة', 'Platform numbers'),
      actions: [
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
          final act = ((d['activity'] as List?) ?? const []).cast<Map>();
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
              Kpi(label: context.L('طلبات بانتظار المراجعة', 'Pending orders'), value: d['pendingOrders'] as int, icon: Icons.receipt_long_rounded, onTap: () => go(context, const OrdersScreen(standalone: true))),
              Kpi(label: context.L('طلبات الأجهزة والأسماء', 'Device / name requests'), value: (d['pendingDevices'] as int) + (d['pendingNames'] as int), icon: Icons.phonelink_lock_rounded, onTap: () => go(context, const RequestsScreen())),
              Kpi(label: context.L('نتائج بانتظار الإرسال', 'Results waiting'), value: (d['pendingExams'] as int?) ?? 0, icon: Icons.fact_check_rounded, onTap: () => go(context, const ExamsScreen())),
              Kpi(label: context.L('شهادات صادرة', 'Certificates'), value: d['certificates'] as int, icon: Icons.workspace_premium_rounded),
              Kpi(label: context.L('رسائل دعم غير مقروءة', 'Unread support'), value: d['unreadSupport'] as int, icon: Icons.support_agent_rounded, onTap: () => go(context, const SupportInboxScreen())),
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
            const SizedBox(height: 12),
            GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(context.L('آخر النشاطات', 'Activity'), style: context.tt.titleMedium),
              const SizedBox(height: 8),
              for (final a in act.take(12)) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [
                Icon(a['actorType'] == 'admin' ? Icons.shield_outlined : Icons.person_outline_rounded, size: 16, color: context.pal.muted), const SizedBox(width: 8),
                Expanded(child: Text('${a['admin'] ?? a['user'] ?? ''} • ${a['action']}', style: const TextStyle(fontSize: 13.5))),
                Text(date(a['at'] as int, ar: true, time: true), style: TextStyle(color: context.pal.muted, fontSize: 11.5)),
              ])),
            ])),
          ]);
        },
      ),
    );
  }
}
