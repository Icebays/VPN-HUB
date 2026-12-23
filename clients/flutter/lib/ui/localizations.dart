import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoLocalizations, DefaultCupertinoLocalizations;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../i18n.dart';

/// The framework's own words (dialog buttons, the time picker, the menu
/// over selected text) in the app's language.
class AppMaterialLocalizations extends DefaultMaterialLocalizations {
  const AppMaterialLocalizations();

  static const LocalizationsDelegate<MaterialLocalizations> delegate = _Delegate();

  @override
  String get backButtonTooltip => tr('返回');
  @override
  String get closeButtonLabel => tr('關閉');
  @override
  String get closeButtonTooltip => tr('關閉');
  @override
  String get cancelButtonLabel => tr('取消');
  @override
  String get okButtonLabel => tr('確定');
  @override
  String get copyButtonLabel => tr('複製');
  @override
  String get cutButtonLabel => tr('剪下');
  @override
  String get pasteButtonLabel => tr('貼上');
  @override
  String get selectAllButtonLabel => tr('全選');
  @override
  String get timePickerDialHelpText => tr('選擇時間');
  @override
  String get timePickerInputHelpText => tr('輸入時間');
  @override
  String get timePickerHourLabel => tr('時');
  @override
  String get timePickerMinuteLabel => tr('分');
  @override
  String get anteMeridiemAbbreviation => tr('上午');
  @override
  String get postMeridiemAbbreviation => tr('下午');
}

class _Delegate extends LocalizationsDelegate<MaterialLocalizations> {
  const _Delegate();
  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<MaterialLocalizations> load(Locale locale) => SynchronousFuture(const AppMaterialLocalizations());
  @override
  bool shouldReload(_Delegate old) => false;
}

/// For every language: the app's own words, and Flutter's plain ones for
/// what never shows (its defaults only take English).
const List<LocalizationsDelegate<Object?>> appLocalizations = [
  AppMaterialLocalizations.delegate,
  _Any<CupertinoLocalizations>(DefaultCupertinoLocalizations()),
  _Any<WidgetsLocalizations>(DefaultWidgetsLocalizations()),
];

class _Any<T> extends LocalizationsDelegate<T> {
  const _Any(this.value);
  final T value;

  @override
  bool isSupported(Locale locale) => true;
  @override
  Future<T> load(Locale locale) => SynchronousFuture(value);
  @override
  bool shouldReload(_Any<T> old) => false;
}
