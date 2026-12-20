import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shuela_ui/shuela_ui.dart';

void main() {
  group('format', () {
    test('money keeps YER whole and isolates digits in Arabic', () {
      expect(money(1500000, 'YER', ar: true), '\u206615,000\u2069 ر.ي');
      expect(money(1250, 'SAR', ar: false), '12.50 SAR');
      expect(money(1000, 'USD', ar: true), '\u2066\$10\u2069');
    });
    test('clock and hours', () {
      expect(clock(65), '01:05');
      expect(clock(3725), '1:02:05');
      expect(hoursLabel(5400), '1.5');
      expect(hoursLabel(36000 + 1800), '11');
    });
  });

  group('tokens', () {
    test('parseHex supports RRGGBB and RRGGBBAA, rejects junk', () {
      expect(parseHex('#A00102', Colors.black), const Color(0xFFA00102));
      expect(parseHex('#A0010280', Colors.black), const Color(0x80A00102));
      expect(parseHex('red', Colors.black), Colors.black);
      expect(parseHex('#12345', Colors.black), Colors.black);
    });
    test('fromConfig clamps unsafe values to the approved bounds', () {
      final t = ShuelaTokens.fromConfig({'radius': 999, 'motion.pageMs': 5});
      expect(t.radius <= 32, isTrue);
      expect(t.pageMs >= 150, isTrue);
    });
  });

  testWidgets('wordmark renders in RTL without overflow', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Directionality(textDirection: TextDirection.rtl, child: Center(child: ShuelaWordmark(fontSize: 44)))));
    expect(tester.takeException(), isNull);
  });
}
