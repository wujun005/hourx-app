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
import 'package:hourx_app/features/auth/auth_layout.dart';
import 'package:hourx_app/features/auth/auth_phone_picker.dart';
import 'package:hourx_app/features/auth/login_page.dart';
import 'package:hourx_app/features/auth/referral.dart';
import 'package:hourx_app/features/auth/referral_field.dart';
import 'package:hourx_app/features/auth/register_page.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';

const _updatePreviews = bool.fromEnvironment('UPDATE_UI_PREVIEWS');
const _cjkFontPath = String.fromEnvironment('UI_CJK_FONT');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await (FontLoader(
      'Inter',
    )..addFont(rootBundle.load('assets/fonts/InterLatin.ttf'))).load();
    await (FontLoader(
      'Noto Sans Arabic',
    )..addFont(rootBundle.load('assets/fonts/NotoSansArabic.ttf'))).load();
    await (FontLoader(
      'Manrope',
    )..addFont(rootBundle.load('assets/fonts/Manrope.ttf'))).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    // Native devices provide CJK fonts. An optional local font lets preview
    // captures render Chinese text without adding a test-only font asset.
    if (_cjkFontPath.isNotEmpty) {
      final font = ByteData.sublistView(File(_cjkFontPath).readAsBytesSync());
      await (FontLoader('PingFang SC')..addFont(Future.value(font))).load();
    }
  });

  tearDown(Get.reset);

  final referral = find.descendant(
    of: find.byType(ReferralField),
    matching: find.byType(TextField),
  );

  testWidgets(
    'a referral stays visible across OTP modes but not password login',
    (tester) async {
      await _pumpAuth(tester, 'login', 'en', const Size(390, 844));
      final login = Get.find<LoginController>();
      final draft = ReferralDraft.current;
      expect(referral, findsNothing);
      await tester.tap(find.text('auth.referralLabel'.tr));
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
      await tester.enterText(referral, 'Event-20');
      login.useEmail();
      await tester.pumpAndSettle();
      expect(draft.code, 'EVENT-20');
      expect(referral, findsOneWidget);
      login.usePassword();
      await tester.pumpAndSettle();
      expect(find.byType(ReferralField), findsNothing);
      login.usePhone();
      await tester.pumpAndSettle();
      expect(referral, findsOneWidget);
      expect(draft.code, 'EVENT-20');
      await tester.tap(find.byTooltip('auth.clearReferral'.tr));
      await tester.pumpAndSettle();
      expect(referral, findsNothing);
      expect(draft.input.text, isEmpty);
      expect(draft.validate(), isTrue);
    },
  );

  testWidgets(
    'a referral link arriving during OTP entry does not steal focus',
    (tester) async {
      await _pumpAuth(tester, 'login', 'en', const Size(390, 844));
      await tester.enterText(find.byType(TextField).last, '123456');
      final focus = FocusManager.instance.primaryFocus;
      ReferralDraft.current.input.text = 'DUBAI';
      await tester.pumpAndSettle();
      expect(referral, findsOneWidget);
      expect(FocusManager.instance.primaryFocus, focus);
      expect(Get.find<LoginController>().codeController.text, '123456');
    },
  );

  for (final page in ['login', 'register']) {
    testWidgets('$page validates referrals before creating an account', (
      tester,
    ) async {
      ReferralDraft.current.input.text = 'DUBAI';
      await _pumpAuth(tester, page, 'zh', const Size(390, 844));
      expect(referral, findsOneWidget);
      expect(find.text('auth.referralNote'.tr), findsOneWidget);
      await tester.enterText(referral, 'invalid value');
      if (page == 'login') {
        final login = Get.find<LoginController>();
        login.accountController.text = '0501234567';
        login.codeController.text = '123456';
        await login.submitCode();
        expect(login.submitting.value, isFalse);
      } else {
        final register = Get.find<RegisterController>();
        register.emailController.text = 'hello@example.com';
        register.phoneController.text = '0501234567';
        register.passwordController.text = 'abc123';
        register.codeController.text = '123456';
        await register.submit();
        expect(register.submitting.value, isFalse);
      }
      await tester.pumpAndSettle();
      expect(find.text('auth.invalidReferral'.tr), findsOneWidget);
      await tester.enterText(referral, 'https://www.hourxhome.com/?ref=staff7');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(find.text('auth.invalidReferral'.tr), findsNothing);
      expect(ReferralDraft.current.input.text, 'STAFF7');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'country picker searches translated names and separates shared codes',
    (tester) async {
      await _pumpAuth(tester, 'login', 'en', const Size(320, 568));
      await tester.tap(find.byType(AuthPhoneRegionPicker));
      await tester.pumpAndSettle();
      final search = find.byKey(const Key('auth-phone-region-search'));
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      await tester.enterText(search, '巴基斯坦');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('auth-phone-region-PK')), findsOneWidget);
      await tester.enterText(search, '+1');
      await tester.pumpAndSettle();
      final list = find.descendant(
        of: find.byType(ListView).last,
        matching: find.byType(Scrollable),
      );
      final canada = find.byKey(const Key('auth-phone-region-CA'));
      await tester.scrollUntilVisible(canada, 130, scrollable: list);
      expect(canada, findsOneWidget);
      final unitedStates = find.byKey(const Key('auth-phone-region-US'));
      await tester.scrollUntilVisible(unitedStates, 130, scrollable: list);
      await tester.tap(unitedStates);
      await tester.pumpAndSettle();
      expect(find.text('+1'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final locale in ['en', 'zh', 'ar']) {
    testWidgets('expanded referral fits a narrow $locale screen and keyboard', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _pumpAuth(tester, 'register', locale, const Size(320, 568));
      final add = find.text('auth.referralLabel'.tr);
      await tester.ensureVisible(add);
      await tester.tap(add);
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      await tester.pumpAndSettle();
      await tester.ensureVisible(referral);
      await tester.pumpAndSettle();
      expect(referral.hitTestable(), findsOneWidget);
      expect(
        find.byTooltip('auth.clearReferral'.tr).hitTestable(),
        findsOneWidget,
      );
      expect(tester.getBottomRight(referral).dy, lessThanOrEqualTo(328));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'phone picker aligns selected and unselected codes in $locale',
      (tester) async {
        await _pumpAuth(tester, 'login', locale, const Size(320, 568));
        await tester.tap(find.byType(AuthPhoneRegionPicker));
        await tester.pumpAndSettle();
        double edge(Finder target, {bool trailing = false}) {
          final rect = tester.getRect(target);
          return (locale == 'ar') != trailing ? rect.right : rect.left;
        }

        final search = find.byKey(const Key('auth-phone-region-search'));
        expect(
          edge(find.text('auth.phoneRegion'.tr)),
          closeTo(edge(search), .01),
        );
        Finder code(String iso, String value) => find.descendant(
          of: find.byKey(Key('auth-phone-region-$iso')),
          matching: find.text(value),
        );
        expect(
          edge(code('AE', '+971'), trailing: true),
          closeTo(edge(code('EG', '+20'), trailing: true), .01),
        );
        expect(tester.takeException(), isNull);
      },
    );
    for (final scale in [1.0, 1.6]) {
      testWidgets('OTP actions fit a narrow $locale screen at $scale', (
        tester,
      ) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await _pumpAuth(tester, 'login', locale, const Size(320, 568));
        final row = find.byType(AuthCodeRow);
        final input = tester.getRect(
          find.descendant(of: row, matching: find.byType(TextField)),
        );
        final action = tester.getRect(
          find.descendant(of: row, matching: find.byType(OutlinedButton)),
        );
        if (scale == 1) {
          expect(action.top, closeTo(input.top, .01));
          expect(action.bottom, closeTo(input.bottom, .01));
        } else {
          expect(action.left, closeTo(input.left, .01));
          expect(action.right, closeTo(input.right, .01));
          expect(action.top, greaterThan(input.bottom));
        }
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets(
    'country search preserves focus on a short screen with large text',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _pumpAuth(tester, 'login', 'en', const Size(320, 480));
      await tester.ensureVisible(find.byType(AuthPhoneRegionPicker));
      await tester.tap(find.byType(AuthPhoneRegionPicker));
      await tester.pumpAndSettle();
      final search = find.byKey(const Key('auth-phone-region-search'));
      await tester.enterText(search, 'egypt');
      tester.view.viewInsets = const FakeViewPadding(bottom: 250);
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue);
      expect(
        find.byKey(const Key('auth-phone-region-EG')).hitTestable(),
        findsOneWidget,
      );
      expect(find.byTooltip('Close').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final page in ['login', 'register']) {
    for (final locale in ['en', 'zh']) {
      for (final width in [390.0, 320.0]) {
        testWidgets('$page in $locale fits a $width wide screen', (
          tester,
        ) async {
          final key = await _pumpAuth(tester, page, locale, Size(width, 844));
          expect(tester.takeException(), isNull);

          if (_updatePreviews && width == 390) {
            await _capture(tester, key, page, locale);
          }
        });
      }

      testWidgets('$page in $locale remains usable with the keyboard open', (
        tester,
      ) async {
        await _pumpAuth(tester, page, locale, const Size(320, 568));
        final field = find.byType(TextField).last;
        await tester.ensureVisible(field);
        await tester.tap(field);
        tester.view.viewInsets = const FakeViewPadding(bottom: 240);
        await tester.pumpAndSettle();
        await tester.ensureVisible(field);
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(tester.getBottomRight(field).dy, lessThanOrEqualTo(328));
      });
    }
  }
}

Future<GlobalKey> _pumpAuth(
  WidgetTester tester,
  String page,
  String locale,
  Size size,
) async {
  Get.testMode = true;
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetViewInsets);

  // Only UI controllers are registered, so these checks cannot call an API.
  Get.put(LocaleController(MemoryStore({LocaleController.storageKey: locale})));
  Get.put(LoginController());
  Get.put(RegisterController());
  final key = GlobalKey();
  await tester.pumpWidget(
    GetMaterialApp(
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      locale: Locale(locale),
      translations: AppTranslations(),
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('zh'), Locale('ar')],
      home: RepaintBoundary(
        key: key,
        child: page == 'login' ? const LoginPage() : const RegisterPage(),
      ),
    ),
  );
  await tester.runAsync(
    () => precacheImage(
      const AssetImage('assets/images/living-room.jpg'),
      key.currentContext!,
    ),
  );
  await tester.pumpAndSettle();
  return key;
}

Future<void> _capture(
  WidgetTester tester,
  GlobalKey key,
  String page,
  String locale,
) async {
  final boundary =
      key.currentContext!.findRenderObject() as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    final directory = Directory('output/ui-preview')
      ..createSync(recursive: true);
    final suffix = locale == 'en' ? '' : '-zh';
    File('${directory.path}/$page$suffix.png')
        .writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}
