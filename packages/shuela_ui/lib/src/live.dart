// The live line: one waiting request that the server answers the moment something is published or
// edited, so what the administration changes is on the student's screen at once.
import 'dart:async';
import 'package:flutter/widgets.dart';
import 'api.dart';

class Live with WidgetsBindingObserver {
  Live({required this.api, required this.path, required this.onChange, this.when});
  final Api Function() api;
  final String path;
  /// `catalog`: something published changed. `mine`: something of this account changed.
  final void Function(bool catalog, bool mine) onChange;
  final bool Function()? when;

  bool _started = false, _awake = true;
  int _turn = 0;
  String? _cursor;

  void start() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    _run();
  }

  /// Another account, or none: the line starts afresh.
  void restart() { _cursor = null; if (_started && _awake) _run(); }

  void stop() { _started = false; _turn++; WidgetsBinding.instance.removeObserver(this); }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) { if (!_awake) { _awake = true; _run(); } }
    else if (state == AppLifecycleState.paused) { _awake = false; _turn++; }
  }

  Future<void> _run() async {
    final turn = ++_turn;
    var wait = 2;
    bool on() => _started && _awake && turn == _turn;
    while (on()) {
      if (when?.call() == false) { await Future<void>.delayed(const Duration(seconds: 3)); continue; }
      final since = _cursor;
      final clock = Stopwatch()..start();
      try {
        final r = (await api().get(path, query: {'since': ?since}) as Map);
        if (!on()) return;
        _cursor = '${r['cursor']}';
        wait = 2;
        final catalog = r['catalog'] == true, mine = r['mine'] == true;
        // A server that answers at once every time must not be asked in a tight loop.
        if (catalog || mine) { onChange(catalog, mine); }
        else if (clock.elapsedMilliseconds < 1000) { await Future<void>.delayed(const Duration(seconds: 2)); }
      } catch (_) {
        await Future<void>.delayed(Duration(seconds: wait));
        wait = (wait * 2).clamp(2, 30);
      }
    }
  }
}
