import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/app/translations/app_translations.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';
import 'package:hourx_app/features/auth/login_page.dart';
import 'package:hourx_app/features/auth/register_page.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => Get.testMode = true);
  tearDown(Get.reset);

  setUpAll(() async {
    await (FontLoader(
      'Manrope',
    )..addFont(rootBundle.load('assets/fonts/Manrope.ttf'))).load();
    await (FontLoader(
      'Noto Sans Arabic',
    )..addFont(rootBundle.load('assets/fonts/NotoSansArabic.ttf'))).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  test(
    'Arabic covers every interface key and preserves replacement tokens',
    () {
      final maps = AppTranslations().keys;
      expect(maps['ar']!.keys.toSet(), maps['en']!.keys.toSet());
      final tokens = RegExp(r'@[A-Za-z]\w*|\{\w+\}');
      for (final entry in maps['en']!.entries) {
        final arabic = maps['ar']![entry.key]!;
        expect(arabic.trim(), isNotEmpty, reason: entry.key);
        expect(
          tokens.allMatches(arabic).map((match) => match.group(0)).toSet(),
          tokens.allMatches(entry.value).map((match) => match.group(0)).toSet(),
          reason: entry.key,
        );
      }
    },
  );

  test(
    'English is the first-install default and Arabic choice persists',
    () async {
      final store = MemoryStore();
      var controller = Get.put(LocaleController(store));
      expect(controller.locale.value.languageCode, 'en');
      await controller.setLocale(const Locale('ar'));
      expect(controller.languageName, 'العربية');
      expect(store.readString(LocaleController.storageKey), 'ar');
      Get.delete<LocaleController>(force: true);
      controller = Get.put(LocaleController(store));
      expect(controller.locale.value.languageCode, 'ar');
      await controller.setLocale(const Locale('fr'));
      expect(controller.locale.value.languageCode, 'ar');
    },
  );

  testWidgets(
    'explicit language picker switches direction and preserves choice',
    (tester) async {
      final store = MemoryStore();
      final locale = Get.put(LocaleController(store));
      await tester.pumpWidget(
        Obx(
          () => _app(
            locale: locale.locale.value,
            home: Scaffold(
              body: Column(
                children: [const LocalePicker(), Text('nav.home'.tr)],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(LocalePicker));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('locale-en')), findsOneWidget);
      expect(find.byKey(const ValueKey('locale-zh')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('locale-ar')));
      await tester.pumpAndSettle();
      expect(find.text('الرئيسية'), findsOneWidget);
      expect(
        Directionality.of(tester.element(find.byType(Scaffold))),
        TextDirection.rtl,
      );
      expect(store.readString(LocaleController.storageKey), 'ar');

      await tester.tap(find.byType(LocalePicker));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('locale-en')));
      await tester.pumpAndSettle();
      expect(
        Directionality.of(tester.element(find.byType(Scaffold))),
        TextDirection.ltr,
      );
      expect(find.text('Home'), findsOneWidget);
    },
  );

  for (final width in [320.0, 390.0]) {
    for (final registration in [false, true]) {
      testWidgets(
        'Arabic ${registration ? 'registration' : 'login'} fits $width',
        (tester) async {
          tester.view.physicalSize = Size(width, 844);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          Get.put(
            LocaleController(MemoryStore({LocaleController.storageKey: 'ar'})),
          );
          Get.put(LoginController());
          Get.put(RegisterController());
          final previewKey = GlobalKey();
          await tester.pumpWidget(
            _app(
              locale: const Locale('ar'),
              home: RepaintBoundary(
                key: previewKey,
                child: registration ? const RegisterPage() : const LoginPage(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            Directionality.of(tester.element(find.byType(Scaffold))),
            TextDirection.rtl,
          );
          expect(find.text('العربية'), findsOneWidget);
          expect(tester.takeException(), isNull);
          if (const bool.fromEnvironment('UPDATE_UI_PREVIEWS')) {
            await _capture(
              tester,
              previewKey,
              registration ? 'register' : 'login',
              width,
            );
          }
        },
      );
    }
  }
}

Widget _app({required Locale locale, required Widget home}) => GetMaterialApp(
  theme: AppTheme.light,
  locale: locale,
  fallbackLocale: const Locale('en'),
  supportedLocales: LocaleController.supportedLocales,
  localizationsDelegates: const [
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  translations: AppTranslations(),
  home: home,
);

Future<void> _capture(
  WidgetTester tester,
  GlobalKey key,
  String page,
  double width,
) async {
  await tester.runAsync(
    () => precacheImage(
      const AssetImage('assets/images/living-room.jpg'),
      key.currentContext!,
    ),
  );
  await tester.pumpAndSettle();
  final boundary =
      key.currentContext!.findRenderObject() as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final directory = Directory('output/ui-preview')
      ..createSync(recursive: true);
    final suffix = width == 320 ? '-320' : '';
    File('${directory.path}/$page-ar$suffix.png')
        .writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}
