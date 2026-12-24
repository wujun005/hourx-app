import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';

enum FestivalTheme {
  christmas(
    'christmas',
    Color(0xffdceadf),
    Color(0xfffff3df),
    Color(0xfff5dedb),
  ),
  newYear('new-year', Color(0xffe0e9f6), Color(0xfffff7e5), Color(0xfff2e3bd)),
  ramadan('ramadan', Color(0xffdae8f2), Color(0xfff8f1df), Color(0xffe9dfc2)),
  eidAlFitr(
    'eid-al-fitr',
    Color(0xffd8eee6),
    Color(0xfffff6e2),
    Color(0xffe1eee3),
  ),
  eidAlAdha(
    'eid-al-adha',
    Color(0xffe0eadb),
    Color(0xfffcf3e1),
    Color(0xffe9e7cf),
  ),
  uaeNationalDay(
    'uae-national-day',
    Color(0xffdeeee3),
    Color(0xfffff4e8),
    Color(0xfff6ded6),
  ),
  diwali('diwali', Color(0xfff3dce5), Color(0xfffff0d5), Color(0xfff2deca)),
  lunarNewYear(
    'lunar-new-year',
    Color(0xfff5d9d4),
    Color(0xfffff0d3),
    Color(0xfff5ded2),
  );

  const FestivalTheme(
    this.key,
    this.headerStart,
    this.headerMiddle,
    this.headerEnd,
  );

  final String key;
  final Color headerStart, headerMiddle, headerEnd;

  String get ornamentAsset => 'assets/images/festivals/ornaments/$key.webp';

  static FestivalTheme? fromPayload(Object? data) {
    if (data is! Map || data['enabled'] != true) return null;
    return values.where((theme) => theme.key == data['theme']).firstOrNull;
  }
}

/// Presents each festival at most once during the application process.
class FestivalIntroRuntime {
  final Set<FestivalTheme> _presented = {};

  bool claim(FestivalTheme theme) => _presented.add(theme);

  bool hasPresented(FestivalTheme theme) => _presented.contains(theme);
}

/// Tints the existing safe-area, navigation and address region as one surface.
class FestivalHeaderSkin extends StatelessWidget {
  const FestivalHeaderSkin({super.key, required this.theme});

  final FestivalTheme theme;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: DecoratedBox(
      key: const ValueKey('home-festival-skin'),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.topEnd,
          colors: [theme.headerStart, theme.headerMiddle, theme.headerEnd],
        ),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [AppColors.canvas.withValues(alpha: 0), AppColors.canvas],
            stops: const [.27, 1],
          ),
        ),
      ),
    ),
  );
}

/// Integrates the transparent seasonal artwork into the existing hero photo.
class FestivalOrnament extends StatefulWidget {
  const FestivalOrnament({
    super.key,
    required this.theme,
    required this.visible,
    required this.runtime,
  });

  final FestivalTheme theme;
  final bool visible;
  final FestivalIntroRuntime runtime;

  @override
  State<FestivalOrnament> createState() => _FestivalOrnamentState();
}

class _FestivalOrnamentState extends State<FestivalOrnament>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  )..addStatusListener(_onStatus);
  bool _playing = false;

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && mounted) {
      setState(() => _playing = false);
    }
  }

  void _stop() {
    if (_playing) _motion.stop();
    _playing = false;
  }

  void _sync() {
    if (!widget.visible || !TickerMode.valuesOf(context).enabled) {
      _stop();
      return;
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      widget.runtime.claim(widget.theme);
      _stop();
      return;
    }
    if (_playing || !widget.runtime.claim(widget.theme)) return;
    _playing = true;
    _motion.forward(from: 0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant FestivalOrnament oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.theme != widget.theme) _stop();
    _sync();
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = (constraints.maxWidth * .26).clamp(64.0, 90.0);
        final ornament = Image.asset(
          widget.theme.ornamentAsset,
          key: const ValueKey('home-festival-ornament'),
          width: size,
          height: size,
          fit: BoxFit.contain,
          alignment: AlignmentDirectional.bottomEnd,
          cacheWidth: 360,
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        );
        return Stack(
          children: [
            if (_playing)
              PositionedDirectional(
                top: 0,
                bottom: 0,
                end: 0,
                width: constraints.maxWidth * .43,
                child: ClipRect(
                  child: AnimatedBuilder(
                    animation: _motion,
                    builder: (context, _) => CustomPaint(
                      key: const ValueKey('home-festival-particles'),
                      painter: _FestivalSparkles(
                        progress: _motion.value,
                        rtl: rtl,
                        snow: widget.theme == FestivalTheme.christmas,
                      ),
                    ),
                  ),
                ),
              ),
            Align(
              alignment: AlignmentDirectional.bottomEnd,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: 5, bottom: 4),
                child: Semantics(
                  label: 'home.festival.${widget.theme.key}'.tr,
                  image: true,
                  child: _playing
                      ? AnimatedBuilder(
                          key: const ValueKey('home-festival-intro'),
                          animation: _motion,
                          child: ornament,
                          builder: (context, image) {
                            final progress = _motion.value;
                            final phase = (progress / .65).clamp(0.0, 1.0);
                            final arrival = Curves.easeOutCubic.transform(
                              phase,
                            );
                            final scale =
                                .56 + .44 * Curves.easeOutBack.transform(phase);
                            return Opacity(
                              opacity: (progress / .2).clamp(0.0, 1.0),
                              child: Transform.translate(
                                offset: Offset(
                                  (rtl ? -1 : 1) * 12 * (1 - arrival),
                                  10 * (1 - arrival),
                                ),
                                child: Transform.scale(
                                  scale: scale,
                                  alignment: rtl
                                      ? Alignment.bottomLeft
                                      : Alignment.bottomRight,
                                  child: image,
                                ),
                              ),
                            );
                          },
                        )
                      : ornament,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _FestivalSparkles extends CustomPainter {
  const _FestivalSparkles({
    required this.progress,
    required this.rtl,
    required this.snow,
  });

  final double progress;
  final bool rtl, snow;

  @override
  void paint(Canvas canvas, Size size) {
    final visibility = math.sin(math.pi * progress).clamp(0.0, 1.0);
    final sweepX =
        size.width * (rtl ? 1.35 - 1.7 * progress : -.35 + 1.7 * progress);
    final sweep = Rect.fromCenter(
      center: Offset(sweepX, size.height / 2),
      width: size.width * .8,
      height: size.height,
    );
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
          colors: [
            Colors.transparent,
            const Color(0xffffdba5).withValues(alpha: visibility * .20),
            Colors.transparent,
          ],
        ).createShader(sweep),
    );
    final paint = Paint()
      ..color = (snow ? Colors.white : const Color(0xffffdfa0)).withValues(
        alpha: visibility * .88,
      )
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    for (final (x, y, radius) in [
      (.11, .06, 2.5),
      (.40, .03, 1.3),
      (.68, .15, 3.3),
      (.91, .08, 1.5),
      (.18, .36, 1.4),
      (.52, .39, 2.3),
      (.87, .50, 1.5),
      (.26, .61, 3.0),
      (.67, .72, 1.4),
    ]) {
      final center = Offset(
        size.width * (rtl ? 1 - x : x) +
            math.sin(progress * math.pi + x * 4) * 3,
        size.height * y + 20 * progress,
      );
      if (radius < 2) {
        canvas.drawCircle(center, radius, paint);
        continue;
      }
      canvas.drawLine(
        center.translate(-radius, 0),
        center.translate(radius, 0),
        paint,
      );
      canvas.drawLine(
        center.translate(0, -radius),
        center.translate(0, radius),
        paint,
      );
      if (snow) {
        canvas.drawLine(
          center.translate(-2, -2),
          center.translate(2, 2),
          paint,
        );
        canvas.drawLine(
          center.translate(-2, 2),
          center.translate(2, -2),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _FestivalSparkles oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.rtl != rtl ||
      oldDelegate.snow != snow;
}
