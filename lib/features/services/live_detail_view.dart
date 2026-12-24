import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/widgets/booking_detail_sections.dart';
import 'package:hourx_app/core/widgets/booking_detail_widgets.dart';
import 'package:hourx_app/core/ui/links.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/booking/visit_flow.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/catalog/live_catalog.dart';
import 'package:hourx_app/features/commerce/cart_repository.dart';
import 'package:hourx_app/features/commerce/voucher_quote.dart';
import 'package:hourx_app/features/commerce/zero_price.dart';
import 'package:hourx_app/features/services/rich_html.dart';
import 'package:hourx_app/features/shell/shell_controller.dart';

class LiveDetailView extends StatefulWidget {
  const LiveDetailView({
    super.key,
    required this.product,
    this.listing,
    required this.flow,
    required this.onCart,
    required this.onBook,
  });

  final LiveProduct product;
  final ServiceOffering? listing;
  final VisitFlow flow;

  bool get _usesListingPrice =>
      !product.hasCurrentMinPrice && listing?.hasPrice == true;

  num? get startingPrice => _usesListingPrice
      ? listing?.priceFromAed
      : product.hasMinPrice
      ? product.minPrice
      : null;

  num? get compareAtAed =>
      _usesListingPrice ? listing?.compareAtAed : product.compareAtAed;
  final Future<void> Function() onCart;
  final Future<void> Function(VoucherQuote?) onBook;

  @override
  State<LiveDetailView> createState() => _LiveDetailViewState();
}

class _LiveDetailViewState extends State<LiveDetailView> {
  final _pages = PageController();
  var _image = 0;
  var _reviewsOpen = false;
  var _busy = false;
  final _optionsKey = GlobalKey();
  String? _purchaseError;

  void _selectionChanged() {
    if (_purchaseError != null) setState(() => _purchaseError = null);
  }

  @override
  void didUpdateWidget(covariant LiveDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.product.id != widget.product.id) {
      _reviewsOpen = false;
      _purchaseError = null;
    }
    if (oldWidget.product.id != widget.product.id ||
        _image >= widget.product.images.length) {
      _image = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pages.hasClients) _pages.jumpToPage(0);
      });
    }
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _continue({required bool addingToCart}) async {
    if (_busy) return;
    final route = ModalRoute.of(context);
    if (route?.isCurrent != true) return;
    final productId = widget.product.id;
    final flow = widget.flow;
    if (flow.product?.id != productId || flow.skuPayload() == null) {
      final available =
          flow.offeredKeys?.isNotEmpty != false &&
          widget.product.specs.every((group) => group.options.isNotEmpty);
      setState(
        () => _purchaseError = available
            ? 'detail.incompleteSelection'.tr
            : 'detail.optionsUnavailable'.tr,
      );
      final options = _optionsKey.currentContext;
      if (options != null) {
        await Scrollable.ensureVisible(
          options,
          alignment: .12,
          duration: const Duration(milliseconds: 220),
        );
      }
      return;
    }

    setState(() {
      _busy = true;
      _purchaseError = null;
    });
    try {
      final quoted = await flow.ensureQuote();
      if (!mounted ||
          route?.isCurrent != true ||
          widget.product.id != productId) {
        return;
      }
      if (!quoted) {
        setState(() => _purchaseError = 'detail.quoteUnavailable'.tr);
        return;
      }
      if (addingToCart) {
        await widget.onCart();
      } else {
        await widget.onBook(null);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openCart() async {
    if (!await ensureLogin() || !mounted) return;
    Get.until((route) => route.isFirst);
    if (Get.isRegistered<ShellController>()) {
      Get.find<ShellController>().go(1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    final flow = widget.flow;
    final reviews = product.reviews;
    final reportedRating = product.reportedRating ?? 0.0;
    final rating = reportedRating > 0
        ? reportedRating.clamp(0.0, 5.0).toDouble()
        : _average(reviews);
    final reportedCount = product.reportedReviewCount ?? 0;
    final reviewCount = reportedCount > 0 ? reportedCount : reviews.length;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: Column(
        children: [
          _TopBar(onCart: _openCart),
          Expanded(
            child: BookingDetailSections(
              key: ValueKey(product.id),
              tabKeyPrefix: 'service-content',
              gallery: BookingDetailGallery(
                key: const ValueKey('service-gallery'),
                countKey: const ValueKey('service-gallery-count'),
                images: product.images,
                controller: _pages,
                index: _image,
                previousLabel: 'detail.previousImage'.tr,
                nextLabel: 'detail.nextImage'.tr,
                onChanged: (value) => setState(() => _image = value),
                placeholder: const _GalleryPlaceholder(),
              ),
              intro: [
                const SizedBox(height: 16),
                Obx(() {
                  final free =
                      flow.quotedTotal.value == 0 &&
                      flow.product?.id == product.id &&
                      flow.service?.id == product.id;
                  final original =
                      flow.quotedServiceDiscount.value?.original ??
                      (flow.qty.isEmpty
                          ? flow.quotedOriginalSubtotal.value
                          : null);
                  return _ServiceSummary(
                    product: product,
                    rating: rating,
                    reviewCount: reviewCount,
                    free: free,
                    startingPrice: widget.startingPrice,
                    compareAtAed: free ? original : widget.compareAtAed,
                  );
                }),
                if (product.specs.isNotEmpty ||
                    product.addons.isNotEmpty ||
                    product.addonGroups.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  _InlineBookingOptions(
                    key: _optionsKey,
                    product: product,
                    flow: flow,
                    busy: _busy,
                    onChange: _selectionChanged,
                  ),
                ],
                const SizedBox(height: 20),
              ],
              sections: [
                BookingDetailSection(
                  label: 'detail.tabOverview'.tr,
                  child: product.descriptionHtml.trim().isNotEmpty
                      ? RichHtmlView(product.descriptionHtml)
                      : Text(
                          product.summary.trim().isNotEmpty
                              ? product.summary
                              : 'detail.empty'.tr,
                          style: AppText.body,
                        ),
                ),
                BookingDetailSection(
                  label: 'detail.tabIncluded'.tr,
                  tabLabel: 'detail.anchorIncluded'.tr,
                  child: product.contentHtml.trim().isNotEmpty
                      ? RichHtmlView(product.contentHtml)
                      : Text('detail.empty'.tr, style: _empty),
                ),
                BookingDetailSection(
                  label: 'detail.tabNotes'.tr,
                  tabLabel: 'detail.anchorTerms'.tr,
                  child: product.noticeHtml.trim().isNotEmpty
                      ? RichHtmlView(product.noticeHtml)
                      : Text('detail.empty'.tr, style: _empty),
                ),
                BookingDetailSection(
                  label: 'detail.tabReviews'.tr,
                  child: _reviewPanel(rating, reviewCount),
                ),
              ],
              footer: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Align(
                  child: TextButton.icon(
                    key: const ValueKey('service-support'),
                    onPressed: openWhatsApp,
                    icon: const Icon(Icons.chat_bubble_outline, size: 16),
                    label: Text('account.support'.tr),
                  ),
                ),
              ),
            ),
          ),
          _BottomBar(
            flow: flow,
            fallback: widget.startingPrice ?? 0,
            hasFallback: widget.startingPrice != null,
            busy: _busy,
            error: _purchaseError,
            product: product,
            onCart: () => _continue(addingToCart: true),
            onBook: () => _continue(addingToCart: false),
          ),
        ],
      ),
    );
  }

  Widget _reviewPanel(double rating, int reviewCount) {
    final reviews = widget.product.reviews;
    final visible = _reviewsOpen ? reviews : reviews.take(3).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (rating > 0) ...[
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              _Stars(value: rating, size: 12),
              Text(
                rating.toStringAsFixed(1),
                style: _title.copyWith(fontSize: 14),
              ),
              Text(
                'detail.reviewMeta'.tr.replaceAll('{count}', '$reviewCount'),
                style: _meta,
              ),
            ],
          ),
          const SizedBox(height: 12),
        ],
        if (reviews.isEmpty) ...[
          Text('detail.emptyReviews'.tr, style: _title.copyWith(fontSize: 14)),
          Text('detail.emptyReviewsHint'.tr, style: _empty),
        ] else
          for (var index = 0; index < visible.length; index++)
            _ReviewTile(note: visible[index], first: index == 0),
        if (reviews.length > 3)
          OutlinedButton(
            onPressed: () => setState(() => _reviewsOpen = !_reviewsOpen),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.ink,
              side: const BorderSide(color: BookingDetailPalette.line),
              minimumSize: const Size.fromHeight(44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: Text(
              _reviewsOpen
                  ? 'detail.showFewer'.tr
                  : 'detail.showAll'.tr.replaceAll(
                      '{count}',
                      '${reviews.length}',
                    ),
            ),
          ),
      ],
    );
  }
}

class _InlineBookingOptions extends StatelessWidget {
  const _InlineBookingOptions({
    super.key,
    required this.product,
    required this.flow,
    required this.busy,
    required this.onChange,
  });

  final LiveProduct product;
  final VisitFlow flow;
  final bool busy;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    final addonGroups = product.addonGroups.isNotEmpty
        ? product.addonGroups
        : [AddonGroup(id: '', nameI18n: const {}, options: product.addons)];
    final hasAddons = addonGroups.any((group) => group.options.isNotEmpty);
    final addonTitle = product.attachModuleTitle.isEmpty
        ? 'detail.optionalAddons'.tr
        : product.attachModuleTitle;
    // A single fixed specification is not a choice. Add-ons are then the
    // options the customer can actually pick, so they stay open.
    final addonsAreTheOnlyChoices = product.specs.every(
      (group) => group.options.length <= 1,
    );
    List<Widget> addonRows(bool free) => [
      for (final group in addonGroups)
        if (group.options.isNotEmpty) ...[
          if (group.label.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(group.label, style: _groupLabel),
              ),
            ),
          for (final extra in group.options)
            _AddonRow(extra: extra, flow: flow, free: free, onChange: onChange),
        ],
    ];
    return BookingDetailCard(
      key: const ValueKey('service-inline-options'),
      margin: EdgeInsets.zero,
      child: Obx(() {
        flow.specChoice.length;
        flow.qty.length;
        flow.skuOffersReady.value;
        if (flow.product?.id != product.id || flow.service?.id != product.id) {
          return Text('detail.loading'.tr, style: _meta);
        }
        final free = flow.quotedTotal.value == 0;
        return AbsorbPointer(
          absorbing: busy,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('detail.customizeBooking'.tr, style: _heading),
              for (final group in product.specs) ...[
                const SizedBox(height: 16),
                Text(group.label, style: _groupLabel),
                const SizedBox(height: 8),
                _SpecGrid(
                  group: group,
                  flow: flow,
                  free: free,
                  onChange: onChange,
                ),
              ],
              if (hasAddons && addonsAreTheOnlyChoices) ...[
                const SizedBox(height: 16),
                Column(
                  key: const ValueKey('service-inline-addons'),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(addonTitle, style: _groupLabel),
                    const SizedBox(height: 8),
                    ...addonRows(free),
                  ],
                ),
              ] else if (hasAddons) ...[
                const SizedBox(height: 8),
                ExpansionTile(
                  key: const ValueKey('service-inline-addons'),
                  tilePadding: EdgeInsets.zero,
                  shape: const Border(top: BorderSide(color: AppColors.line)),
                  collapsedShape: const Border(
                    top: BorderSide(color: AppColors.line),
                  ),
                  title: Text(addonTitle, style: _groupLabel),
                  children: addonRows(free),
                ),
              ],
            ],
          ),
        );
      }),
    );
  }
}

class _ServiceSummary extends StatelessWidget {
  const _ServiceSummary({
    required this.product,
    required this.rating,
    required this.reviewCount,
    required this.free,
    required this.startingPrice,
    required this.compareAtAed,
  });

  final LiveProduct product;
  final double rating;
  final int reviewCount;
  final bool free;
  final num? startingPrice;
  final num? compareAtAed;

  @override
  Widget build(BuildContext context) {
    final tags = product.tags
        .map((tag) => tag.label)
        .where((label) => label.isNotEmpty)
        .toSet();
    return BookingDetailCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(16),
      child: Column(
        key: const ValueKey('service-summary'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 8,
              spacing: 8,
              children: [
                Text(
                  product.name,
                  style: AppText.pageTitle.copyWith(fontSize: 24, height: 1.2),
                ),
                if (free && (startingPrice != null || compareAtAed != null))
                  ZeroPriceLabel(
                    original: compareAtAed,
                    style: AppText.price.copyWith(fontSize: 20, height: 1.2),
                  )
                else if (startingPrice case final price?)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (compareAtAed case final original?)
                        Text(
                          _money(original),
                          style: _meta.copyWith(
                            decoration: TextDecoration.lineThrough,
                          ),
                        ),
                      Text(
                        '${'detail.priceFrom'.tr} ${_money(price)}',
                        key: const ValueKey('service-starting-price'),
                        style: AppText.price.copyWith(
                          fontSize: 20,
                          height: 1.2,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
          if (tags.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final label in tags)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.sandSoft,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      label,
                      style: AppText.label.copyWith(
                        fontSize: 11,
                        color: AppColors.sandInk,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          _Meta(
            rating: rating,
            count: reviewCount,
            soldCount: product.soldCount,
          ),
        ],
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.onCart});

  final VoidCallback onCart;

  @override
  Widget build(BuildContext context) {
    const cartIcon = Icon(Icons.shopping_cart_outlined, size: 21);
    final cart = Get.isRegistered<CartRepository>()
        ? Get.find<CartRepository>()
        : null;
    return Material(
      color: AppColors.paper,
      child: SafeArea(
        bottom: false,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: [
              SizedBox(
                width: 48,
                child: IconButton(
                  tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                  onPressed: Get.back,
                  icon: const Icon(Icons.arrow_back_ios_new, size: 18),
                  color: BookingDetailPalette.ink,
                ),
              ),
              Expanded(
                child: Text(
                  'detail.pageTitle'.tr,
                  textAlign: TextAlign.center,
                  style: AppText.label.copyWith(fontSize: 18),
                ),
              ),
              SizedBox(
                width: 48,
                child: IconButton(
                  tooltip: 'nav.cart'.tr,
                  onPressed: onCart,
                  style: IconButton.styleFrom(
                    backgroundColor: const Color(0xFFF1F5F9),
                    foregroundColor: AppColors.ink,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: cart == null
                      ? cartIcon
                      : Obx(() {
                          final count = cart.items.length;
                          return Badge(
                            isLabelVisible: count > 0,
                            label: Text(count > 99 ? '99+' : '$count'),
                            child: cartIcon,
                          );
                        }),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GalleryPlaceholder extends StatelessWidget {
  const _GalleryPlaceholder();

  @override
  Widget build(BuildContext context) => const ColoredBox(
    color: AppColors.sandSoft,
    child: Center(
      child: Icon(Icons.home_work_outlined, color: AppColors.sandInk, size: 42),
    ),
  );
}

class _Meta extends StatelessWidget {
  const _Meta({
    required this.rating,
    required this.count,
    required this.soldCount,
  });

  final double rating;
  final int count;
  final int soldCount;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 4,
      children: [
        if (rating > 0) _Stars(value: rating, size: 12),
        Text(
          'detail.reviewMeta'.tr.replaceAll('{count}', '$count'),
          style: _meta,
        ),
        if (soldCount > 0) ...[
          Text('·', style: _meta),
          Text(
            'detail.sold'.tr.replaceAll('{count}', '$soldCount'),
            style: _meta,
          ),
        ],
      ],
    );
  }
}

class _Stars extends StatelessWidget {
  const _Stars({required this.value, required this.size});

  final double value;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var star = 1; star <= 5; star++)
          Icon(
            value >= star
                ? Icons.star_rounded
                : value >= star - 0.5
                ? Icons.star_half_rounded
                : Icons.star_outline_rounded,
            size: size,
            color: AppColors.sandInk,
          ),
      ],
    );
  }
}

class _SpecGrid extends StatelessWidget {
  const _SpecGrid({
    required this.group,
    required this.flow,
    required this.free,
    required this.onChange,
  });

  final SpecGroup group;
  final VisitFlow flow;
  final bool free;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    final options = flow.visibleOptions(group, allowRelatedChanges: true);
    if (group.options.length == 1 &&
        options.length == 1 &&
        flow.specChoice[group.id] == options.single.id) {
      final option = options.single;
      return BookingDetailFixedOption(
        label: _optionLabel(option),
        remark: option.remark,
      );
    }
    final choices = [
      for (final option in group.options)
        BookingDetailOption(
          label: _optionLabel(option),
          remark: option.remark,
          selected: flow.specChoice[group.id] == option.id,
          onTap: options.contains(option)
              ? () {
                  flow.selectSpec(
                    group.id,
                    option.id,
                    allowRelatedChanges: true,
                  );
                  onChange();
                }
              : null,
        ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 8.0;
        final columns = _columns(context, constraints.maxWidth, gap);
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final choice in choices) SizedBox(width: width, child: choice),
          ],
        );
      },
    );
  }

  int _columns(BuildContext context, double width, double gap) {
    final count = group.options.length;
    if (count < 2 ||
        group.options.any((option) => option.remark.trim().isNotEmpty)) {
      return 1;
    }
    // Measure with the same typography as BookingDetailOption. Keep compact
    // labels in equal columns and let long or translated options use a full row.
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    );
    final style = DefaultTextStyle.of(context).style.merge(
      AppText.label.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
    );
    var columns = count == 4 ? 2 : count.clamp(1, 3);
    for (final option in group.options) {
      painter.text = TextSpan(text: _optionLabel(option), style: style);
      painter.layout();
      final minimum = painter.width.ceilToDouble() + 24;
      while (columns > 1 && minimum * columns + gap * (columns - 1) > width) {
        columns--;
      }
      if (columns == 1) break;
    }
    painter.dispose();
    return columns;
  }

  String _optionLabel(SpecOption option) {
    if (!group.priced || option.price == null) return option.label;
    if (free && flow.specChoice[group.id] == option.id) {
      return '${option.label} · AED 0.00';
    }
    return '${option.label} · +AED ${option.price!.toStringAsFixed(2)}';
  }
}

Widget _freeAddonPrice(AddonOption extra) {
  final unit = extra.unitLabel.isEmpty ? 'detail.unit'.tr : extra.unitLabel;
  return Wrap(
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 4,
    children: [
      ZeroPriceLabel(
        original: extra.hasPrice ? extra.price : null,
        style: _meta.copyWith(fontWeight: FontWeight.w600),
      ),
      Text('/ $unit', style: _meta),
    ],
  );
}

class _AddonRow extends StatelessWidget {
  const _AddonRow({
    required this.extra,
    required this.flow,
    required this.free,
    required this.onChange,
  });

  final AddonOption extra;
  final VisitFlow flow;
  final bool free;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    final unit = extra.unitLabel.isEmpty ? 'detail.unit'.tr : extra.unitLabel;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: BookingDetailPalette.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: LayoutBuilder(
          builder: (context, box) {
            final description = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(extra.label, style: _groupLabel),
                const SizedBox(height: 4),
                if (free && (flow.qty[extra.id] ?? 0) > 0)
                  _freeAddonPrice(extra)
                else
                  Text(
                    extra.hasPrice
                        ? 'detail.attachPrice'.tr
                              .replaceAll(
                                '{price}',
                                extra.price.toStringAsFixed(2),
                              )
                              .replaceAll('{unit}', unit)
                        : 'services.priceConsult'.tr,
                    style: _meta,
                  ),
              ],
            );
            final quantity = _Qty(
              value: flow.qty[extra.id] ?? 0,
              onChanged: (delta) {
                flow.changeQty(extra.id, delta);
                onChange();
              },
            );
            if (box.maxWidth < 260 ||
                MediaQuery.textScalerOf(context).scale(14) > 17) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  description,
                  const SizedBox(height: 8),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: quantity,
                  ),
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: description),
                const SizedBox(width: 12),
                quantity,
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Qty extends StatelessWidget {
  const _Qty({required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _qtyButton(Icons.remove, value == 0 ? null : () => onChanged(-1)),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 32),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              '$value',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: BookingDetailPalette.ink,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        _qtyButton(Icons.add, () => onChanged(1)),
      ],
    );
  }

  Widget _qtyButton(IconData icon, VoidCallback? onTap) {
    return SizedBox(
      width: 44,
      height: 44,
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: BookingDetailPalette.line),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Icon(
            icon,
            size: 16,
            color: onTap == null
                ? AppColors.mist.withValues(alpha: .5)
                : BookingDetailPalette.ink,
          ),
        ),
      ),
    );
  }
}

class _ReviewTile extends StatelessWidget {
  const _ReviewTile({required this.note, required this.first});

  final ReviewNote note;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final name = note.title.isEmpty ? '—' : note.title;
    return Container(
      padding: EdgeInsets.only(top: first ? 0 : 14, bottom: 14),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: first ? Colors.transparent : AppColors.line),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 14,
                backgroundColor: AppColors.sandSoft,
                child: note.avatarUrl == null
                    ? Text(
                        name.characters.first.toUpperCase(),
                        style: const TextStyle(
                          color: BookingDetailPalette.ink,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      )
                    : ClipOval(
                        child: Image.network(
                          note.avatarUrl!,
                          width: 28,
                          height: 28,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Text(
                            name.characters.first.toUpperCase(),
                            style: const TextStyle(
                              color: BookingDetailPalette.ink,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(
                        color: BookingDetailPalette.ink,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (note.time.isNotEmpty) Text(note.time, style: _meta),
                  ],
                ),
              ),
            ],
          ),
          if (note.rating > 0) ...[
            const SizedBox(height: 8),
            _Stars(value: note.rating.toDouble(), size: 12),
          ],
          if (note.body.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              note.body,
              style: const TextStyle(
                color: BookingDetailPalette.muted,
                fontSize: 14,
                height: 1.6,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.flow,
    required this.fallback,
    required this.hasFallback,
    required this.busy,
    required this.error,
    required this.product,
    required this.onCart,
    required this.onBook,
  });

  final VisitFlow flow;
  final num fallback;
  final bool hasFallback;
  final bool busy;
  final String? error;
  final LiveProduct product;
  final VoidCallback onCart;
  final VoidCallback onBook;

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final quotedTotal = flow.quotedTotal.value;
      final quotedSubtotal = flow.quotedSubtotal.value;
      final quotedVat = flow.quotedVat.value;
      final quoteLoading = flow.quoteLoading.value;
      final serviceDiscount = flow.quotedServiceDiscount.value;
      final matchingProduct =
          flow.product?.id == product.id && flow.service?.id == product.id;
      final total = matchingProduct ? quotedTotal : null;
      final subtotal = matchingProduct ? quotedSubtotal : null;
      final vat = matchingProduct ? quotedVat : null;
      final quoting = matchingProduct && quoteLoading;
      final discount = matchingProduct ? serviceDiscount : null;
      final selection = [
        if (matchingProduct)
          for (final group in product.specs)
            for (final option in group.options)
              if (flow.specChoice[group.id] == option.id) option.label,
      ].join(' · ');
      final amount = total ?? subtotal ?? fallback;
      final label = total != null
          ? 'detail.total'.tr
          : subtotal != null
          ? 'summary.beforeTax'.tr
          : 'detail.priceFrom'.tr;
      return BookingDetailFooter(
        cartKey: const ValueKey('service-open-cart'),
        bookKey: const ValueKey('service-open-book'),
        cartLabel: 'detail.cart'.tr,
        bookLabel: 'detail.confirmOrder'.tr,
        onCart: busy || !matchingProduct ? null : onCart,
        onBook: busy || !matchingProduct ? null : onBook,
        summary: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selection.isNotEmpty)
              Text(
                selection,
                key: const ValueKey('service-selected-summary'),
                style: _meta,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            if (quoting)
              Semantics(
                liveRegion: true,
                child: Text('detail.updatingPrice'.tr, style: _meta),
              )
            else ...[
              Text(label, style: _meta),
              const SizedBox(height: 2),
              if (total == 0)
                ZeroPriceLabel(
                  original: flow.quotedOriginalTotal.value,
                  style: _price.copyWith(fontSize: 18),
                )
              else
                Text(
                  total != null || subtotal != null || hasFallback
                      ? _money(amount)
                      : 'services.priceConsult'.tr,
                  style: _price.copyWith(fontSize: 18),
                ),
              if (total == 0)
                Text('pay.noPaymentRequired'.tr, style: _meta)
              else if (total != null && vat != null)
                Text('${'flow.vat'.tr} ${_money(vat)}', style: _meta)
              else if (total == null && subtotal == null && hasFallback)
                Text('flow.exclVat'.tr, style: _meta),
              if (total != null && total > 0 && discount != null)
                Text(
                  'detail.savings'.trParams({
                    'price': _money(discount.original - discount.current),
                  }),
                  style: _meta.copyWith(fontWeight: FontWeight.w600),
                ),
            ],
            if (error != null && !flow.hasValidQuote)
              Semantics(
                liveRegion: true,
                child: Text(
                  error!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: _meta.copyWith(color: AppColors.danger),
                ),
              ),
          ],
        ),
      );
    });
  }
}

const _title = TextStyle(
  color: BookingDetailPalette.ink,
  fontWeight: FontWeight.w600,
);

const _price = TextStyle(
  color: BookingDetailPalette.ink,
  fontSize: 28,
  height: 1.15,
  fontWeight: FontWeight.w600,
);

const _heading = TextStyle(
  color: BookingDetailPalette.ink,
  fontSize: 16,
  fontWeight: FontWeight.w600,
);

const _groupLabel = TextStyle(
  color: BookingDetailPalette.ink,
  fontSize: 14,
  height: 1.4,
  fontWeight: FontWeight.w600,
);

const _meta = TextStyle(
  color: BookingDetailPalette.muted,
  fontSize: 12,
  height: 1.5,
  fontWeight: FontWeight.w400,
);

const _empty = TextStyle(
  color: BookingDetailPalette.muted,
  fontSize: 12,
  height: 1.5,
);

String _money(num value) => 'AED ${value.toStringAsFixed(2)}';

double _average(List<ReviewNote> notes) {
  if (notes.isEmpty) return 0;
  final total = notes.fold<num>(0, (sum, note) => sum + note.rating);
  if (total <= 0) return 0;
  return double.parse((total / notes.length).toStringAsFixed(1));
}
