import 'package:flutter/material.dart';
import 'package:hourx_app/app/theme/app_theme.dart';

class BookingDetailGallery extends StatelessWidget {
  const BookingDetailGallery({
    super.key,
    required this.images,
    required this.controller,
    required this.index,
    required this.onChanged,
    required this.previousLabel,
    required this.nextLabel,
    this.placeholder,
    this.countKey,
  });

  final List<String> images;
  final PageController controller;
  final int index;
  final ValueChanged<int> onChanged;
  final String previousLabel;
  final String nextLabel;
  final Widget? placeholder;
  final Key? countKey;

  @override
  Widget build(BuildContext context) {
    final fallback =
        placeholder ??
        const Center(
          child: Icon(Icons.photo_outlined, size: 36, color: AppColors.mist),
        );
    return SizedBox(
      height: 240,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: ColoredBox(
          color: const Color(0xFFECE8E1),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (images.isEmpty)
                fallback
              else
                PageView.builder(
                  controller: controller,
                  itemCount: images.length,
                  onPageChanged: onChanged,
                  itemBuilder: (context, page) => Image.network(
                    images[page],
                    fit: BoxFit.cover,
                    cacheWidth:
                        (MediaQuery.sizeOf(context).width *
                                MediaQuery.devicePixelRatioOf(context))
                            .round()
                            .clamp(320, 1600),
                    errorBuilder: (_, _, _) => fallback,
                  ),
                ),
              if (images.length > 1) ...[
                Positioned(
                  bottom: 8,
                  left: 16,
                  right: 16,
                  child: Row(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (var page = 0; page < images.length; page++)
                                  Container(
                                    width: page == index ? 15 : 6,
                                    height: 6,
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: page == index
                                          ? Colors.white
                                          : Colors.white60,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: AppColors.ink.withValues(alpha: .72),
                          borderRadius: BorderRadius.circular(22),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _arrow(context, previousLabel, -1),
                            Text(
                              '${index + 1} / ${images.length}',
                              key: countKey,
                              style: AppText.label.copyWith(
                                color: Colors.white,
                                fontSize: 11,
                              ),
                            ),
                            _arrow(context, nextLabel, 1),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _arrow(BuildContext context, String label, int step) => IconButton(
    tooltip: label,
    onPressed: () => controller.animateToPage(
      (index + step) % images.length,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    ),
    style: IconButton.styleFrom(
      foregroundColor: Colors.white,
      minimumSize: const Size(40, 40),
      padding: EdgeInsets.zero,
    ),
    icon: Icon(
      (step < 0) == (Directionality.of(context) == TextDirection.ltr)
          ? Icons.chevron_left_rounded
          : Icons.chevron_right_rounded,
      size: 18,
    ),
  );
}

const bookingDetailContentWidth = 768.0;

class BookingDetailFooter extends StatelessWidget {
  const BookingDetailFooter({
    super.key,
    required this.summary,
    required this.cartLabel,
    required this.bookLabel,
    required this.onCart,
    required this.onBook,
    this.cartKey,
    this.bookKey,
  });

  final Widget summary;
  final String cartLabel;
  final String bookLabel;
  final VoidCallback? onCart;
  final VoidCallback? onBook;
  final Key? cartKey;
  final Key? bookKey;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(top: BorderSide(color: AppColors.line)),
      boxShadow: [
        BoxShadow(
          color: Color(0x140F172A),
          blurRadius: 24,
          offset: Offset(0, -8),
        ),
      ],
    ),
    child: SafeArea(
      top: false,
      child: Align(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: bookingDetailContentWidth + 32,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: LayoutBuilder(
              builder: (context, box) {
                final cart = OutlinedButton(
                  key: cartKey,
                  onPressed: onCart,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 4,
                    ),
                    side: const BorderSide(color: AppColors.line),
                    foregroundColor: AppColors.ink,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.shopping_cart_outlined, size: 18),
                      const SizedBox(height: 2),
                      Text(
                        cartLabel,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 10, height: 1.2),
                      ),
                    ],
                  ),
                );
                final book = FilledButton(
                  key: bookKey,
                  onPressed: onBook,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 6,
                    ),
                    backgroundColor: AppColors.ink,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: Text(
                    bookLabel,
                    textAlign: TextAlign.center,
                    style: AppText.label.copyWith(
                      color: Colors.white,
                      fontSize: 13,
                      height: 1.2,
                    ),
                  ),
                );
                final cartWidth = (box.maxWidth * .22).clamp(68.0, 82.0);
                final bookWidth = (box.maxWidth * .29).clamp(92.0, 108.0);
                final largeText =
                    MediaQuery.textScalerOf(context).scale(14) > 18;
                if (largeText || box.maxWidth < 280) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      summary,
                      const SizedBox(height: 8),
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: cart),
                            const SizedBox(width: 8),
                            Expanded(child: book),
                          ],
                        ),
                      ),
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: summary),
                    const SizedBox(width: 8),
                    IntrinsicHeight(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(width: cartWidth, child: cart),
                          const SizedBox(width: 8),
                          SizedBox(width: bookWidth, child: book),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    ),
  );
}

/// The same booking presentation is used for services and package options.
abstract final class BookingDetailPalette {
  static const ink = AppColors.ink;
  static const muted = AppColors.mist;
  static const line = AppColors.line;
  static const teal = AppColors.mintInk;
  static const priceBg = AppColors.sandSoft;
}

class BookingDetailCard extends StatelessWidget {
  const BookingDetailCard({
    super.key,
    required this.child,
    this.margin,
    this.padding,
  });

  final Widget child;
  final EdgeInsetsGeometry? margin;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: margin ?? const EdgeInsets.fromLTRB(16, 12, 16, 0),
    child: Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: BookingDetailPalette.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: padding ?? const EdgeInsets.all(16),
        child: child,
      ),
    ),
  );
}

class BookingDetailOption extends StatelessWidget {
  const BookingDetailOption({
    super.key,
    required this.label,
    this.remark,
    required this.selected,
    this.onTap,
  });

  final String label;
  final String? remark;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    enabled: onTap != null,
    child: Material(
      color: selected
          ? const Color(0xFFF4EEE5)
          : onTap == null
          ? AppColors.canvas
          : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: selected ? const Color(0xFFA88F6C) : BookingDetailPalette.line,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: AppText.label.copyWith(
                    fontSize: 14,
                    height: 1.25,
                    fontWeight: FontWeight.w600,
                    color: onTap == null
                        ? BookingDetailPalette.muted
                        : selected
                        ? const Color(0xFF59462B)
                        : BookingDetailPalette.ink,
                  ),
                ),
                if (remark?.trim().isNotEmpty == true) ...[
                  const SizedBox(height: 3),
                  Text(
                    remark!,
                    textAlign: TextAlign.center,
                    style: AppText.body.copyWith(
                      fontSize: 12,
                      height: 1.4,
                      color: BookingDetailPalette.muted,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class BookingDetailFixedOption extends StatelessWidget {
  const BookingDetailFixedOption({super.key, required this.label, this.remark});

  final String label;
  final String? remark;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(top: 2),
          child: Icon(
            Icons.check_circle_outline_rounded,
            color: BookingDetailPalette.teal,
            size: 19,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: AppText.body.copyWith(color: BookingDetailPalette.ink),
              ),
              if (remark?.trim().isNotEmpty == true) ...[
                const SizedBox(height: 2),
                Text(remark!, style: AppText.body.copyWith(fontSize: 12)),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

class BookingDetailPrice extends StatelessWidget {
  const BookingDetailPrice({
    super.key,
    required this.label,
    required this.amount,
    this.original,
    this.saving,
    this.perVisit,
  });

  final String label;
  final num amount;
  final num? original;
  final num? saving;
  final String? perVisit;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    decoration: BoxDecoration(
      color: BookingDetailPalette.priceBg,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: AppColors.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppText.label.copyWith(
            fontSize: 12,
            color: BookingDetailPalette.muted,
          ),
        ),
        const SizedBox(height: 6),
        LayoutBuilder(
          builder: (context, constraints) => Wrap(
            spacing: 10,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: constraints.maxWidth),
                child: Text(
                  'AED ${amount.toStringAsFixed(2)}',
                  style: AppText.price.copyWith(
                    color: BookingDetailPalette.ink,
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                    height: 1.15,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (original != null && original! > amount)
                Text(
                  'AED ${original!.toStringAsFixed(2)}',
                  style: AppText.body.copyWith(
                    fontSize: 12,
                    decoration: TextDecoration.lineThrough,
                  ),
                ),
              if (saving != null && saving! > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.mintSoft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '− AED ${saving!.toStringAsFixed(2)}',
                    style: AppText.label.copyWith(
                      fontSize: 12,
                      color: BookingDetailPalette.teal,
                    ),
                  ),
                ),
              if (perVisit?.isNotEmpty == true)
                Text(perVisit!, style: AppText.body.copyWith(fontSize: 12)),
            ],
          ),
        ),
      ],
    ),
  );
}
