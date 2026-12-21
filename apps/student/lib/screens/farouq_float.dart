// Farouq as the student's companion on the home screen: a soft square with his photo that floats in
// the corner, now and then says something, can be moved anywhere, and is dismissed by dropping it on
// the ✕ in the middle. It returns when the app is opened again.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/app_state.dart';
import 'farouq.dart';

class FarouqFloat extends StatefulWidget {
  const FarouqFloat({super.key});
  @override
  State<FarouqFloat> createState() => _FarouqFloatState();
}

class _FarouqFloatState extends State<FarouqFloat> {
  static const _size = 66.0, _target = 84.0;
  static Offset? _pos; // where the student left it (this run of the app)
  static int _turn = 0;
  bool _dragging = false, _over = false, _talking = false;
  Timer? _say, _hush;

  @override
  void initState() {
    super.initState();
    _say = Timer(const Duration(seconds: 3), _speak);
  }

  void _speak() {
    if (!mounted) return;
    if (!_dragging && !AppState.I.farouqHidden.value) {
      setState(() { _talking = true; _turn++; });
      _hush = Timer(const Duration(milliseconds: 5200), () { if (mounted) setState(() => _talking = false); });
    }
    _say = Timer(const Duration(seconds: 16), _speak);
  }

  @override
  void dispose() { _say?.cancel(); _hush?.cancel(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    return ValueListenableBuilder<bool>(
      valueListenable: app.farouqHidden,
      builder: (context, hidden, _) => hidden ? const SizedBox.shrink() : LayoutBuilder(builder: (context, c) => _layer(context, c.biggest)),
    );
  }

  Widget _layer(BuildContext context, Size box) {
    final s = context.s;
    final pad = MediaQuery.paddingOf(context);
    final area = Rect.fromLTRB(14, pad.top + 72, box.width - 14 - _size, box.height - (pad.bottom > 0 ? pad.bottom : 12) - 70 - 16 - _size);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    Offset clamp(Offset o) => Offset(o.dx.clamp(area.left, area.right), o.dy.clamp(area.top, area.bottom));
    final pos = clamp(_pos ?? Offset(rtl ? area.left : area.right, area.bottom));
    final onLeft = pos.dx + _size / 2 < box.width / 2;
    final centre = Offset(box.width / 2, box.height / 2);
    final text = s.t(_turn.isOdd ? 'farouq.bubble_ask' : 'farouq.bubble_courses');

    return Stack(children: [
      // Drop target in the middle, only while dragging.
      Positioned.fill(child: IgnorePointer(child: AnimatedOpacity(
        opacity: _dragging ? 1 : 0,
        duration: const Duration(milliseconds: 200),
        child: Stack(children: [
          const Positioned.fill(child: ColoredBox(color: Color(0x33000000))),
          Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
            const SizedBox(height: 40),
            AnimatedScale(
              scale: _over ? 1.22 : 1,
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOutBack,
              child: Container(width: _target, height: _target, decoration: BoxDecoration(shape: BoxShape.circle, color: _over ? context.cs.primary : const Color(0xE6202024), border: Border.all(color: Colors.white, width: 2)), child: const Icon(Icons.close_rounded, color: Colors.white, size: 38)),
            ),
            const SizedBox(height: 10),
            SizedBox(height: 30, child: Text(s.t('farouq.drop_here'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, shadows: [Shadow(blurRadius: 8)]))),
          ])),
        ]),
      ))),
      AnimatedPositioned(
        duration: Duration(milliseconds: _dragging ? 0 : 320),
        curve: Curves.easeOutCubic,
        left: onLeft ? pos.dx + _size + 8 : 14,
        right: onLeft ? 14 : box.width - pos.dx + 8,
        top: pos.dy + 10,
        child: IgnorePointer(
          ignoring: !_talking,
          child: Align(
            alignment: onLeft ? Alignment.centerLeft : Alignment.centerRight,
            child: AnimatedOpacity(
              opacity: _talking && !_dragging ? 1 : 0,
              duration: const Duration(milliseconds: 320),
              child: AnimatedScale(
                scale: _talking && !_dragging ? 1 : 0.85,
                alignment: onLeft ? Alignment.centerLeft : Alignment.centerRight,
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutBack,
                child: GestureDetector(
                  onTap: () => openFarouqHome(context),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(color: context.isDark ? const Color(0xFF1C1C21) : Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: context.pal.border), boxShadow: const [BoxShadow(color: Color(0x1F000000), blurRadius: 16, offset: Offset(0, 5))]),
                    child: Text(text, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5)),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      AnimatedPositioned(
        duration: Duration(milliseconds: _dragging ? 0 : 320),
        curve: Curves.easeOutCubic,
        left: pos.dx, top: pos.dy, width: _size, height: _size,
        child: Semantics(
          button: true,
          label: s.t('farouq.bubble_ask'),
          child: GestureDetector(
            onTap: () { HapticFeedback.selectionClick(); openFarouqHome(context); },
            onPanStart: (_) => setState(() { _pos = pos; _dragging = true; _talking = false; }),
            onPanUpdate: (d) {
              final next = clamp(_pos! + d.delta);
              final over = (next + const Offset(_size / 2, _size / 2) - centre).distance < _target;
              if (over && !_over) HapticFeedback.mediumImpact();
              setState(() { _pos = next; _over = over; });
            },
            onPanEnd: (_) {
              if (_over) {
                _pos = null;
                AppState.I.farouqHidden.value = true;
                showToast(context, s.t('farouq.hidden_hint'), icon: Icons.forum_outlined);
              } else {
                _pos = Offset(_pos!.dx + _size / 2 < box.width / 2 ? area.left : area.right, _pos!.dy); // rests at the nearer side
              }
              setState(() { _dragging = false; _over = false; });
            },
            onPanCancel: () => setState(() { _dragging = false; _over = false; }),
            child: AnimatedScale(
              scale: _dragging ? (_over ? 0.8 : 1.08) : 1,
              duration: const Duration(milliseconds: 180),
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(color: context.isDark ? const Color(0xFF1C1C21) : Colors.white, borderRadius: BorderRadius.circular(22), boxShadow: [BoxShadow(color: context.cs.primary.withValues(alpha: 0.28), blurRadius: 18, offset: const Offset(0, 6))]),
                child: FarouqAvatar(photo: AppState.I.catalog['farouqPhoto'] as String?, size: _size - 6),
              ),
            ),
          ),
        ),
      ),
    ]);
  }
}
