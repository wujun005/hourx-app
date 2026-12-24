import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hourx_app/features/home/christmas_decor.dart';

void main() {
  testWidgets('title art uses spare width only and preserves title height', (
    tester,
  ) async {
    const title = SizedBox(width: 165, height: 26, key: ValueKey('title'));
    final label = find.byKey(const ValueKey('title'));
    for (final direction in TextDirection.values) {
      for (final packages in [true, false]) {
        final art = find.byKey(
          ValueKey('home-christmas-${packages ? "burst" : "deer"}'),
        );
        Future<void> show(double width) => tester.pumpWidget(
          Directionality(
            textDirection: direction,
            child: Center(
              child: SizedBox(
                width: width,
                child: ChristmasTitleDecor(packages: packages, child: title),
              ),
            ),
          ),
        );
        await show(350);
        expect(art, findsOneWidget);
        final bounds = tester.getRect(find.byType(ChristmasTitleDecor));
        expect(bounds.height, 26);
        expect(tester.getRect(label).overlaps(tester.getRect(art)), isFalse);
        expect(
          tester.getRect(label).center.dx < tester.getRect(art).center.dx,
          direction == TextDirection.ltr,
        );
        await show(180);
        expect(art, findsNothing);
        expect(tester.getSize(label), const Size(165, 26));
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets('hat, pine and weather leave the underlying targets tappable', (
    tester,
  ) async {
    var taps = 0;
    final content = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => taps++,
      child: const SizedBox(width: 51, height: 44),
    );
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(390, 844)),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: ChristmasHeaderPine(
              child: Stack(
                children: [
                  ChristmasLogoHat(child: content),
                  const Positioned.fill(
                    child: ChristmasBannerEffects(active: false),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    expect(
      tester.getSize(find.byType(ChristmasHeaderPine)),
      const Size(51, 44),
    );
    await tester.tapAt(
      tester.getTopRight(find.byType(ChristmasLogoHat)) + const Offset(-10, 5),
    );
    expect(taps, 1);
  });

  testWidgets('large banner flakes stay clear of copy on narrow phones', (
    tester,
  ) async {
    const size = Size(288, 160);
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: MediaQueryData(),
          child: ChristmasBannerEffects(active: false),
        ),
      ),
    );
    final canvas = TestRecordingCanvas();
    final weather = find.byKey(const ValueKey('home-christmas-weather'));
    tester.widget<CustomPaint>(weather).painter!.paint(canvas, size);
    var left = 0.0, top = 0.0, scale = 1.0;
    var dots = 0;
    final centers = <double>{};
    for (final record in canvas.invocations) {
      final call = record.invocation;
      final args = call.positionalArguments;
      if (call.memberName == #translate) {
        left = args.first as double;
        top = args.last as double;
      }
      if (call.memberName == #drawCircle && (args[1] as double) > 1) dots++;
      if (call.memberName == #scale) scale = args.first as double;
      if (call.memberName != #drawPath ||
          (args[1] as Paint).style != PaintingStyle.stroke) {
        continue;
      }
      final bounds = (args.first as Path).getBounds();
      expect(bounds.height * scale, inInclusiveRange(18, 21));
      expect(left + bounds.left * scale, greaterThan(size.width * .57));
      expect(left + bounds.right * scale, lessThan(size.width));
      expect(top + bounds.top * scale, greaterThan(0));
      expect(top + bounds.bottom * scale, lessThan(size.height));
      centers.add(left);
    }
    expect(centers, hasLength(7));
    expect(dots, 20);
  });

  testWidgets(
    'banner animation pauses offscreen, in background and on request',
    (tester) async {
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      Future<void> show({
        bool active = true,
        bool reduced = false,
        bool ticking = true,
      }) => tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.rtl,
          child: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: TickerMode(
              enabled: ticking,
              child: SingleChildScrollView(
                controller: scroll,
                child: Column(
                  children: [
                    SizedBox(
                      height: 180,
                      child: ChristmasBannerEffects(active: active),
                    ),
                    const SizedBox(height: 1300),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      bool playing() => tester.binding.transientCallbackCount != 0;
      await show();
      await tester.pump(const Duration(milliseconds: 100));
      expect(playing(), isTrue);
      scroll.jumpTo(250);
      await tester.pump();
      expect(playing(), isFalse);
      scroll.jumpTo(0);
      await tester.pump();
      expect(playing(), isTrue);
      await show(active: false);
      expect(playing(), isFalse);
      await show(reduced: true);
      expect(playing(), isFalse);
      await show(ticking: false);
      expect(playing(), isFalse);
      await show();
      expect(playing(), isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(playing(), isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(playing(), isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(playing(), isFalse);
      expect(tester.takeException(), isNull);
    },
  );
}
