import 'dart:ui';

import 'i18n_data.dart';

/// The languages of the app. The texts in the code are the Traditional
/// Chinese ones; the others are in i18n/strings.json (at the top of the
/// repository), which tool/i18n.py turns into i18n_data.dart.
enum Lang {
  zhHant('zh-Hant', '繁體中文', Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant', countryCode: 'TW')),
  zhHans('zh-Hans', '简体中文', Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans', countryCode: 'CN')),
  yue('yue', '廣東話', Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant', countryCode: 'HK')),
  en('en', 'English', Locale('en'));

  const Lang(this.code, this.label, this.locale);
  final String code, label;
  final Locale locale;

  static Lang? parse(String? code) {
    for (final l in values) {
      if (l.code == code) return l;
    }
    return null;
  }

  /// The best for a list of system languages, most wanted first.
  static Lang forSystem(List<Locale> locales) {
    for (final l in locales) {
      switch (l.languageCode) {
        case 'yue':
          return l.scriptCode == 'Hans' ? zhHans : yue;
        case 'zh':
          if (l.scriptCode == 'Hans') return zhHans;
          if (l.scriptCode == 'Hant') return zhHant;
          return const {'TW', 'HK', 'MO'}.contains(l.countryCode) ? zhHant : zhHans;
        case 'en':
          return en;
      }
    }
    return en;
  }
}

/// The language in use; [setLanguage] changes it.
Lang get lang => _lang;
Lang _lang = Lang.zhHant;

/// [code]: one of [Lang], or anything else to follow the system.
void setLanguage(String? code) => _lang = Lang.parse(code) ?? Lang.forSystem(PlatformDispatcher.instance.locales);

/// [key] (Traditional Chinese, with {} for each of [args]) in the language
/// in use. A translation may put them in another order: {0}, {1}…
String tr(String key, [List<Object?> args = const []]) {
  final text = _find(key) ?? key;
  if (args.isEmpty) return text;
  var next = 0;
  return text.replaceAllMapped(_hole, (m) {
    final i = m[1]!.isEmpty ? next++ : int.parse(m[1]!);
    return i < args.length ? '${args[i]}' : m[0]!;
  });
}

final _hole = RegExp(r'\{(\d*)\}');

String? _find(String key) => _lang == Lang.zhHant ? null : i18nTable[key]?[_lang.index - 1];

/// A text made elsewhere (a router or a server, in Traditional Chinese):
/// looked up whole, then as one of the texts with something filled in.
String trAny(String text) {
  if (_lang == Lang.zhHant || text.isEmpty) return text;
  final whole = _find(text);
  if (whole != null) return whole;
  if (!_han.hasMatch(text)) return text;
  for (final (re, key) in _patterns) {
    final m = re.firstMatch(text);
    if (m != null) return tr(key, [for (var i = 1; i <= m.groupCount; i++) trAny(m[i]!)]);
  }
  return text;
}

final _han = RegExp('[\u3400-\u9fff]');

/// The most specific (longest) first.
final List<(RegExp, String)> _patterns = () {
  final keys = [
    for (final k in i18nTable.keys)
      if (k.contains('{}') && _han.allMatches(k).length > 1) k,
  ]..sort((a, b) => b.length - a.length);
  return [for (final k in keys) (RegExp('^${k.split('{}').map(RegExp.escape).join('(.*?)')}\$', dotAll: true), k)];
}();
