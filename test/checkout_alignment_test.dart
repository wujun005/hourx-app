import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/features/booking/booking_policy_panel.dart';

void main() {
  setUpAll(() async {
    for (final (family, asset) in [
      ('Inter', 'InterLatin'),
      ('Manrope', 'Manrope'),
      ('Noto Sans Arabic', 'NotoSansArabic'),
    ]) {
      await (FontLoader(
        family,
      )..addFont(rootBundle.load('assets/fonts/$asset.ttf'))).load();
    }
  });

  for (final (language, width, scale) in [
    ('en', 390.0, 1.0),
    ('en', 320.0, 1.4),
    ('ar', 320.0, 1.4),
  ]) {
    testWidgets(
      'checkout amounts, consent and action align in $language at $width',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 844);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            locale: Locale(language),
            supportedLocales: const [Locale('en'), Locale('ar')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(
                  size: Size(width, 844),
                  textScaler: TextScaler.linear(scale),
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: BookingPolicyPanel(
                    agreed: false,
                    onAgreed: (_) {},
                    subtotal: 'AED 123.00',
                    tax: 'AED 6.15',
                    total: 'AED 129.15',
                    continueLabel: 'Continue to payment',
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final rtl = language == 'ar';
        double trailing(String amount) {
          final rect = tester.getRect(find.text(amount));
          return rtl ? rect.left : rect.right;
        }

        final total = trailing('AED 129.15');
        expect(trailing('AED 123.00'), closeTo(total, .1));
        expect(trailing('AED 6.15'), closeTo(total, .1));
        expect(total, rtl ? lessThan(width / 2) : greaterThan(width / 2));

        final lead = tester.getRect(
          find.descendant(
            of: find.byType(CheckboxListTile),
            matching: find.byType(Text),
          ),
        );
        final link = tester.getRect(
          find.descendant(
            of: find.byType(TextButton),
            matching: find.byType(Text),
          ),
        );
        expect(
          rtl ? link.right : link.left,
          closeTo(rtl ? lead.right : lead.left, .1),
        );

        final button = tester.getRect(find.byType(FilledButton));
        expect(button.left, closeTo(16, .1));
        expect(button.right, closeTo(width - 16, .1));
        expect(button.height, greaterThanOrEqualTo(52));
        final action = tester.getRect(find.text('Continue to payment'));
        expect(button.contains(action.center), isTrue);
        expect(action.center.dx, closeTo(button.center.dx, .1));
      },
    );
  }
}
