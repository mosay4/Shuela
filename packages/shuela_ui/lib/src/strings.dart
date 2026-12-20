// Texts come from the shared catalog (bundled defaults) with remote overrides from the published
// control-centre configuration. Every visible string goes through t(key) — so every string is editable.
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

class Catalog {
  Catalog(this.raw);
  final Map<String, dynamic> raw;
  Map<String, dynamic> get texts => raw['texts'] as Map<String, dynamic>;
  static Catalog? _instance;
  static Catalog get instance => _instance!;
  static Future<Catalog> load() async {
    if (_instance != null) return _instance!;
    final s = await rootBundle.loadString('packages/shuela_ui/assets/ui_catalog.json');
    return _instance = Catalog(jsonDecode(s) as Map<String, dynamic>);
  }
}

class Strings {
  Strings(this.lang, this.overrides);
  final String lang;
  final Map<String, dynamic> overrides; // published config.texts
  bool get ar => lang == 'ar';
  TextDirection get dir => ar ? TextDirection.rtl : TextDirection.ltr;

  String t(String key) {
    final o = (overrides[lang] as Map?)?[key];
    if (o is String && o.isNotEmpty) return o;
    final def = Catalog.instance.texts[key] as Map<String, dynamic>?;
    if (def == null) return key;
    return (def[lang] ?? def['ar']) as String;
  }

  /// Picks the language variant of a server {ar, en} object, falling back to Arabic.
  String pick(dynamic m) {
    if (m is String) return m;
    if (m is Map) {
      final v = m[lang];
      if (v is String && v.trim().isNotEmpty) return v;
      return (m['ar'] ?? m['en'] ?? '').toString();
    }
    return '';
  }
}

class StringsScope extends InheritedWidget {
  const StringsScope({super.key, required this.strings, required super.child});
  final Strings strings;
  static Strings of(BuildContext c) => c.dependOnInheritedWidgetOfExactType<StringsScope>()!.strings;
  @override
  bool updateShouldNotify(StringsScope o) => o.strings.lang != strings.lang || !identical(o.strings.overrides, strings.overrides);
}

extension StringsX on BuildContext {
  Strings get s => StringsScope.of(this);
  String t(String key) => StringsScope.of(this).t(key);
}
