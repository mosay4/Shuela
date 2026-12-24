// The certificate: one design picture, the student's name in its empty place and a QR of their own.
// The PDF keeps the design as it was uploaded, with the name shaped by the app's Arabic font.
import 'dart:ui' as ui;
import 'package:barcode/barcode.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

const kCertificateAsset = 'packages/shuela_ui/assets/cert/template.jpg';
const _ink = Color(0xFF3D0607);

/// Places as fractions of the picture: the name's box, and the QR square (side = fraction of the width).
class CertLayout {
  const CertLayout({this.name = const Rect.fromLTWH(0.255, 0.504, 0.486, 0.062), this.qr = const Offset(0.7019, 0.7043), this.qrSide = 0.0852});
  final Rect name;
  final Offset qr;
  final double qrSide;

  factory CertLayout.of(dynamic j) {
    if (j is! Map || j['name'] is! Map || j['qr'] is! Map) return const CertLayout();
    double d(dynamic v) => (v as num).toDouble();
    final n = j['name'] as Map, q = j['qr'] as Map;
    if (n['w'] == null || q['s'] == null) return const CertLayout();
    return CertLayout(name: Rect.fromLTWH(d(n['x']), d(n['y']), d(n['w']), d(n['h'])), qr: Offset(d(q['x']), d(q['y'])), qrSide: d(q['s']));
  }
  Map<String, dynamic> toJson() => {
        'name': {'x': name.left, 'y': name.top, 'w': name.width, 'h': name.height},
        'qr': {'x': qr.dx, 'y': qr.dy, 's': qrSide},
      };
  CertLayout copyWith({Rect? name, Offset? qr, double? qrSide}) => CertLayout(name: name ?? this.name, qr: qr ?? this.qr, qrSide: qrSide ?? this.qrSide);
}

Barcode _qr() => Barcode.qrCode(errorCorrectLevel: BarcodeQRCorrectionLevel.low);

TextPainter _namePainter(String name, Size box) {
  TextPainter at(double size) => TextPainter(
        text: TextSpan(text: name, style: TextStyle(fontFamily: 'packages/shuela_ui/Cairo', fontWeight: FontWeight.w800, fontSize: size, color: _ink, height: 1.2)),
        textDirection: RegExp(r'[\u0600-\u06FF]').hasMatch(name) ? TextDirection.rtl : TextDirection.ltr, maxLines: 1)..layout();
  var size = box.height * 0.8;
  final p = at(size);
  if (p.width <= box.width) return p;
  size *= box.width / p.width;
  p.dispose();
  return at(size);
}

class _CertPainter extends CustomPainter {
  _CertPainter(this.layout, this.name, this.url);
  final CertLayout layout;
  final String name;
  final String? url;
  @override
  void paint(Canvas canvas, Size size) {
    final box = Rect.fromLTWH(layout.name.left * size.width, layout.name.top * size.height, layout.name.width * size.width, layout.name.height * size.height);
    if (name.isNotEmpty) {
      final t = _namePainter(name, box.size);
      t.paint(canvas, box.center - Offset(t.width / 2, t.height / 2));
      t.dispose();
    }
    final side = layout.qrSide * size.width;
    final at = Offset(layout.qr.dx * size.width, layout.qr.dy * size.height);
    canvas.drawRect((at & Size(side, side)).inflate(side * 0.03), Paint()..color = const Color(0xFFFEFBFB));
    if (url == null) return;
    final ink = Paint()..color = Colors.black..isAntiAlias = false;
    for (final e in _qr().make(url!, width: side, height: side)) {
      if (e is BarcodeBar && e.black) canvas.drawRect(Rect.fromLTWH(at.dx + e.left, at.dy + e.top, e.width, e.height), ink);
    }
  }
  @override
  bool shouldRepaint(_CertPainter o) => o.name != name || o.url != url || o.layout != layout;
}

/// The certificate as it will be delivered. `design` = the administration's picture, or the bundled one.
class CertificateView extends StatelessWidget {
  const CertificateView({super.key, this.design, this.layout = const CertLayout(), required this.name, this.url, this.overlay});
  final ImageProvider? design;
  final CertLayout layout;
  final String name;
  final String? url;
  final Widget? overlay;
  @override
  Widget build(BuildContext context) => Stack(children: [
        Image(image: design ?? const AssetImage(kCertificateAsset), width: double.infinity, fit: BoxFit.fitWidth, gaplessPlayback: true, errorBuilder: (_, _, _) => const AspectRatio(aspectRatio: 1.414, child: ColoredBox(color: Colors.white))),
        Positioned.fill(child: CustomPaint(painter: _CertPainter(layout, name, url))),
        if (overlay != null) Positioned.fill(child: overlay!),
      ]);
}

Future<Uint8List> certificatePdf({Uint8List? design, CertLayout layout = const CertLayout(), required String name, required String url}) async {
  final picture = design ?? (await rootBundle.load(kCertificateAsset)).buffer.asUint8List();
  final codec = await ui.instantiateImageCodec(picture);
  final img = (await codec.getNextFrame()).image;
  final page = PdfPageFormat(PdfPageFormat.a4.height, PdfPageFormat.a4.height * img.height / img.width);
  final isJpeg = picture.length > 2 && picture[0] == 0xFF && picture[1] == 0xD8;
  final back = isJpeg ? picture : (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  img.dispose();
  // The name as a sharp transparent picture: letters join and read correctly in every PDF reader.
  final w = (layout.name.width * 3600).round(), h = (layout.name.height * 3600 * page.height / page.width).round();
  final rec = ui.PictureRecorder();
  final t = _namePainter(name, Size(w.toDouble(), h.toDouble()));
  t.paint(Canvas(rec), Offset((w - t.width) / 2, (h - t.height) / 2));
  t.dispose();
  final nameImg = await rec.endRecording().toImage(w, h);
  final namePng = (await nameImg.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  nameImg.dispose();
  final side = layout.qrSide * page.width;
  final doc = pw.Document(title: 'SHUELA certificate', author: 'SHUELA Foundation');
  doc.addPage(pw.Page(
    pageFormat: page, margin: pw.EdgeInsets.zero,
    build: (_) => pw.Stack(children: [
      pw.Positioned.fill(child: pw.Image(pw.MemoryImage(back), fit: pw.BoxFit.fill)),
      pw.Positioned(left: layout.name.left * page.width, top: layout.name.top * page.height, child: pw.Image(pw.MemoryImage(namePng), width: layout.name.width * page.width, height: layout.name.height * page.height, fit: pw.BoxFit.fill)),
      pw.Positioned(left: layout.qr.dx * page.width - side * 0.03, top: layout.qr.dy * page.height - side * 0.03, child: pw.Container(
        width: side * 1.06, height: side * 1.06, color: const PdfColor.fromInt(0xFFFEFBFB), padding: pw.EdgeInsets.all(side * 0.03),
        child: pw.BarcodeWidget(barcode: _qr(), data: url, width: side, height: side, drawText: false),
      )),
    ]),
  ));
  return doc.save();
}
