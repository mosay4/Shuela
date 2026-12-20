// Responsive admin shell: bottom bar on phones, side rail on tablets/web. Badges on Orders/More.
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/state.dart';
import 'courses.dart';
import 'dashboard.dart';
import 'more.dart';
import 'orders.dart';
import 'students.dart';

class AdminShell extends StatefulWidget {
  const AdminShell({super.key});
  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  int _i = 0;
  final _pages = const [DashboardScreen(), CoursesScreen(), OrdersScreen(), StudentsScreen(), MoreScreen()];

  void _go(int i) { setState(() => _i = i); AdminState.I.ambient.pulse(0.6); }

  @override
  Widget build(BuildContext context) {
    final st = context.st;
    final b = st.badges;
    final items = [
      (Icons.space_dashboard_rounded, context.L('الرئيسية', 'Dashboard'), 0),
      (Icons.video_library_rounded, context.L('الدورات', 'Courses'), 0),
      (Icons.receipt_long_rounded, context.L('الطلبات', 'Orders'), ((b['orders'] ?? 0) as int) + ((b['requests'] ?? 0) as int)),
      (Icons.groups_rounded, context.L('الطلاب', 'Students'), 0),
      (Icons.apps_rounded, context.L('المزيد', 'More'), (b['support'] ?? 0) as int),
    ];
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final body = Stack(children: [
      for (var i = 0; i < _pages.length; i++)
        IgnorePointer(ignoring: i != _i, child: AnimatedOpacity(opacity: i == _i ? 1 : 0, duration: const Duration(milliseconds: 240), child: TickerMode(enabled: i == _i, child: _pages[i]))),
    ]);
    Widget badge(int n, Widget child) => n == 0 ? child : Badge(label: Text('$n'), backgroundColor: context.cs.primary, child: child);
    if (wide) {
      return Scaffold(
        body: Row(children: [
          NavigationRail(
            backgroundColor: context.pal.card,
            selectedIndex: _i,
            onDestinationSelected: _go,
            labelType: NavigationRailLabelType.all,
            leading: const Padding(padding: EdgeInsets.symmetric(vertical: 18), child: FlameLogo(height: 44)),
            indicatorColor: context.cs.primary.withValues(alpha: 0.12),
            destinations: [for (final it in items) NavigationRailDestination(icon: badge(it.$3, Icon(it.$1)), selectedIcon: badge(it.$3, Icon(it.$1, color: context.cs.primary)), label: Text(it.$2))],
          ),
          Expanded(child: body),
        ]),
      );
    }
    return Scaffold(
      body: body,
      bottomNavigationBar: NavigationBar(
        backgroundColor: context.pal.card,
        indicatorColor: context.cs.primary.withValues(alpha: 0.12),
        selectedIndex: _i,
        onDestinationSelected: _go,
        destinations: [for (final it in items) NavigationDestination(icon: badge(it.$3, Icon(it.$1)), selectedIcon: badge(it.$3, Icon(it.$1, color: context.cs.primary)), label: it.$2)],
      ),
    );
  }
}
