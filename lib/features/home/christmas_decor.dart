import 'dart:math' as math;
import 'dart:ui' show ClipOp;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Decorations never own the input or accessibility target under them.
class _Art extends StatelessWidget {
  const _Art(this.name, {required this.width, this.mirror = false});

  final String name;
  final double width;
  final bool mirror;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Image.asset(
      'assets/images/festivals/christmas/$name.webp',
      key: ValueKey('home-christmas-$name'),
      width: width,
      fit: BoxFit.contain,
      matchTextDirection: mirror,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    ),
  );
}

class ChristmasLogoHat extends StatelessWidget {
  const ChristmasLogoHat({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    clipBehavior: Clip.none,
    children: [
      child,
      // The HourX roof keeps its original orientation in all languages.
      const Positioned(right: -2, top: -11, child: _Art('hat', width: 34)),
    ],
  );
}

class ChristmasHeaderPine extends StatelessWidget {
  const ChristmasHeaderPine({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      child,
      PositionedDirectional(
        end: -6,
        top: -8,
        child: _Art(
          'pine',
          width: math.min(121.0, MediaQuery.sizeOf(context).width * .31),
          mirror: true,
        ),
      ),
    ],
  );
}

/// Give the unmodified title first claim on the entire available width.
/// Only the spare space is decorated. The art never sets the row height.
class ChristmasTitleDecor extends StatelessWidget {
  const ChristmasTitleDecor({
    super.key,
    required this.packages,
    required this.child,
  });

  final bool packages;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (!constraints.hasBoundedWidth) return child;
      return Row(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth),
            child: child,
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, space) {
                final width = math.min(
                  packages ? 51.0 : 153.0,
                  space.maxWidth - 12,
                );
                if (width < (packages ? 30 : 60)) {
                  return const SizedBox.shrink();
                }
                return SizedBox(
                  height: 0,
                  child: OverflowBox(
                    alignment: AlignmentDirectional(packages ? .4 : 1, 0),
                    minWidth: width,
                    maxWidth: width,
                    minHeight: 0,
                    maxHeight: 51,
                    child: _Art(
                      packages ? 'burst' : 'deer',
                      width: width,
                      mirror: !packages,
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      );
    },
  );
}

/// Local to the photo banner; active is supplied by the home tab and route.
class ChristmasBannerEffects extends StatefulWidget {
  const ChristmasBannerEffects({super.key, required this.active});

  final bool active;

  @override
  State<ChristmasBannerEffects> createState() => _ChristmasBannerEffectsState();
}

class _ChristmasBannerEffectsState extends State<ChristmasBannerEffects>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(minutes: 1),
  );
  ScrollPosition? _scroll;
  bool _visible = false;
  bool _canAnimate = false;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _canAnimate =
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    final scroll = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    if (_scroll != scroll) {
      _scroll?.removeListener(_checkVisibility);
      _scroll = scroll?..addListener(_checkVisibility);
    }
    _checkVisibility();
    _sync();
  }

  @override
  void didUpdateWidget(ChristmasBannerEffects oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) => _sync();

  void _checkVisibility() {
    if (_checking) return;
    _checking = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checking = false;
      if (!mounted) return;
      final box = context.findRenderObject();
      if (box is! RenderBox || !box.hasSize || !box.attached) return;
      final viewport = RenderAbstractViewport.maybeOf(box);
      _visible =
          viewport == null ||
          viewport.paintBounds.overlaps(
            box.localToGlobal(Offset.zero, ancestor: viewport) & box.size,
          );
      _sync();
    });
  }

  void _sync() {
    final state = WidgetsBinding.instance.lifecycleState;
    final playing =
        widget.active &&
        _visible &&
        _canAnimate &&
        (state == null || state == AppLifecycleState.resumed);
    if (playing == _motion.isAnimating) return;
    if (playing) {
      _motion.repeat();
    } else {
      _motion.stop();
    }
  }

  @override
  void dispose() {
    _scroll?.removeListener(_checkVisibility);
    WidgetsBinding.instance.removeObserver(this);
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          key: const ValueKey('home-christmas-weather'),
          painter: _SnowPainter(_motion, Directionality.of(context)),
          size: Size.infinite,
        ),
      ),
    ),
  );
}

// Reuse the same six branches in the greeting and on the banner. A soft dark
// edge keeps the fine white strokes visible even over bright interiors.
final _flake = _snowflake();
final _flakeEdge = Paint()
  ..style = PaintingStyle.stroke
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round
  ..strokeWidth = 2.25
  ..color = const Color(0x3206182B);
final _flakeWhite = Paint()
  ..style = PaintingStyle.stroke
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round
  ..strokeWidth = 1.15
  ..color = const Color(0xE8FFFCF7);

Path _snowflake() {
  final path = Path();
  for (var i = 0; i < 6; i++) {
    final x = math.sin(i * math.pi / 3);
    final y = math.cos(i * math.pi / 3);
    path
      ..moveTo(0, 0)
      ..lineTo(8 * x, 8 * y)
      ..moveTo(6 * x + 2 * y, 6 * y - 2 * x)
      ..lineTo(4 * x, 4 * y)
      ..lineTo(6 * x - 2 * y, 6 * y + 2 * x);
  }
  return path;
}

void drawChristmasSnowflake(Canvas canvas, Offset center, double radius) {
  canvas
    ..save()
    ..translate(center.dx, center.dy)
    ..scale(radius / 8)
    ..drawPath(_flake, _flakeEdge)
    ..drawPath(_flake, _flakeWhite)
    ..restore();
}

/// A single repaint-only animation for all flakes and stars. Each track loops
/// an integer number of times a minute to avoid a jump on controller wrap.
class _SnowPainter extends CustomPainter {
  _SnowPainter(this.motion, this.direction) : super(repaint: motion);

  final Animation<double> motion;
  final TextDirection direction;
  static const _dust = [
    (.935, .21),
    (.60, .78),
    (.25, .06),
    (.34, .96),
    (.43, .04),
    (.48, .24),
    (.51, .90),
    (.54, .11),
    (.69, .34),
    (.81, .70),
    (.91, .07),
    (.95, .82),
    (.59, .37),
    (.65, .90),
    (.67, .26),
    (.73, .51),
    (.79, .13),
    (.84, .85),
    (.925, .63),
    (.97, .38),
  ];
  // Horizontal fraction, phase, radius, start height and falls per minute.
  // Nearby pairs share a speed and stay roughly half a cycle apart. Only
  // the outer tracks fall the full height, clear of the central portrait.
  static const _flakes = [
    (.620, .20, 10.5, 0.0, 6),
    (.644, .70, 9.0, 0.0, 6),
    (.735, .14, 9.0, .45, 8),
    (.754, .59, 10.0, .45, 8),
    (.849, .245, 9.5, .45, 7),
    (.945, .16, 10.0, 0.0, 5),
    (.953, .66, 9.0, 0.0, 5),
  ];
  static const _stars = [
    (.02, .59, 6.0),
    (.43, .09, 8.0),
    (.49, .73, 11.0),
    (.94, .085, 9.0),
    (.79, .86, 8.0),
    (.96, .62, 10.0),
  ];
  static final _star = Path()
    ..moveTo(0, -1)
    ..quadraticBezierTo(.09, -.08, 1, 0)
    ..quadraticBezierTo(.09, .08, 0, 1)
    ..quadraticBezierTo(-.09, .08, -1, 0)
    ..quadraticBezierTo(-.09, -.08, 0, -1);

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    if (direction == TextDirection.rtl) {
      canvas.translate(w, 0);
      canvas.scale(-1, 1);
    }
    // Keep the title, price, button and central upper portrait clear.
    canvas.clipRect(
      Rect.fromLTRB(11, 9, w * .38, h - 9),
      clipOp: ClipOp.difference,
    );
    canvas.clipRect(
      Rect.fromLTRB(w * .38, h * .13, w * .57, h * .70),
      clipOp: ClipOp.difference,
    );
    canvas.clipRect(
      Rect.fromLTRB(w * .69, h * .1, w * .90, h * .43),
      clipOp: ClipOp.difference,
    );
    final paint = Paint();
    final phase = motion.value;
    for (final (i, dot) in _dust.indexed) {
      final t = (dot.$2 + .04 + phase * (8 - i % 4)) % 1;
      final x = w * dot.$1 + 2 * math.sin(2 * math.pi * t);
      final y = (h + 16) * t - 8;
      canvas.drawCircle(
        Offset(x, y),
        i.isEven ? 1.5 : 2.2,
        paint..color = const Color(0xB3FFFFFF),
      );
    }
    for (final (left, start, radius, top, speed) in _flakes) {
      final t = (start + phase * speed) % 1;
      final x = w * left + 3 * math.sin(2 * math.pi * t);
      final from = top == 0 ? -12.0 : h * top;
      final y = from + (h + 12 - from) * t;
      // Flakes starting inside the card grow into view below the portrait.
      final scale = top == 0 ? 1.0 : math.min(1.0, t * 8);
      drawChristmasSnowflake(canvas, Offset(x, y), radius * scale);
    }
    for (final (i, star) in _stars.indexed) {
      final pulse =
          .5 + .5 * math.sin(2 * math.pi * (phase * (14 + 2 * i) + .17 * i));
      final radius = star.$3 * (.32 + .23 * pulse);
      canvas.save();
      canvas.translate(w * star.$1, h * star.$2);
      canvas.scale(radius);
      canvas.drawCircle(
        Offset.zero,
        1,
        paint..color = Color.fromRGBO(255, 185, 85, .12 * pulse),
      );
      canvas.drawPath(
        _star,
        paint..color = Color.fromRGBO(255, 228, 147, .25 + .75 * pulse),
      );
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SnowPainter oldDelegate) =>
      oldDelegate.direction != direction || oldDelegate.motion != motion;
}
