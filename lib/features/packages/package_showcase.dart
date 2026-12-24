import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/features/packages/package_catalog_models.dart';
import 'package:hourx_app/features/packages/package_presentation.dart';

final _thousands = RegExp(r'\d(?=(\d{3})+\.)');
String _displayAed(num amount) =>
    'AED ${amount.toStringAsFixed(2).replaceAllMapped(_thousands, (digit) => '${digit[0]},')}';

class PackageShowcase extends StatefulWidget {
  const PackageShowcase({
    super.key,
    required this.groups,
    required this.onOpen,
    this.onViewAll,
    this.onRetry,
    this.loading = false,
    this.error,
    this.homeTitleDecor,
  });

  final List<PackageGroup> groups;
  final ValueChanged<PackageCard> onOpen;
  final VoidCallback? onViewAll;
  final VoidCallback? onRetry;
  final bool loading;
  final String? error;
  final Widget Function(Widget title)? homeTitleDecor;

  @override
  State<PackageShowcase> createState() => _PackageShowcaseState();
}

class _PackageShowcaseState extends State<PackageShowcase> {
  static const _cardGap = 12.0;
  static const _catalogMaxWidth = 520.0;
  late final _rail = ScrollController(
    keepScrollOffset: widget.onViewAll == null,
  );
  String? _category;
  bool _canScrollPrevious = false;
  bool _canScrollNext = false;

  @override
  void dispose() {
    _rail.dispose();
    super.dispose();
  }

  void _observeRail() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final position = _rail.hasClients ? _rail.position : null;
      final previous = (position?.extentBefore ?? 0) > 1;
      final next = (position?.extentAfter ?? 0) > 1;
      if (previous != _canScrollPrevious || next != _canScrollNext) {
        setState(() {
          _canScrollPrevious = previous;
          _canScrollNext = next;
        });
      }
    });
  }

  void _scrollRail(int direction) {
    final position = _rail.position;
    final cardStride =
        math.min(position.viewportDimension, _catalogMaxWidth) + _cardGap;
    final current = (position.pixels / cardStride).round();
    final offset = ((current + direction) * cardStride)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    if (MediaQuery.disableAnimationsOf(context)) {
      _rail.jumpTo(offset);
    } else {
      _rail.animateTo(
        offset,
        duration: const Duration(milliseconds: 230),
        curve: Curves.easeOut,
      );
    }
  }

  Widget _categoryRail(
    List<PackageGroup> groups,
    PackageGroup selected, {
    required bool home,
  }) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final (index, group) in groups.indexed) ...[
            if (index > 0) const SizedBox(width: 8),
            Semantics(
              selected: group.id == selected.id,
              child: TextButton(
                key: ValueKey('package-category-${group.id}'),
                onPressed: () {
                  if (_rail.hasClients) _rail.jumpTo(0);
                  setState(() => _category = group.id);
                },
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  foregroundColor: group.id == selected.id
                      ? Colors.white
                      : AppColors.ink,
                  backgroundColor: group.id == selected.id
                      ? AppColors.ink
                      : AppColors.paper,
                  shape: const StadiumBorder(),
                  side: BorderSide(
                    color: group.id == selected.id
                        ? AppColors.ink
                        : AppColors.line,
                  ),
                ),
                child: Row(
                  children: [
                    Text(group.name, style: const TextStyle(fontSize: 12)),
                    if (!home) ...[
                      const SizedBox(width: 6),
                      Text(
                        '${group.cards.length}',
                        style: const TextStyle(fontSize: 10),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final groups = widget.groups;
    final selected =
        groups.where((group) => group.id == _category).firstOrNull ??
        groups.firstOrNull;
    final home = widget.onViewAll != null;
    final homeTitle = Text(
      'pkg.homeTitle'.tr,
      style: AppText.screen.copyWith(fontSize: 22),
    );
    if (!home) _observeRail();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (home) ...[
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: widget.homeTitleDecor?.call(homeTitle) ?? homeTitle,
                ),
              ),
              if (groups.isNotEmpty)
                TextButton(
                  key: const ValueKey('home-package-view-all'),
                  onPressed: widget.onViewAll,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsetsDirectional.only(start: 12),
                  ),
                  child: Text(
                    'pkg.homeViewAll'.tr,
                    style: AppText.label.copyWith(
                      decoration: TextDecoration.underline,
                    ),
                  ),
                ),
            ],
          ),
          Text(
            'pkg.homeSubtitle'.tr,
            style: AppText.body.copyWith(fontSize: 13),
          ),
        ] else ...[
          Text(
            'pkg.catalogEyebrow'.tr,
            style: AppText.eyebrow.copyWith(color: AppColors.sandInk),
          ),
          const SizedBox(height: 8),
          Text(
            'packages.title'.tr,
            style: AppText.screen.copyWith(fontSize: 27, height: 1.2),
          ),
          const SizedBox(height: 8),
          Text('pkg.catalogSubtitle'.tr, style: AppText.body),
        ],
        if (selected != null) ...[
          const SizedBox(height: 12),
          const Divider(height: 1, color: AppColors.line),
          const SizedBox(height: 10),
          if (home)
            _categoryRail(groups, selected, home: true)
          else
            Row(
              children: [
                Expanded(child: _categoryRail(groups, selected, home: false)),
                if (_canScrollPrevious || _canScrollNext) ...[
                  const SizedBox(width: 8),
                  _IconControl(
                    label: 'pkg.catalogPrevious'.tr,
                    icon: Icons.arrow_back_rounded,
                    onPressed: _canScrollPrevious
                        ? () => _scrollRail(-1)
                        : null,
                  ),
                  const SizedBox(width: 5),
                  _IconControl(
                    label: 'pkg.catalogNext'.tr,
                    icon: Icons.arrow_forward_rounded,
                    onPressed: _canScrollNext ? () => _scrollRail(1) : null,
                  ),
                ],
              ],
            ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              const gap = _cardGap;
              final width = constraints.maxWidth;
              final multiple = selected.cards.length > 1;
              final cardWidth = home
                  ? (multiple ? width * .86 : width).clamp(0, 340).toDouble()
                  : math.min(width, _catalogMaxWidth);
              final snap = multiple && cardWidth * 2 + gap > width;
              final rows = _measureCardRows(
                context,
                selected,
                cardWidth: cardWidth,
                home: home,
              );
              final rail = SingleChildScrollView(
                key: ValueKey('package-card-rail-${selected.id}'),
                controller: _rail,
                scrollDirection: Axis.horizontal,
                physics: snap
                    ? _PackageCardScrollPhysics(cardWidth + gap)
                    : null,
                // Each card can reach the leading edge, including the last.
                padding: snap
                    ? EdgeInsetsDirectional.only(end: width - cardWidth)
                    : null,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (index, card) in selected.cards.indexed) ...[
                      if (index > 0) const SizedBox(width: gap),
                      SizedBox(
                        width: cardWidth,
                        child: _CatalogPackageCard(
                          card: card,
                          categoryName: selected.name,
                          onOpen: () => widget.onOpen(card),
                          isHome: home,
                          rows: rows,
                        ),
                      ),
                    ],
                  ],
                ),
              );
              if (home) return rail;
              return NotificationListener<ScrollMetricsNotification>(
                onNotification: (_) {
                  _observeRail();
                  return false;
                },
                child: NotificationListener<ScrollNotification>(
                  onNotification: (notification) {
                    if (notification.depth == 0) _observeRail();
                    return false;
                  },
                  child: rail,
                ),
              );
            },
          ),
        ] else if (widget.loading)
          const Padding(
            padding: EdgeInsets.all(48),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (!home)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Column(
              children: [
                Text(
                  widget.error?.tr ?? 'pkg.empty'.tr,
                  style: AppText.body,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: widget.onRetry,
                  child: Text('common.retry'.tr),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _PackageCardScrollPhysics extends ScrollPhysics {
  const _PackageCardScrollPhysics(this.stride, {super.parent});

  final double stride;

  @override
  _PackageCardScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      _PackageCardScrollPhysics(stride, parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if ((velocity <= 0 && position.pixels <= position.minScrollExtent) ||
        (velocity >= 0 && position.pixels >= position.maxScrollExtent)) {
      return super.createBallisticSimulation(position, velocity);
    }
    final tolerance = toleranceFor(position);
    var card = position.pixels / stride;
    if (velocity.abs() > tolerance.velocity) card += velocity.sign * .5;
    final target = (card.round() * stride)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    if (target == position.pixels) return null;
    return ScrollSpringSimulation(
      spring,
      position.pixels,
      target,
      velocity,
      tolerance: tolerance,
    );
  }
}

class _IconControl extends StatelessWidget {
  const _IconControl({
    required this.label,
    required this.icon,
    required this.onPressed,
  });
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    child: IconButton(
      icon: Icon(icon, size: 16),
      onPressed: onPressed,
      style: IconButton.styleFrom(
        minimumSize: const Size.square(34),
        padding: EdgeInsets.zero,
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(9),
          side: const BorderSide(color: AppColors.line),
        ),
      ),
    ),
  );
}

String _cardSubtitle(PackageCard card) {
  final parts = <String>[];
  final visits = card.visits ?? 0;
  if (visits == 1) {
    parts.add('pkg.oneVisit'.tr);
  } else if (visits > 1) {
    parts.add('pkg.catalogVisits'.trParams({'count': '$visits'}));
  }
  return parts.join(', ');
}

String? _validityLabel(PackageCard card) {
  final days = card.validDays ?? 0;
  if (days <= 0) return null;
  return 'pkg.validDays'.trParams({'days': '$days'});
}

String _cardCategory(PackageCard card, String categoryName) =>
    (card.serviceCount ?? 0) > 1 ? 'pkg.bundleLabel'.tr : categoryName;

bool _showsOriginal(PackageCard card) {
  final original = card.originalPrice;
  return original != null && original > card.price;
}

String? _unitPrice(PackageCard card) {
  final visits = card.visits;
  if (visits == null || visits < 2) return null;
  return 'pkg.perVisit'.trParams({'price': _displayAed(card.price / visits)});
}

final _badgeStyle = AppText.label.copyWith(
  fontSize: 11,
  color: AppColors.sandInk,
);
final _detailsStyle = AppText.body.copyWith(fontSize: 12);
final _validityStyle = AppText.label.copyWith(
  fontSize: 12,
  fontWeight: FontWeight.w800,
  height: 1.2,
  color: const Color(0xFF8A4B12),
);
const _validityPadding = EdgeInsets.symmetric(horizontal: 8, vertical: 4);
final _unitPriceStyle = AppText.body.copyWith(fontSize: 11);
final _originalPriceStyle = AppText.body.copyWith(
  fontSize: 13,
  decoration: TextDecoration.lineThrough,
);
EdgeInsets _cardPadding(bool home) => EdgeInsets.all(home ? 12 : 16);

TextStyle _titleStyle(bool home) => AppText.title.copyWith(
  fontSize: home ? 16 : 20,
  fontWeight: FontWeight.w800,
  height: 1.2,
);

TextStyle _priceStyle(bool home) =>
    AppText.price.copyWith(fontSize: home ? 17 : 22);

typedef _CardRows = ({
  double badges,
  double title,
  double details,
  double validity,
  double price,
  double unitPrice,
});

_CardRows _measureCardRows(
  BuildContext context,
  PackageGroup group, {
  required double cardWidth,
  required bool home,
}) {
  final textWidth = math.max(0.0, cardWidth - _cardPadding(home).horizontal);
  final locale = Localizations.maybeLocaleOf(context);
  final direction = Directionality.of(context);
  final scaler = MediaQuery.textScalerOf(context);
  final defaults = DefaultTextStyle.of(context);
  Size measure(String label, TextStyle style, {int? maxLines, double? width}) {
    final painter = TextPainter(
      text: TextSpan(text: label, style: defaults.style.merge(style)),
      textDirection: direction,
      textScaler: scaler,
      locale: locale,
      textHeightBehavior: defaults.textHeightBehavior,
      textWidthBasis: defaults.textWidthBasis,
      maxLines: maxLines,
      ellipsis: maxLines == null ? null : '…',
    )..layout(maxWidth: width ?? textWidth);
    final size = painter.size;
    painter.dispose();
    return size;
  }

  final titleStyle = _titleStyle(home);
  final priceStyle = _priceStyle(home);
  var title = 0.0;
  var badges = 0.0;
  var details = 0.0;
  var validity = 0.0;
  var price = 0.0;
  var unitPrice = 0.0;
  for (final card in group.cards) {
    title = math.max(
      title,
      measure(card.title, titleStyle, maxLines: 2).height,
    );
    badges = math.max(
      badges,
      measure(_cardCategory(card, group.name), _badgeStyle, maxLines: 1).height,
    );
    final description = _cardSubtitle(card);
    if (description.isNotEmpty) {
      details = math.max(
        details,
        measure(description, _detailsStyle, maxLines: 2).height,
      );
    }
    if (_validityLabel(card) case final label?) {
      validity = math.max(
        validity,
        measure(
              label,
              _validityStyle,
              width: math.max(0, textWidth - _validityPadding.horizontal - 2),
            ).height +
            _validityPadding.vertical +
            2,
      );
    }
    final total = measure(_displayAed(card.price), priceStyle);
    var priceHeight = total.height;
    if (!home && _showsOriginal(card)) {
      final original = measure(
        _displayAed(card.originalPrice!),
        _originalPriceStyle,
      );
      priceHeight = total.width + 5 + original.width <= textWidth
          ? math.max(total.height, original.height)
          : total.height + original.height;
    }
    price = math.max(price, priceHeight);
    if (_unitPrice(card) case final unit?) {
      unitPrice = math.max(unitPrice, measure(unit, _unitPriceStyle).height);
    }
  }
  return (
    badges: badges,
    title: title,
    details: details,
    validity: validity,
    price: price,
    unitPrice: unitPrice,
  );
}

class _CatalogPackageCard extends StatelessWidget {
  const _CatalogPackageCard({
    required this.card,
    required this.categoryName,
    required this.onOpen,
    required this.isHome,
    required this.rows,
  });
  final PackageCard card;
  final String categoryName;
  final VoidCallback onOpen;
  final bool isHome;
  final _CardRows rows;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.line),
      ),
      child: InkWell(
        key: ValueKey(
          '${isHome ? 'home-package' : 'package-catalog-card'}-${card.id}',
        ),
        onTap: onOpen,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _PackageCatalogMedia(card: card, height: isHome ? 146 : 184),
            Padding(padding: _cardPadding(isHome), child: _information()),
          ],
        ),
      ),
    );
  }

  Widget _information() {
    final details = _cardSubtitle(card);
    final unit = _unitPrice(card);

    Widget row(double height, Widget? child) => SizedBox(
      height: height,
      child: child == null
          ? null
          : Align(alignment: AlignmentDirectional.topStart, child: child),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: rows.badges,
          child: Text(
            _cardCategory(card, categoryName),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _badgeStyle,
          ),
        ),
        const SizedBox(height: 4),
        row(
          rows.title,
          Text(
            card.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: _titleStyle(isHome),
          ),
        ),
        if (rows.details > 0) ...[
          const SizedBox(height: 8),
          row(
            rows.details,
            details.isEmpty
                ? null
                : Text(
                    details,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: _detailsStyle,
                  ),
          ),
        ],
        if (rows.validity > 0) ...[
          const SizedBox(height: 6),
          row(
            rows.validity,
            _validityLabel(card) == null
                ? null
                : Container(
                    padding: _validityPadding,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF1D6),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFE4C48A)),
                    ),
                    child: Text(_validityLabel(card)!, style: _validityStyle),
                  ),
          ),
        ],
        const SizedBox(height: 8),
        row(
          rows.price,
          Wrap(
            spacing: 5,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(_displayAed(card.price), style: _priceStyle(isHome)),
              if (!isHome && _showsOriginal(card))
                Text(
                  _displayAed(card.originalPrice!),
                  style: _originalPriceStyle,
                ),
            ],
          ),
        ),
        if (rows.unitPrice > 0) ...[
          const SizedBox(height: 2),
          row(
            rows.unitPrice,
            unit == null ? null : Text(unit, style: _unitPriceStyle),
          ),
        ],
        if (!isHome) ...[
          const Divider(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Flexible(child: Text('pkg.catalogView'.tr, style: AppText.label)),
              const SizedBox(width: 8),
              const Icon(Icons.arrow_forward_rounded, size: 18),
            ],
          ),
        ],
      ],
    );
  }
}

class _PackageCatalogMedia extends StatelessWidget {
  const _PackageCatalogMedia({required this.card, required this.height});

  final PackageCard card;
  final double height;

  @override
  Widget build(BuildContext context) {
    final artwork = card.catalogImages.isEmpty
        ? [if (card.image?.isNotEmpty == true) card.image!]
        : card.catalogImages.take(2).toList();
    final split = artwork.length == 2;
    return SizedBox(
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (artwork.isEmpty)
            ColoredBox(
              color: const Color(0xFFEDF2F8),
              child: ExcludeSemantics(
                child: Center(
                  child: Text(
                    card.title.characters.firstOrNull ?? 'H',
                    textScaler: TextScaler.noScaling,
                    style: AppText.screen.copyWith(
                      fontSize: 56,
                      fontWeight: FontWeight.w800,
                      color: const Color(0xFF60738B),
                    ),
                  ),
                ),
              ),
            )
          else
            Row(
              children: [
                for (final (index, url) in artwork.indexed) ...[
                  if (index > 0) const SizedBox(width: 3),
                  Expanded(
                    child: PackageArtwork(url: url, height: height, radius: 0),
                  ),
                ],
              ],
            ),
          if (split)
            Center(
              key: ValueKey('package-split-media-${card.id}'),
              child: ExcludeSemantics(
                child: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: AppColors.ink,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 3),
                  ),
                  child: const Icon(Icons.add, size: 16, color: Colors.white),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
