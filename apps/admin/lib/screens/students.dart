// Students: search & filters → full profile (device, per-lesson progress, attempts, orders,
// certificates, Farouq usage) with actions: message, grant, extend, suspend, ban, unbind, notes.
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/state.dart';
import '../ui/kit.dart';

final _api = AdminState.I.api;

class StudentsScreen extends StatefulWidget {
  const StudentsScreen({super.key});
  @override
  State<StudentsScreen> createState() => _StudentsScreenState();
}

class _StudentsScreenState extends State<StudentsScreen> {
  final _q = TextEditingController();
  String _filter = '';
  final _key = GlobalKey<LoaderState<List>>();

  @override
  Widget build(BuildContext context) {
    final filters = {'': context.L('الكل', 'All'), 'active': context.L('مشتركون', 'Subscribed'), 'expired': context.L('منتهية', 'Expired'), 'banned': context.L('محظورون', 'Banned')};
    return AdminPage(
      title: context.L('الطلاب', 'Students'),
      showBack: false,
      body: Column(children: [
        Padding(padding: const EdgeInsets.fromLTRB(20, 4, 20, 8), child: ShuelaField(controller: _q, hint: context.L('بحث بالاسم أو البريد أو الرقم أو واتساب', 'Search name, email, ID, WhatsApp'), icon: Icons.search_rounded, textInputAction: TextInputAction.search, onSubmitted: (_) => _key.currentState?.reload())),
        PillTabs<String>(items: filters.keys.toList(), selected: _filter, label: (f) => filters[f]!, onSelect: (f) { setState(() => _filter = f); _key.currentState?.reload(); }),
        const SizedBox(height: 8),
        Expanded(child: Loader<List>(
          key: _key,
          load: () async => (await _api.get('/api/v1/admin/students', query: {if (_filter.isNotEmpty) 'filter': _filter, if (_q.text.trim().isNotEmpty) 'q': _q.text.trim()})) as List,
          builder: (context, list, reload) => list.isEmpty
              ? ListView(children: [const SizedBox(height: 60), StateView(kind: StateKind.empty, message: context.L('لا يوجد طلاب مطابقون', 'No matching students'))])
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 100),
                  itemCount: list.length,
                  itemBuilder: (context, i) {
                    final s = list[i] as Map;
                    final online = (s['lastSeenAt'] as int? ?? 0) > DateTime.now().millisecondsSinceEpoch - 5 * 60000;
                    return Reveal(delayMs: 20 * i.clamp(0, 12), child: Padding(padding: const EdgeInsets.only(bottom: 10), child: GlassCard(
                      onTap: () async { await go(context, StudentProfile(id: s['id'] as String)); reload(); },
                      padding: const EdgeInsets.all(12),
                      child: Row(children: [
                        Stack(children: [
                          Avatar(url: s['avatar'] != null ? AdminState.I.media(s['avatar'] as String) : null, name: s['name'] as String? ?? '', size: 46),
                          if (online) PositionedDirectional(bottom: 0, end: 0, child: Container(width: 12, height: 12, decoration: BoxDecoration(color: kSuccess, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)))),
                        ]),
                        const SizedBox(width: 12),
                        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(s['name'] as String? ?? '', style: context.tt.titleSmall),
                          Text('${s['publicId']} • ${s['email']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.pal.muted, fontSize: 12.5)),
                        ])),
                        if (s['status'] == 'banned') const StatusChip('banned') else Tag('${s['activeCourses']}', icon: Icons.play_circle_outline_rounded),
                      ]),
                    )));
                  },
                ),
        )),
      ]),
    );
  }
}

class StudentProfile extends StatefulWidget {
  const StudentProfile({super.key, required this.id});
  final String id;
  @override
  State<StudentProfile> createState() => _StudentProfileState();
}

class _StudentProfileState extends State<StudentProfile> {
  final _key = GlobalKey<LoaderState<Map>>();

  Future<void> _run(Future<void> Function() f, String done) async {
    try { await f(); if (mounted) { showToast(context, done, success: true); _key.currentState?.reload(); } } catch (e) { if (mounted) showErr(context, e); }
  }

  Future<void> _grant(Map p) async {
    final courses = (await _api.get('/api/v1/admin/courses')) as List;
    if (!mounted) return;
    await showFormSheet(context, title: context.L('منح اشتراك', 'Grant subscription'), fields: [
      FieldSpec('courseId', context.L('الدورة', 'Course'), kind: FieldKind.select, required: true, options: {for (final c in courses.where((c) => c['deletedAt'] == null)) c['id'] as String: c['titleAr'] as String}),
      FieldSpec('reasonKind', context.L('السبب', 'Reason'), kind: FieldKind.select, required: true, options: {'gift': context.L('هدية', 'Gift'), 'contest': context.L('مسابقة', 'Contest'), 'compensation': context.L('تعويض', 'Compensation'), 'scholarship': context.L('منحة', 'Scholarship'), 'cash': context.L('دفع نقدي', 'Cash payment')}),
      FieldSpec('days', context.L('الأيام (فارغ = الافتراضي)', 'Days (empty = default)'), kind: FieldKind.number),
      FieldSpec('cashMinor', context.L('المبلغ النقدي (للدفع النقدي)', 'Cash amount (cash only)'), kind: FieldKind.money),
      FieldSpec('cashCurrency', context.L('عملة الدفع النقدي', 'Cash currency'), kind: FieldKind.select, options: const {'YER': 'YER', 'SAR': 'SAR', 'USD': 'USD'}),
      FieldSpec('note', context.L('ملاحظة', 'Note'), kind: FieldKind.multiline),
    ], onSave: (v) => _api.post('/api/v1/admin/grants', {...v, 'userId': widget.id}));
    _key.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    return AdminPage(
      title: context.L('ملف الطالب', 'Student'),
      body: Loader<Map>(
        key: _key,
        load: () async => (await _api.get('/api/v1/admin/students/${widget.id}')) as Map,
        builder: (context, p, reload) {
          final banned = p['status'] == 'banned';
          final dev = p['device'] as Map?;
          final courses = ((p['courses'] as List?) ?? const []).cast<Map>();
          final orders = ((p['orders'] as List?) ?? const []).cast<Map>();
          final certs = ((p['certificates'] as List?) ?? const []).cast<Map>();
          return ListView(padding: const EdgeInsets.fromLTRB(20, 6, 20, 40), children: [
            GlassCard(child: Column(children: [
              Avatar(url: p['avatar'] != null ? AdminState.I.media(p['avatar'] as String) : null, name: p['name'] as String? ?? '', size: 76),
              const SizedBox(height: 10),
              Text(p['name'] as String? ?? '', style: context.tt.titleLarge, textAlign: TextAlign.center),
              Text('${p['publicId']}', style: TextStyle(color: context.pal.muted, fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              Row2(context.L('البريد', 'Email'), '${p['email']}${p['emailVerified'] == true ? ' ✓' : ''}', ltr: true),
              Row2(context.L('واتساب', 'WhatsApp'), '${p['countryCode'] ?? ''} ${p['whatsapp'] ?? ''}', ltr: true),
              Row2(context.L('الجهاز', 'Device'), dev == null ? context.L('غير مرتبط', 'Not bound') : '${dev['model']} (${dev['platform']}) • ${date(dev['boundAt'] as int, ar: true)}'),
              Row2(context.L('آخر ظهور', 'Last seen'), p['lastSeenAt'] == null ? '—' : date(p['lastSeenAt'] as int, ar: true, time: true)),
              Row2(context.L('فاروق', 'Farouq'), '${(p['farouq'] as Map?)?['messages'] ?? 0} ${context.L('رسالة', 'messages')} • \$${(((p['farouq'] as Map?)?['costUsd'] as num?) ?? 0).toStringAsFixed(2)}'),
              if (banned) Row2(context.L('الحظر', 'Ban'), '${p['banReason'] ?? ''}${p['banUntil'] != null ? ' — ${context.L('حتى', 'until')} ${date(p['banUntil'] as int, ar: true)}' : ''}'),
              if (p['notes'] != null) Row2(context.L('ملاحظات', 'Notes'), '${p['notes']}'),
            ])),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              ActionChip(avatar: const Icon(Icons.campaign_outlined, size: 18), label: Text(context.L('إرسال إشعار', 'Notify')), onPressed: () async { await showFormSheet(context, title: context.L('إشعار للطالب', 'Notify student'), fields: [FieldSpec('title', context.L('العنوان', 'Title'), required: true), FieldSpec('body', context.L('النص', 'Body'), kind: FieldKind.multiline, required: true)], onSave: (v) => _api.post('/api/v1/admin/students/${widget.id}/notify', v)); }),
              ActionChip(avatar: const Icon(Icons.card_giftcard_rounded, size: 18), label: Text(context.L('منح اشتراك', 'Grant')), onPressed: () => _grant(p)),
              ActionChip(avatar: const Icon(Icons.edit_outlined, size: 18), label: Text(context.L('تعديل البيانات', 'Edit')), onPressed: () async { if (await showFormSheet(context, title: context.L('تعديل البيانات', 'Edit'), initial: {'fullName': p['name'], 'whatsapp': p['whatsapp'], 'notes': p['notes']}, fields: [FieldSpec('fullName', context.L('الاسم الرباعي', 'Full name')), FieldSpec('whatsapp', context.L('واتساب', 'WhatsApp'), ltr: true), FieldSpec('notes', context.L('ملاحظات داخلية', 'Internal notes'), kind: FieldKind.multiline)], onSave: (v) => _api.patch('/api/v1/admin/students/${widget.id}', v))) reload(); }),
              if (dev != null) ActionChip(avatar: const Icon(Icons.phonelink_erase_rounded, size: 18), label: Text(context.L('فك ربط الجهاز', 'Unbind device')), onPressed: () async { if (await confirmDialog(context, title: context.L('فك ربط الجهاز', 'Unbind device'), message: context.L('سيُسجَّل خروج الطالب ويمكنه الدخول من أول جهاز يستخدمه.', 'The student is signed out and can sign in on the next device.'), confirm: context.L('تأكيد', 'Confirm'), cancel: context.L('إلغاء', 'Cancel')) && context.mounted) _run(() => _api.post('/api/v1/admin/students/${widget.id}/unbind-device'), context.L('تم فك الربط', 'Unbound')); }),
              ActionChip(avatar: Icon(banned ? Icons.lock_open_rounded : Icons.block_rounded, size: 18), label: Text(banned ? context.L('رفع الحظر', 'Unban') : context.L('حظر', 'Ban')), onPressed: () async {
                if (banned) { _run(() => _api.post('/api/v1/admin/students/${widget.id}/ban', {'ban': false}), context.L('تم رفع الحظر', 'Unbanned')); return; }
                await showFormSheet(context, title: context.L('حظر الطالب', 'Ban student'), fields: [FieldSpec('reason', context.L('السبب', 'Reason'), required: true), FieldSpec('days', context.L('المدة بالأيام (فارغ = دائم)', 'Days (empty = permanent)'), kind: FieldKind.number)], onSave: (v) => _api.post('/api/v1/admin/students/${widget.id}/ban', {'ban': true, ...v}));
                reload();
              }),
            ]),
            for (final c in courses) ...[
              const SizedBox(height: 12),
              GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [Expanded(child: Text(c['title'] as String, style: context.tt.titleMedium)), StatusChip(c['state'] as String)]),
                Text('${date(c['startsAt'] as int, ar: true)} → ${date(c['endsAt'] as int, ar: true)} • ${context.L('دورة', 'cycle')} ${c['cycle']}', style: TextStyle(color: context.pal.muted, fontSize: 12.5)),
                const SizedBox(height: 8),
                for (final l in ((c['lessons'] as List?) ?? const []).cast<Map>()) Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Row(children: [
                  Expanded(child: Text(l['title'] as String, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5))),
                  SizedBox(width: 90, child: ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: ((l['pct'] as num?) ?? 0) / 100, minHeight: 6, color: l['completedAt'] != null ? kSuccess : null))),
                  SizedBox(width: 44, child: Text('${l['pct']}%', textAlign: TextAlign.end, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
                ])),
                for (final a in ((c['attempts'] as List?) ?? const []).cast<Map>()) Text('${context.L('محاولة', 'Attempt')} ${a['attemptNo']} • ${a['scorePct'] ?? '—'}% • ${a['passed'] == 1 ? context.L('ناجح', 'passed') : a['status']}', style: TextStyle(color: context.pal.muted, fontSize: 12.5)),
                const SizedBox(height: 6),
                Wrap(spacing: 6, children: [
                  TextButton.icon(onPressed: () async { await showFormSheet(context, title: context.L('تمديد الاشتراك', 'Extend'), fields: [FieldSpec('days', context.L('عدد الأيام', 'Days'), kind: FieldKind.number, required: true), FieldSpec('note', context.L('ملاحظة', 'Note'))], onSave: (v) => _api.post('/api/v1/admin/students/${widget.id}/subscriptions/${c['courseId']}/extend', v)); reload(); }, icon: const Icon(Icons.more_time_rounded, size: 18), label: Text(context.L('تمديد', 'Extend'))),
                  TextButton.icon(onPressed: () async {
                    final suspended = c['state'] == 'suspended';
                    final reason = suspended ? '' : await askText(context, title: context.L('سبب الإيقاف', 'Suspension reason'));
                    if (reason == null || !context.mounted) return;
                    _run(() => _api.post('/api/v1/admin/students/${widget.id}/subscriptions/${c['courseId']}/suspend', {'suspend': !suspended, 'reason': reason}), context.L('تم', 'Done'));
                  }, icon: Icon(c['state'] == 'suspended' ? Icons.play_arrow_rounded : Icons.pause_rounded, size: 18), label: Text(c['state'] == 'suspended' ? context.L('استئناف', 'Resume') : context.L('إيقاف مؤقت', 'Suspend'))),
                ]),
              ])),
            ],
            if (orders.isNotEmpty) ...[
              const SizedBox(height: 12),
              GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(context.L('الطلبات', 'Orders'), style: context.tt.titleMedium),
                for (final o in orders) Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Row(children: [Text('#${o['number']}'), const SizedBox(width: 8), StatusChip(o['status'] as String), const Spacer(), Text(moneyOrHidden(o['amount'] as int, o['currency'] as String))])),
              ])),
            ],
            if (certs.isNotEmpty) ...[
              const SizedBox(height: 12),
              GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(context.L('الشهادات', 'Certificates'), style: context.tt.titleMedium),
                for (final c in certs) Row2('${c['serial']}', '${c['course']} • ${c['scorePct']}% • ${c['status']}'),
              ])),
            ],
          ]);
        },
      ),
    );
  }
}
