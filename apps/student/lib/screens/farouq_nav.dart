// Farouq in the middle of the bottom bar: raised above it, always in the same place, and now and then
// he says something. His picture, his words and their timing come from the administration.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shuela_ui/shuela_ui.dart';
import '../core/app_state.dart';
import 'farouq.dart';

const kFarouqSize = 64.0;

class FarouqNavButton extends StatelessWidget {
  const FarouqNavButton({super.key});
  @override
  Widget build(BuildContext context) {
    final photo = context.app.catalog['farouqPhoto'] as String?;
    return Semantics(
      button: true, label: context.t('farouq.title'), excludeSemantics: true,
      child: Pressable(
        onTap: () { HapticFeedback.selectionClick(); openFarouqHome(context); },
        glow: false, scale: 0.93,
        child: Container(
          width: kFarouqSize, height: kFarouqSize, padding: const EdgeInsets.all(3.5),
          decoration: BoxDecoration(shape: BoxShape.circle, color: context.isDark ? const Color(0xFF1C1C21) : Colors.white, boxShadow: [BoxShadow(color: context.cs.primary.withValues(alpha: 0.38), blurRadius: 18, offset: const Offset(0, 6))]),
          child: Container(
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: context.cs.primary, width: 2.2)),
            child: ClipOval(child: FarouqAvatar(photo: photo, size: kFarouqSize - 7)),
          ),
        ),
      ),
    );
  }
}

/// The words that pop out of Farouq, just above his picture.
class FarouqSays extends StatefulWidget {
  const FarouqSays({super.key});
  @override
  State<FarouqSays> createState() => _FarouqSaysState();
}

class _FarouqSaysState extends State<FarouqSays> {
  Timer? _t;
  bool _on = false;
  static int _turn = -1;
  String _text = '';

  Map get _cfg => (AppState.I.catalog['farouqPopup'] as Map?) ?? const {};

  @override
  void initState() { super.initState(); _t = Timer(const Duration(seconds: 3), _speak); }
  @override
  void dispose() { _t?.cancel(); super.dispose(); }

  void _speak() {
    if (!mounted) return;
    final texts = ((_cfg['texts'] as List?) ?? const []).cast<String>();
    final every = (_cfg['everySec'] as int?) ?? 30, show = (_cfg['showSec'] as int?) ?? 5;
    if (_cfg['enabled'] == false || texts.isEmpty) { _t = Timer(const Duration(seconds: 30), _speak); return; }
    setState(() { _turn++; _text = texts[_turn % texts.length]; _on = true; });
    _t = Timer(Duration(seconds: show), () {
      if (!mounted) return;
      setState(() => _on = false);
      _t = Timer(Duration(seconds: every), _speak);
    });
  }

  @override
  Widget build(BuildContext context) {
    final paper = context.isDark ? const Color(0xFF1C1C21) : Colors.white;
    return IgnorePointer(
      ignoring: !_on,
      child: AnimatedOpacity(
        opacity: _on ? 1 : 0, duration: const Duration(milliseconds: 280),
        child: AnimatedScale(
          scale: _on ? 1 : 0.6, alignment: Alignment.bottomCenter, duration: const Duration(milliseconds: 380), curve: Curves.easeOutBack,
          child: GestureDetector(
            onTap: () => openFarouqHome(context),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                constraints: const BoxConstraints(maxWidth: 280),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(color: paper, borderRadius: BorderRadius.circular(18), boxShadow: const [BoxShadow(color: Color(0x26000000), blurRadius: 18, offset: Offset(0, 5))]),
                child: Text(_text, textAlign: TextAlign.center, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14, height: 1.5)),
              ),
              CustomPaint(size: const Size(20, 10), painter: _Tail(paper)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Tail extends CustomPainter {
  _Tail(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size s) => canvas.drawPath(Path()..moveTo(0, 0)..quadraticBezierTo(s.width / 2, 1, s.width / 2, s.height)..quadraticBezierTo(s.width / 2, 1, s.width, 0)..close(), Paint()..color = color);
  @override
  bool shouldRepaint(_Tail old) => old.color != color;
}
