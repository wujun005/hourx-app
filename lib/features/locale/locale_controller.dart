import 'dart:ui';

import 'package:get/get.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';

class LocaleController extends GetxController {
  LocaleController(this._store);

  final KeyValueStore _store;
  final locale = const Locale('en').obs;

  static const storageKey = 'locale';
  static const supportedLocales = [Locale('en'), Locale('zh'), Locale('ar')];

  String get languageName => nameFor(locale.value.languageCode);

  static String nameFor(String code) => switch (code) {
    'ar' => 'العربية',
    'zh' => '中文',
    _ => 'English',
  };

  @override
  void onInit() {
    super.onInit();
    final saved = _store.readString(storageKey);
    if (supportedLocales.any((locale) => locale.languageCode == saved)) {
      locale.value = Locale(saved!);
      return;
    }
    // A first install starts in English. Device language must not override
    // an explicit choice, and switching languages never changes the account.
  }

  Future<void> toggle() {
    final index = supportedLocales.indexWhere(
      (item) => item.languageCode == locale.value.languageCode,
    );
    return setLocale(supportedLocales[(index + 1) % supportedLocales.length]);
  }

  Future<void> setLocale(Locale next) async {
    if (!supportedLocales.any(
      (item) => item.languageCode == next.languageCode,
    )) {
      return;
    }
    Get.locale = next;
    locale.value = next;
    await _store.writeString(storageKey, next.languageCode);
  }
}
