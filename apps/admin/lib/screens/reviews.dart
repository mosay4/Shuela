// Students' reviews, of one course or of all: average and breakdown, reply, edit, delete.
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/state.dart';
import '../ui/kit.dart';

final _api = AdminState.I.api;

class ReviewsList extends StatelessWidget {
  const ReviewsList({super.key, this.courseId});
  final String? courseId;

  Future<void> _put(BuildContext context, Map r, Map<String, dynamic> body, Future<void> Function() reload) async {
    try { await _api.put('/api/v1/admin/reviews/${r['id']}', body); await reload(); } catch (e) { if (context.mounted) showErr(context, e); }
  }

  @override
  Widget build(BuildContext context) {
    final red = context.cs.primary;
    return Loader<List>(
      load: () async => (await _api.get(courseId == null ? '/api/v1/admin/reviews' : '/api/v1/admin/courses/$courseId/reviews')) as List,
      builder: (context, list, reload) {
        if (list.isEmpty) return emptyList(context.L('لا توجد تقييمات بعد', 'No reviews yet'));
        final rs = list.cast<Map>();
        final shown = rs.where((r) => r['status'] != 'hidden').toList();
        final avg = shown.isEmpty ? 0.0 : shown.fold<int>(0, (a, r) => a + (r['stars'] as int)) / shown.length;
        return ListView(padding: const EdgeInsets.all(16), children: [
          GlassCard(child: Row(children: [
            Column(children: [
              Text(avg.toStringAsFixed(1), style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, height: 1.2)),
              Icon(Icons.star_rounded, color: red),
              Text('${shown.length} ${context.L('تقييم', 'reviews')}', style: TextStyle(color: context.pal.muted, fontSize: 12.5)),
            ]),
            const SizedBox(width: 18),
            Expanded(child: Column(children: [
              for (var n = 5; n >= 1; n--) () {
                final share = shown.isEmpty ? 0.0 : shown.where((r) => r['stars'] == n).length / shown.length;
                return Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Row(children: [
                  SizedBox(width: 14, child: Text('$n', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5))),
                  const SizedBox(width: 6),
                  Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(minHeight: 6, value: share))),
                  SizedBox(width: 42, child: Text('${(share * 100).round()}%', textAlign: TextAlign.end, style: TextStyle(color: context.pal.muted, fontSize: 12.5))),
                ]));
              }(),
            ])),
          ])),
          const SizedBox(height: 12),
          for (final r in rs) GlassCard(key: ValueKey(r['id']), margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.fromLTRB(14, 14, 14, 6), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Avatar(name: '${r['name']}', size: 38),
              const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${r['name']}', style: context.tt.titleSmall),
                Text('${courseId == null ? '${r['course']} • ' : ''}${date(r['createdAt'] as int, ar: context.st.ar)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.pal.muted, fontSize: 11.5)),
              ])),
              Stars(value: r['stars'] as int),
            ]),
            if ((r['body'] as String?)?.isNotEmpty == true) Padding(padding: const EdgeInsets.only(top: 10), child: Text(r['body'] as String, style: const TextStyle(height: 1.6))),
            if ((r['reply'] as String?)?.isNotEmpty == true) Container(
              margin: const EdgeInsetsDirectional.only(top: 10, start: 24),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: red.withValues(alpha: 0.07), borderRadius: BorderRadius.circular(14)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(context.L('ردكم', 'Your reply'), style: TextStyle(color: red, fontWeight: FontWeight.w800, fontSize: 12.5)), Text(r['reply'] as String, style: const TextStyle(height: 1.6))]),
            ),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              if (r['status'] == 'hidden') TextButton(onPressed: () => _put(context, r, {'status': 'visible'}, reload), child: Text(context.L('مخفي — إظهار', 'Hidden — show'))),
              TextButton.icon(
                onPressed: () async {
                  final t = await askText(context, title: context.L('الرد على التقييم', 'Reply'), initial: r['reply'] as String?, required: false, confirm: context.L('إرسال', 'Send'));
                  if (t != null && context.mounted) await _put(context, r, {'reply': t}, reload);
                },
                icon: const Icon(Icons.reply_rounded, size: 18), label: Text(context.L('رد', 'Reply'))),
              IconButton(tooltip: context.L('تعديل التقييم', 'Edit'), icon: Icon(Icons.edit_outlined, size: 20, color: red), onPressed: () async {
                final v = await showGlassSheet<Map<String, dynamic>>(context, builder: (_) => _EditReview(r: r));
                if (v != null && context.mounted) await _put(context, r, v, reload);
              }),
              IconButton(tooltip: context.L('حذف', 'Delete'), icon: Icon(Icons.delete_outline_rounded, size: 20, color: red), onPressed: () async {
                final ok = await confirmDialog(context, title: context.L('حذف التقييم', 'Delete review'), message: context.L('يُحذف تقييم ${r['name']} نهائيًا.', 'Permanently deletes this review.'), confirm: context.L('حذف', 'Delete'), cancel: context.L('إلغاء', 'Cancel'), destructive: true);
                if (!ok) return;
                try { await _api.delete('/api/v1/admin/reviews/${r['id']}'); await reload(); } catch (e) { if (context.mounted) showErr(context, e); }
              }),
            ]),
          ])),
        ]);
      },
    );
  }
}

class Stars extends StatelessWidget {
  const Stars({super.key, required this.value, this.size = 18, this.onPick});
  final int value;
  final double size;
  final ValueChanged<int>? onPick;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 1; i <= 5; i++) GestureDetector(
          onTap: onPick == null ? null : () => onPick!(i),
          child: Padding(padding: EdgeInsets.all(onPick == null ? 0 : 5), child: Icon(i <= value ? Icons.star_rounded : Icons.star_outline_rounded, size: size, color: context.cs.primary)),
        ),
      ]);
}

class _EditReview extends StatefulWidget {
  const _EditReview({required this.r});
  final Map r;
  @override
  State<_EditReview> createState() => _EditReviewState();
}

class _EditReviewState extends State<_EditReview> {
  late int _stars = widget.r['stars'] as int;
  late final _body = TextEditingController(text: widget.r['body'] as String?);
  @override
  void dispose() { _body.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(22, 14, 22, 22),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(context.L('تعديل التقييم', 'Edit review'), style: context.tt.titleLarge, textAlign: TextAlign.center),
          const SizedBox(height: 14),
          Center(child: Stars(value: _stars, size: 38, onPick: (n) => setState(() => _stars = n))),
          const SizedBox(height: 14),
          TextField(controller: _body, minLines: 3, maxLines: 6, maxLength: 1500, decoration: const InputDecoration(counterText: '')),
          const SizedBox(height: 16),
          PrimaryButton(label: context.L('حفظ', 'Save'), onPressed: () => Navigator.pop(context, {'stars': _stars, 'body': _body.text.trim()})),
        ]),
      );
}
