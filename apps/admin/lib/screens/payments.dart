// Where students send the money (banks, wallets, local networks, Western Union) and discount coupons.
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/state.dart';
import '../ui/kit.dart';

final _api = AdminState.I.api;

class PaymentsScreen extends StatelessWidget {
  const PaymentsScreen({super.key});
  @override
  Widget build(BuildContext context) => TabsPage(title: context.L('الدفع', 'Payment'), tabs: [
        (context.L('طرق الدفع', 'Methods'), const MethodsTab(), 0),
        (context.L('الكوبونات', 'Coupons'), const CouponsTab(), 0),
      ]);
}

class MethodsTab extends StatelessWidget {
  const MethodsTab({super.key});

  Map<String, dynamic> _body(Map m, {bool? active}) => {
        'nameAr': (m['name'] as Map)['ar'], 'nameEn': (m['name'] as Map)['en'], 'beneficiary': m['beneficiary'], 'account': m['account'], 'currencies': m['currencies'], 'kind': m['kind'], 'logos': m['logos'],
        'instructionsAr': (m['instructions'] as Map?)?['ar'], 'instructionsEn': (m['instructions'] as Map?)?['en'], 'active': active ?? m['active'],
      };

  @override
  Widget build(BuildContext context) => Loader<Map>(
        load: () async => (await _api.get('/api/v1/admin/payment-methods')) as Map,
        builder: (context, d, reload) {
          final list = ((d['items'] as List?) ?? const []).cast<Map>();
          Future<void> edit([Map? m]) async { if (await showGlassSheet<bool>(context, builder: (_) => _MethodForm(m: m)) == true) reload(); }
          return ListView(padding: const EdgeInsets.all(16), children: [
            ReorderableListView(
              shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), buildDefaultDragHandles: false,
              onReorderItem: (a, b) async {
                final l = [...list]; final x = l.removeAt(a); l.insert(b, x);
                try { await _api.post('/api/v1/admin/reorder/payment_methods', {'ids': [for (final e in l) e['id']]}); reload(); } catch (e) { if (context.mounted) showErr(context, e); }
              },
              children: [for (var i = 0; i < list.length; i++) () {
                final m = list[i];
                final logos = ((m['logos'] as List?) ?? const []).cast<String>();
                final ready = m['ready'] == true;
                return GlassCard(
                  key: ValueKey(m['id']), margin: const EdgeInsets.only(bottom: 10), padding: const EdgeInsetsDirectional.fromSTEB(6, 10, 10, 10),
                  onTap: () => edit(m),
                  child: Row(children: [
                    ReorderableDragStartListener(index: i, child: Padding(padding: const EdgeInsets.all(6), child: Icon(Icons.drag_indicator_rounded, color: context.pal.muted, size: 20))),
                    if (logos.isEmpty) Icon(Icons.account_balance_rounded, color: context.cs.primary, size: 34) else PayLogo(logos.first, media: AdminState.I.media),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text((m['name'] as Map)['ar'] as String, style: context.tt.titleSmall),
                      Text(ready ? '${m['beneficiary']}\n${m['account']}' : context.L('اضغط لإضافة بيانات التحويل', 'Tap to add the transfer details'), style: TextStyle(color: ready ? context.pal.muted : context.pal.notice, fontSize: 12.5, height: 1.5, fontWeight: ready ? null : FontWeight.w700)),
                      if (logos.length > 1) Padding(padding: const EdgeInsets.only(top: 6), child: Wrap(spacing: 5, runSpacing: 5, children: [for (final l in logos.skip(1)) PayLogo(l, size: 26, media: AdminState.I.media)])),
                    ])),
                    Switch(value: m['active'] == true, onChanged: (v) async {
                      if (v && !ready) { edit(m); return; }
                      try { await _api.put('/api/v1/admin/payment-methods/${m['id']}', _body(m, active: v)); reload(); } catch (e) { if (context.mounted) showErr(context, e); }
                    }),
                  ]),
                );
              }()],
            ),
            const SizedBox(height: 4),
            SoftButton(label: context.L('إضافة طريقة دفع', 'Add a method'), leading: const Icon(Icons.add_rounded), onPressed: () => edit()),
          ]);
        },
      );
}

class _MethodForm extends StatefulWidget {
  const _MethodForm({this.m});
  final Map? m;
  @override
  State<_MethodForm> createState() => _MethodFormState();
}

class _MethodFormState extends State<_MethodForm> {
  late final Map? m = widget.m;
  late final _name = TextEditingController(text: (m?['name'] as Map?)?['ar'] as String?);
  late final _who = TextEditingController(text: m?['beneficiary'] as String?);
  late final _account = TextEditingController(text: m?['account'] as String?);
  late final _note = TextEditingController(text: (m?['instructions'] as Map?)?['ar'] as String?);
  late String _kind = m?['kind'] as String? ?? 'bank';
  late final List<String> _logos = ((m?['logos'] as List?) ?? const []).cast<String>().toList();
  bool _busy = false, _uploading = false;
  @override
  void dispose() { for (final c in [_name, _who, _account, _note]) { c.dispose(); } super.dispose(); }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) { showToast(context, context.L('اكتب الاسم', 'Write the name')); return; }
    setState(() => _busy = true);
    final account = _account.text.trim();
    final body = {
      'nameAr': _name.text.trim(), 'nameEn': (m?['name'] as Map?)?['en'], 'kind': _kind, 'logos': _logos,
      'beneficiary': _who.text.trim(), 'account': account, 'currencies': m?['currencies'] ?? const ['YER', 'SAR', 'USD'],
      'instructionsAr': _note.text.trim(), 'instructionsEn': (m?['instructions'] as Map?)?['en'],
      // Filling in the details for the first time is what puts it in front of students.
      'active': account.isNotEmpty && (m == null || m!['ready'] != true || m!['active'] == true),
    };
    try {
      if (m == null) { await _api.post('/api/v1/admin/payment-methods', body); } else { await _api.put('/api/v1/admin/payment-methods/${m!['id']}', body); }
      if (mounted) Navigator.pop(context, true);
    } catch (e) { if (mounted) { setState(() => _busy = false); showErr(context, e); } }
  }

  Future<void> _own() async {
    setState(() => _uploading = true);
    try { final id = await pickAndUpload('brand'); if (id != null && mounted) setState(() => _logos.add(id)); }
    catch (e) { if (mounted) showErr(context, e); } finally { if (mounted) setState(() => _uploading = false); }
  }

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
        child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(22, 14, 22, 22), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(m == null ? context.L('طريقة دفع جديدة', 'New method') : _name.text, style: context.tt.titleLarge, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          if (m == null) ...[
            ChoiceRow<String>(value: _kind, onChanged: (v) => setState(() => _kind = v), options: {'bank': context.L('بنك أو محفظة', 'Bank or wallet'), 'network': context.L('شبكة محلية', 'Local network'), 'international': context.L('حوالة دولية', 'International')}),
            const SizedBox(height: 14),
          ],
          TextField(controller: _name, decoration: InputDecoration(labelText: context.L('الاسم الظاهر للطالب', 'Name shown'))),
          const SizedBox(height: 12),
          TextField(controller: _who, decoration: InputDecoration(labelText: context.L('اسم المستلم', 'Beneficiary'))),
          const SizedBox(height: 12),
          TextField(controller: _account, textDirection: TextDirection.ltr, textAlign: TextAlign.end, decoration: InputDecoration(labelText: _kind == 'bank' ? context.L('رقم الحساب أو المحفظة', 'Account or wallet number') : context.L('رقم هاتف المستلم', "Beneficiary's phone"))),
          const SizedBox(height: 12),
          TextField(controller: _note, minLines: 1, maxLines: 5, decoration: InputDecoration(labelText: context.L('ملاحظة للطالب (اختياري)', 'Note to the student (optional)'))),
          const SizedBox(height: 16),
          Text(context.L('الشعار', 'Logo'), style: context.tt.titleSmall),
          const SizedBox(height: 10),
          Wrap(spacing: 10, runSpacing: 10, children: [
            for (final l in [...kPayLogos.keys, ..._logos.where((x) => !kPayLogos.containsKey(x))]) () {
              final on = _logos.contains(l);
              return GestureDetector(
                onTap: () => setState(() => on ? _logos.remove(l) : _logos.add(l)),
                child: Stack(clipBehavior: Clip.none, children: [
                  AnimatedOpacity(duration: const Duration(milliseconds: 180), opacity: on ? 1 : 0.4, child: PayLogo(l, size: 50, media: AdminState.I.media)),
                  if (on) const PositionedDirectional(end: -5, top: -5, child: CircleAvatar(radius: 9, backgroundColor: kSuccess, child: Icon(Icons.check_rounded, size: 13, color: Colors.white))),
                ]),
              );
            }(),
            GestureDetector(onTap: _uploading ? null : _own, child: Container(width: 50, height: 50, decoration: BoxDecoration(color: context.pal.field, borderRadius: BorderRadius.circular(12), border: Border.all(color: context.pal.border)), child: _uploading ? const Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))) : Icon(Icons.add_photo_alternate_outlined, color: context.cs.primary))),
          ]),
          const SizedBox(height: 20),
          PrimaryButton(label: context.L('حفظ', 'Save'), loading: _busy, onPressed: _save),
        ])),
      );
}

class CouponsTab extends StatelessWidget {
  const CouponsTab({super.key});
  static const _day = 86400000;

  /// The list comes with the database's names; the form and the server's save use the app's.
  Map<String, dynamic> _read(Map c) => {
        'code': c['code'], 'kind': c['kind'], 'value': c['value'], 'fixed': c['kind'] == 'fixed' ? c['value'] : null, 'percent': c['kind'] == 'percent' ? c['value'] : null, 'currency': c['currency'],
        'courseId': c['course_id'] ?? '', 'userId': c['user_id'], 'startsAt': c['starts_at'], 'endsAt': c['ends_at'], 'maxUses': c['max_uses'], 'maxPerUser': c['max_per_user'], 'stackable': c['stackable'] == 1, 'active': c['active'] == 1,
      };

  Map<String, dynamic> _write(Map<String, dynamic> v) {
    final fixed = v['kind'] == 'fixed';
    final days = v['days'] as int?;
    return {...v, 'value': (fixed ? v['fixed'] : v['percent']) ?? 0, 'courseId': v['courseId'] == '' ? null : v['courseId'], 'endsAt': days == null ? v['endsAt'] : days == 0 ? null : DateTime.now().millisecondsSinceEpoch + days * _day};
  }

  Future<void> _edit(BuildContext context, Future<void> Function() reload, [Map? c]) async {
    final courses = ((await _api.get('/api/v1/admin/courses')) as List).cast<Map>().where((x) => x['deletedAt'] == null);
    if (!context.mounted) return;
    final ok = await showFormSheet(context, title: c == null ? context.L('كوبون جديد', 'New coupon') : c['code'] as String, initial: c == null ? {'kind': 'percent', 'percent': 20, 'active': true, 'courseId': '', 'days': 0, 'maxPerUser': 1} : _read(c), fields: [
      FieldSpec('code', context.L('رمز الكوبون', 'Code'), required: true, ltr: true, hint: 'SHUELA20'),
      if (c?['kind'] != 'fixed') FieldSpec('percent', context.L('نسبة الخصم', 'Discount'), kind: FieldKind.number, choices: const {10: '10%', 15: '15%', 20: '20%', 25: '25%', 30: '30%', 50: '50%'}),
      FieldSpec('courseId', context.L('يعمل على', 'Works on'), kind: FieldKind.select, options: {'': context.L('كل الدورات', 'All courses'), for (final x in courses) x['id'] as String: x['titleAr'] as String}),
      FieldSpec('maxUses', context.L('عدد مرات الاستخدام', 'Uses'), kind: FieldKind.number, choices: {null: context.L('بلا حد', 'No limit'), 10: '10', 50: '50', 100: '100'}),
      FieldSpec('days', c?['ends_at'] == null ? context.L('مدة الصلاحية', 'Valid for') : '${context.L('ينتهي', 'Ends')} ${date(c!['ends_at'] as int, ar: true)} — ${context.L('تغيير المدة', 'change')}', kind: FieldKind.number, choices: {0: context.L('دائم', 'Always'), 7: context.L('أسبوع', 'A week'), 30: context.L('شهر', 'A month'), 90: context.L('3 أشهر', '3 months')}),
      if (c != null) FieldSpec('active', context.L('يعمل الآن', 'Working'), kind: FieldKind.toggle),
      FieldSpec('kind', context.L('نوع الخصم', 'Type'), kind: FieldKind.select, more: true, options: {'percent': context.L('نسبة', 'Percent'), 'fixed': context.L('مبلغ ثابت', 'Fixed amount')}),
      FieldSpec('fixed', context.L('المبلغ الثابت', 'Fixed amount'), kind: FieldKind.money, more: true),
      FieldSpec('currency', context.L('عملة المبلغ', 'Currency'), kind: FieldKind.select, more: true, options: {'YER': context.L('ريال يمني', 'YER'), 'SAR': context.L('ريال سعودي', 'SAR'), 'USD': context.L('دولار', 'USD')}),
      FieldSpec('stackable', context.L('يُجمع مع خصم الدورة', 'Adds to the course discount'), kind: FieldKind.toggle, more: true),
    ], onSave: (v) => c == null ? _api.post('/api/v1/admin/coupons', _write(v)) : _api.put('/api/v1/admin/coupons/${c['id']}', _write(v)));
    if (ok) reload();
  }

  @override
  Widget build(BuildContext context) => Loader<List>(
        load: () async => (await _api.get('/api/v1/admin/coupons')) as List,
        builder: (context, list, reload) => ListView(padding: const EdgeInsets.all(16), children: [
          for (final c in list.cast<Map>()) Opacity(opacity: c['active'] == 1 ? 1 : 0.5, child: GlassCard(
            margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(14),
            onTap: () => _edit(context, reload, c),
            child: Row(children: [
              Icon(Icons.local_offer_outlined, color: context.cs.primary), const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c['code'] as String, textDirection: TextDirection.ltr, style: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1)),
                Text('${context.L('استُخدم', 'used')} ${c['used'] ?? 0}${c['max_uses'] != null ? ' / ${c['max_uses']}' : ''}${c['ends_at'] != null ? ' • ${context.L('حتى', 'until')} ${date(c['ends_at'] as int, ar: true)}' : ''}', style: TextStyle(color: context.pal.muted, fontSize: 12.5)),
              ])),
              Tag(c['kind'] == 'percent' ? '${c['value']}%' : money(c['value'] as int, c['currency'] as String? ?? 'USD', ar: true)),
            ]),
          )),
          SoftButton(label: context.L('كوبون جديد', 'New coupon'), leading: const Icon(Icons.add_rounded), onPressed: () => _edit(context, reload)),
        ]),
      );
}
