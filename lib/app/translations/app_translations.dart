import 'package:get/get.dart';
import 'package:hourx_app/app/translations/en.dart';
import 'package:hourx_app/app/translations/ar.dart';
import 'package:hourx_app/app/translations/zh.dart';

class AppTranslations extends Translations {
  @override
  Map<String, Map<String, String>> get keys => const {
    'en': en,
    'zh': zh,
    'ar': ar,
  };
}
