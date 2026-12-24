import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/features/promotions/popup_promotions.dart';

const _gutter = 16.0;
const _gap = 10.0;
const _bodyPadding = 10.0;
const _offerGreen = Color(0xFF086946);
const _offerSoft = Color(0xFFEAF6EF);

// Reserve the same rows throughout the rail, even for offers without a badge,
// a crossed-out price or a quota. The media height is shared separately.
typedef _DealRows = ({
  double badge,
  double title,
  double subtitle,
  double prices,
  double quota,
});

class LimitedTimeDeals extends StatelessWidget {
  const LimitedTimeDeals({
    super.key,
    required this.deals,
    required this.onOpen,
  });

  final List<LimitedTimeDeal> deals;
  final ValueChanged<LimitedTimeDeal> onOpen;

  _DealRows _rows(TextScaler scaler) {
    double line(double size, int count) =>
        (scaler.scale(size) * 1.25).ceilToDouble() * count;
    final hasBadge = deals.any((deal) => deal.badge.isNotEmpty);
    final hasSubtitle = deals.any((deal) => deal.subtitle.isNotEmpty);
    final hasPrice = deals.any((deal) => deal.price != null);
    final hasOriginal = deals.any((deal) => deal.originalPrice != null);
    final hasQuota = deals.any((deal) => deal.remainingQuota != null);
    return (
      badge: hasBadge ? line(11, 1) + 8 : 0.0,
      title: line(15, 2),
      subtitle: hasSubtitle ? line(12, 2) + 5 : 0.0,
      prices: hasPrice
          ? line(15, 1) + 8 + (hasOriginal ? line(11, 1) + 3 : 0)
          : 0.0,
      quota: hasQuota ? line(11, 1) + 4 : 0.0,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (deals.isEmpty) return const SizedBox.shrink();

    final showArtwork = deals.any((deal) => deal.image != null);
    final rows = _rows(MediaQuery.textScalerOf(context));
    return Padding(
      padding: const EdgeInsets.only(top: 28, bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(
              _gutter,
              0,
              _gutter,
              10,
            ),
            child: Semantics(
              header: true,
              child: Text('home.limitedTimeDeals'.tr, style: AppText.title),
            ),
          ),
          LayoutBuilder(
            builder: (context, constraints) {
              // Leave a sliver of the next card in view when there are more deals.
              final spacing = deals.length > 2
                  ? _gutter + _gap * 2 + 12
                  : _gutter * 2 + _gap;
              final width = ((constraints.maxWidth - spacing) / 2).clamp(
                108.0,
                220.0,
              );
              final artworkHeight = showArtwork ? width * 9 / 16 : 0.0;
              final height =
                  artworkHeight +
                  _bodyPadding * 2 +
                  rows.badge +
                  rows.title +
                  rows.subtitle +
                  rows.prices +
                  rows.quota;
              return SizedBox(
                height: height,
                child: ListView.separated(
                  key: const ValueKey('limited-time-deals-rail'),
                  padding: const EdgeInsets.symmetric(horizontal: _gutter),
                  scrollDirection: Axis.horizontal,
                  itemCount: deals.length,
                  separatorBuilder: (_, _) => const SizedBox(width: _gap),
                  itemBuilder: (context, index) {
                    final deal = deals[index];
                    return SizedBox(
                      width: width,
                      child: _DealCard(
                        key: ValueKey('limited-time-${deal.id}'),
                        deal: deal,
                        rows: rows,
                        artworkHeight: artworkHeight,
                        onOpen: () => onOpen(deal),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _DealCard extends StatelessWidget {
  const _DealCard({
    super.key,
    required this.deal,
    required this.rows,
    required this.artworkHeight,
    required this.onOpen,
  });

  final LimitedTimeDeal deal;
  final _DealRows rows;
  final double artworkHeight;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final price = deal.price;
    final originalPrice = deal.originalPrice;
    final remainingQuota = deal.remainingQuota;
    final offerImage = deal.image;
    return Material(
      color: AppColors.paper,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(13),
        side: const BorderSide(color: AppColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (artworkHeight > 0)
              SizedBox(
                height: artworkHeight,
                child: offerImage == null
                    ? const _ArtPlaceholder()
                    : Image.network(
                        offerImage,
                        fit: deal.containArtwork
                            ? BoxFit.contain
                            : BoxFit.cover,
                        excludeFromSemantics: true,
                        errorBuilder: (_, _, _) => const _ArtPlaceholder(),
                      ),
              ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(_bodyPadding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      height: rows.badge,
                      child: Align(
                        alignment: AlignmentDirectional.topStart,
                        child: deal.badge.isEmpty
                            ? null
                            : Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: _offerSoft,
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  deal.badge,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppText.label.copyWith(
                                    color: _offerGreen,
                                    fontSize: 11,
                                    height: 1.25,
                                  ),
                                ),
                              ),
                      ),
                    ),
                    SizedBox(
                      height: rows.title,
                      child: Text(
                        deal.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.title.copyWith(
                          fontSize: 15,
                          height: 1.25,
                        ),
                      ),
                    ),
                    if (deal.subtitle.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        deal.subtitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.body.copyWith(
                          fontSize: 12,
                          height: 1.25,
                        ),
                      ),
                    ],
                    const Spacer(),
                    if (price != null)
                      SizedBox(
                        height: rows.prices,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Align(
                            alignment: AlignmentDirectional.topStart,
                            child: Wrap(
                              runSpacing: 3,
                              spacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                _Amount(
                                  price,
                                  AppText.label.copyWith(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    height: 1.25,
                                  ),
                                ),
                                if (originalPrice != null)
                                  _Amount(
                                    originalPrice,
                                    AppText.body.copyWith(
                                      fontSize: 11,
                                      height: 1.25,
                                      decoration: TextDecoration.lineThrough,
                                    ),
                                    showCurrency: false,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    if (rows.quota > 0)
                      SizedBox(
                        height: rows.quota,
                        child: Align(
                          alignment: AlignmentDirectional.bottomStart,
                          child: remainingQuota == null
                              ? null
                              : Text(
                                  'home.dealRemaining'.trParams({
                                    'count': '$remainingQuota',
                                  }),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppText.body.copyWith(
                                    fontSize: 11,
                                    height: 1.25,
                                  ),
                                ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Amount extends StatelessWidget {
  const _Amount(this.amount, this.style, {this.showCurrency = true});

  final num amount;
  final TextStyle style;
  final bool showCurrency;

  @override
  Widget build(BuildContext context) {
    final digits = amount.toStringAsFixed(2);
    final fullAmount = 'AED $digits';
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Text(
        showCurrency ? fullAmount : digits,
        semanticsLabel: fullAmount,
        style: style,
        textDirection: TextDirection.ltr,
      ),
    );
  }
}

class _ArtPlaceholder extends StatelessWidget {
  const _ArtPlaceholder();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: AppColors.sandSoft,
      child: Center(
        child: Icon(
          Icons.local_offer_outlined,
          size: 23,
          color: AppColors.sandInk,
        ),
      ),
    );
  }
}
