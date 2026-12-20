// Numbers, money, dates and durations for Arabic (RTL) and English (LTR).
// Latin digits are used in both languages for clarity of prices and codes.
import 'package:intl/intl.dart';

String money(int minor, String currency, {required bool ar}) {
  final v = minor / 100;
  final digits = currency == 'YER' ? 0 : (minor % 100 == 0 ? 0 : 2);
  final n = NumberFormat.decimalPatternDigits(locale: 'en', decimalDigits: digits).format(v);
  final sym = {'YER': ar ? 'ر.ي' : 'YER', 'SAR': ar ? 'ر.س' : 'SAR', 'USD': '\$'}[currency] ?? currency;
  if (currency == 'USD') return '\u2066\$$n\u2069';
  return ar ? '\u2066$n\u2069 $sym' : '$n $sym';
}

String date(int ms, {required bool ar, bool time = false}) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final f = DateFormat(time ? 'dd/MM/yyyy  HH:mm' : 'dd/MM/yyyy', 'en');
  return f.format(d);
}

String clock(int seconds) {
  final h = seconds ~/ 3600, m = (seconds % 3600) ~/ 60, s = seconds % 60;
  final mm = m.toString().padLeft(2, '0'), ss = s.toString().padLeft(2, '0');
  return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
}

String hoursLabel(int totalSec) {
  final h = totalSec / 3600;
  return h >= 10 ? h.round().toString() : (h == h.roundToDouble() ? h.round().toString() : h.toStringAsFixed(1));
}

/// Remaining time split for the entitlement header (days, then hours/minutes under a day).
({int days, int hours, int minutes}) remaining(int endsAt, int now) {
  final ms = (endsAt - now).clamp(0, 1 << 52);
  final d = ms ~/ 86400000;
  final h = (ms % 86400000) ~/ 3600000;
  final m = (ms % 3600000) ~/ 60000;
  return (days: d, hours: h, minutes: m);
}
