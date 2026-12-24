import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_pages.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/app/translations/app_translations.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:hourx_app/features/promotions/promotion_popup.dart';

class HourxApp extends StatelessWidget {
  const HourxApp({super.key});

  @override
  Widget build(BuildContext context) {
    final locales = Get.find<LocaleController>();
    return Obx(
      () => GetMaterialApp(
        title: 'HourX',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light,
        locale: locales.locale.value,
        fallbackLocale: const Locale('en'),
        supportedLocales: LocaleController.supportedLocales,
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        translations: AppTranslations(),
        initialRoute: AppRoutes.shell,
        getPages: AppPages.pages,
        navigatorObservers: [promotionRouteObserver],
        defaultTransition: Transition.native,
        transitionDuration: const Duration(milliseconds: 240),
        popGesture: true,
        smartManagement: SmartManagement.full,
        builder: (context, child) {
          final media = MediaQuery.of(context);
          return MediaQuery(
            data: media.copyWith(
              textScaler: media.textScaler.clamp(
                minScaleFactor: 1,
                maxScaleFactor: 1.4,
              ),
            ),
            child: child ?? const SizedBox.shrink(),
          );
        },
      ),
    );
  }
}
