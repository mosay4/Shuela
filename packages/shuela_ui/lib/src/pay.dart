import 'package:flutter/material.dart';

/// Logos bundled with the apps; anything else is the id of a picture the administration uploaded.
const kPayLogos = {
  'jeep': 'محفظة جيب', 'kuraimi': 'بنك الكريمي', 'qutaibi': 'بنك القطيبي',
  'najm': 'النجم', 'emtiaz': 'الامتياز', 'hazmi': 'حزمي تحويل', 'dadia': 'دادية', 'akwa': 'الأكوع موني', 'saree': 'السريع للحوالات',
  'westernunion': 'ويسترن يونيون', 'moneygram': 'موني جرام',
};

/// A payment company's logo in a small square with soft corners.
class PayLogo extends StatelessWidget {
  const PayLogo(this.logo, {super.key, this.size = 44, required this.media});
  final String logo;
  final double size;
  final String Function(String id) media;
  @override
  Widget build(BuildContext context) {
    final px = (size * MediaQuery.devicePixelRatioOf(context)).round();
    final ImageProvider img = kPayLogos.containsKey(logo) ? AssetImage('packages/shuela_ui/assets/pay/$logo.jpg') : NetworkImage(media(logo));
    return Semantics(
      label: kPayLogos[logo], image: true,
      child: Container(
        width: size, height: size,
        foregroundDecoration: BoxDecoration(borderRadius: BorderRadius.circular(size * 0.24), border: Border.all(color: const Color(0x1F000000))),
        child: ClipRRect(borderRadius: BorderRadius.circular(size * 0.24), child: Image(image: ResizeImage(img, width: px), fit: BoxFit.cover, filterQuality: FilterQuality.medium, errorBuilder: (_, _, _) => ColoredBox(color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.08), child: Icon(Icons.account_balance_rounded, size: size * 0.5, color: Theme.of(context).colorScheme.primary)))),
      ),
    );
  }
}
