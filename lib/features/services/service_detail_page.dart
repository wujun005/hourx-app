import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/analytics/usage_analytics.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/ui/app_feedback.dart';
import 'package:hourx_app/core/ui/links.dart';
import 'package:hourx_app/core/widgets/booking_detail_sections.dart';
import 'package:hourx_app/core/widgets/booking_detail_widgets.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';
import 'package:hourx_app/features/booking/visit_flow.dart';
import 'package:hourx_app/features/commerce/checkout.dart';
import 'package:hourx_app/features/commerce/booking_summary.dart';
import 'package:hourx_app/features/commerce/voucher_quote.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/catalog/live_catalog.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:hourx_app/features/orders/order_repository.dart' show formatAed;
import 'package:hourx_app/features/services/live_detail_view.dart';

class ServiceDetailController extends GetxController {
  ServiceDetailController({String? serviceId}) : _id = serviceId;
  ServiceOffering? offering;
  final product = Rxn<LiveProduct>();
  final loading = false.obs;
  final error = RxnString();
  var _loadSerial = 0;
  Worker? _localeWorker;
  Worker? _catalogWorker;
  String? _id;

  @override
  void onInit() {
    super.onInit();
    final id = Get.arguments;
    if (id is String) {
      _id = id;
    }
    UsageAnalytics.serviceDetail(_id ?? '');
    _resolve();
    _localeWorker = ever(Get.find<LocaleController>().locale, (_) => _load());
  }

  void _resolve() {
    final id = _id;
    if (id == null) return;
    final catalog = Get.find<CatalogRepository>();
    offering = catalog.serviceById(id);
    if (offering == null && catalog is RemoteCatalogRepository) {
      _catalogWorker ??= ever(catalog.tick, (_) {
        offering = catalog.serviceById(id);
        if (offering != null) {
          _catalogWorker?.dispose();
          _catalogWorker = null;
          _load();
        }
      });
    }
    _load();
  }

  Future<void> reload() => _load(force: true);

  Future<void> _load({bool force = false}) async {
    final id = offering?.id ?? _id;
    if (id == null || isClosed) return;
    final catalog = Get.find<CatalogRepository>();
    if (catalog is! RemoteCatalogRepository) return;
    final serial = ++_loadSerial;
    error.value = null;
    loading.value = true;
    try {
      final loaded = await catalog.product(id, force: force);
      if (serial != _loadSerial || isClosed) return;
      product.value = loaded;
      if (offering == null && loaded != null) {
        offering = ServiceOffering(
          id: loaded.id,
          categoryId: CatalogCategory.all,
          nameKey: '',
          summaryKey: '',
          detailKey: '',
          timeKey: '',
          priceFromAed: loaded.minPrice,
          includeKeys: loaded.includes,
          nameI18n: loaded.nameI18n,
          imageUrl: loaded.images.isEmpty ? null : loaded.images.first,
          hasPrice: loaded.hasMinPrice,
          tags: loaded.tags,
        );
      }
      final item = offering;
      if (item != null && loaded != null && Get.isRegistered<VisitFlow>()) {
        final flow = Get.find<VisitFlow>();
        flow.beginService(item);
        flow.useProduct(loaded);
      }
    } catch (failure) {
      if (serial != _loadSerial || isClosed) return;
      error.value = failure is ApiException
          ? failure.message
          : 'detail.missing'.tr;
    } finally {
      if (serial == _loadSerial && !isClosed) loading.value = false;
    }
  }

  @override
  void onClose() {
    ++_loadSerial;
    _localeWorker?.dispose();
    _catalogWorker?.dispose();
    if (Get.isRegistered<VisitFlow>()) {
      final flow = Get.find<VisitFlow>();
      if (flow.product != null && flow.product!.id == (offering?.id ?? _id)) {
        flow.stopSkuPreload();
      }
    }
    super.onClose();
  }
}

class ServiceDetailBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut(ServiceDetailController.new, fenix: true);
  }
}

class ServiceDetailPage extends GetView<ServiceDetailController> {
  const ServiceDetailPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      controller.loading.value;
      controller.product.value;
      final item = controller.offering;
      if (Get.find<CatalogRepository>() is RemoteCatalogRepository &&
          controller.product.value == null) {
        return Scaffold(
          backgroundColor: AppColors.canvas,
          appBar: AppBar(centerTitle: true, title: Text('detail.pageTitle'.tr)),
          body: controller.loading.value
              ? const Center(child: CircularProgressIndicator())
              : Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          controller.error.value ?? 'detail.missing'.tr,
                          textAlign: TextAlign.center,
                          style: AppText.body,
                        ),
                        TextButton(
                          onPressed: controller.reload,
                          child: Text(
                            MaterialLocalizations.of(context)
                                .refreshIndicatorSemanticLabel,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
        );
      }
      if (item == null) {
        return controller.loading.value
            ? const Scaffold(body: Center(child: CircularProgressIndicator()))
            : const MissingScaffold();
      }
      final flow = Get.find<VisitFlow>();
      final live = controller.product.value;
      if (live != null) {
        return LiveDetailView(
          product: live,
          listing: Get.find<CatalogRepository>().serviceById(live.id),
          flow: flow,
          onCart: () => _addToCart(item, flow),
          onBook: (voucher) => _bookNow(item, flow, voucher),
        );
      }
      final title = offeringLabel(item);
      return Scaffold(
        backgroundColor: AppColors.canvas,
        appBar: AppBar(centerTitle: true, title: Text('detail.pageTitle'.tr)),
        body: BookingDetailSections(
          key: ValueKey(item.id),
          tabKeyPrefix: 'service-local-content',
          gallery: SizedBox(
            height: 240,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: _DetailImage(
                url: item.imageUrl,
                fallbackAsset: item.categoryId == CatalogCategory.cleaning,
              ),
            ),
          ),
          intro: [
            const SizedBox(height: 20),
            BookingDetailCard(
              margin: EdgeInsets.zero,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  Text(title, style: AppText.title.copyWith(fontSize: 24)),
                  if (item.hasPrice)
                    Text(
                      formatAed(item.priceFromAed),
                      style: AppText.price.copyWith(fontSize: 20),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 20),
          ],
          sections: [
            BookingDetailSection(
              label: 'detail.tabOverview'.tr,
              child: Text(offeringSummary(item), style: AppText.body),
            ),
            BookingDetailSection(
              label: 'detail.tabIncluded'.tr,
              tabLabel: 'detail.anchorIncluded'.tr,
              child: item.includeKeys.isEmpty
                  ? Text('detail.empty'.tr, style: AppText.body)
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final key in item.includeKeys)
                          BookingDetailFixedOption(label: _line(key)),
                      ],
                    ),
            ),
            BookingDetailSection(
              label: 'detail.tabNotes'.tr,
              tabLabel: 'detail.anchorTerms'.tr,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.detailKey.tr, style: AppText.body),
                  TextButton(
                    onPressed: openTerms,
                    child: Text('flow.policy'.tr),
                  ),
                ],
              ),
            ),
            BookingDetailSection(
              label: 'detail.tabReviews'.tr,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('detail.emptyReviews'.tr, style: AppText.label),
                  Text('detail.emptyReviewsHint'.tr, style: AppText.body),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: DecoratedBox(
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: AppColors.line)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'meta.fromPrice'.trParams({
                            'price': moneyDigits(item.priceFromAed),
                          }),
                          style: AppText.price.copyWith(fontSize: 18),
                        ),
                        Text('flow.exclVat'.tr, style: AppText.body),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: HourxButton(
                      label: 'flow.choose'.tr,
                      busy: controller.loading.value,
                      onPressed: () {
                        flow.beginService(item);
                        _showOptions(context, flow);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    });
  }

  Future<void> _addToCart(ServiceOffering item, VisitFlow flow) =>
      _configureBooking(item, flow, 'cart');

  Future<void> _bookNow(
    ServiceOffering item,
    VisitFlow flow, [
    VoucherQuote? voucher,
  ]) => _configureBooking(item, flow, 'book', voucher: voucher);

  Future<void> _configureBooking(
    ServiceOffering item,
    VisitFlow flow,
    String mode, {
    VoucherQuote? voucher,
  }) async {
    if (flow.service?.id == item.id) flow.stopSkuPreload();
    if (flow.service?.id != item.id || !await flow.ensureQuote()) {
      showToast('flow.placeFailed'.tr);
      return;
    }
    final payload = flow.skuPayload();
    if (payload == null) {
      showToast('flow.placeFailed'.tr);
      return;
    }
    await Get.toNamed(
      AppRoutes.confirm,
      arguments: CheckoutDraft(
        mode: mode,
        title: flow.title.isEmpty ? offeringLabel(item) : flow.title,
        spuId: item.id,
        skuDetail: payload,
        imageUrl: flow.product?.images.firstOrNull ?? item.imageUrl,
        subtotal: flow.subtotal,
        tax: flow.vat,
        total: flow.total,
        originalSubtotal: flow.quotedOriginalSubtotal.value,
        originalTotal: flow.quotedOriginalTotal.value,
        voucher: voucher,
        selections: describeBookingSelection(flow),
        scopeHtml: flow.product?.contentHtml ?? '',
        noticeHtml: flow.product?.noticeHtml ?? '',
      ),
    );
  }

  void _showOptions(BuildContext context, VisitFlow flow) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.paper,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: DraggableScrollableSheet(
            expand: false,
            initialChildSize: 0.76,
            minChildSize: 0.5,
            maxChildSize: 0.94,
            builder: (context, scroll) {
              return Obx(() {
                flow.homeKind.value;
                flow.sizeKey.value;
                flow.qty.length;
                flow.specChoice.length;
                flow.skuOffersReady.value;
                flow.quotedTotal.value;
                final product = flow.product;
                return ListView(
                  controller: scroll,
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('detail.options'.tr, style: AppText.title),
                              const SizedBox(height: 4),
                              Text(flow.title, style: AppText.body),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'detail.closeOptions'.tr,
                          onPressed: () => Navigator.pop(context),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                    const Divider(height: 22),
                    if (product != null) ...[
                      for (final group in product.specs) ...[
                        Text(group.label, style: AppText.label),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final option in flow.visibleOptions(group))
                              HourxChip(
                                label: option.label,
                                selected:
                                    flow.specChoice[group.id] == option.id,
                                onTap: () =>
                                    flow.selectSpec(group.id, option.id),
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),
                      ],
                      if (product.addons.isNotEmpty)
                        Text(
                          'flow.extras'.tr,
                          style: AppText.label.copyWith(fontSize: 16),
                        ),
                      const SizedBox(height: 8),
                      for (final extra in product.addons)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '${extra.label} · ${formatAed(extra.price)}',
                                  style: AppText.label,
                                ),
                              ),
                              _Stepper(
                                value: flow.qty[extra.id] ?? 0,
                                onChanged: (delta) =>
                                    flow.changeQty(extra.id, delta),
                              ),
                            ],
                          ),
                        ),
                    ] else ...[
                      Text('flow.yourHome'.tr, style: AppText.label),
                      const SizedBox(height: 8),
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: _KindButton(
                                label: 'flow.apartment'.tr,
                                icon: Icons.apartment,
                                selected: flow.homeKind.value == 'apartment',
                                onTap: () => flow.homeKind.value = 'apartment',
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _KindButton(
                                label: 'flow.villa'.tr,
                                icon: Icons.home_outlined,
                                selected: flow.homeKind.value == 'villa',
                                onTap: () => flow.homeKind.value = 'villa',
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text('flow.homeSize'.tr, style: AppText.label),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: flow.sizeKey.value,
                        decoration: const InputDecoration(),
                        items: [
                          for (final key in homeSizeKeys)
                            DropdownMenuItem(value: key, child: Text(key.tr)),
                        ],
                        onChanged: (value) {
                          if (value != null) flow.sizeKey.value = value;
                        },
                      ),
                      const SizedBox(height: 18),
                      Text(
                        'flow.extras'.tr,
                        style: AppText.label.copyWith(fontSize: 16),
                      ),
                      const SizedBox(height: 8),
                      for (final extra in visitExtras)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.countertops_outlined,
                                color: AppColors.ink,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  extra.labelKey.tr,
                                  style: AppText.label,
                                ),
                              ),
                              _Stepper(
                                value: flow.qty[extra.id] ?? 0,
                                onChanged: (delta) =>
                                    flow.changeQty(extra.id, delta),
                              ),
                            ],
                          ),
                        ),
                    ],
                    const Divider(),
                    _PriceRow('flow.service'.tr, formatAed(flow.subtotal)),
                    _PriceRow('flow.vat'.tr, formatAed(flow.vat)),
                    _PriceRow(
                      'flow.total'.tr,
                      formatAed(flow.total),
                      strong: true,
                    ),
                    const SizedBox(height: 16),
                    HourxButton(
                      label: 'flow.continue'.tr,
                      onPressed: () {
                        Navigator.pop(context);
                        Get.toNamed(AppRoutes.booking);
                      },
                    ),
                  ],
                );
              });
            },
          ),
        );
      },
    );
  }
}

String _line(String key) {
  if (key.startsWith('svc.') ||
      key.startsWith('pkg.') ||
      key.startsWith('flow.')) {
    return key.tr;
  }
  return key;
}

class _KindButton extends StatelessWidget {
  const _KindButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.mintSoft : AppColors.paper,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.all(8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? AppColors.mint : AppColors.line,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: AppColors.ink),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: AppText.label.copyWith(color: AppColors.ink),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({required this.value, required this.onChanged});

  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton(
          onPressed: value == 0 ? null : () => onChanged(-1),
          icon: const Icon(Icons.remove_circle_outline),
        ),
        Text('$value', style: AppText.label),
        IconButton(
          onPressed: () => onChanged(1),
          icon: const Icon(Icons.add_circle_outline),
        ),
      ],
    );
  }
}

class _DetailImage extends StatelessWidget {
  const _DetailImage({required this.url, required this.fallbackAsset});

  final String? url;
  final bool fallbackAsset;

  @override
  Widget build(BuildContext context) {
    if (url != null && url!.isNotEmpty) {
      return Image.network(
        url!,
        fit: BoxFit.cover,
        cacheWidth:
            (MediaQuery.sizeOf(context).width *
                    MediaQuery.devicePixelRatioOf(context))
                .round()
                .clamp(320, 1600),
        errorBuilder: (_, _, _) => const ColoredBox(color: AppColors.canvas),
      );
    }
    if (fallbackAsset) {
      return Image.asset(
        'assets/images/living-room.jpg',
        fit: BoxFit.cover,
        cacheWidth: 900,
      );
    }
    return const ColoredBox(color: AppColors.canvas);
  }
}

class _PriceRow extends StatelessWidget {
  const _PriceRow(this.label, this.value, {this.strong = false});

  final String label;
  final String value;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final style = strong
        ? AppText.label.copyWith(fontSize: 16)
        : AppText.body.copyWith(color: AppColors.ink);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: HourxAmountRow(
        label: label,
        amount: value,
        labelStyle: style,
        amountStyle: style,
      ),
    );
  }
}
