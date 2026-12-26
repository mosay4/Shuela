// Admin building blocks: page scaffold, KPI tiles, lightweight charts, generic loader, form sheets
// built from field specs, image upload field, reason prompts and status chips.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/state.dart';

class AdminPage extends StatelessWidget {
  const AdminPage({super.key, required this.title, required this.body, this.actions, this.fab, this.showBack = true});
  final String title;
  final Widget body;
  final List<Widget>? actions;
  final Widget? fab;
  final bool showBack;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: ShuelaTopBar(title: title, actions: actions, showBack: showBack),
        floatingActionButton: fab,
        // The phone's own bar at the bottom never covers a button (owner, 26-12).
        body: SafeArea(top: false, child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1100), child: body))),
      );
}

/// Loads a future, shows skeleton / error / data, supports pull-to-refresh.
class Loader<T> extends StatefulWidget {
  const Loader({super.key, required this.load, required this.builder});
  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data, Future<void> Function() reload) builder;
  @override
  State<Loader<T>> createState() => LoaderState<T>();
}

class LoaderState<T> extends State<Loader<T>> {
  T? _data;
  Object? _err;
  bool _loading = true;
  @override
  void initState() { super.initState(); reload(); }
  Future<void> reload() async {
    if (!mounted) return;
    setState(() { _loading = true; });
    try {
      final d = await widget.load();
      if (mounted) setState(() { _data = d; _err = null; _loading = false; });
    } catch (e) {
      if (mounted) setState(() { _err = e; _loading = false; });
    }
  }
  @override
  Widget build(BuildContext context) {
    if (_data == null && _loading) return ListView(padding: const EdgeInsets.all(20), children: [for (var i = 0; i < 5; i++) const Padding(padding: EdgeInsets.only(bottom: 12), child: Skeleton(height: 74, radius: 18))]);
    if (_data == null) return StateView(kind: _err is ApiException && (_err as ApiException).isOffline ? StateKind.offline : StateKind.error, message: _err.toString(), actionLabel: context.L('إعادة المحاولة', 'Retry'), onAction: reload);
    return DotsRefresh(onRefresh: reload, child: widget.builder(context, _data as T, reload));
  }
}

class Kpi extends StatelessWidget {
  const Kpi({super.key, required this.label, required this.value, required this.icon, this.money, this.onTap, this.color});
  final String label;
  final num value;
  final IconData icon;
  final String? money;
  final VoidCallback? onTap;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final c = color ?? context.cs.primary;
    final hidden = money != null && AdminState.I.hideMoney;
    return GlassCard(
      onTap: onTap,
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Container(width: 38, height: 38, decoration: BoxDecoration(color: c.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)), child: Icon(icon, color: c, size: 21)),
          const Spacer(),
          if (onTap != null) Icon(Icons.chevron_right_rounded, color: context.pal.muted, size: 20),
        ]),
        const SizedBox(height: 12),
        hidden
            ? const Text('•••••', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800))
            : money != null
                ? Text(money!, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800))
                : CountUp(value: value, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
        const SizedBox(height: 2),
        Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.pal.muted, fontWeight: FontWeight.w600, fontSize: 13)),
      ]),
    );
  }
}

/// Smooth area line chart drawn once with an entry animation.
class LineChartView extends StatelessWidget {
  const LineChartView({super.key, required this.points, this.height = 160, this.color, this.labels});
  final List<double> points;
  final double height;
  final Color? color;
  final List<String>? labels;
  @override
  Widget build(BuildContext context) {
    final c = color ?? context.cs.primary;
    return SizedBox(
      height: height,
      child: points.length < 2
          ? Center(child: Text(context.L('لا توجد بيانات كافية بعد', 'Not enough data yet'), style: TextStyle(color: context.pal.muted)))
          : TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1), duration: const Duration(milliseconds: 1100), curve: Curves.easeOutCubic,
              builder: (_, t, _) => CustomPaint(size: Size.infinite, painter: _LinePainter(points, c, t, context.cs.onSurface.withValues(alpha: 0.08))),
            ),
    );
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.p, this.c, this.t, this.grid);
  final List<double> p;
  final Color c, grid;
  final double t;
  @override
  void paint(Canvas canvas, Size s) {
    final maxV = p.reduce(math.max), minV = math.min(0.0, p.reduce(math.min));
    final span = (maxV - minV) == 0 ? 1 : (maxV - minV);
    for (var i = 0; i <= 3; i++) { final y = s.height * i / 3; canvas.drawLine(Offset(0, y), Offset(s.width, y), Paint()..color = grid); }
    Offset pt(int i) => Offset(s.width * i / (p.length - 1), s.height - (p[i] - minV) / span * s.height * 0.9 * t - 4);
    final path = Path()..moveTo(pt(0).dx, pt(0).dy);
    for (var i = 1; i < p.length; i++) {
      final a = pt(i - 1), b = pt(i);
      final mx = (a.dx + b.dx) / 2;
      path.cubicTo(mx, a.dy, mx, b.dy, b.dx, b.dy);
    }
    final fill = Path.from(path)..lineTo(s.width, s.height)..lineTo(0, s.height)..close();
    canvas.drawPath(fill, Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [c.withValues(alpha: 0.28), c.withValues(alpha: 0)]).createShader(Offset.zero & s));
    canvas.drawPath(path, Paint()..color = c..style = PaintingStyle.stroke..strokeWidth = 2.6..strokeCap = StrokeCap.round);
    final last = pt(p.length - 1);
    canvas.drawCircle(last, 5, Paint()..color = c);
    canvas.drawCircle(last, 9, Paint()..color = c.withValues(alpha: 0.2));
  }
  @override
  bool shouldRepaint(_LinePainter o) => o.t != t || o.p != p;
}

class BarChartView extends StatelessWidget {
  const BarChartView({super.key, required this.values, required this.labels, this.height = 170});
  final List<double> values;
  final List<String> labels;
  final double height;
  @override
  Widget build(BuildContext context) {
    if (values.isEmpty) return SizedBox(height: height, child: Center(child: Text(context.L('لا توجد بيانات بعد', 'No data yet'), style: TextStyle(color: context.pal.muted))));
    final maxV = values.reduce(math.max);
    return SizedBox(
      height: height,
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (var i = 0; i < values.length; i++)
          Expanded(child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: maxV == 0 ? 0 : values[i] / maxV), duration: Duration(milliseconds: 700 + 60 * i), curve: Curves.easeOutCubic,
                builder: (_, v, _) => Container(height: math.max(3, (height - 34) * v), decoration: BoxDecoration(borderRadius: BorderRadius.circular(8), gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [context.cs.primary, context.cs.primary.withValues(alpha: 0.55)]))),
              ),
              const SizedBox(height: 6),
              Text(labels[i], maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: context.pal.muted)),
            ]),
          )),
      ]),
    );
  }
}

class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});
  final String status;
  static (String, String, Color) info(String s) => switch (s) {
        'pending_review' => ('بانتظار المراجعة', 'Pending review', const Color(0xFFB7791F)),
        'awaiting_receipt' => ('بانتظار السند', 'Awaiting receipt', const Color(0xFF6B6B75)),
        'reupload_requested' => ('إعادة رفع', 'Re-upload', const Color(0xFF8A5A00)),
        'approved' || 'active' || 'valid' || 'published' || 'open' => (s == 'published' ? 'منشورة' : s == 'open' ? 'مفتوحة' : s == 'valid' ? 'صالحة' : s == 'active' ? 'نشط' : 'مقبول', s, kSuccess),
        'rejected' || 'revoked' || 'banned' => (s == 'revoked' ? 'ملغاة' : s == 'banned' ? 'محظور' : 'مرفوض', s, const Color(0xFF8A1C1C)),
        'cancelled' || 'expired' || 'closed' => (s == 'closed' ? 'مغلقة' : s == 'expired' ? 'منتهي' : 'ملغى', s == 'closed' ? 'Closed' : s == 'expired' ? 'Expired' : 'Cancelled', const Color(0xFF6B6B75)),
        'draft' => ('مسودة', 'Draft', const Color(0xFF6B6B75)),
        'scheduled' => ('مجدولة', 'Scheduled', const Color(0xFF2B6CB0)),
        'hidden' => ('مخفية', 'Hidden', const Color(0xFF6B6B75)),
        'suspended' => ('موقوف مؤقتًا', 'Suspended', const Color(0xFFB7791F)),
        'pending' => ('بانتظار القرار', 'Pending', const Color(0xFFB7791F)),
        'sent' => ('أُرسل', 'Sent', kSuccess),
        'failed' => ('فشل', 'Failed', const Color(0xFF8A1C1C)),
        'archived' => ('مؤرشفة', 'Archived', const Color(0xFF6B6B75)),
        'superseded' => ('استُبدلت', 'Superseded', const Color(0xFF6B6B75)),
        _ => (s, s, const Color(0xFF6B6B75)),
      };
  @override
  Widget build(BuildContext context) {
    final (ar, en, c) = info(status);
    return Tag(context.L(ar, en), color: c);
  }
}

enum FieldKind { text, multiline, number, money, toggle, select, image, date, password, list }

class FieldSpec {
  const FieldSpec(this.key, this.label, {this.kind = FieldKind.text, this.options = const {}, this.required = false, this.hint, this.uploadKind = 'cover', this.ltr = false, this.choices = const {}, this.more = false});
  final String key;
  final String label;
  final FieldKind kind;
  final Map<String, String> options; // select: value → label
  final bool required;
  final String? hint;
  final String uploadKind;
  final bool ltr;
  /// number: ready answers (value → label), plus one's own number. An empty value means «not set».
  final Map<int?, String> choices;
  /// Rarely needed: folded under «خيارات إضافية».
  final bool more;
}

/// Generic form sheet. `initial` values are edited in place; `onSave` receives the result map.
Future<bool> showFormSheet(BuildContext context, {required String title, required List<FieldSpec> fields, Map<String, dynamic>? initial, required Future<void> Function(Map<String, dynamic> v) onSave, String? saveLabel}) async {
  final v = <String, dynamic>{...?initial};
  final ok = await showGlassSheet<bool>(context, builder: (_) => _FormSheet(title: title, fields: fields, values: v, onSave: onSave, saveLabel: saveLabel));
  return ok == true;
}

class _FormSheet extends StatefulWidget {
  const _FormSheet({required this.title, required this.fields, required this.values, required this.onSave, this.saveLabel});
  final String title;
  final List<FieldSpec> fields;
  final Map<String, dynamic> values;
  final Future<void> Function(Map<String, dynamic>) onSave;
  final String? saveLabel;
  @override
  State<_FormSheet> createState() => _FormSheetState();
}

class _FormSheetState extends State<_FormSheet> {
  final _ctl = <String, TextEditingController>{};
  bool _busy = false, _more = false;

  TextEditingController _c(FieldSpec f) => _ctl[f.key] ??= TextEditingController(text: switch (f.kind) {
        FieldKind.money => widget.values[f.key] == null ? '' : ((widget.values[f.key] as num) / 100).toStringAsFixed(((widget.values[f.key] as num) % 100) == 0 ? 0 : 2),
        FieldKind.list => [for (final e in (widget.values[f.key] as List?) ?? const []) e is Map ? '${e['ar'] ?? ''}' : '$e'].join('\n'),
        _ => widget.values[f.key]?.toString() ?? '',
      });

  Future<void> _save() async {
    final out = <String, dynamic>{...widget.values};
    for (final f in widget.fields) {
      final t = _ctl[f.key]?.text.trim();
      switch (f.kind) {
        case FieldKind.text || FieldKind.multiline || FieldKind.password:
          if (t != null) out[f.key] = t;
        case FieldKind.number:
          if (t != null) out[f.key] = t.isEmpty ? null : int.tryParse(t);
        case FieldKind.money:
          if (t != null) out[f.key] = t.isEmpty ? null : ((double.tryParse(t) ?? 0) * 100).round();
        case FieldKind.list:
          if (t != null) out[f.key] = t.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
        default:
          break;
      }
      if (f.required && (out[f.key] == null || out[f.key] == '')) { showToast(context, '${context.L('الحقل مطلوب', 'Required')}: ${f.label}'); return; }
    }
    setState(() => _busy = true);
    try {
      await widget.onSave(out);
      if (mounted) { Sounds.play(Tone.success, volume: 0.35); Navigator.pop(context, true); }
    } catch (e) {
      if (mounted) { setState(() => _busy = false); showErr(context, e); }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 14, 22, 22),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.title, style: context.tt.titleLarge, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          for (final f in widget.fields) if (!f.more) Padding(padding: const EdgeInsets.only(bottom: 14), child: _field(f)),
          if (widget.fields.any((f) => f.more)) TextButton.icon(onPressed: () => setState(() => _more = !_more), icon: Icon(_more ? Icons.expand_less_rounded : Icons.expand_more_rounded), label: Text(context.L('خيارات إضافية', 'More options'))),
          if (_more) for (final f in widget.fields) if (f.more) Padding(padding: const EdgeInsets.only(bottom: 14), child: _field(f)),
          const SizedBox(height: 6),
          PrimaryButton(label: widget.saveLabel ?? context.L('حفظ', 'Save'), loading: _busy, onPressed: _save),
        ]),
      ),
    );
  }

  Widget _field(FieldSpec f) {
    switch (f.kind) {
      case FieldKind.toggle:
        return SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(f.label, style: context.tt.titleSmall), value: widget.values[f.key] == true || widget.values[f.key] == 1, onChanged: (x) => setState(() => widget.values[f.key] = x));
      case FieldKind.select when f.options.length <= 6:
        return ChoiceRow<String>(label: f.label, options: f.options, value: widget.values[f.key] as String?, onChanged: (x) => setState(() => widget.values[f.key] = x));
      case FieldKind.number when f.choices.isNotEmpty:
        return NumberChoice(label: f.label, choices: f.choices, value: widget.values[f.key] as int?, onChanged: (x) => setState(() => widget.values[f.key] = x));
      case FieldKind.select:
        return DropdownButtonFormField<String>(
          initialValue: f.options.containsKey(widget.values[f.key]) ? widget.values[f.key] as String : null,
          decoration: InputDecoration(labelText: f.label),
          borderRadius: BorderRadius.circular(16),
          items: [for (final e in f.options.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: (x) => setState(() => widget.values[f.key] = x),
        );
      case FieldKind.image:
        return ImageField(label: f.label, fileId: widget.values[f.key] as String?, kind: f.uploadKind, onChanged: (id) => setState(() => widget.values[f.key] = id));
      case FieldKind.date:
        final ms = widget.values[f.key] as int?;
        return SoftButton(
          label: ms == null ? f.label : '${f.label}: ${date(ms, ar: true, time: true)}',
          leading: const Icon(Icons.event_rounded),
          onPressed: () async {
            final d = await showDatePicker(context: context, firstDate: DateTime.now().subtract(const Duration(days: 365)), lastDate: DateTime.now().add(const Duration(days: 365 * 3)), initialDate: ms == null ? DateTime.now() : DateTime.fromMillisecondsSinceEpoch(ms));
            if (d == null || !mounted) return;
            final t = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 9, minute: 0));
            final dt = DateTime(d.year, d.month, d.day, t?.hour ?? 9, t?.minute ?? 0);
            setState(() => widget.values[f.key] = dt.millisecondsSinceEpoch);
          },
        );
      default:
        return TextField(
          controller: _c(f),
          obscureText: f.kind == FieldKind.password,
          maxLines: f.kind == FieldKind.multiline || f.kind == FieldKind.list ? 5 : 1,
          minLines: f.kind == FieldKind.multiline || f.kind == FieldKind.list ? 2 : 1,
          textDirection: f.ltr ? TextDirection.ltr : null,
          keyboardType: f.kind == FieldKind.number ? TextInputType.number : f.kind == FieldKind.money ? const TextInputType.numberWithOptions(decimal: true) : null,
          inputFormatters: f.kind == FieldKind.number ? [FilteringTextInputFormatter.digitsOnly] : f.kind == FieldKind.money ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))] : null,
          decoration: InputDecoration(labelText: f.label + (f.required ? ' *' : ''), hintText: f.hint),
        );
    }
  }
}

/// Picks a picture and uploads it. The phone shrinks it first (a 12 MB photo leaves as ~300 KB), so it
/// goes up in a moment and opens quickly for students. Null = nothing chosen.
Future<String?> pickAndUpload(String kind) async {
  final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, maxHeight: 1600, imageQuality: 84, requestFullMetadata: false);
  if (f == null) return null;
  final r = await AdminState.I.api.upload('/api/v1/admin/uploads/$kind', await f.readAsBytes(), f.name);
  return r['fileId'] as String;
}

/// A picture chosen with one tap.
class ImageField extends StatefulWidget {
  const ImageField({super.key, required this.label, required this.fileId, required this.kind, required this.onChanged});
  final String label;
  final String? fileId;
  final String kind;
  final ValueChanged<String?> onChanged;
  @override
  State<ImageField> createState() => _ImageFieldState();
}

class _ImageFieldState extends State<ImageField> {
  bool _busy = false;
  Future<void> _pick() async {
    setState(() => _busy = true);
    try {
      final id = await pickAndUpload(widget.kind);
      if (id != null) widget.onChanged(id);
    } catch (e) {
      if (mounted) showErr(context, e);
    } finally { if (mounted) setState(() => _busy = false); }
  }
  @override
  Widget build(BuildContext context) {
    return Row(children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Container(
          width: 92, height: 64, color: context.pal.field,
          child: widget.fileId == null ? Icon(Icons.image_outlined, color: context.pal.muted) : NetPicture(AdminState.I.media(widget.fileId, w: 480), fallback: const Icon(Icons.broken_image_outlined)),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(child: Text(widget.label, style: context.tt.titleSmall)),
      if (widget.fileId != null) IconButton(onPressed: () => widget.onChanged(null), icon: const Icon(Icons.close_rounded)),
      _busy ? const SizedBox(width: 60, child: Center(child: LoadingDots())) : SizedBox(width: 110, child: SoftButton(label: context.L('اختيار', 'Choose'), height: 44, onPressed: _pick)),
    ]);
  }
}

/// Asks for one line or paragraph.
Future<String?> askText(BuildContext context, {required String title, String? hint, bool required = true, String? initial, String? confirm, bool number = false}) async {
  final c = TextEditingController(text: initial);
  return showGlassSheet<String>(context, builder: (ctx) => Padding(
    padding: const EdgeInsets.fromLTRB(22, 14, 22, 22),
    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(title, style: ctx.tt.titleLarge, textAlign: TextAlign.center),
      const SizedBox(height: 14),
      number
          ? TextField(controller: c, autofocus: true, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly], textAlign: TextAlign.center, decoration: InputDecoration(hintText: hint))
          : ShuelaField(controller: c, hint: hint ?? '', maxLines: 4),
      const SizedBox(height: 14),
      PrimaryButton(label: confirm ?? ctx.L('تأكيد', 'Confirm'), onPressed: () {
        if (required && c.text.trim().isEmpty) { showToast(ctx, ctx.L('الحقل فارغ', 'Nothing written')); return; }
        Navigator.pop(ctx, c.text.trim());
      }),
    ]),
  ));
}

/// Shows an image fetched with the admin session (receipts, support images).
class PrivateImage extends StatelessWidget {
  const PrivateImage({super.key, required this.fileId, this.height = 260});
  final String fileId;
  final double height;
  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: AdminState.I.privateBytes(fileId),
        builder: (context, snap) {
          if (snap.hasError) return SizedBox(height: 80, child: Center(child: Text(context.L('تعذّر تحميل الصورة', 'Could not load image'))));
          if (!snap.hasData) return SizedBox(height: height, child: const Center(child: LoadingDots()));
          return GestureDetector(
            onTap: () => showDialog(context: context, builder: (_) => Dialog.fullscreen(backgroundColor: Colors.black, child: Stack(children: [InteractiveViewer(maxScale: 6, child: Center(child: Image.memory(snap.data!))), SafeArea(child: IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded, color: Colors.white)))]))),
            child: ClipRRect(borderRadius: BorderRadius.circular(16), child: Image.memory(snap.data!, height: height, width: double.infinity, fit: BoxFit.contain)),
          );
        },
      );
}

class Row2 extends StatelessWidget {
  const Row2(this.k, this.v, {super.key, this.ltr = false});
  final String k, v;
  final bool ltr;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 120, child: Text(k, style: TextStyle(color: context.pal.muted))),
          Expanded(child: SelectableText(v, textDirection: ltr ? TextDirection.ltr : null, style: const TextStyle(fontWeight: FontWeight.w700))),
        ]),
      );
}

/// Responsive grid for KPI tiles.
class TileGrid extends StatelessWidget {
  const TileGrid({super.key, required this.children, this.minWidth = 170});
  final List<Widget> children;
  final double minWidth;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final n = math.max(2, (c.maxWidth / minWidth).floor());
        final w = (c.maxWidth - (n - 1) * 12) / n;
        return Wrap(spacing: 12, runSpacing: 12, children: [for (final ch in children) SizedBox(width: w, child: ch)]);
      });
}

/// Pick one of a few answers: rounded chips under a label.
class ChoiceRow<T> extends StatelessWidget {
  const ChoiceRow({super.key, this.label, required this.options, required this.value, required this.onChanged, this.trailing});
  final String? label;
  final Map<T, String> options;
  final T? value;
  final ValueChanged<T> onChanged;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (label != null) ...[Text(label!, style: context.tt.titleSmall), const SizedBox(height: 8)],
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final e in options.entries) ChoicePill(label: e.value, on: e.key == value, onTap: () => onChanged(e.key)),
          ?trailing,
        ]),
      ]);
}

class ChoicePill extends StatelessWidget {
  const ChoicePill({super.key, required this.label, required this.on, required this.onTap});
  final String label;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Pressable(
        onTap: () { HapticFeedback.selectionClick(); onTap(); },
        radius: 20, glow: false,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
          decoration: BoxDecoration(color: on ? context.cs.primary : context.pal.field, borderRadius: BorderRadius.circular(20), border: Border.all(color: on ? context.cs.primary : context.pal.border)),
          child: Text(label, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13.5, height: 1.3, color: on ? Colors.white : context.cs.onSurface)),
        ),
      );
}

/// Ready numbers, and «أخرى» for any other one.
class NumberChoice extends StatelessWidget {
  const NumberChoice({super.key, required this.label, required this.choices, required this.value, required this.onChanged});
  final String label;
  final Map<int?, String> choices;
  final int? value;
  final ValueChanged<int?> onChanged;
  @override
  Widget build(BuildContext context) {
    final own = value != null && !choices.containsKey(value);
    return ChoiceRow<int?>(
      label: label, options: choices, value: own ? -1 : value, onChanged: onChanged,
      trailing: ChoicePill(label: own ? '$value' : context.L('أخرى', 'Other'), on: own, onTap: () async {
        final t = await askText(context, title: label, required: false, initial: own ? '$value' : null, number: true);
        final n = int.tryParse(t ?? '');
        if (n != null) onChanged(n);
      }),
    );
  }
}

/// One question, a few ready answers; returns the chosen one.
Future<T?> askChoice<T>(BuildContext context, {required String title, String? message, required Map<T, String> options, required T initial, required String confirm}) {
  var v = initial;
  return showGlassSheet<T>(context, builder: (ctx) => StatefulBuilder(builder: (ctx, set) => Padding(
    padding: const EdgeInsets.fromLTRB(22, 14, 22, 22),
    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(title, style: ctx.tt.titleLarge, textAlign: TextAlign.center),
      if (message != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(message, textAlign: TextAlign.center, style: TextStyle(color: ctx.pal.muted))),
      const SizedBox(height: 18),
      Center(child: ChoiceRow<T>(options: options, value: v, onChanged: (x) => set(() => v = x))),
      const SizedBox(height: 20),
      PrimaryButton(label: confirm, onPressed: () => Navigator.pop(ctx, v)),
    ]),
  )));
}

/// A section with a few parts, one tab each; a tab may carry a count.
class TabsPage extends StatelessWidget {
  const TabsPage({super.key, required this.title, required this.tabs, this.actions, this.initial = 0});
  final String title;
  final List<(String, Widget, int)> tabs;
  final List<Widget>? actions;
  final int initial;
  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: tabs.length, initialIndex: initial,
        child: AdminPage(title: title, actions: actions, body: Column(children: [
          TabBar(indicatorColor: context.cs.primary, labelColor: context.cs.primary, dividerColor: Colors.transparent, labelPadding: const EdgeInsets.symmetric(horizontal: 6), isScrollable: tabs.length > 3, tabAlignment: tabs.length > 3 ? TabAlignment.center : null, tabs: [
            for (final t in tabs) Tab(child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (tabs.length > 3) Text(t.$1, style: const TextStyle(fontWeight: FontWeight.w700)) else Flexible(child: FitText(t.$1, style: const TextStyle(fontWeight: FontWeight.w700))),
              if (t.$3 > 0) ...[const SizedBox(width: 6), Badge(label: Text('${t.$3}'), backgroundColor: context.cs.primary)],
            ])),
          ]),
          Expanded(child: TabBarView(children: [for (final t in tabs) t.$2])),
        ])),
      );
}

Widget emptyList(String message) => ListView(children: [const SizedBox(height: 60), StateView(kind: StateKind.empty, message: message)]);

/// A tappable settings line: icon, title, an optional short state, and an arrow.
class NavRow extends StatelessWidget {
  const NavRow({super.key, required this.icon, required this.title, this.sub, this.onTap, this.trailing, this.color});
  final IconData icon;
  final String title;
  final String? sub;
  final VoidCallback? onTap;
  final Widget? trailing;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final c = color ?? context.cs.primary;
    final row = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(children: [
        Container(width: 38, height: 38, decoration: BoxDecoration(color: c.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)), child: Icon(icon, size: 21, color: c)),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          FitText(title, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15, color: color)),
          if (sub != null) Text(sub!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.pal.muted, fontSize: 12.5)),
        ])),
        const SizedBox(width: 6),
        trailing ?? Icon(Icons.chevron_right_rounded, color: context.pal.muted),
      ]),
    );
    return onTap == null ? row : Pressable(glow: false, onTap: onTap, child: row);
  }
}

/// The three prices and which one is shown first: the same sheet for courses and for the store.
Future<bool> editPrices(BuildContext context, {required String title, required String path, required List prices, required String? display, bool renew = false}) {
  final list = prices.cast<Map>();
  Map? p(String cur) { for (final x in list) { if (x['currency'] == cur) return x; } return null; }
  final names = {'USD': context.L('دولار \$', 'US dollar'), 'SAR': context.L('ريال سعودي', 'Saudi riyal'), 'YER': context.L('ريال يمني', 'Yemeni rial')};
  final init = <String, dynamic>{'displayCurrency': display ?? (p('USD') != null || list.isEmpty ? 'USD' : list.first['currency'])};
  for (final cur in names.keys) {
    init['$cur.price'] = p(cur)?['price']; init['$cur.compare'] = p(cur)?['compare']; init['$cur.renew'] = p(cur)?['renew'];
  }
  return showFormSheet(context, title: title, initial: init, fields: [
    FieldSpec('displayCurrency', context.L('العملة التي تظهر أولًا', 'Shown first'), kind: FieldKind.select, options: names),
    for (final cur in names.keys) ...[
      FieldSpec('$cur.price', '${context.L('السعر', 'Price')} — ${names[cur]}', kind: FieldKind.money),
      FieldSpec('$cur.compare', '${context.L('السعر قبل الخصم', 'Before discount')} — ${names[cur]}', kind: FieldKind.money, more: true),
      if (renew) FieldSpec('$cur.renew', '${context.L('سعر التجديد', 'Renewal price')} — ${names[cur]}', kind: FieldKind.money, more: true),
    ],
  ], onSave: (v) => AdminState.I.api.put(path, {'displayCurrency': v['displayCurrency'], 'prices': [
    for (final cur in names.keys) if (v['$cur.price'] != null) {'currency': cur, 'price': v['$cur.price'], 'compare': v['$cur.compare'], if (renew) 'renew': v['$cur.renew'] ?? v['$cur.price']},
  ]}));
}
