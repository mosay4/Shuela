// Everything waiting for the administration's word: receipts of courses and of the store's tools
// (approve / reject / another receipt), then moving or unlocking a tool, changing phone, and names.
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/state.dart';
import '../ui/kit.dart';
import 'students.dart';

final _api = AdminState.I.api;

class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key});
  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  String _status = 'pending_review', _type = 'all';
  final _q = TextEditingController();
  final _key = GlobalKey<LoaderState<List>>();
  void _tick() => _key.currentState?.reload();
  @override
  void initState() { super.initState(); AdminState.I.liveTick.addListener(_tick); }
  @override
  void dispose() { AdminState.I.liveTick.removeListener(_tick); _q.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final st = context.st;
    final requests = (st.badges['requests'] ?? 0) as int;
    final types = {'all': context.L('الكل', 'All'), 'course': context.L('الدورات', 'Courses'), 'tool': context.L('المتجر', 'Store')};
    final statuses = {'pending_review': context.L('بانتظارك', 'Waiting'), 'approved': context.L('مقبولة', 'Approved'), 'rejected': context.L('مرفوضة', 'Rejected'), 'all': context.L('الكل', 'All')};
    return AdminPage(
      title: context.L('الموافقات', 'Approvals'),
      body: Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(20, 4, 20, 8), child: GlassCard(
          padding: EdgeInsets.zero,
          onTap: () async { await go(context, const RequestsScreen()); st.refreshBadges(); },
          child: NavRow(icon: Icons.phonelink_lock_rounded, title: context.L('طلبات الأدوات والهواتف والأسماء', 'Tool, phone and name requests'), sub: requests == 0 ? context.L('لا جديد', 'Nothing new') : '$requests ${context.L('بانتظارك', 'waiting')}', trailing: requests == 0 ? null : Badge(label: Text('$requests'), backgroundColor: context.cs.primary, largeSize: 22, padding: const EdgeInsets.symmetric(horizontal: 7))),
        )),
        Padding(padding: const EdgeInsets.fromLTRB(20, 4, 20, 8), child: ShuelaField(controller: _q, hint: context.L('ابحث باسم الطالب أو رقم الطلب', 'Search by name or number'), icon: Icons.search_rounded, onSubmitted: (_) => _key.currentState?.reload(), textInputAction: TextInputAction.search)),
        PillTabs<String>(items: statuses.keys.toList(), selected: _status, label: (s) => statuses[s]!, onSelect: (s) { setState(() => _status = s); _key.currentState?.reload(); }),
        Padding(padding: const EdgeInsets.fromLTRB(20, 8, 20, 8), child: Align(alignment: AlignmentDirectional.centerStart, child: ChoiceRow<String>(options: types, value: _type, onChanged: (t) { setState(() => _type = t); _key.currentState?.reload(); }))),
        Expanded(child: Loader<List>(
          key: _key,
          load: () async => (await _api.get('/api/v1/admin/orders', query: {'status': _status, 'type': _type, if (_q.text.trim().isNotEmpty) 'q': _q.text.trim()})) as List,
          builder: (context, list, reload) => list.isEmpty
              ? ListView(children: [const SizedBox(height: 60), StateView(kind: StateKind.empty, message: context.L('لا توجد طلبات هنا', 'No orders here'))])
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 100),
                  itemCount: list.length,
                  itemBuilder: (context, i) {
                    final o = list[i] as Map;
                    return Reveal(delayMs: 25 * i.clamp(0, 12), child: Padding(padding: const EdgeInsets.only(bottom: 10), child: GlassCard(
                      onTap: () async { await go(context, OrderDetail(id: o['id'] as String)); reload(); st.refreshBadges(); },
                      padding: const EdgeInsets.all(14),
                      child: Row(children: [
                        Container(width: 50, height: 50, alignment: Alignment.center, decoration: BoxDecoration(color: context.cs.primary.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(14)), child: Text('#${o['number']}', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, color: context.cs.primary))),
                        const SizedBox(width: 12),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${o['name']}', style: context.tt.titleSmall),
                          Text('${o['type'] == 'tool' ? context.L('أداة', 'Tool') : context.L('دورة', 'Course')}: ${o['course']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                          Text(date(o['createdAt'] as int, ar: true, time: true), style: TextStyle(color: context.pal.muted, fontSize: 12.5)),
                          if ((o['duplicates'] as int? ?? 0) > 0) Padding(padding: const EdgeInsets.only(top: 4), child: Tag(context.L('سند مكرر محتمل', 'Possible duplicate receipt'), color: context.pal.notice, icon: Icons.warning_amber_rounded)),
                        ])),
                        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text(moneyOrHidden(o['amount'] as int, o['currency'] as String), style: const TextStyle(fontWeight: FontWeight.w800)),
                          const SizedBox(height: 4),
                          StatusChip(o['status'] as String),
                        ]),
                      ]),
                    )));
                  },
                ),
        )),
      ]),
    );
  }
}

class OrderDetail extends StatefulWidget {
  const OrderDetail({super.key, required this.id});
  final String id;
  @override
  State<OrderDetail> createState() => _OrderDetailState();
}

class _OrderDetailState extends State<OrderDetail> {
  final _key = GlobalKey<LoaderState<Map>>();
  bool _busy = false;

  Future<void> _approve(Map o) async {
    final tool = o['type'] == 'tool' || o['toolKind'] != null;
    if (o['toolKind'] == 'service') {
      final t = await askText(context, title: context.L('بيانات الاشتراك التي تصل للطالب', 'What the student receives'), hint: context.L('البريد وكلمة المرور، أو رابط التفعيل وخطواته', 'Email and password, or the activation link'), confirm: context.L('قبول وإرسال', 'Approve and send'));
      if (t != null && mounted) _act(() => _api.post('/api/v1/admin/orders/${widget.id}/approve', {'delivery': t}), context.L('تم القبول، ووصلت البيانات للطالب', 'Approved and delivered'));
      return;
    }
    final ok = await confirmDialog(context, title: context.L('تأكيد القبول', 'Approve?'), message: tool ? context.L('تظهر الأداة في «أدواتي» عند الطالب فورًا ويصله إشعار.', 'The tool appears for the student at once, with a notification.') : context.L('سيُفعّل الاشتراك فورًا ويصل إشعار للطالب.', 'The subscription activates immediately and the student is notified.'), confirm: context.L('قبول', 'Approve'), cancel: context.L('إلغاء', 'Cancel'));
    if (ok && mounted) _act(() => _api.post('/api/v1/admin/orders/${widget.id}/approve'), tool ? context.L('تم القبول وتسليم الأداة', 'Approved and delivered') : context.L('تم القبول والتفعيل', 'Approved'));
  }

  Future<void> _act(Future<void> Function() f, String done) async {
    setState(() => _busy = true);
    try { await f(); if (mounted) { Sounds.play(Tone.success, volume: 0.4); showToast(context, done, success: true); _key.currentState?.reload(); } } catch (e) { if (mounted) showErr(context, e); } finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) {
    return AdminPage(
      title: context.L('تفاصيل الطلب', 'Order details'),
      body: Loader<Map>(
        key: _key,
        load: () async => (await _api.get('/api/v1/admin/orders/${widget.id}')) as Map,
        builder: (context, o, reload) {
          final snap = (o['snapshot'] as Map?) ?? const {};
          final stu = (snap['student'] as Map?) ?? const {};
          final m = (snap['method'] as Map?) ?? const {};
          final pending = o['status'] == 'pending_review', tool = o['toolKind'] != null;
          final dups = ((o['duplicates'] as List?) ?? const []).cast<Map>();
          return ListView(padding: const EdgeInsets.fromLTRB(20, 6, 20, 40), children: [
            GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [Text('#${o['number']}', style: context.tt.titleLarge), const Spacer(), StatusChip(o['status'] as String)]),
              const SizedBox(height: 8),
              Row2(context.L('الطالب', 'Student'), '${stu['name']}'),
              Row2(context.L('واتساب', 'WhatsApp'), '${stu['countryCode'] ?? ''} ${stu['whatsapp'] ?? ''}', ltr: true),
              Row2(context.L('البريد', 'Email'), '${stu['email']}', ltr: true),
              Row2(tool ? context.L('الأداة', 'Tool') : context.L('الدورة', 'Course'), '${(snap['courseTitle'] as Map?)?['ar'] ?? ''}'),
              Row2(context.L('النوع', 'Kind'), tool ? (o['toolKind'] == 'service' ? context.L('اشتراك من المتجر', 'Store subscription') : context.L('أداة من المتجر', 'Store tool')) : o['kind'] == 'renewal' ? context.L('تجديد', 'Renewal') : context.L('شراء', 'Purchase')),
              Row2(context.L('المبلغ', 'Amount'), moneyOrHidden(o['finalMinor'] as int, o['currency'] as String)),
              if ((o['discountMinor'] as int) > 0) Row2(context.L('الخصم', 'Discount'), moneyOrHidden(o['discountMinor'] as int, o['currency'] as String)),
              Row2(context.L('طريقة الدفع', 'Method'), '${(m['name'] as Map?)?['ar'] ?? ''} — ${m['account'] ?? ''}'),
              if (o['delivery'] != null) Row2(context.L('ما وصل للطالب', 'Delivered'), '${o['delivery']}'),
              if (o['decisionReason'] != null) Row2(context.L('ملاحظة القرار', 'Decision note'), '${o['decisionReason']}'),
              const SizedBox(height: 8),
              TextButton.icon(onPressed: () => go(context, StudentProfile(id: o['userId'] as String)), icon: const Icon(Icons.person_search_rounded), label: Text(context.L('فتح ملف الطالب', 'Open student'))),
            ])),
            if (dups.isNotEmpty) ...[
              const SizedBox(height: 12),
              GlassCard(color: context.pal.notice.withValues(alpha: 0.08), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [Icon(Icons.warning_amber_rounded, color: context.pal.notice), const SizedBox(width: 8), Text(context.L('نفس صورة السند استُخدمت في طلبات أخرى', 'Same receipt image used in other orders'), style: TextStyle(fontWeight: FontWeight.w800, color: context.pal.notice))]),
                for (final d in dups) Text('#${d['number']} • ${context.st.ar ? StatusChip.info(d['status'] as String).$1 : StatusChip.info(d['status'] as String).$2}'),
              ])),
            ],
            const SizedBox(height: 12),
            if (o['receiptFile'] != null) GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(context.L('سند الدفع (اضغط للتكبير)', 'Receipt (tap to zoom)'), style: context.tt.titleMedium),
              const SizedBox(height: 10),
              PrivateImage(fileId: o['receiptFile'] as String, height: 340),
            ])) else GlassCard(child: Text(context.L('لم يُرفع سند بعد', 'No receipt uploaded yet'), style: TextStyle(color: context.pal.muted))),
            const SizedBox(height: 16),
            if (pending) ...[
              PrimaryButton(label: tool ? context.L('قبول وتسليم الأداة', 'Approve & deliver') : context.L('قبول وتفعيل الاشتراك', 'Approve & activate'), icon: Icons.check_rounded, loading: _busy, onPressed: () => _approve(o)),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: SoftButton(label: context.L('سند آخر', 'Another receipt'), leading: const Icon(Icons.refresh_rounded), onPressed: _busy ? null : () async {
                  final note = await askChoice<String>(context, title: context.L('طلب سند آخر', 'Ask for another receipt'), confirm: context.L('إرسال للطالب', 'Send'), initial: 'صورة السند غير واضحة', options: {'صورة السند غير واضحة': context.L('الصورة غير واضحة', 'Unclear picture'), 'هذه ليست صورة سند': context.L('ليست صورة سند', 'Not a receipt'), 'السند غير مكتمل': context.L('السند غير مكتمل', 'Incomplete')});
                  if (note != null && context.mounted) _act(() => _api.post('/api/v1/admin/orders/${widget.id}/reupload', {'note': note}), context.L('أُرسل الطلب للطالب', 'Sent to student'));
                })),
                const SizedBox(width: 10),
                Expanded(child: SoftButton(label: context.L('رفض', 'Reject'), foreground: context.cs.primary, leading: Icon(Icons.close_rounded, color: context.cs.primary), onPressed: _busy ? null : () async {
                  final reason = await askChoice<String>(context, title: context.L('رفض عملية الدفع', 'Reject the payment'), message: context.L('يصل الطالب إشعار، ويستطيع إعادة الطلب.', 'The student is notified and can subscribe again.'), confirm: context.L('رفض', 'Reject'), initial: 'لم نتمكن من تأكيد عملية الدفع', options: {'لم نتمكن من تأكيد عملية الدفع': context.L('لم يتأكد الدفع', 'Not confirmed'), 'المبلغ غير مطابق': context.L('المبلغ غير مطابق', 'Wrong amount'), 'السند مستخدم من قبل': context.L('سند مستخدم', 'Used receipt')});
                  if (reason != null && context.mounted) _act(() => _api.post('/api/v1/admin/orders/${widget.id}/reject', {'reason': reason}), context.L('تم الرفض', 'Rejected'));
                })),
              ]),
            ],
          ]);
        },
      ),
    );
  }
}

class RequestsScreen extends StatelessWidget {
  const RequestsScreen({super.key, this.initialTab = 0});
  final int initialTab;
  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3, initialIndex: initialTab,
      child: AdminPage(
        title: context.L('الطلبات', 'Requests'),
        body: Column(children: [
          TabBar(indicatorColor: context.cs.primary, labelColor: context.cs.primary, tabs: [Tab(text: context.L('الأدوات', 'Tools')), Tab(text: context.L('تغيير الهاتف', 'Phone')), Tab(text: context.L('تصحيح الاسم', 'Name'))]),
          Expanded(child: TabBarView(children: [
            const _ToolRequests(),
            Loader<List>(
              load: () async => (await _api.get('/api/v1/admin/requests/devices')) as List,
              builder: (context, list, reload) => list.isEmpty ? ListView(children: [const SizedBox(height: 60), StateView(kind: StateKind.empty, message: context.L('لا توجد طلبات', 'No requests'))]) : ListView(padding: const EdgeInsets.all(16), children: [
                for (final r in list.cast<Map>()) Padding(padding: const EdgeInsets.only(bottom: 10), child: GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [Expanded(child: Text('${r['name']} (${r['publicId']})', style: context.tt.titleSmall)), StatusChip(r['status'] == 'pending' ? 'pending_review' : r['status'] as String)]),
                  const SizedBox(height: 6),
                  Row2(context.L('الجهاز الحالي', 'Current device'), '${r['oldModel'] ?? '—'}'),
                  Row2(context.L('الجهاز الجديد', 'New device'), '${r['newModel'] ?? '—'} (${r['newPlatform'] ?? ''})'),
                  Row2(context.L('السبب', 'Reason'), '${r['reason']}'),
                  Row2(context.L('التاريخ', 'Date'), date(r['createdAt'] as int, ar: true, time: true)),
                  if (r['status'] == 'pending') Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    TextButton(onPressed: () async { try { await _api.post('/api/v1/admin/requests/devices/${r['id']}', {'approve': false}); reload(); AdminState.I.refreshBadges(); } catch (e) { if (context.mounted) showErr(context, e); } }, child: Text(context.L('رفض', 'Reject'))),
                    FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(0, 42)), onPressed: () async { try { await _api.post('/api/v1/admin/requests/devices/${r['id']}', {'approve': true}); Sounds.play(Tone.success, volume: 0.4); reload(); AdminState.I.refreshBadges(); } catch (e) { if (context.mounted) showErr(context, e); } }, child: Text(context.L('موافقة', 'Approve'))),
                  ]),
                ]))),
              ]),
            ),
            Loader<List>(
              load: () async => (await _api.get('/api/v1/admin/requests/names')) as List,
              builder: (context, list, reload) => list.isEmpty ? ListView(children: [const SizedBox(height: 60), StateView(kind: StateKind.empty, message: context.L('لا توجد طلبات', 'No requests'))]) : ListView(padding: const EdgeInsets.all(16), children: [
                for (final r in list.cast<Map>()) Padding(padding: const EdgeInsets.only(bottom: 10), child: GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [Expanded(child: Text('${r['publicId']}', style: context.tt.titleSmall)), StatusChip(r['status'] == 'pending' ? 'pending_review' : r['status'] as String)]),
                  Row2(context.L('الاسم الحالي', 'Current'), '${r['oldName']}'),
                  Row2(context.L('الاسم المطلوب', 'Requested'), '${r['newName']}'),
                  if (r['reason'] != null) Row2(context.L('السبب', 'Reason'), '${r['reason']}'),
                  if (r['status'] == 'pending') Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    TextButton(onPressed: () async { try { await _api.post('/api/v1/admin/requests/names/${r['id']}', {'approve': false}); reload(); } catch (e) { if (context.mounted) showErr(context, e); } }, child: Text(context.L('رفض', 'Reject'))),
                    FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(0, 42)), onPressed: () async { try { await _api.post('/api/v1/admin/requests/names/${r['id']}', {'approve': true}); reload(); } catch (e) { if (context.mounted) showErr(context, e); } }, child: Text(context.L('موافقة', 'Approve'))),
                  ]),
                ]))),
              ]),
            ),
          ])),
        ]),
      ),
    );
  }
}

/// Moving a tool to another phone, or opening one that locked itself.
class _ToolRequests extends StatefulWidget {
  const _ToolRequests();
  @override
  State<_ToolRequests> createState() => _ToolRequestsState();
}

class _ToolRequestsState extends State<_ToolRequests> {
  final _key = GlobalKey<LoaderState<List>>();
  void _tick() => _key.currentState?.reload();
  @override
  void initState() { super.initState(); AdminState.I.liveTick.addListener(_tick); }
  @override
  void dispose() { AdminState.I.liveTick.removeListener(_tick); super.dispose(); }

  Future<void> _decide(Map r, bool approve, String? note) async {
    try {
      await _api.post('/api/v1/admin/requests/tools/${r['id']}', {'approve': approve, 'note': note});
      Sounds.play(Tone.success, volume: 0.4);
      _tick(); AdminState.I.refreshBadges();
    } catch (e) { if (mounted) showErr(context, e); }
  }

  Future<void> _refuse(Map r) async {
    final note = await askText(context, title: context.L('الرد الذي يصل للطالب', 'Your answer to the student'), hint: context.L('اكتب سبب الرفض أو ما تحتاجه منه', 'Why not, or what you need'), confirm: context.L('إرسال الرد', 'Send'));
    if (note != null) await _decide(r, false, note);
  }

  @override
  Widget build(BuildContext context) => Loader<List>(
        key: _key,
        load: () async => (await _api.get('/api/v1/admin/requests/tools', query: {'status': 'all'})) as List,
        builder: (context, list, reload) => list.isEmpty ? emptyList(context.L('لا توجد طلبات', 'No requests')) : ListView(padding: const EdgeInsets.all(16), children: [
          for (final r in list.cast<Map>()) Padding(padding: const EdgeInsets.only(bottom: 10), child: GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(r['kind'] == 'unlock' ? Icons.lock_open_rounded : Icons.phonelink_rounded, color: context.cs.primary), const SizedBox(width: 8),
              Expanded(child: Text(r['kind'] == 'unlock' ? context.L('فتح أداة مقفلة', 'Unlock a tool') : context.L('نقل أداة إلى هاتف آخر', 'Move a tool to another phone'), style: context.tt.titleSmall)),
              StatusChip(r['status'] as String),
            ]),
            const SizedBox(height: 6),
            Row2(context.L('الأداة', 'Tool'), '${r['tool']}'),
            Row2(context.L('الطالب', 'Student'), '${r['name']} (${r['publicId']})'),
            Row2(context.L('السبب', 'Reason'), '${r['reason']}'),
            if (r['kind'] == 'unlock') Row2(context.L('سبب القفل', 'Locked because'), '${r['lockReason'] ?? '—'}')
            else Row2(context.L('الهاتف', 'Phone'), r['samePhone'] == 1 ? '${r['oldModel'] ?? '—'}' : '${r['oldModel'] ?? '—'} ← ${r['newModel'] ?? '—'}'),
            Row2(context.L('الترخيص', 'Licence'), '${r['serial']}', ltr: true),
            Row2(context.L('التاريخ', 'Date'), date(r['createdAt'] as int, ar: true, time: true)),
            if (r['note'] != null) Row2(context.L('ردك', 'Your answer'), '${r['note']}'),
            if (r['status'] == 'pending') Padding(padding: const EdgeInsets.only(top: 8), child: Row(children: [
              Expanded(child: SoftButton(label: context.L('رفض مع رد', 'Refuse'), height: 46, onPressed: () => _refuse(r))),
              const SizedBox(width: 10),
              Expanded(child: PrimaryButton(label: context.L('موافقة', 'Approve'), height: 46, onPressed: () => _decide(r, true, null))),
            ])),
          ]))),
        ]),
      );
}
