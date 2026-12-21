// Moving the account between phones without the administration (owner, 21-12):
// the new phone asks, the old phone approves or rejects, then the account works on the new one only.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/app_state.dart';

/// Old phone: looks for a waiting request while the app is open and shows it right away.
class TransferWatch with WidgetsBindingObserver {
  TransferWatch(this.nav);
  final GlobalKey<NavigatorState> nav;
  Timer? _t;
  String? _shown;
  bool _busy = false;

  void start() {
    WidgetsBinding.instance.addObserver(this);
    _arm();
  }

  void _arm() { _t?.cancel(); _t = Timer.periodic(const Duration(seconds: 20), (_) => check()); }
  void stop() { WidgetsBinding.instance.removeObserver(this); _t?.cancel(); }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) { check(); _arm(); } else if (state == AppLifecycleState.paused) { _t?.cancel(); }
  }

  Future<void> check({bool force = false}) async {
    final app = AppState.I;
    if (!app.signedIn || app.inExam || _busy) return;
    _busy = true;
    try {
      final r = ((await app.api.get('/api/v1/me/transfer')) as Map)['request'] as Map?;
      final key = r == null ? null : '${r['id']}:${r['createdAt']}';
      if (r == null || key == _shown || nav.currentState == null || app.inExam) return;
      _shown = key;
      nav.currentState!.push(shuelaRoute<void>(TransferDecisionScreen(request: r)));
    } catch (_) {/* offline: next round */} finally { _busy = false; }
  }
}

/// Opened from the notification.
Future<void> openTransfer(BuildContext context) async {
  try {
    final r = ((await AppState.I.api.get('/api/v1/me/transfer')) as Map)['request'] as Map?;
    if (!context.mounted) return;
    if (r == null) { showToast(context, context.s.ar ? 'لا يوجد طلب نقل قائم' : 'No transfer is waiting'); return; }
    await go(context, TransferDecisionScreen(request: r));
  } catch (e) { if (context.mounted) showError(context, e); }
}

class TransferDecisionScreen extends StatefulWidget {
  const TransferDecisionScreen({super.key, required this.request});
  final Map request;
  @override
  State<TransferDecisionScreen> createState() => _TransferDecisionScreenState();
}

class _TransferDecisionScreenState extends State<TransferDecisionScreen> {
  bool? _busy; // true = approving, false = rejecting

  Future<void> _decide(bool approve) async {
    final app = AppState.I;
    setState(() => _busy = approve);
    try {
      await app.api.post('/api/v1/me/transfer/${widget.request['id']}', {'approve': approve});
      if (!mounted) return;
      if (approve) {
        // This phone's session has just ended on the server; the next call returns to sign-in.
        try { await app.api.get('/api/v1/me/home'); } catch (_) {}
        return;
      }
      showToast(context, context.t('device.rejected_done'), success: true);
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) { setState(() => _busy = null); showError(context, e); }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final r = widget.request;
    Widget phone(String label, String? model, {bool isNew = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Row(children: [
            Icon(Icons.smartphone_rounded, size: 34, color: isNew ? context.cs.primary : context.pal.muted),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: TextStyle(color: context.pal.muted, fontSize: 13, fontWeight: FontWeight.w600)),
              Text(model ?? '—', textDirection: TextDirection.ltr, style: context.tt.titleMedium?.copyWith(fontSize: 17)),
            ])),
          ]),
        );
    return Scaffold(
      appBar: const ShuelaTopBar(),
      body: SafeArea(
        top: false,
        child: ListView(padding: const EdgeInsets.fromLTRB(22, 10, 22, 24), children: [
          Reveal(child: Center(child: Container(width: 96, height: 96, decoration: BoxDecoration(shape: BoxShape.circle, color: context.cs.primary.withValues(alpha: 0.09)), child: Icon(Icons.phonelink_ring_rounded, size: 46, color: context.cs.primary)))),
          const SizedBox(height: 18),
          Text(s.t('device.transfer_title'), textAlign: TextAlign.center, style: context.tt.headlineSmall),
          const SizedBox(height: 8),
          Text(s.t('device.transfer_ask'), textAlign: TextAlign.center, style: context.tt.bodyLarge?.copyWith(color: context.pal.muted)),
          const SizedBox(height: 22),
          GlassCard(padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4), child: Column(children: [
            phone(s.t('device.current'), r['currentModel'] as String?),
            const Divider(),
            phone(s.t('device.new'), r['newModel'] as String?, isNew: true),
          ])),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: context.cs.primary.withValues(alpha: context.isDark ? 0.18 : 0.06), borderRadius: BorderRadius.circular(16)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.info_outline_rounded, color: context.cs.primary, size: 20),
              const SizedBox(width: 10),
              Expanded(child: Text(s.t('device.transfer_note'), style: const TextStyle(height: 1.6, fontWeight: FontWeight.w600))),
            ]),
          ),
          const SizedBox(height: 24),
          PrimaryButton(label: s.t('device.approve'), loading: _busy == true, onPressed: _busy != null ? null : () => _decide(true)),
          const SizedBox(height: 12),
          SoftButton(label: s.t('device.reject'), foreground: context.cs.primary, onPressed: _busy != null ? null : () => _decide(false)),
        ]),
      ),
    );
  }
}

enum _Step { idle, waiting, admin, rejected }

/// New phone: sends the request, waits, and signs in by itself once the old phone approves.
class DeviceConflictScreen extends StatefulWidget {
  const DeviceConflictScreen({super.key, required this.ticket, required this.onToken});
  final String? ticket;
  final Future<void> Function(BuildContext context, String token) onToken;
  @override
  State<DeviceConflictScreen> createState() => _DeviceConflictScreenState();
}

class _DeviceConflictScreenState extends State<DeviceConflictScreen> {
  _Step _step = _Step.idle;
  bool _busy = false, _polling = false;
  Timer? _t;

  @override
  void dispose() { _t?.cancel(); super.dispose(); }

  void _wait(_Step step) {
    setState(() => _step = step);
    _t?.cancel();
    _t = Timer.periodic(Duration(seconds: step == _Step.admin ? 12 : 4), (_) => _poll());
  }

  Future<void> _poll() async {
    if (_polling) return;
    _polling = true;
    try {
      final r = (await AppState.I.api.post('/api/v1/auth/transfer/status', {'ticket': widget.ticket})) as Map;
      if (!mounted) return;
      final token = r['token'] as String?;
      if (token != null) {
        _t?.cancel();
        await widget.onToken(context, token);
      } else if (r['status'] == 'rejected') {
        _t?.cancel();
        setState(() => _step = _Step.rejected);
      }
    } on ApiException catch (e) {
      if (!e.isOffline && mounted) { _t?.cancel(); showError(context, e); if (e.isAuth) Navigator.maybePop(context); }
    } finally { _polling = false; }
  }

  Future<void> _request() async {
    setState(() => _busy = true);
    try {
      await AppState.I.api.post('/api/v1/auth/transfer', {'ticket': widget.ticket});
      if (mounted) { Sounds.play(Tone.send, volume: 0.4); _wait(_Step.waiting); }
    } catch (e) { if (mounted) showError(context, e); } finally { if (mounted) setState(() => _busy = false); }
  }

  /// The old phone is gone: only this path reaches the administration.
  Future<void> _lost() async {
    final s = context.s;
    final reason = TextEditingController();
    final sent = await showGlassSheet<bool>(context, builder: (ctx) {
      var busy = false;
      return StatefulBuilder(builder: (ctx, set) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 18, 22, 22),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(s.t('device.old_lost'), style: ctx.tt.titleLarge, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          Text(s.t('device.old_lost_body'), textAlign: TextAlign.center, style: TextStyle(color: ctx.pal.muted, height: 1.6)),
          const SizedBox(height: 16),
          ShuelaField(controller: reason, hint: s.t('device.reason_hint'), maxLines: 3, maxLength: 500),
          const SizedBox(height: 16),
          PrimaryButton(label: s.t('device.send'), loading: busy, onPressed: () async {
            if (reason.text.trim().length < 3) { showToast(ctx, s.t('device.reason_hint')); return; }
            set(() => busy = true);
            try {
              await AppState.I.api.post('/api/v1/auth/device-request', {'ticket': widget.ticket, 'reason': reason.text.trim()});
              if (ctx.mounted) Navigator.pop(ctx, true);
            } catch (e) {
              set(() => busy = false);
              if (e is ApiException && e.code == 'request_pending' && ctx.mounted) { Navigator.pop(ctx, true); return; }
              if (ctx.mounted) showError(ctx, e);
            }
          }),
        ]),
      ));
    });
    if (sent == true && mounted) _wait(_Step.admin);
  }

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    final waiting = _step == _Step.waiting || _step == _Step.admin;
    return Scaffold(
      appBar: const ShuelaTopBar(),
      body: SafeArea(
        top: false,
        child: ListView(padding: const EdgeInsets.fromLTRB(24, 12, 24, 24), children: [
          Center(child: Stack(alignment: Alignment.center, children: [
            if (waiting) SizedBox(width: 112, height: 112, child: CircularProgressIndicator(strokeWidth: 3, color: context.cs.primary)),
            Container(width: 96, height: 96, decoration: BoxDecoration(shape: BoxShape.circle, color: context.cs.primary.withValues(alpha: 0.09)), child: Icon(waiting ? Icons.phonelink_ring_rounded : Icons.phonelink_lock_rounded, size: 44, color: context.cs.primary)),
          ])),
          const SizedBox(height: 22),
          Text(_step == _Step.waiting ? s.t('device.waiting_title') : _step == _Step.rejected ? s.t('device.rejected') : s.t('device.conflict_title'), textAlign: TextAlign.center, style: context.tt.headlineSmall),
          const SizedBox(height: 12),
          Text(_step == _Step.waiting ? s.t('device.waiting_body') : _step == _Step.admin ? s.t('device.pending') : s.t('device.conflict_body'), textAlign: TextAlign.center, style: context.tt.bodyLarge?.copyWith(color: context.pal.muted)),
          const SizedBox(height: 28),
          if (_step != _Step.admin) PrimaryButton(label: _step == _Step.idle ? s.t('device.request_btn') : s.t('device.resend'), icon: Icons.send_to_mobile_rounded, loading: _busy, onPressed: widget.ticket == null ? null : _request),
          if (_step != _Step.admin) ...[
            const SizedBox(height: 10),
            Center(child: TextButton(onPressed: widget.ticket == null ? null : _lost, child: Text(s.t('device.old_lost')))),
          ],
        ]),
      ),
    );
  }
}
