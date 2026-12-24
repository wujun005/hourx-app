import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/widgets/booking_detail_widgets.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/catalog/live_catalog.dart';
import 'package:hourx_app/features/commerce/booking_summary.dart';
import 'package:hourx_app/features/commerce/voucher_quote.dart';
import 'package:hourx_app/features/commerce/checkout.dart';
import 'package:hourx_app/features/commerce/zero_price.dart';
import 'package:hourx_app/features/orders/order_repository.dart';
import 'package:hourx_app/features/packages/package_specs.dart';
import 'package:hourx_app/features/packages/package_visit_quota.dart';

export 'package_specs.dart';
export 'package_visit_quota.dart' show packageVisitCount;

/// Match the C/H5 flag contract: only an explicit numeric zero is unavailable.
/// Missing and unrecognised legacy flags remain offered.
bool packageSkuOffered(dynamic valid) {
  if (valid == null || valid == '') return true;
  if (valid is bool) return valid;
  final text = '$valid'.trim();
  final number = text.isEmpty ? 0 : num.tryParse(text);
  return number == null || !number.isFinite || number != 0;
}

class PackagePurchaseItem {
  const PackagePurchaseItem({
    required this.key,
    required this.spuId,
    required this.label,
    required this.options,
    this.packageItemId,
    this.visits,
    this.bindType = 0,
    this.selectable = true,
  });
  final String key;
  final String spuId;
  final String label;
  final String? packageItemId;
  final int? visits;
  final List<PackageSku> options;
  final int bindType;
  final bool selectable;
}

class PackagePurchasePlan {
  const PackagePurchasePlan({
    required this.items,
    required this.subtotal,
    this.visits = 0,
  });
  final List<PackagePurchaseItem> items;
  final num? subtotal;
  final int visits;
  List<PackageSpecItem> get specItems => [
    for (final item in items)
      if (item.selectable) PackageSpecItem(item.key, item.options),
  ];
  List<PackageSharedSpec> get sharedSpecs => findPackageSharedSpecs(specItems);
  Map<String, String> get initialSelections {
    final initial = {for (final item in items) item.key: item.options.first.id};
    return resolvePackageSharedSpecs(
          specItems,
          sharedSpecs,
          initial,
          preserveLocal: false,
        ) ??
        initial;
  }
  // Catalog subtotal is indicative only. Checkout always uses a server quote.

  static PackagePurchasePlan? parse(dynamic payload) {
    if (payload is! Map) return null;
    final raw = payload['displaySalePrice'] ?? payload['salePrice'];
    final amount = raw is num ? raw : num.tryParse('$raw');
    if (raw != null && (amount == null || !amount.isFinite || amount < 0)) {
      return null;
    }
    final items = <PackagePurchaseItem>[];
    if (payload['items'] is! List ||
        (payload['items'] as List).any((item) => item is! Map)) {
      return null;
    }
    final limit = packageVisitLimit(payload);
    final keys = <String>{};
    for (final (index, row) in mapList(payload['items']).indexed) {
      final spuId = packagePositiveId(row['spuId']);
      final visits = limit ?? num.tryParse('${row['redeemTimes'] ?? 0}') ?? 0;
      final itemId = packagePositiveId(row['packageItemId']);
      if ((spuId == null && itemId == null) || visits <= 0 || visits % 1 != 0) {
        return null;
      }
      final bindType = int.tryParse('${row['bindType']}') ?? 0;
      final selectable =
          bindType != 2 &&
          (bindType == 1 || mapList(row['skuOptions']).isNotEmpty);
      final options = <PackageSku>[];
      for (final sku in mapList(row['skuOptions'])) {
        final id = packagePositiveId(sku['skuId']);
        final valid = sku['valid'];
        if (id == null ||
            !packageSkuOffered(valid) ||
            options.any((option) => option.id == id)) {
          continue;
        }
        options.add(
          PackageSku(
            id,
            _spec(sku['specI18n']),
            parts: _specParts(sku['specI18n']),
          ),
        );
      }
      final fixed = packagePositiveId(row['skuId']);
      if (selectable && options.isEmpty) return null;
      if (!selectable && fixed == null) return null;
      if (!selectable && fixed != null) {
        options
          ..clear()
          ..add(
            PackageSku(
              fixed,
              _spec(row['specI18n']),
              parts: _specParts(row['specI18n']),
            ),
          );
      }
      if (options.isEmpty) return null;
      final key = itemId ?? '$spuId:$index';
      if (!keys.add(key)) return null;
      items.add(
        PackagePurchaseItem(
          key: key,
          spuId: spuId ?? '',
          packageItemId: itemId,
          visits: visits.toInt(),
          label: packageLocalized(
            row['spuNameI18n'],
            catalogDisplayText(row['spuName']) ??
                catalogDisplayText(row['spuEnglishName']) ??
                '',
          ),
          options: options,
          bindType: bindType,
          selectable: selectable,
        ),
      );
    }
    if (items.isEmpty) return null;
    return PackagePurchasePlan(
      items: items,
      subtotal: amount,
      visits: packageVisitCount(payload),
    );
  }

  PackagePurchaseChoice? choiceFor(Map<String, String> choices) {
    if (choices.length != items.length ||
        items.any(
          (item) =>
              !item.options.any((option) => option.id == choices[item.key]),
        )) {
      return null;
    }
    return PackagePurchaseChoice(
      firstSpuId: items.first.spuId,
      firstSkuId: choices[items.first.key]!,
      chosenSkuIds: Map.unmodifiable(choices),
      selections: [
        for (final item in items)
          if (item.selectable)
            {
              if (item.packageItemId != null)
                'packageItemId': apiId(item.packageItemId!),
              if (item.spuId.isNotEmpty) 'spuId': apiId(item.spuId),
              'skuId': apiId(choices[item.key]!),
            },
      ],
    );
  }

  @Deprecated('Use choiceFor; every included service is scheduled at checkout.')
  PackagePurchaseChoice? choose(
    Map<String, String> choices,
    String firstItemKey,
  ) {
    final choice = choiceFor(choices);
    final first = items.where((item) => item.key == firstItemKey).firstOrNull;
    if (choice == null || first == null) return null;
    return PackagePurchaseChoice(
      firstSpuId: first.spuId,
      firstSkuId: choices[first.key]!,
      selections: choice.selections,
      chosenSkuIds: choice.chosenSkuIds,
    );
  }
}

class PackagePurchaseChoice {
  const PackagePurchaseChoice({
    required this.firstSpuId,
    required this.firstSkuId,
    required this.selections,
    this.chosenSkuIds = const {},
  });
  final String firstSpuId;
  final String firstSkuId;
  final List<Map<String, dynamic>> selections;
  final Map<String, String> chosenSkuIds;
}

/// Resolve the cart's stored selections against every current package line,
/// including fixed SKUs that are omitted from the cart's selections array.
List<Map<String, dynamic>>? cartPackageServices(
  dynamic detail, {
  required String packageId,
  required List<Map<String, dynamic>> selections,
}) {
  if (detail is! Map) return null;
  final returnedId = packagePositiveId(detail['id'] ?? detail['packageId']);
  if (returnedId != null && returnedId != packageId) return null;
  final plan = PackagePurchasePlan.parse(detail);
  if (plan == null) return null;
  final byItem = <String, String>{};
  final bySpu = <String, String>{};
  for (final selection in selections) {
    final itemId = packagePositiveId(selection['packageItemId']);
    final spuId = packagePositiveId(selection['spuId']);
    final sku = packagePositiveId(selection['skuId']);
    final key = itemId ?? spuId;
    final map = itemId == null ? bySpu : byItem;
    if (key == null || sku == null || map.containsKey(key)) return null;
    map[key] = sku;
  }
  final usedItems = <String>{};
  final usedSpus = <String>{};
  final services = <Map<String, dynamic>>[];
  for (final item in plan.items) {
    if (item.spuId.isEmpty) return null;
    final itemId = item.packageItemId;
    final byItemSku = byItem[itemId];
    final sku = byItemSku ?? bySpu[item.spuId];
    if (byItemSku != null) {
      usedItems.add(itemId!);
    } else if (sku != null) {
      usedSpus.add(item.spuId);
    }
    final option = sku == null && !item.selectable
        ? item.options.single
        : item.options.firstWhereOrNull((option) => option.id == sku);
    if (option == null) return null;
    services.add({
      'spuId': item.spuId,
      'skuId': option.id,
      'name': item.label,
      'spec': option.label,
      'redeemTimes': item.visits,
    });
  }
  if (usedItems.length != byItem.length || usedSpus.length != bySpu.length) {
    return null;
  }
  return services;
}

class PackagePriceQuote {
  const PackagePriceQuote({
    required this.subtotal,
    required this.tax,
    required this.total,
    this.original,
    this.saved,
    this.discount,
    this.campaign,
  });
  final num subtotal;
  final num tax;
  final num total;
  final num? original;
  final num? saved;
  final num? discount;
  final PackageCampaignPrice? campaign;

  /// Only the comparison price needs VAT here. Keep the actual bill exactly
  /// as quoted. /client/package/price returns the list price before VAT and
  /// rounds 5% VAT half-up to the nearest fil before adding it.
  num? get originalTotal {
    final price = original;
    if (price == null || price <= subtotal || !price.isFinite || total != 0) {
      return null;
    }
    final rawFils = price * 100;
    if (!rawFils.isFinite || (rawFils - rawFils.round()).abs() > 0.0001) {
      return null;
    }
    final fils = rawFils.round();
    return (fils + (fils * 5 + 50) ~/ 100) / 100;
  }

  static PackagePriceQuote? parse(dynamic value) {
    if (value is! Map) return null;

    final subtotal = _quoteAmount(value['salePrice']);
    final tax = _quoteAmount(value['taxPrice']);
    final total = _quoteAmount(value['totalPriceWithTax']);
    if (subtotal == null ||
        tax == null ||
        total == null ||
        (total == 0 && (subtotal != 0 || tax != 0)) ||
        (subtotal + tax - total).abs() > 0.02) {
      return null;
    }
    final original = _quoteAmount(value['originalPrice']);
    final saved = _quoteAmount(value['savedPrice']);
    final discount = _quoteAmount(value['discount']);
    if (value['originalPrice'] != null && original == null ||
        value['savedPrice'] != null && saved == null ||
        value['discount'] != null && (discount == null || discount <= 0)) {
      return null;
    }
    return PackagePriceQuote(
      subtotal: subtotal,
      tax: tax,
      total: total,
      original: original,
      saved: saved,
      discount: discount,
      campaign: PackageCampaignPrice.parse(value['campaign'], subtotal),
    );
  }

  bool samePrice(PackagePriceQuote other) =>
      (subtotal - other.subtotal).abs() < 0.005 &&
      (tax - other.tax).abs() < 0.005 &&
      (total - other.total).abs() < 0.005;
  BookingAmounts get amounts =>
      BookingAmounts(subtotal: subtotal, tax: tax, total: total);
}

num? _quoteAmount(Object? value) {
  final parsed = value is num ? value : num.tryParse('$value');
  return parsed != null && parsed.isFinite && parsed >= 0 ? parsed : null;
}

class PackageCampaignPrice {
  const PackageCampaignPrice._(this.name, this.basePackagePrice, this.savings);

  final String name;
  final num basePackagePrice;
  final num savings;

  static PackageCampaignPrice? parse(Object? value, num subtotal) {
    if (value is! Map || packagePositiveId(value['id']) == null) return null;
    final base = _quoteAmount(value['basePackagePrice']);
    final savings = _quoteAmount(value['savings']);
    if (base == null ||
        savings == null ||
        base <= subtotal ||
        savings <= 0 ||
        (base - savings - subtotal).abs() >= 0.005) {
      return null;
    }
    return PackageCampaignPrice._(
      packageLocalized(value['nameI18n']),
      base,
      savings,
    );
  }
}

/// Equal-width facts use only supplied metadata, with one accessible label per
/// fact. The numeric emphasis does not alter translated text or invent values.
class PackageShopFacts extends StatelessWidget {
  const PackageShopFacts({
    super.key,
    this.visits,
    this.validDays,
    this.services,
  });
  final int? visits, validDays, services;

  @override
  Widget build(BuildContext context) {
    final facts = <({String label, String number})>[
      if (visits != null && visits! > 0)
        (
          label: (visits == 1 ? 'meta.visit' : 'meta.visits').trParams({
            'count': '$visits',
          }),
          number: '$visits',
        ),
      if (validDays != null && validDays! > 0)
        (
          label: 'pkg.validDays'.trParams({'days': '$validDays'}),
          number: '$validDays',
        ),
      if (services != null && services! > 0)
        (
          label: (services == 1 ? 'pkg.design.service' : 'pkg.design.services')
              .trParams({'count': '$services'}),
          number: '$services',
        ),
    ];
    if (facts.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 13),
      decoration: BoxDecoration(
        color: AppColors.sandSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, fact) in facts.indexed)
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    border: index == 0
                        ? null
                        : const BorderDirectional(
                            start: BorderSide(color: AppColors.line),
                          ),
                  ),
                  child: Center(
                    child: Text.rich(
                      TextSpan(children: _factSpans(fact.label, fact.number)),
                      textAlign: TextAlign.center,
                      style: AppText.label.copyWith(
                        fontSize: 12,
                        height: 1.5,
                        color: AppColors.mist,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<InlineSpan> _factSpans(String label, String number) {
    final index = label.indexOf(number);
    if (index < 0) return [TextSpan(text: label)];
    return [
      TextSpan(text: label.substring(0, index)),
      TextSpan(
        text: number,
        style: AppText.price.copyWith(fontSize: 21, height: 1.2),
      ),
      TextSpan(text: label.substring(index + number.length)),
    ];
  }
}

List<CheckoutSelection> describePackagePurchase(
  PackagePurchasePlan plan,
  PackagePurchaseChoice choice,
) {
  final descriptions = <CheckoutSelection>[];
  for (final item in plan.items) {
    final selection = choice.selections
        .where(
          (entry) =>
              '${entry['spuId']}' == item.spuId &&
              (item.packageItemId == null ||
                  '${entry['packageItemId']}' == item.packageItemId),
        )
        .firstOrNull;
    final option = item.options
        .where(
          (option) =>
              option.id ==
              (choice.chosenSkuIds[item.key] ?? '${selection?['skuId']}'),
        )
        .firstOrNull;
    if (option == null) continue;
    descriptions.add(
      CheckoutSelection(
        label: item.label.isEmpty ? 'orders.service'.tr : item.label,
        value: [
          option.label.isEmpty ? 'confirm.inPackage'.tr : option.label,
          if (item.visits != null)
            (item.visits == 1 ? 'meta.visit' : 'meta.visits').trParams({
              'count': '${item.visits}',
            }),
        ].join(' · '),
      ),
    );
  }
  return descriptions;
}

Future<bool?> reviewPackagePurchase(
  BuildContext context, {
  required String title,
  required PackagePurchasePlan plan,
  required PackagePurchaseChoice choice,
  required BookingAmounts amounts,
  num? originalTotal,
  PackageCampaignPrice? campaign,
  VoucherQuote? voucher,
  bool priceChanged = false,
  List<CheckoutSelection>? selections,
}) => showModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: false,
  backgroundColor: AppColors.canvas,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
  ),
  clipBehavior: Clip.antiAlias,
  builder: (context) {
    final services = selections ?? describePackagePurchase(plan, choice);
    final free = amounts.total == 0 && voucher == null;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.9,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 18),
                    decoration: BoxDecoration(
                      color: AppColors.line,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                Text('flow.reviewTitle'.tr, style: AppText.pageTitle),
              ],
            ),
          ),
          Flexible(
            fit: FlexFit.loose,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('pkg.design.reviewHint'.tr, style: AppText.body),
                  const SizedBox(height: 12),
                  if (priceChanged) ...[
                    _PackageNotice(
                      icon: Icons.info_outline_rounded,
                      text: 'summary.priceUpdated'.tr,
                    ),
                    const SizedBox(height: 12),
                  ],
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.ink,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        const SizedBox.square(
                          dimension: 30,
                          child: Icon(
                            Icons.inventory_2_outlined,
                            color: AppColors.sand,
                            size: 24,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: AppText.title.copyWith(
                                  color: Colors.white,
                                ),
                              ),
                              if (plan.visits > 0) ...[
                                const SizedBox(height: 4),
                                Text(
                                  (plan.visits == 1
                                          ? 'meta.visit'
                                          : 'meta.visits')
                                      .trParams({'count': '${plan.visits}'}),
                                  style: AppText.label.copyWith(
                                    color: AppColors.heroMuted,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text('pkg.design.reviewServices'.tr, style: AppText.label),
                  const SizedBox(height: 12),
                  _PackagePanel(
                    padding: EdgeInsets.zero,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (index, service) in services.indexed) ...[
                          if (index > 0)
                            const Divider(height: 1, indent: 16, endIndent: 16),
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _ServiceNumber(index + 1, compact: true),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(service.label, style: AppText.label),
                                      const SizedBox(height: 5),
                                      Text(service.value, style: AppText.body),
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
                  const SizedBox(height: 16),
                  Text('pkg.design.reviewPrice'.tr, style: AppText.label),
                  const SizedBox(height: 12),
                  _PackagePanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (campaign != null) ...[
                          _PackagePriceLine(
                            label: 'pkg.basePriceBeforeCampaign'.tr,
                            amount: campaign.basePackagePrice,
                          ),
                          _PackagePriceLine(
                            label: 'pkg.campaignDiscount'.tr,
                            amount: -campaign.savings,
                          ),
                        ],
                        if (free)
                          ZeroPriceTotal(
                            label: 'summary.totalInclTax'.tr,
                            original: originalTotal,
                          )
                        else ...[
                          if (amounts.subtotal != null)
                            _PackagePriceLine(
                              label: 'summary.beforeTax'.tr,
                              amount: amounts.subtotal!,
                            ),
                          if (amounts.tax != null)
                            _PackagePriceLine(
                              label: 'confirm.vat'.tr,
                              amount: amounts.tax!,
                            ),
                          if (amounts.total != null) ...[
                            const Divider(height: 16),
                            _PackagePriceLine(
                              label: 'summary.totalInclTax'.tr,
                              amount: amounts.total!,
                              strong: true,
                            ),
                          ],
                          if (amounts.subtotal == null || amounts.tax == null)
                            Text('cart.taxPending'.tr, style: AppText.body),
                        ],
                        BookingPriceSummary(
                          title: '',
                          subtotal: amounts.subtotal,
                          tax: amounts.tax,
                          total: amounts.total,
                          showAmounts: false,
                          voucher: voucher,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          DecoratedBox(
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: AppColors.line)),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.ink,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(52),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 16,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      onPressed: () => Navigator.pop(context, true),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Flexible(
                            child: Text(
                              'orders.continue'.tr,
                              textAlign: TextAlign.center,
                            ),
                          ),
                          const SizedBox(width: 12),
                          const Icon(Icons.arrow_forward_rounded, size: 19),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: Text(
                        'account.cancel'.tr,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  },
);

Future<PackagePurchaseChoice?> selectPackagePurchase(
  BuildContext context,
  PackagePurchasePlan plan,
) {
  var selections = plan.initialSelections;
  return showDialog<PackagePurchaseChoice>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        backgroundColor: AppColors.canvas,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        titlePadding: const EdgeInsets.fromLTRB(16, 20, 16, 12),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16),
        actionsPadding: const EdgeInsets.all(16),
        actionsOverflowButtonSpacing: 8,
        title: Text('pkg.chooseSku'.tr, style: AppText.title),
        content: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: PackageOptions(
              plan: plan,
              selections: selections,
              onChanged: (value) => update(() => selections = value),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('account.cancel'.tr),
          ),
          FilledButton(
            onPressed: plan.choiceFor(selections) == null
                ? null
                : () => Navigator.pop(context, plan.choiceFor(selections)),
            child: Text('flow.review'.tr, textAlign: TextAlign.center),
          ),
        ],
      ),
    ),
  );
}

/// Shared fields solve against actual SKU rows. Toggling back to shared mode
/// must preserve service-specific choices or explain the incompatibility.
class PackageOptions extends StatefulWidget {
  const PackageOptions({
    super.key,
    required this.plan,
    required this.selections,
    required this.onChanged,
    this.enabled = true,
    this.initialSeparate = false,
    this.onModeChanged,
  });
  final PackagePurchasePlan plan;
  final Map<String, String> selections;
  final ValueChanged<Map<String, String>> onChanged;
  final bool enabled;
  final bool initialSeparate;
  final ValueChanged<bool>? onModeChanged;
  @override
  State<PackageOptions> createState() => _PackageOptionsState();
}

class _PackageOptionsState extends State<PackageOptions> {
  bool _separate = false;
  bool _conflict = false;
  List<PackageSharedSpec> get _shared =>
      _separate ? const [] : widget.plan.sharedSpecs;

  @override
  void initState() {
    super.initState();
    _separate = widget.initialSeparate;
  }

  void _toggle() {
    if (!widget.enabled) return;
    if (!_separate) {
      setState(() {
        _separate = true;
        _conflict = false;
      });
      widget.onModeChanged?.call(true);
      return;
    }
    final resolved = resolvePackageSharedSpecs(
      widget.plan.specItems,
      widget.plan.sharedSpecs,
      widget.selections,
    );
    if (resolved == null) {
      setState(() => _conflict = true);
      return;
    }
    setState(() {
      _separate = false;
      _conflict = false;
    });
    widget.onModeChanged?.call(false);
    widget.onChanged(resolved);
  }

  PackageSku? _localChoice(
    PackagePurchaseItem item,
    String type,
    String value,
  ) {
    final selected =
        item.options
            .where((option) => option.id == widget.selections[item.key])
            .firstOrNull ??
        item.options.first;
    final desired = {
      for (final part in selected.parts) part.typeKey: part.valueKey,
      type: value,
    };
    final exact = item.options
        .where(
          (choice) => desired.entries.every(
            (entry) => choice.parts.any(
              (part) =>
                  part.typeKey == entry.key && part.valueKey == entry.value,
            ),
          ),
        )
        .firstOrNull;
    if (_shared.any((group) => group.itemIds.contains(item.key))) return exact;
    return exact ??
        item.options
            .where(
              (choice) => choice.parts.any(
                (part) => part.typeKey == type && part.valueKey == value,
              ),
            )
            .firstOrNull;
  }

  Widget _optionCards(
    List<({String id, String label, bool selected, VoidCallback? select})>
    options, {
    bool shared = false,
    bool singleColumn = false,
  }) => LayoutBuilder(
    builder: (context, constraints) {
      if (options.isEmpty) return const SizedBox.shrink();
      const gap = 8.0;
      final width = constraints.maxWidth;
      final painter = TextPainter(
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      );
      final measuringStyle = _packageChoiceText.copyWith(
        fontWeight: FontWeight.w700,
      );
      final labelWidths = <double>[];
      for (final option in options) {
        painter.text = TextSpan(text: option.label, style: measuringStyle);
        painter.layout();
        labelWidths.add(
          painter.didExceedMaxLines ? double.infinity : painter.width,
        );
      }
      painter.dispose();
      final widest = labelWidths.fold(72.0, (a, b) => a > b ? a : b);
      final minTileWidth = widest.clamp(0.0, width) + _packageChoicePadding * 2;
      final preferredColumns = singleColumn
          ? 1
          : options.length == 4
          ? 2
          : options.length.clamp(1, 3);
      final columns = ((width + gap) / (minTileWidth + gap)).floor().clamp(
        1,
        preferredColumns,
      );
      final tileWidth = (width - (columns - 1) * gap) / columns;

      return Column(
        children: [
          for (var start = 0; start < options.length; start += columns) ...[
            if (start > 0) const SizedBox(height: gap),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, option)
                      in options.skip(start).take(columns).indexed) ...[
                    if (index > 0) const SizedBox(width: gap),
                    SizedBox(
                      key: ValueKey(option.id),
                      width: tileWidth,
                      child: _PackageChoiceTile(
                        label: option.label,
                        selected: option.selected,
                        onTap: option.select,
                        shared: shared,
                        canExpand:
                            labelWidths[start + index] >
                            tileWidth - _packageChoicePadding * 2,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final definitions = widget.plan.sharedSpecs;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (definitions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _PackagePanel(
              tint: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      Text(
                        'pkg.sharedSpecs'.tr,
                        style: AppText.label.copyWith(
                          color: const Color(0xFF18384A),
                        ),
                      ),
                      TextButton(
                        onPressed: widget.enabled ? _toggle : null,
                        style: TextButton.styleFrom(padding: EdgeInsets.zero),
                        child: Text(
                          (_separate ? 'pkg.useShared' : 'pkg.useSeparate').tr,
                          style: AppText.body.copyWith(
                            fontSize: 12,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_separate)
                    Text(
                      'pkg.separateHint'.tr,
                      style: AppText.body.copyWith(fontSize: 12),
                    ),
                  if (_conflict) ...[
                    const SizedBox(height: 12),
                    _PackageNotice(
                      icon: Icons.info_outline_rounded,
                      text: 'pkg.sharedConflict'.tr,
                      isError: true,
                    ),
                  ],
                  for (final (index, group) in _shared.indexed) ...[
                    SizedBox(height: index == 0 ? 4 : 16),
                    Text(group.label, style: AppText.label),
                    const SizedBox(height: 8),
                    _optionCards([
                      for (final option in group.options)
                        () {
                          final values = group.itemIds.map((id) {
                            final item = widget.plan.items.firstWhere(
                              (item) => item.key == id,
                            );
                            return item.options
                                .where(
                                  (choice) =>
                                      choice.id == widget.selections[id],
                                )
                                .firstOrNull
                                ?.parts
                                .where((part) => part.typeKey == group.id)
                                .firstOrNull
                                ?.valueKey;
                          }).toList();
                          final resolved = resolvePackageSharedSpecs(
                            widget.plan.specItems,
                            _shared,
                            widget.selections,
                            patch: {group.id: option.id},
                          );
                          return (
                            id: option.id,
                            label: option.label,
                            selected:
                                values.isNotEmpty &&
                                values.every((value) => value == option.id),
                            select: !widget.enabled || resolved == null
                                ? null
                                : () => widget.onChanged(resolved),
                          );
                        }(),
                    ], shared: true),
                    const SizedBox(height: 8),
                    Text(
                      widget.plan.items
                          .where((item) => group.itemIds.contains(item.key))
                          .map((item) => item.label)
                          .join(' · '),
                      style: AppText.body,
                    ),
                  ],
                ],
              ),
            ),
          ),
        for (final (index, item) in widget.plan.items.indexed)
          Padding(
            padding: EdgeInsets.only(top: index > 0 ? 12 : 0),
            child: _PackagePanel(
              outline: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          item.label.isEmpty ? 'orders.service'.tr : item.label,
                          style: AppText.label.copyWith(
                            fontSize: 14,
                            height: 1.35,
                          ),
                        ),
                      ),
                      if (item.visits != null) ...[
                        const SizedBox(width: 8),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 112),
                          child: Text(
                            (item.visits == 1 ? 'meta.visit' : 'meta.visits')
                                .trParams({'count': '${item.visits}'}),
                            textAlign: TextAlign.end,
                            style: AppText.label.copyWith(
                              fontSize: 14,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (item.options.length == 1 || !item.selectable) ...[
                    const SizedBox(height: 8),
                    BookingDetailFixedOption(
                      label: item.options.first.label.isEmpty
                          ? 'confirm.inPackage'.tr
                          : item.options.first.label,
                    ),
                  ] else if (item.options.every(
                    (option) => option.parts.isNotEmpty,
                  )) ...[
                    for (final type in {
                      for (final option in item.options)
                        for (final part in option.parts) part.typeKey,
                    })
                      if (!_shared.any(
                        (group) =>
                            group.id == type &&
                            group.itemIds.contains(item.key),
                      )) ...[
                        const SizedBox(height: 16),
                        Text(
                          item.options
                              .expand((option) => option.parts)
                              .firstWhere((part) => part.typeKey == type)
                              .typeLabel,
                          style: AppText.label,
                        ),
                        const SizedBox(height: 8),
                        _optionCards([
                          for (final value in {
                            for (final option in item.options)
                              for (final part in option.parts)
                                if (part.typeKey == type) part.valueKey,
                          })
                            () {
                              final part = item.options
                                  .expand((option) => option.parts)
                                  .firstWhere(
                                    (part) =>
                                        part.typeKey == type &&
                                        part.valueKey == value,
                                  );
                              final selected = item.options
                                  .where(
                                    (option) =>
                                        option.id ==
                                        widget.selections[item.key],
                                  )
                                  .firstOrNull;
                              final next = _localChoice(item, type, value);
                              return (
                                id: value,
                                label: part.valueLabel,
                                selected:
                                    selected?.parts.any(
                                      (part) =>
                                          part.typeKey == type &&
                                          part.valueKey == value,
                                    ) ??
                                    false,
                                select: !widget.enabled || next == null
                                    ? null
                                    : () => widget.onChanged({
                                        ...widget.selections,
                                        item.key: next.id,
                                      }),
                              );
                            }(),
                        ]),
                      ],
                    if (_shared.any(
                      (group) => group.itemIds.contains(item.key),
                    )) ...[
                      const SizedBox(height: 8),
                      Text(
                        item.options
                                .where(
                                  (option) =>
                                      option.id == widget.selections[item.key],
                                )
                                .firstOrNull
                                ?.label ??
                            '',
                        style: AppText.body,
                      ),
                    ],
                  ] else ...[
                    const SizedBox(height: 12),
                    _optionCards([
                      for (final option in item.options)
                        (
                          id: option.id,
                          label: option.label.isEmpty
                              ? '#${option.id}'
                              : option.label,
                          selected: widget.selections[item.key] == option.id,
                          select: !widget.enabled
                              ? null
                              : () => widget.onChanged({
                                  ...widget.selections,
                                  item.key: option.id,
                                }),
                        ),
                    ], singleColumn: true),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _PackagePriceLine extends StatelessWidget {
  const _PackagePriceLine({
    required this.label,
    required this.amount,
    this.strong = false,
  });
  final String label;
  final num amount;
  final bool strong;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: HourxAmountRow(
      label: label,
      amount: 'AED ${amount.toStringAsFixed(2)}',
      labelStyle: strong ? AppText.label : AppText.body,
      amountStyle: strong
          ? AppText.price.copyWith(fontSize: 18)
          : AppText.label,
    ),
  );
}

class _PackagePanel extends StatelessWidget {
  const _PackagePanel({
    required this.child,
    this.padding,
    this.tint = false,
    this.outline = false,
  });
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final bool tint;
  final bool outline;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: tint ? const Color(0xFFF2F7F7) : Colors.white,
      borderRadius: BorderRadius.circular(tint || outline ? 12 : 16),
      border: Border.all(
        color: tint ? const Color(0xFFD8E6E6) : AppColors.line,
      ),
    ),
    child: Padding(
      padding: padding ?? EdgeInsets.all(tint || outline ? 12 : 16),
      child: child,
    ),
  );
}

class _ServiceNumber extends StatelessWidget {
  const _ServiceNumber(this.number, {this.compact = false});
  final int number;
  final bool compact;

  @override
  Widget build(BuildContext context) => Container(
    width: compact ? 30 : 42,
    height: compact ? 30 : 42,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: compact ? AppColors.mintSoft : AppColors.ink,
      borderRadius: BorderRadius.circular(compact ? 10 : 14),
    ),
    child: ExcludeSemantics(
      child: Text(
        '$number'.padLeft(2, '0'),
        style: AppText.label.copyWith(
          color: compact ? BookingDetailPalette.teal : Colors.white,
          fontSize: compact ? 10 : 12,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
        textDirection: TextDirection.ltr,
      ),
    ),
  );
}

const _packageChoicePadding = 8.0;
final _packageChoiceText = AppText.label.copyWith(fontSize: 13, height: 1.3);

class _PackageChoiceTile extends StatefulWidget {
  const _PackageChoiceTile({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.shared,
    required this.canExpand,
  });
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final bool shared;
  final bool canExpand;

  @override
  State<_PackageChoiceTile> createState() => _PackageChoiceTileState();
}

class _PackageChoiceTileState extends State<_PackageChoiceTile> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    const sharedInk = Color(0xFF153B49);
    final selected = widget.selected;
    final shared = widget.shared;
    final onTap = widget.onTap;
    final canExpand = widget.canExpand;
    final collapsed = canExpand && !_expanded;
    final color = selected && shared ? Colors.white : AppColors.ink;
    return Material(
      color: !selected
          ? AppColors.canvas
          : shared
          ? sharedInk
          : AppColors.sandSoft,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(9),
        side: BorderSide(
          color: !selected
              ? AppColors.line
              : shared
              ? sharedInk
              : AppColors.ink,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Semantics(
              button: true,
              selected: selected,
              enabled: onTap != null,
              child: InkWell(
                onTap: onTap,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: _packageChoicePadding,
                      vertical: 8,
                    ),
                    child: Align(
                      alignment: canExpand
                          ? AlignmentDirectional.centerStart
                          : Alignment.center,
                      child: Text(
                        widget.label,
                        textAlign: canExpand
                            ? TextAlign.start
                            : TextAlign.center,
                        maxLines: collapsed ? 1 : null,
                        overflow: collapsed ? TextOverflow.ellipsis : null,
                        style: _packageChoiceText.copyWith(
                          color: onTap == null && !selected
                              ? AppColors.mist
                              : color,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (canExpand)
            Semantics(
              expanded: _expanded,
              child: IconButton(
                tooltip:
                    (_expanded ? 'pkg.collapseOption' : 'pkg.expandOption').tr,
                style: IconButton.styleFrom(
                  minimumSize: const Size.square(44),
                  padding: EdgeInsets.zero,
                  foregroundColor: color,
                ),
                onPressed: () => setState(() => _expanded = !_expanded),
                icon: Icon(
                  _expanded
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                  size: 20,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PackageNotice extends StatelessWidget {
  const _PackageNotice({
    required this.icon,
    required this.text,
    this.isError = false,
  });
  final IconData icon;
  final String text;
  final bool isError;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(13),
    decoration: BoxDecoration(
      color: isError ? const Color(0xFFFFF0EA) : AppColors.mintSoft,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          icon,
          size: 18,
          color: isError ? AppColors.danger : BookingDetailPalette.teal,
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            text,
            style: AppText.body.copyWith(
              fontSize: 12,
              color: isError ? AppColors.danger : AppColors.ink,
            ),
          ),
        ),
      ],
    ),
  );
}

String _localized(dynamic map) => map is Map
    ? catalogText({
        for (final entry in map.entries)
          if (entry.value is String) '${entry.key}': entry.value as String,
      })
    : '';

String packageLocalized(dynamic value, [String fallback = '']) {
  final localized = _localized(value);
  return (localized.isEmpty ? catalogDisplayText(fallback) ?? '' : localized)
      .replaceAll(RegExp(r'<[^>]*>'), ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&nbsp;', ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

List<PackageSpecPart> _specParts(dynamic value) => [
  for (final (index, line) in mapList(value).indexed)
    () {
      final typeId = packagePositiveId(line['specTypeId']);
      final valueId = packagePositiveId(line['specValueId']);
      final typeLabel = packageLocalized(line['specTypeNameI18n']);
      final valueLabel = packageLocalized(line['specValueNameI18n']);
      final typeKey = typeId == null
          ? (typeLabel.isEmpty ? 'type-$index' : typeLabel)
          : 'type:$typeId';
      return PackageSpecPart(
        typeKey: typeKey,
        typeLabel: typeLabel.isEmpty ? 'pkg.chooseSku'.tr : typeLabel,
        valueKey: typeId != null && valueId != null
            ? 'value:$valueId'
            : '$typeKey::${valueLabel.isEmpty ? index : valueLabel}',
        valueLabel: valueLabel,
        typeId: typeId,
        valueId: valueId,
      );
    }(),
];

/// Fail closed when the purchased identities cannot be proven. Catalog choices
/// are never substituted for the immutable order's SKU snapshot.
List<Map<String, dynamic>>? purchasedPackageServices(
  Map<String, dynamic> rawOrder, {
  required String orderId,
  required String packageId,
  bool remainingOnly = false,
  bool preserveItems = false,
}) {
  final order = withPackageOrderView(rawOrder);
  if (order['packageOrder'] != true && '${order['orderType']}' != '2') {
    return null;
  }
  final snapshot = order['packageSnapshot'];
  if (packagePositiveId(order['orderId'] ?? order['id']) != orderId ||
      packagePositiveId(
            snapshot is Map
                ? snapshot['packageId'] ?? order['packageId']
                : order['packageId'],
          ) !=
          packageId) {
    return null;
  }
  if (remainingOnly) return _remainingPackageServices(order);
  if (snapshot is! Map) return null;
  final items = snapshot['items'];
  if (items is! List || items.isEmpty) return null;
  final limit = packageVisitLimit(order);
  final seen = <String>{};
  final services = <Map<String, dynamic>>[];
  for (final raw in items) {
    if (raw is! Map) return null;
    final sku = packagePositiveId(
      '${raw['bindType']}' == '1'
          ? raw['chosenSkuId']
          : raw['chosenSkuId'] ?? raw['skuId'],
    );
    final spu = packagePositiveId(raw['spuId']);
    final count = limit ?? num.tryParse('${raw['redeemTimes']}');
    if (sku == null ||
        spu == null ||
        count == null ||
        !count.isFinite ||
        count <= 0 ||
        count % 1 != 0) {
      return null;
    }
    if (!preserveItems && !seen.add('$spu:$sku')) continue;
    services.add({
      'spuId': spu,
      'skuId': sku,
      if (packagePositiveId(raw['packageItemId']) != null)
        'packageItemId': '${raw['packageItemId']}',
      'name': packageLocalized(raw['spuNameI18n'], 'orders.service'.tr),
      'spec': _spec(raw['specs'] ?? raw['specI18n']),
      'redeemTimes': count.toInt(),
    });
  }
  return services.isEmpty ? null : services;
}

/// Follow-up quotas and locked locations come from live packageItems, not the
/// initial snapshot's counters (which older servers omit altogether).
List<Map<String, dynamic>>? _remainingPackageServices(
  Map<String, dynamic> order,
) {
  final rows = order['packageItems'];
  if (rows is! List || rows.isEmpty) return null;
  final snapshot = order['packageSnapshot'];
  final limit = packageVisitLimit(order);
  final remaining = limit == null ? null : packageRemainingVisits(order, limit);
  if (remaining == 0) return null;
  final snapshots = snapshot is Map
      ? mapList(snapshot['items'])
      : <Map<String, dynamic>>[];
  final visits = mapList(order['fulfillmentList']);
  final services = <Map<String, dynamic>>[];
  num? count(dynamic value) {
    final n = num.tryParse('$value');
    return n != null && n.isFinite && n >= 0 && n % 1 == 0 ? n : null;
  }

  String text(dynamic value) => value?.toString().trim() ?? '';
  String address(Map source) =>
      ['serviceAddress', 'building', 'roomNo', 'community']
          .map((key) => text(source[key]))
          .where((part) => part.isNotEmpty)
          .join(' · ');
  for (final raw in rows) {
    if (raw is! Map) return null;
    final redeem = limit ?? count(raw['redeemTimes']);
    final occupied = count(raw['occupiedTimes']);
    final lineRemaining =
        count(raw['remainingTimes']) ??
        (redeem != null && occupied != null
            ? (redeem - occupied).clamp(0, redeem)
            : limit == null
            ? redeem
            : null);
    final available = remaining == null
        ? lineRemaining
        : (lineRemaining ?? remaining).clamp(0, remaining);
    // No proven positive live quota is never added to this visit. In particular
    // an exhausted service needs neither a snapshot row nor a catalog request.
    if (available == null || available <= 0) continue;
    final spu = packagePositiveId(raw['spuId']);
    if (spu == null) return null;
    final variable = '${raw['bindType']}' == '1' || raw['skuId'] == null;
    final matches = snapshots
        .where(
          (item) => variable
              ? packagePositiveId(item['spuId']) == spu &&
                    ('${item['bindType']}' == '1' || item['skuId'] == null)
              : packagePositiveId(item['skuId']) ==
                    packagePositiveId(raw['skuId']),
        )
        .toList();
    // Duplicate identical snapshots describe one identity. Conflicting chosen
    // SKUs for one SPU cannot be resolved by taking the first row.
    if (variable &&
        matches.map((item) => '${item['chosenSkuId'] ?? ''}').toSet().length >
            1) {
      return null;
    }
    final purchased = matches.firstOrNull;
    final rawSku = variable ? (purchased?['chosenSkuId']) : raw['skuId'];
    final sku = packagePositiveId(rawSku);
    if (!variable && sku == null || rawSku != null && sku == null) return null;
    // A SPU quota on an older paid order may not carry a chosen SKU; fulfill
    // schedules every remaining SPU and deliberately receives no skuId.
    final previous = visits
        .where(
          (visit) =>
              '${visit['scheduleStatus']}' != '2' &&
              text(visit['serviceAddress']).isNotEmpty &&
              (sku != null
                  ? packagePositiveId(visit['skuId']) == sku
                  : packagePositiveId(visit['spuId']) == spu),
        )
        .firstOrNull;
    final locked = text(raw['serviceAddress']).isNotEmpty ? raw : previous;
    final itemSpecs = mapList(raw['specI18n']);
    services.add({
      'spuId': spu,
      'skuId': sku ?? '',
      'packageItemId': ?packagePositiveId(
        raw['packageItemId'] ?? purchased?['packageItemId'],
      ),
      'name': packageLocalized(
        raw['spuNameI18n'],
        packageLocalized(purchased?['spuNameI18n'], 'orders.service'.tr),
      ),
      'spec': _spec(
        itemSpecs.isNotEmpty
            ? itemSpecs
            : purchased?['specs'] ?? purchased?['specI18n'],
      ),
      if (redeem != null) 'redeemTimes': redeem.toInt(),
      'remainingTimes': available.toInt(),
      'lockedAddress': locked == null ? '' : address(locked),
    });
  }
  return services.isEmpty ? null : services;
}

List<CheckoutSelection> describePurchasedPackageServices(
  List<Map<String, dynamic>> services,
) => [
  for (final service in services)
    CheckoutSelection(
      label: '${service['name']}',
      value: [
        if ('${service['spec'] ?? ''}'.isNotEmpty) '${service['spec']}',
        if (service['remainingTimes'] != null || service['redeemTimes'] != null)
          _visitCountLabel(service['remainingTimes'] ?? service['redeemTimes']),
      ].join(' · '),
    ),
];

String _visitCountLabel(Object? count) =>
    (int.tryParse('$count') == 1 ? 'meta.visit' : 'meta.visits').trParams({
      'count': '$count',
    });

String _spec(dynamic value) => mapList(value)
    .map(
      (line) => [
        packageLocalized(line['specTypeNameI18n']),
        packageLocalized(line['specValueNameI18n']),
      ].where((part) => part.isNotEmpty).join(': '),
    )
    .where((part) => part.isNotEmpty)
    .join(' · ');
