import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/features/home/christmas_decor.dart';
import 'package:hourx_app/features/home/festival_banner.dart';

const _portrait = AssetImage('assets/images/festivals/christmas/intro.webp');
const _landscape = AssetImage('assets/images/festivals/christmas/wide.webp');

/// Owns the short Christmas greeting for the whole shell, including its bottom
/// navigation. Pointer events still reach the page while the greeting fades.
class ChristmasIntroHost extends StatefulWidget {
  const ChristmasIntroHost({
    super.key,
    required this.enabled,
    required this.visible,
    required this.ready,
    required this.builder,
  });

  final bool enabled, visible, ready;
  final Widget Function(bool suspendPromotion) builder;

  @override
  State<ChristmasIntroHost> createState() => _ChristmasIntroHostState();
}

class _ChristmasIntroHostState extends State<ChristmasIntroHost>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..addStatusListener(_onStatus);
  bool _waiting = false;
  bool _playing = false;
  bool _interacted = false;
  bool _gateExpired = false;
  Timer? _gateTimer;
  int _attempt = 0;

  bool get _pending => _waiting || _playing;
  bool get _initialDelay => !widget.ready && !_interacted && !_gateExpired;
  FestivalIntroRuntime get _runtime => Get.find<FestivalIntroRuntime>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && mounted) {
      setState(_stop);
    }
  }

  void _stop() {
    if (!_pending) return;
    _attempt++;
    if (_playing) _motion.stop();
    _playing = false;
    _waiting = false;
  }

  bool get _canShow {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    return widget.enabled &&
        widget.visible &&
        (lifecycle == null || lifecycle == AppLifecycleState.resumed) &&
        TickerMode.valuesOf(context).enabled;
  }

  ImageProvider<Object> get _artwork =>
      MediaQuery.orientationOf(context) == Orientation.landscape
      ? _landscape
      : _portrait;

  BoxFit get _artworkFit {
    final ratio = MediaQuery.sizeOf(context).aspectRatio;
    final landscape = ratio > 1;
    final fitsCover = landscape
        ? ratio >= 1.4 && ratio <= 2
        : ratio >= .40 && ratio <= .55;
    return fitsCover ? BoxFit.cover : BoxFit.contain;
  }

  void _syncGate() {
    if (!_initialDelay) {
      _gateTimer?.cancel();
      _gateTimer = null;
      return;
    }
    if (!widget.visible || _gateTimer != null) return;
    _gateTimer = Timer(const Duration(milliseconds: 1500), () {
      _gateTimer = null;
      if (!mounted || !_initialDelay) return;
      // A late configuration may still update the storefront, but it should
      // not surprise a customer with a welcome screen after the first visit.
      setState(() => _gateExpired = true);
    });
  }

  void _sync() {
    _syncGate();
    if (!_canShow) {
      _stop();
      return;
    }
    if (_interacted ||
        _gateExpired ||
        MediaQuery.disableAnimationsOf(context)) {
      _runtime.claim(FestivalTheme.christmas);
      _stop();
      return;
    }
    if (_pending || _runtime.hasPresented(FestivalTheme.christmas)) return;
    _waiting = true;
    unawaited(_prepare(++_attempt, _artwork));
  }

  Future<void> _prepare(int attempt, ImageProvider<Object> artwork) async {
    var failed = false;
    // Start decoding before the fade. A slow image decoder never delays the
    // greeting (or the original storefront) by more than this small allowance.
    await precacheImage(
      artwork,
      context,
      onError: (_, _) => failed = true,
    ).timeout(const Duration(milliseconds: 120), onTimeout: () {});
    if (!mounted || _attempt != attempt || !_waiting) return;
    if (!_canShow || _interacted) {
      setState(_stop);
      return;
    }
    final first = _runtime.claim(FestivalTheme.christmas);
    if (failed || !first) {
      setState(_stop);
      return;
    }
    setState(() {
      _waiting = false;
      _playing = true;
      _motion.forward(from: 0);
    });
  }

  void _dismiss() {
    if (!widget.visible) return;
    final releaseGate = _initialDelay;
    _interacted = true;
    _syncGate();
    if (_pending) {
      _runtime.claim(FestivalTheme.christmas);
      setState(_stop);
    } else if (releaseGate) {
      setState(() {});
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant ChristmasIntroHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (mounted) setState(_sync);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _gateTimer?.cancel();
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (_) => _dismiss(),
    onPointerSignal: (_) => _dismiss(),
    onPointerPanZoomStart: (_) => _dismiss(),
    child: Stack(
      fit: StackFit.expand,
      children: [
        widget.builder(_pending || _initialDelay),
        if (_playing)
          Positioned.fill(
            child: IgnorePointer(
              child: Semantics(
                image: true,
                liveRegion: true,
                label: 'home.festival.christmas'.tr,
                child: ExcludeSemantics(
                  child: RepaintBoundary(
                    child: _ChristmasGreeting(
                      motion: _motion,
                      artwork: _artwork,
                      fit: _artworkFit,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class _ChristmasGreeting extends StatelessWidget {
  const _ChristmasGreeting({
    required this.motion,
    required this.artwork,
    required this.fit,
  });

  final Animation<double> motion;
  final ImageProvider<Object> artwork;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: motion,
    child: Image(
      key: const ValueKey('home-christmas-intro-art'),
      image: artwork,
      width: double.infinity,
      height: double.infinity,
      fit: fit,
      alignment: Alignment.center,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    ),
    builder: (context, image) {
      final progress = motion.value;
      final fadeIn = (progress / .12).clamp(0.0, 1.0);
      final fadeOut = ((1 - progress) / .27).clamp(0.0, 1.0);
      return Opacity(
        key: const ValueKey('home-christmas-intro'),
        opacity: math.min(fadeIn, fadeOut),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (fit == BoxFit.contain)
              const ColoredBox(
                key: ValueKey('home-christmas-intro-letterbox'),
                color: Color(0xff08182b),
              ),
            image!,
            CustomPaint(
              key: const ValueKey('home-christmas-intro-weather'),
              painter: _GreetingWeather(progress),
            ),
          ],
        ),
      );
    },
  );
}

class _GreetingWeather extends CustomPainter {
  const _GreetingWeather(this.progress);

  final double progress;

  // Keep the larger crystals around the edges of the greeting artwork.
  static const _flakes = [
    (.075, .207),
    (.945, .255),
    (.94, .55),
    (.21, .82),
    (.095, .43),
    (.93, .775),
    (.235, .235),
    (.44, .06),
    (.73, .055),
    (.955, .36),
    (.14, .551),
    (.064, .68),
    (.763, .859),
    (.425, .905),
  ];
  static const _dots = [
    (.12, .28),
    (.26, .17),
    (.37, .07),
    (.63, .08),
    (.88, .32),
    (.95, .21),
    (.06, .49),
    (.18, .57),
    (.93, .63),
    (.11, .78),
    (.29, .85),
    (.71, .89),
    (.04, .95),
    (.53, .965),
    (.77, .16),
    (.04, .33),
    (.89, .72),
    (.54, .81),
    (.29, .33),
    (.92, .915),
    (.12, .14),
    (.65, .51),
    (.27, .935),
    (.975, .415),
    (.34, .86),
    (.15, .02),
    (.82, .43),
    (.37, .50),
    (.045, .58),
    (.82, .94),
    (.75, .26),
    (.28, .08),
  ];

  Offset _position(Size size, (double, double) track, int index) {
    final (x, y) = track;
    // Landscape lettering occupies the right half of the illustration.
    final overText =
        size.width > size.height && x > .55 && x < .93 && y > .11 && y < .72;
    return Offset(
      size.width * (overText ? x - .5 : x) + math.sin(progress * 2 + index) * 4,
      size.height * (y + (.016 + index % 4 * .004) * progress),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    for (final (index, track) in _flakes.indexed) {
      drawChristmasSnowflake(
        canvas,
        _position(size, track, index),
        index.isEven ? 9 : 10,
      );
    }
    final snow = Paint();
    for (final (index, track) in _dots.indexed) {
      snow.color = Colors.white.withValues(alpha: .45 + (index % 3) * .16);
      canvas.drawCircle(
        _position(size, track, index),
        1.5 + index % 3 * .45,
        snow,
      );
    }
    final gold = Paint();
    for (final (index, (x, y, radius)) in const [
      (.11, .32, 4.0),
      (.84, .39, 5.5),
      (.08, .67, 4.7),
      (.54, .12, 2.7),
      (.91, .19, 3.2),
      (.73, .61, 4.0),
    ].indexed) {
      final brightness =
          .40 + .54 * math.sin(progress * math.pi * 2 + index).abs();
      gold.color = const Color(0xffffdfa0).withValues(alpha: brightness);
      final center = Offset(size.width * x, size.height * y);
      final inset = radius * .25;
      final star = Path()
        ..moveTo(center.dx, center.dy - radius)
        ..lineTo(center.dx + inset, center.dy - inset)
        ..lineTo(center.dx + radius, center.dy)
        ..lineTo(center.dx + inset, center.dy + inset)
        ..lineTo(center.dx, center.dy + radius)
        ..lineTo(center.dx - inset, center.dy + inset)
        ..lineTo(center.dx - radius, center.dy)
        ..lineTo(center.dx - inset, center.dy - inset)
        ..close();
      canvas.drawPath(star, gold);
    }
  }

  @override
  bool shouldRepaint(covariant _GreetingWeather oldDelegate) =>
      oldDelegate.progress != progress;
}
