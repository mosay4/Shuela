// Dashboard: live KPIs (count-up), money eye toggle, growth + revenue charts, top courses,
// recent payments and activity feed.
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/state.dart';
import '../ui/kit.dart';
import 'more.dart';
import 'orders.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final st = context.st;
    return AdminPage(
      title: '${context.L('مرحبًا', 'Hello')}، ${st.me?['displayName'] ?? ''}',
      showBack: false,
      actions: [
        IconButton(tooltip: context.L('إخفاء المبالغ', 'Hide amounts'), onPressed: () => st.setHideMoney(!st.hideMoney), icon: AnimatedSwitcher(duration: const Duration(milliseconds: 250), child: Icon(st.hideMoney ? Icons.visibility_off_rounded : Icons.visibility_rounded, key: ValueKey(st.hideMoney)))),
        IconButton(tooltip: context.L('الإشعارات', 'Notifications'), onPressed: () => go(context, const AdminFeedScreen()), icon: Badge(isLabelVisible: ((st.badges['notifications'] ?? 0) as int) > 0, backgroundColor: context.cs.primary, child: const Icon(Icons.notifications_none_rounded))),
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
