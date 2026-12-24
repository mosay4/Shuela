// Course reviews: the overall rating out of all students, each review, and the student's own one.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/app_state.dart';

/// 4.5 with stars, and how many gave five, four, three…
class RatingSummary extends StatelessWidget {
  const RatingSummary({super.key, required this.rating, required this.breakdown});
  final Map rating;
  final List<Map> breakdown;
  @override
  Widget build(BuildContext context) {
    final avg = (rating['avg'] as num?)?.toDouble() ?? 0;
    final count = (rating['count'] as int?) ?? 0;
    return GlassCard(
      color: context.isDark ? null : Colors.white,
      child: Row(children: [
        Column(mainAxisSize: MainAxisSize.min, children: [
          Text(avg.toStringAsFixed(1), style: const TextStyle(fontSize: 38, height: 1.15, fontWeight: FontWeight.w800)),
          Stars(avg, size: 17),
          const SizedBox(height: 4),
          Text('$count', style: TextStyle(color: context.pal.muted, fontWeight: FontWeight.w700, fontSize: 13)),
        ]),
        const SizedBox(width: 20),
        Expanded(child: Column(children: [
          for (final b in breakdown) Padding(padding: const EdgeInsets.symmetric(vertical: 2.5), child: Row(children: [
            SizedBox(width: 12, child: Text('${b['stars']}', textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, height: 1.2, fontWeight: FontWeight.w700, color: context.pal.muted))),
            const SizedBox(width: 8),
            Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: count == 0 ? 0 : (b['count'] as int) / count, minHeight: 7))),
          ])),
        ])),
      ]),
    );
  }
}

/// Stars with halves (4.5 → four and a half).
class Stars extends StatelessWidget {
  const Stars(this.value, {super.key, this.size = 18});
  final double value;
  final double size;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 1; i <= 5; i++)
          Icon(value >= i - 0.25 ? Icons.star_rounded : value >= i - 0.75 ? Icons.star_half_rounded : Icons.star_outline_rounded, size: size, color: context.cs.primary),
      ]);
}

class ReviewTile extends StatelessWidget {
  const ReviewTile({super.key, required this.r});
  final Map r;
  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Avatar(name: (r['name'] as String?) ?? '', size: 36),
          const SizedBox(width: 10),
          Expanded(child: Text(((r['name'] as String?) ?? '').split(' ').take(2).join(' '), style: context.tt.titleSmall)),
          Stars(((r['stars'] as int?) ?? 0).toDouble(), size: 17),
        ]),
        if ((r['body'] as String?)?.isNotEmpty == true) ...[const SizedBox(height: 8), Text(r['body'] as String, style: context.tt.bodyMedium)],
        if ((r['reply'] as String?)?.isNotEmpty == true) ...[const SizedBox(height: 10), ReplyBox(text: r['reply'] as String, title: s.t('course.admin_reply'))],
      ])),
    );
  }
}

class ReplyBox extends StatelessWidget {
  const ReplyBox({super.key, required this.text, required this.title});
  final String text, title;
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: context.cs.primary.withValues(alpha: 0.06), borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: TextStyle(fontWeight: FontWeight.w800, color: context.cs.primary, fontSize: 13)), const SizedBox(height: 4), Text(text)]),
      );
}

/// Stars and a short comment written in place, like a small chat box.
class ReviewComposer extends StatefulWidget {
  const ReviewComposer({super.key, required this.courseId, required this.mine, required this.allowed, required this.onSent, this.title});
  final String courseId;
  final Map? mine;
  final bool allowed;
  final VoidCallback onSent;
  final String? title;
  @override
  State<ReviewComposer> createState() => _ReviewComposerState();
}

class _ReviewComposerState extends State<ReviewComposer> {
  late int _stars = (widget.mine?['stars'] as int?) ?? 0;
  late final _body = TextEditingController(text: widget.mine?['body'] as String?);
  bool _busy = false;

  @override
  void didUpdateWidget(ReviewComposer old) {
    super.didUpdateWidget(old);
    final a = old.mine, b = widget.mine;
    if (b != null && (a?['stars'] != b['stars'] || a?['body'] != b['body'])) { _stars = (b['stars'] as int?) ?? 0; _body.text = (b['body'] as String?) ?? ''; }
  }

  @override
  void dispose() { _body.dispose(); super.dispose(); }

  Future<void> _send() async {
    final s = context.s;
    if (!widget.allowed) { showToast(context, s.t('course.review_after_sub')); return; }
    if (_stars == 0) { showToast(context, s.t('course.pick_stars')); return; }
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      await AppState.I.api.post('/api/v1/courses/${widget.courseId}/reviews', {'stars': _stars, 'body': _body.text.trim()});
      if (!mounted) return;
      Sounds.play(Tone.success, volume: 0.35);
      showToast(context, s.t(widget.mine == null ? 'course.review_sent' : 'course.review_edited'), success: true);
      widget.onSent();
    } catch (e) { if (mounted) showError(context, e); } finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final reply = widget.mine?['reply'] as String?;
    return GlassCard(
      color: context.isDark ? null : Colors.white,
      padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 8, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (widget.title != null) Padding(padding: const EdgeInsetsDirectional.fromSTEB(0, 8, 8, 0), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.title!, style: context.tt.titleLarge?.copyWith(fontSize: 19)),
          if (widget.mine != null) Text(s.t('learn.rate_thanks'), style: TextStyle(color: context.pal.muted, fontSize: 13)),
        ])),
        TextField(
          controller: _body,
          readOnly: !widget.allowed,
          onTap: widget.allowed ? null : () => showToast(context, s.t('course.review_after_sub')),
          minLines: 1, maxLines: 4, maxLength: 1500,
          decoration: InputDecoration(hintText: s.t('course.write_here'), counterText: '', filled: false, isDense: true, border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, contentPadding: const EdgeInsets.symmetric(vertical: 10)),
        ),
        Row(children: [
          for (var i = 1; i <= 5; i++)
            IconButton(
              tooltip: '$i/5',
              padding: EdgeInsets.zero, constraints: const BoxConstraints(minWidth: 38, minHeight: 42),
              onPressed: () { if (!widget.allowed) { showToast(context, s.t('course.review_after_sub')); return; } HapticFeedback.selectionClick(); setState(() => _stars = i); },
              icon: AnimatedScale(scale: i <= _stars ? 1.08 : 1, duration: const Duration(milliseconds: 220), curve: Curves.easeOutBack, child: Icon(i <= _stars ? Icons.star_rounded : Icons.star_outline_rounded, size: 27, color: context.cs.primary)),
            ),
          const Spacer(),
          _busy
              ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)))
              : IconButton(tooltip: s.t('common.send'), onPressed: _send, icon: Icon(Icons.send_rounded, color: context.cs.primary)),
        ]),
        if (reply != null && reply.isNotEmpty) Padding(padding: const EdgeInsetsDirectional.fromSTEB(0, 4, 8, 10), child: ReplyBox(text: reply, title: s.t('course.admin_reply'))),
      ]),
    );
  }
}
