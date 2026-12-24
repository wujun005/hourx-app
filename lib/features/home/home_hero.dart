import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/promotions/popup_promotions.dart';

const _navy = Color(0xFF091A30);
const _photos = 'assets/images/home';

class HomeHero extends StatefulWidget {
  const HomeHero({
    super.key,
    required this.banners,
    required this.rotationSeconds,
    required this.onCategory,
    required this.onBanner,
    required this.onImpression,
    this.festivalOrnament,
    this.christmasWeather,
  });

  final List<PopupPromotion> banners;
  final int rotationSeconds;
  final ValueChanged<String?> onCategory;
  final void Function(PopupPromotion, {bool image}) onBanner;
  final ValueChanged<PopupPromotion> onImpression;
  final Widget? festivalOrnament;
  final Widget? christmasWeather;

  @override
  State<HomeHero> createState() => _HomeHeroState();
}

class _HomeHeroState extends State<HomeHero> {
  Timer? _timer;
  var _index = 0;
  var _animate = true;
  var _focused = false;

  int get _length => widget.banners.isEmpty ? 3 : widget.banners.length;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animate = !MediaQuery.disableAnimationsOf(context);
    _schedule();
    _recordImpression();
  }

  @override
  void didUpdateWidget(covariant HomeHero oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_index >= _length) _index = 0;
    if (oldWidget.rotationSeconds != widget.rotationSeconds ||
        !identical(oldWidget.banners, widget.banners)) {
      _schedule();
      _recordImpression();
    }
  }

  void _recordImpression() {
    final card = widget.banners.elementAtOrNull(_index);
    if (card != null) widget.onImpression(card);
  }

  void _schedule() {
    _timer?.cancel();
    if (!_animate || _focused || _length < 2) return;
    _timer = Timer(Duration(seconds: widget.rotationSeconds), () {
      if (!mounted) return;
      if (TickerMode.valuesOf(context).enabled &&
          ModalRoute.of(context)?.isCurrent != false) {
        _select((_index + 1) % _length);
      } else {
        _schedule();
      }
    });
  }

  void _select(int index) {
    setState(() => _index = index);
    _recordImpression();
    _schedule();
  }

  void _open(_HeroSlide slide, {bool image = false}) {
    if (slide.card case final card?) {
      widget.onBanner(card, image: image);
    } else {
      widget.onCategory(slide.category);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final language = Get.locale?.languageCode ?? 'en';
    final slides = widget.banners.isEmpty
        ? _HeroSlide.fallbacks(language)
        : [
            for (final card in widget.banners)
              _HeroSlide(
                asset: '$_photos/home-hero-cleaning.webp',
                eyebrow: card.copy('eyebrow', language),
                title: card.copy('title', language, card.title),
                accent: card.copy('titleLine2', language),
                description: card.copy('subtitle', language),
                offer: card.copy('badge', language),
                action: card.copy(
                  'button',
                  language,
                  _HeroSlide.fallbacks(language).first.action,
                ),
                imageUrl: card.imageUrl(language),
                alt: card.copy('alt', language),
                card: card,
              ),
          ];
    final slide = slides[_index];
    final controls = Wrap(
      alignment: WrapAlignment.center,
      children: [
        for (var index = 0; index < slides.length; index++)
          Semantics(
            selected: index == _index,
            label: slides[index].label,
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => _select(index),
              child: SizedBox(
                width: 44,
                height: 44,
                child: Center(
                  child: Container(
                    width: index == _index ? 16 : 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: index == _index
                          ? AppColors.sand
                          : const Color(0xFFAAADB0),
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Focus(
        onFocusChange: (focused) {
          _focused = focused;
          _schedule();
        },
        child: GestureDetector(
          onHorizontalDragEnd: slides.length < 2
              ? null
              : (event) {
                  final velocity = event.primaryVelocity ?? 0;
                  if (velocity.abs() < 100) return;
                  final ltr = Directionality.of(context) == TextDirection.ltr;
                  final step = (velocity < 0) == ltr ? 1 : -1;
                  _select((_index + step) % slides.length);
                },
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Material(
                key: const ValueKey('home-hero-card'),
                color: _navy,
                clipBehavior: Clip.antiAlias,
                borderRadius: BorderRadius.circular(16),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.maxWidth;
                    final minHeight = (width * 0.42).clamp(140.0, 210.0);
                    final photo = Semantics(
                      button: true,
                      label: slide.alt.isEmpty ? slide.label : slide.alt,
                      child: InkWell(
                        onTap: () => _open(slide, image: true),
                        child: _HeroPhoto(slide: slide),
                      ),
                    );
                    final imageOnly = slide.card?.imageOnly == true;
                    return Stack(
                      children: [
                        if (imageOnly)
                          SizedBox(
                            height: minHeight,
                            child: SizedBox.expand(child: photo),
                          )
                        else ...[
                          PositionedDirectional(
                            top: 0,
                            bottom: 0,
                            end: 0,
                            width: width * 0.49,
                            child: photo,
                          ),
                          if (widget.christmasWeather != null)
                            Positioned.fill(
                              child: IgnorePointer(
                                child: widget.christmasWeather,
                              ),
                            ),
                          ConstrainedBox(
                            constraints: BoxConstraints(minHeight: minHeight),
                            child: Padding(
                              padding: EdgeInsetsDirectional.fromSTEB(
                                15,
                                12,
                                width * 0.43,
                                12,
                              ),
                              child: _HeroCopy(
                                slide: slide,
                                onOpen: () => _open(slide),
                              ),
                            ),
                          ),
                        ],
                        if (!imageOnly && widget.festivalOrnament != null)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: widget.festivalOrnament,
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
              if (slides.length > 1) controls,
            ],
          ),
        ),
      ),
    );
  }
}

class _HeroCopy extends StatelessWidget {
  const _HeroCopy({required this.slide, required this.onOpen});

  final _HeroSlide slide;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final headline = AppText.title.copyWith(
      color: AppColors.paper,
      fontSize: 18,
      fontWeight: FontWeight.w800,
      height: 1.12,
    );
    // Built-in fallback banners use English when no Arabic artwork exists.
    // Keep punctuation in reading order while the surrounding layout mirrors.
    final ltrFallback =
        slide.card == null && Directionality.of(context) == TextDirection.rtl;
    final copyDirection = ltrFallback ? TextDirection.ltr : null;
    final copyAlign = ltrFallback ? TextAlign.right : TextAlign.start;
    const gold = Color(0xFFE0AB67);
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (slide.eyebrow.isNotEmpty) ...[
          Text(
            slide.eyebrow.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.eyebrow.copyWith(color: gold, fontSize: 11),
          ),
          const SizedBox(height: 5),
        ],
        if (slide.title.isNotEmpty || slide.accent.isNotEmpty) ...[
          Semantics(
            header: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final line in [slide.title, slide.accent])
                  if (line.isNotEmpty)
                    Text(
                      line,
                      textDirection: copyDirection,
                      textAlign: copyAlign,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: headline,
                    ),
              ],
            ),
          ),
          const SizedBox(height: 4),
        ],
        if (slide.description.isNotEmpty) ...[
          Text(
            slide.description,
            textDirection: copyDirection,
            textAlign: copyAlign,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppText.body.copyWith(
              color: AppColors.heroMuted,
              fontSize: 11,
              height: 1.24,
            ),
          ),
          const SizedBox(height: 4),
        ],
        if (slide.offer.isNotEmpty)
          Text(
            slide.offer,
            textDirection: copyDirection,
            textAlign: copyAlign,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppText.label.copyWith(color: gold, fontSize: 12),
          ),
        const SizedBox(height: 2),
        FilledButton(
          onPressed: onOpen,
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 36),
            backgroundColor: AppColors.canvas,
            foregroundColor: AppColors.ink,
            textStyle: AppText.label.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  slide.action,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 5),
              const Icon(Icons.arrow_forward, size: 15),
            ],
          ),
        ),
      ],
    );
  }
}

class _HeroPhoto extends StatelessWidget {
  const _HeroPhoto({required this.slide});
  final _HeroSlide slide;

  @override
  Widget build(BuildContext context) {
    final imageOnly = slide.card?.imageOnly == true;
    final illustration = Image.asset(
      slide.asset,
      fit: BoxFit.cover,
      alignment: const Alignment(0, -.25),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          child: slide.imageUrl.isNotEmpty
              ? Image.network(
                  slide.imageUrl,
                  fit: imageOnly ? BoxFit.contain : BoxFit.cover,
                  alignment: imageOnly
                      ? Alignment.center
                      : const Alignment(0, -.25),
                  errorBuilder: (_, _, _) => illustration,
                )
              : illustration,
        ),
        if (!imageOnly)
          const IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: AlignmentDirectional.centerStart,
                  end: AlignmentDirectional.centerEnd,
                  colors: [_navy, Color(0xAA091A30), Colors.transparent],
                  stops: [0.0, 0.13, 0.40],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _HeroSlide {
  const _HeroSlide({
    required this.asset,
    required this.eyebrow,
    required this.title,
    required this.accent,
    required this.description,
    required this.offer,
    required this.action,
    this.category,
    this.imageUrl = '',
    this.alt = '',
    this.card,
  });

  final String asset;
  final String eyebrow;
  final String title;
  final String accent;
  final String description;
  final String offer;
  final String action;
  final String? category;
  final String imageUrl;
  final String alt;
  final PopupPromotion? card;
  String get label =>
      eyebrow.isNotEmpty ? eyebrow : (alt.isNotEmpty ? alt : title);

  static List<_HeroSlide> fallbacks(String language) {
    final zh = language == 'zh';
    return [
      _HeroSlide(
        asset: '$_photos/home-hero-cleaning.webp',
        category: CatalogCategory.cleaning,
        eyebrow: zh ? '家庭清洁服务' : 'Home Cleaning',
        title: zh ? '家里干净，生活更舒心' : 'A Cleaner Home.',
        accent: zh ? '提前预约，享更多优惠' : 'A Better Deal.',
        description: zh
            ? '每小时 AED 45 起，最低预约 2 小时'
            : 'From AED 45/hour · Minimum 2 hours',
        offer: zh ? '立享 8 折优惠' : '20% OFF',
        action: zh ? '立即预约清洁服务' : 'Book Home Cleaning',
      ),
      _HeroSlide(
        asset: '$_photos/home-hero-ac.webp',
        category: CatalogCategory.ac,
        eyebrow: zh ? '空调清洗与保养' : 'AC Services',
        title: zh ? '空调干净，制冷更舒心' : 'Stay Cool.',
        accent: zh ? '清爽空气，舒适生活' : 'Stay Comfortable.',
        description: zh
            ? '提供空调清洗、定期保养及维修服务'
            : 'AC cleaning, maintenance & repair.',
        offer: zh ? '空调服务享 9 折' : '10% OFF',
        action: zh ? '立即预约空调服务' : 'Book AC Service',
      ),
      _HeroSlide(
        asset: '$_photos/home-hero-app.webp',
        eyebrow: 'HourX App',
        title: zh ? '家居服务，一站搞定' : 'More Services.',
        accent: zh ? '时间灵活，预约更方便' : 'On Your Schedule.',
        description: zh ? '多种家居服务，轻松预约' : 'One platform. More possibilities.',
        offer: zh ? 'HOURX APP 即将上线' : 'COMING SOON',
        action: zh ? '立即在线预约' : 'Book on Our Website',
      ),
    ];
  }
}
