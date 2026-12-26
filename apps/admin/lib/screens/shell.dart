// The administration's home: only the sections (owner, 24-12). Everything else is inside one of them.
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/push.dart';
import '../core/state.dart';
import '../ui/kit.dart';
import 'certificates.dart';
import 'community.dart';
import 'courses.dart';
import 'exams.dart';
import 'notifications.dart';
import 'orders.dart';
import 'payments.dart';
import 'settings.dart';
import 'stats.dart';
import 'store.dart';
import 'students.dart';

class AdminShell extends StatefulWidget {
  const AdminShell({super.key});
  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  @override
  void initState() { super.initState(); WidgetsBinding.instance.addPostFrameCallback((_) => openWaitingNote()); }

  @override
  Widget build(BuildContext context) {
    final st = context.st;
    int n(String k) => (st.badges[k] ?? 0) as int;
    String waiting(int c, String ar, String en) => c == 0 ? context.L('لا جديد', 'Nothing new') : context.L('$c $ar', '$c $en');
    final orders = n('orders') + n('requests');
    final tiles = <(IconData, String, String, Widget, int)>[
      (Icons.video_library_rounded, context.L('الدورات', 'Courses'), context.L('الفيديوهات والأسعار', 'Videos and prices'), const CoursesScreen(), 0),
      (Icons.storefront_rounded, context.L('المتجر', 'Store'), context.L('الأدوات والمهارات', 'Tools and skills'), const StoreAdminScreen(), 0),
      (Icons.receipt_long_rounded, context.L('الموافقات', 'Approvals'), waiting(orders, 'بانتظارك', 'waiting'), const OrdersScreen(), orders),
      (Icons.groups_rounded, context.L('الطلاب', 'Students'), context.L('الحسابات والمنح', 'Accounts and grants'), const StudentsScreen(), 0),
      (Icons.fact_check_rounded, context.L('الاختبارات', 'Exams'), waiting(n('exams'), 'نتيجة بانتظار الإرسال', 'results waiting'), const ExamsScreen(), n('exams')),
      (Icons.workspace_premium_rounded, context.L('الشهادات', 'Certificates'), context.L('التصميم والتسليم', 'Design and delivery'), const CertificatesScreen(), 0),
      (Icons.forum_rounded, context.L('التواصل', 'Community'), waiting(n('support'), 'رسالة جديدة', 'new messages'), const CommunityScreen(), n('support')),
      (Icons.campaign_rounded, context.L('الإشعارات', 'Notifications'), context.L('إرسال ورسائل متكررة', 'Send and repeat'), const NotificationsScreen(), 0),
      (Icons.account_balance_rounded, context.L('الدفع', 'Payment'), context.L('البنوك والكوبونات', 'Banks and coupons'), const PaymentsScreen(), 0),
      (Icons.tune_rounded, context.L('الإعدادات', 'Settings'), context.L('فاروق والبانرات والمظهر', 'Farouq, banners, look'), const SettingsScreen(), 0),
    ];
    return AdminPage(
      title: '${context.L('مرحبًا', 'Hello')}، ${st.me?['displayName'] ?? ''}',
      showBack: false,
      actions: [IconButton(
        tooltip: context.L('التنبيهات', 'Alerts'),
        onPressed: () => go(context, const AdminFeedScreen()),
        icon: Badge(isLabelVisible: st.newNotes > 0, label: Text('${st.newNotes}'), backgroundColor: context.cs.primary, child: const Icon(Icons.notifications_none_rounded)),
      )],
      body: LayoutBuilder(builder: (context, c) {
        const gap = 12.0;
        final cols = c.maxWidth >= 760 ? 4 : 2;
        final rows = (tiles.length / cols).ceil();
        final h = ((c.maxHeight - 78 - 16 - gap * rows) / rows).clamp(116.0, 168.0);
        return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
          GlassCard(
            padding: EdgeInsets.zero,
            onTap: () => go(context, const StatsScreen()),
            child: NavRow(icon: Icons.bar_chart_rounded, title: context.L('بيانات المنصة', 'Platform numbers'), sub: context.L('الأرباح والطلاب والمبيعات', 'Income, students, sales')),
          ),
          const SizedBox(height: gap),
          GridView.builder(
            shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), padding: EdgeInsets.zero,
            itemCount: tiles.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisSpacing: gap, crossAxisSpacing: gap, mainAxisExtent: h),
            itemBuilder: (context, i) => Reveal(delayMs: 35 * i, child: _Section(tile: tiles[i])),
          ),
        ]);
      }),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.tile});
  final (IconData, String, String, Widget, int) tile;
  @override
  Widget build(BuildContext context) {
    final red = context.cs.primary;
    return GlassCard(
      onTap: () async { await go(context, tile.$4); AdminState.I.refreshBadges(); },
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 46, height: 46,
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(15), gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [red, Color.lerp(red, Colors.black, 0.28)!]), boxShadow: [BoxShadow(color: red.withValues(alpha: 0.28), blurRadius: 12, offset: const Offset(0, 5))]),
            child: Icon(tile.$1, color: Colors.white, size: 25),
          ),
          const Spacer(),
          if (tile.$5 > 0) Badge(label: Text('${tile.$5}'), backgroundColor: red, largeSize: 22, padding: const EdgeInsets.symmetric(horizontal: 7)),
        ]),
        const Spacer(),
        FitText(tile.$2, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17, height: 1.3)),
        Text(tile.$3, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.pal.muted, fontSize: 12.5, height: 1.4)),
      ]),
    );
  }
}

/// New orders, requests, messages, exam results — each one opens its place.
class AdminFeedScreen extends StatefulWidget {
  const AdminFeedScreen({super.key});
  @override
  State<AdminFeedScreen> createState() => _AdminFeedScreenState();
}

class _AdminFeedScreenState extends State<AdminFeedScreen> {
  final _key = GlobalKey<LoaderState<List>>();
  void _tick() => _key.currentState?.reload();
  @override
  void initState() { super.initState(); AdminState.I.noteTick.addListener(_tick); WidgetsBinding.instance.addPostFrameCallback((_) => AdminState.I.notesSeen()); }
  @override
  void dispose() { AdminState.I.noteTick.removeListener(_tick); super.dispose(); }

  @override
  Widget build(BuildContext context) => AdminPage(
        title: context.L('التنبيهات', 'Alerts'),
        body: Loader<List>(
          key: _key,
          load: () async => (await AdminState.I.api.get('/api/v1/admin/feed')) as List,
          builder: (context, list, reload) => list.isEmpty ? emptyList(context.L('لا توجد تنبيهات', 'No alerts')) : ListView(padding: const EdgeInsets.all(16), children: [
            for (final n in list.cast<Map>()) GlassCard(margin: const EdgeInsets.only(bottom: 8), onTap: () => openAdminLink(Navigator.of(context), n['link'] as String?), padding: const EdgeInsets.all(14), child: Row(children: [
              Icon(switch (n['kind']) { 'order' => Icons.receipt_long_rounded, 'support' => Icons.support_agent_rounded, 'device_request' => Icons.phonelink_lock_rounded, 'tool' => Icons.handyman_outlined, 'name_request' => Icons.badge_outlined, 'exam' => Icons.fact_check_outlined, 'review' => Icons.star_outline_rounded, 'certificate' => Icons.workspace_premium_outlined, _ => Icons.notifications_none_rounded }, color: context.cs.primary),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(n['title'] as String? ?? '', style: context.tt.titleSmall), if (n['body'] != null) Text(n['body'] as String, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.pal.muted))])),
              const SizedBox(width: 6),
              Text(date(n['createdAt'] as int, ar: true, time: true), style: TextStyle(fontSize: 11, color: context.pal.muted)),
            ])),
          ]),
        ),
      );
}
