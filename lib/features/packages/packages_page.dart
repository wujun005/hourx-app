import 'dart:async';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/ui/app_feedback.dart';
import 'package:hourx_app/core/widgets/booking_detail_sections.dart';
import 'package:hourx_app/core/widgets/booking_detail_widgets.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/commerce/checkout.dart';
import 'package:hourx_app/features/commerce/zero_price.dart';
import 'package:hourx_app/features/commerce/cart_repository.dart';
import 'package:hourx_app/features/commerce/voucher_code.dart';
import 'package:hourx_app/features/home/home_page.dart';
import 'package:hourx_app/features/orders/order_repository.dart';
import 'package:hourx_app/core/analytics/usage_analytics.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/features/packages/package_purchase.dart';
import 'package:hourx_app/features/packages/package_content_preview.dart';
import 'package:hourx_app/features/packages/package_presentation.dart';
import 'package:hourx_app/features/catalog/live_catalog.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/orders/orders_page.dart';
import 'package:hourx_app/features/shell/shell_controller.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:hourx_app/features/services/rich_html.dart';
import 'package:hourx_app/features/packages/package_catalog_page.dart';

class PackagesPage extends StatelessWidget {
  const PackagesPage({super.key});
  @override
  Widget build(BuildContext context) {
    final selected = Get.arguments?.toString().trim() ?? '';
    if (packagePositiveId(selected) != null) {
      return PackagePurchasePage(packageId: selected);
    }
    final home = Get.isRegistered<HomeController>()
        ? Get.find<HomeController>()
        : Get.put(HomeController());
    return PackageCatalogPage(home: home);
  }
}

/// Actual catalog details and SKU choices stay available to guests; account
/// ownership is bound only when the customer starts a cart or purchase action.
class PackagePurchasePage extends StatefulWidget {
  const PackagePurchasePage({
    super.key,
    required this.packageId,
    this.fallbackTitle = '',
  });
  final String packageId;
  final String fallbackTitle;
  @override
  State<PackagePurchasePage> createState() => _PackagePurchasePageState();
}

class _PackagePurchasePageState extends State<PackagePurchasePage> {
  Map<String, dynamic>? _raw;
  PackagePurchasePlan? _plan;
  Map<String, String> _selections = {};
  PackagePriceQuote? _quote;
  _PendingPackage? _pending;
  bool _loading = true;
  bool _priceLoading = false;
  bool _busy = false;
  String? _error;
  String? _priceError;
  int _loadSequence = 0;
  int _priceSequence = 0;
  int _imageIndex = 0;
  Worker? _localeWorker;
  Worker? _authWorker;
  final _gallery = PageController();
  Future<void>? _sessionReload;
  bool _separateSpecs = false;
  String get _title => packageLocalized(
    _raw?['nameI18n'],
    catalogDisplayText(_raw?['packageName']) ??
        catalogDisplayText(_raw?['packageEnglishName']) ??
        catalogDisplayText(widget.fallbackTitle) ??
        'pkg.catalogPackage'.tr,
  );

  @override
  void initState() {
    super.initState();
    UsageAnalytics.serviceDetail('package:${widget.packageId}');
    if (Get.isRegistered<LocaleController>()) {
      _localeWorker = ever(Get.find<LocaleController>().locale, (_) {
        unawaited(_load());
      });
    }
    _authWorker = ever(Get.find<AuthController>().session, (_) {
      _pending = null;
      _sessionReload = _load();
    });
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant PackagePurchasePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.packageId == widget.packageId) return;
    _raw = null;
    _plan = null;
    _selections = {};
    _pending = null;
    _sessionReload = null;
    _separateSpecs = false;
    _imageIndex = 0;
    _busy = false;
    unawaited(_load());
  }

  @override
  void dispose() {
    _loadSequence++;
    _priceSequence++;
    _localeWorker?.dispose();
    _authWorker?.dispose();
    _gallery.dispose();
    super.dispose();
  }

  Future<void> _load({bool force = false}) async {
    final sequence = ++_loadSequence;
    _priceSequence++;
    setState(() {
      _loading = true;
      _error = null;
      _quote = null;
      _priceLoading = false;
      _priceError = null;
    });
    try {
      if (packagePositiveId(widget.packageId) == null) {
        throw ApiException('pkg.unavailable'.tr);
      }
      final client = Get.find<ApiClient>();
      final result = await client.readPackageDisplay(
        '/client/package/detail/${widget.packageId}',
        force: force,
      );
      if (result is! Map) throw ApiException('pkg.unavailable'.tr);
      final data = await hydratePackageSpecIds(
        result.cast<String, dynamic>(),
        client,
      );
      if (!mounted || sequence != _loadSequence) return;
      final returnedId = packagePositiveId(data['id'] ?? data['packageId']);
      if (returnedId != null && returnedId != widget.packageId) {
        throw ApiException('pkg.unavailable'.tr);
      }
      final plan = PackagePurchasePlan.parse(data);
      if (plan == null) throw ApiException('pkg.unavailable'.tr);
      setState(() {
        _raw = data;
        _plan = plan;
        _selections = plan.choiceFor(_selections) != null
            ? Map.of(_selections)
            : plan.initialSelections;
        _loading = false;
      });
      await _loadPrice();
    } catch (error) {
      if (!mounted || sequence != _loadSequence) return;
      setState(() {
        _loading = false;
        _error = error is ApiException ? error.message : 'pkg.unavailable'.tr;
      });
    }
  }

  Future<PackagePriceQuote?> _loadPrice() async {
    final sequence = ++_priceSequence;
    final choice = _plan?.choiceFor(_selections);
    if (!mounted || choice == null) return null;
    final auth = Get.find<AuthController>();
    final session = auth.session.value;
    final revision = auth.revision;
    setState(() {
      _quote = null;
      _priceLoading = true;
      _priceError = null;
    });
    try {
      final data = await Get.find<ApiClient>().post('/client/package/price', {
        'packageId': apiId(widget.packageId),
        'selections': choice.selections,
      });
      if (!mounted ||
          sequence != _priceSequence ||
          revision != auth.revision ||
          !identical(session, auth.session.value)) {
        return null;
      }
      final quote = PackagePriceQuote.parse(data);
      if (quote == null) throw ApiException('summary.quoteFailed'.tr);
      setState(() {
        _quote = quote;
        _priceLoading = false;
      });
      return quote;
    } catch (error) {
      if (!mounted ||
          sequence != _priceSequence ||
          revision != auth.revision ||
          !identical(session, auth.session.value)) {
        return null;
      }
      setState(() {
        _priceLoading = false;
        _priceError = error is ApiException
            ? error.message
            : 'summary.quoteFailed'.tr;
      });
      return null;
    }
  }

  bool get _canPurchase =>
      !_busy &&
      !_loading &&
      _error == null &&
      _plan?.choiceFor(_selections) != null &&
      (!Get.find<AuthController>().isLoggedIn ||
          (!_priceLoading && _quote != null));

  Future<void> _buy() => _checkout(addToCart: false);

  Future<void> _checkout({required bool addToCart}) async {
    if (_busy ||
        (_pending == null && !_canPurchase) ||
        (addToCart && _pending != null)) {
      return;
    }
    final route = ModalRoute.of(context);
    if (route?.isCurrent != true) return;
    final packageId = widget.packageId;
    final selections = Map<String, String>.of(_selections);
    setState(() => _busy = true);
    final auth = Get.find<AuthController>();
    Session? owner;
    int? revision;
    bool ownsCheckout() =>
        mounted &&
        route?.isActive == true &&
        widget.packageId == packageId &&
        auth.isLoggedIn &&
        revision == auth.revision &&
        identical(owner, auth.session.value);
    bool active() => ownsCheckout() && route?.isCurrent == true;
    try {
      if (!await ensureLogin() || !mounted) return;
      owner = auth.session.value;
      revision = auth.revision;
      if (!active()) return;
      if (_pending != null &&
          (_pending!.revision != revision ||
              !identical(_pending!.owner, owner))) {
        _pending = null;
      }
      if (_pending != null) {
        await _resume(_pending!, active, review: true);
        return;
      }

      // After sign-in, ensure the quote and SKU choices belong to the
      // authenticated catalogue and still match the configuration requested.
      await _sessionReload;
      if (!active() || _loading || _error != null) return;
      final plan = _plan;
      if (plan == null) return;
      final choice = plan.choiceFor(selections);
      if (choice == null || !mapEquals(selections, _selections)) {
        showToast('pkg.selectionChanged'.tr);
        return;
      }
      if (addToCart) {
        final fresh = await _loadPrice();
        if (fresh == null || !active()) return;
        final images = _raw?['imageUrls'];
        await Get.toNamed(
          AppRoutes.confirm,
          arguments: CheckoutDraft(
            mode: 'cartPackage',
            title: _title,
            spuId: choice.firstSpuId,
            imageUrl: images is List
                ? images.whereType<String>().firstOrNull
                : null,
            skuDetail: {
              'packageMode': true,
              'packageId': packageId,
              'packageSelections': List<Map<String, dynamic>>.unmodifiable(
                choice.selections.map(Map<String, dynamic>.unmodifiable),
              ),
            },
            subtotal: fresh.subtotal,
            tax: fresh.tax,
            total: fresh.total,
            originalSubtotal: fresh.original,
            originalTotal: fresh.originalTotal,
            selections: describePackagePurchase(plan, choice),
          ),
        );
        return;
      }

      var quote = _quote ?? await _loadPrice();
      if (quote == null || !active()) return;
      var changed = false;
      while (active()) {
        if (!mounted) return;
        final accepted = await reviewPackagePurchase(
          context,
          title: _title,
          plan: plan,
          choice: choice,
          amounts: quote!.amounts,
          originalTotal: quote.originalTotal,
          campaign: quote.campaign,
          priceChanged: changed,
        );
        if (accepted != true || !active()) return;
        if (!mapEquals(selections, _selections)) {
          showToast('pkg.selectionChanged'.tr);
          return;
        }
        final current = await _loadPrice();
        if (current == null || !active()) return;
        if (!quote.samePrice(current)) {
          quote = current;
          changed = true;
          continue;
        }
        final images = _raw?['imageUrls'];
        final card = PackageCard(
          id: packageId,
          title: _title,
          price: current.subtotal,
          image: images is List ? images.whereType<String>().firstOrNull : null,
        );
        await Get.toNamed(
          AppRoutes.confirm,
          arguments: CheckoutDraft(
            mode: 'bookPackage',
            title: card.title,
            spuId: choice.firstSpuId,
            imageUrl: card.image,
            skuDetail: {
              'packageMode': true,
              'packageId': packageId,
              'packageSelections': List<Map<String, dynamic>>.unmodifiable(
                choice.selections.map(Map<String, dynamic>.unmodifiable),
              ),
            },
            subtotal: current.subtotal,
            tax: current.tax,
            total: current.total,
            originalSubtotal: current.original,
            originalTotal: current.originalTotal,
            selections: describePackagePurchase(plan, choice),
            onOrderCreated: (orderId) {
              if (!ownsCheckout()) return;
              setState(() {
                _pending = _PendingPackage(
                  card: card,
                  plan: plan,
                  choice: choice,
                  quote: current,
                  orderId: orderId,
                  owner: owner!,
                  revision: revision!,
                );
              });
            },
          ),
        );
        return;
      }
    } on ApiException catch (error) {
      if (active()) showToast(error.message);
    } catch (_) {
      if (active()) {
        showToast((addToCart ? 'cart.loadFailed' : 'flow.placeFailed').tr);
      }
    } finally {
      if (mounted && widget.packageId == packageId) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _changePendingOptions() async {
    final pending = _pending;
    if (_busy || pending == null) return;
    final route = ModalRoute.of(context);
    final auth = Get.find<AuthController>();
    bool current() =>
        mounted &&
        route?.isCurrent == true &&
        identical(_pending, pending) &&
        auth.isLoggedIn &&
        auth.revision == pending.revision &&
        identical(auth.session.value, pending.owner);
    if (!current()) return;
    setState(() => _busy = true);
    try {
      final agreed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          actionsOverflowButtonSpacing: 8,
          title: Text('pkg.changeOptions'.tr),
          content: Text('pkg.changeOptionsConfirmation'.tr),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text('orders.keepBooking'.tr, textAlign: TextAlign.center),
            ),
            FilledButton(
              key: const ValueKey('package-confirm-edit-options'),
              onPressed: () => Navigator.pop(context, true),
              child: Text('pkg.changeOptions'.tr, textAlign: TextAlign.center),
            ),
          ],
        ),
      );
      if (agreed != true || !current()) return;
      await Get.find<OrderRepository>().abandonPackageCheckout(pending.orderId);
      if (!current()) return;
      setState(() => _pending = null);
      await _loadPrice();
      await refreshOrders(syncAddress: false);
    } on ApiException catch (error) {
      if (current()) showToast(error.message);
    } catch (_) {
      if (current()) showToast('orders.cancelUnavailable'.tr);
    } finally {
      if (mounted && widget.packageId == pending.card.id) {
        setState(() => _busy = false);
      }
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
    final raw = _raw;
    final plan = _plan;
    final quote = _quote;
    final images = raw?['imageUrls'] is List
        ? (raw!['imageUrls'] as List)
              .whereType<String>()
              .where((url) => url.trim().isNotEmpty)
              .toList()
        : <String>[];
    String html(String key, [String fallback = '']) => catalogText(
      raw?[key] is Map
          ? {
              for (final entry in (raw![key] as Map).entries)
                if (entry.value is String)
                  '${entry.key}': entry.value as String,
            }
          : {},
      fallback,
    );
    final description = html('descI18n', raw?['packageDesc']?.toString() ?? '');
    final included = html('serviceContentTextI18n');
    final terms = html('bookingNoticeI18n');
    final validDays = int.tryParse('${raw?['validDays']}');
    final cart = Get.isRegistered<CartRepository>()
        ? Get.find<CartRepository>()
        : null;
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        centerTitle: true,
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: Text(
          'detail.packagesTitle'.tr,
          style: AppText.label.copyWith(fontSize: 18),
        ),
        actions: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 16),
            child: IconButton(
              tooltip: 'nav.cart'.tr,
              onPressed: _openCart,
              style: IconButton.styleFrom(
                backgroundColor: const Color(0xFFF1F5F9),
                foregroundColor: AppColors.ink,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: cart == null
                  ? const Icon(Icons.shopping_cart_outlined, size: 21)
                  : Obx(() {
                      final count = cart.items.length;
                      return Badge(
                        isLabelVisible: count > 0,
                        label: Text(count > 99 ? '99+' : '$count'),
                        child: const Icon(
                          Icons.shopping_cart_outlined,
                          size: 21,
                        ),
                      );
                    }),
            ),
          ),
        ],
      ),
      body: _loading
          ? Center(child: Text('detail.loading'.tr, style: AppText.body))
          : _error != null || plan == null
          ? Center(
              child: BookingDetailCard(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _error ?? 'pkg.unavailable'.tr,
                      style: AppText.body,
                      textAlign: TextAlign.center,
                    ),
                    TextButton(
                      onPressed: () => _load(force: true),
                      child: Text('common.retry'.tr),
                    ),
                  ],
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: _busy || _pending != null
                  ? () async {}
                  : () => _load(force: true),
              child: BookingDetailSections(
                key: ValueKey(widget.packageId),
                tabKeyPrefix: 'package-content',
                physics: const AlwaysScrollableScrollPhysics(),
                gallery: BookingDetailGallery(
                  images: images,
                  controller: _gallery,
                  index: _imageIndex,
                  previousLabel: 'detail.previousImage'.tr,
                  nextLabel: 'detail.nextImage'.tr,
                  onChanged: (index) => setState(() => _imageIndex = index),
                  placeholder: const Center(
                    child: Icon(
                      Icons.home_work_outlined,
                      size: 42,
                      color: AppColors.sandInk,
                    ),
                  ),
                ),
                intro: [
                  const SizedBox(height: 20),
                  _trust(context),
                  const SizedBox(height: 20),
                  _summary(plan, quote, validDays),
                  const SizedBox(height: 12),
                ],
                sections: [
                  BookingDetailSection(
                    label: 'detail.tabOverview'.tr,
                    child: _content(description),
                  ),
                  BookingDetailSection(
                    label: 'detail.tabIncluded'.tr,
                    tabLabel: 'detail.anchorIncluded'.tr,
                    child: PackageContentPreview(
                      key: const ValueKey('package-included-preview'),
                      child: _includedServices(plan, included),
                    ),
                  ),
                  BookingDetailSection(
                    label: 'pkg.termsTitle'.tr,
                    tabLabel: 'detail.anchorTerms'.tr,
                    child: PackageContentPreview(
                      key: const ValueKey('package-terms-preview'),
                      child: _content(terms),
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
            ),
      bottomNavigationBar: _pending == null && (plan == null || _loading)
          ? null
          : _purchaseBar(quote, validDays),
    );
  }

  Widget _trust(BuildContext context) {
    final stacked = MediaQuery.textScalerOf(context).scale(12) > 15;
    final items = [
      for (final (icon, key) in const [
        (Icons.verified_user_outlined, 'pkg.trustProfessional'),
        (Icons.calendar_month_outlined, 'pkg.trustFlexible'),
        (Icons.check_circle_outline_rounded, 'pkg.trustPricing'),
      ])
        Flex(
          direction: stacked ? Axis.horizontal : Axis.vertical,
          mainAxisSize: MainAxisSize.min,
          spacing: 6,
          children: [
            Icon(icon, size: 18, color: AppColors.sandInk),
            Flexible(
              child: Text(
                key.tr,
                textAlign: stacked ? TextAlign.start : TextAlign.center,
                style: AppText.body.copyWith(fontSize: 12, height: 1.35),
              ),
            ),
          ],
        ),
    ];
    if (stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: items,
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [for (final item in items) Expanded(child: item)],
    );
  }

  Widget _content(String html) => html.trim().isEmpty
      ? Text('detail.empty'.tr, style: AppText.body)
      : RichHtmlView(html);

  Widget _summary(
    PackagePurchasePlan plan,
    PackagePriceQuote? quote,
    int? validDays,
  ) {
    final original = quote?.original;
    final saving = quote?.saved;
    final campaign = quote?.campaign;
    final price = quote?.subtotal ?? plan.subtotal;
    final free = quote?.total == 0;
    final needsLogin = !Get.find<AuthController>().isLoggedIn;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BookingDetailCard(
          margin: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _title,
                style: AppText.title.copyWith(fontSize: 24, height: 1.2),
              ),
              const SizedBox(height: 8),
              Text(
                (quote == null && price != null
                        ? 'detail.priceFrom'
                        : campaign == null
                        ? 'pkg.priceLabel'
                        : 'pkg.campaignPrice')
                    .tr,
                style: AppText.body.copyWith(fontSize: 12),
              ),
              if (free) ...[
                const SizedBox(height: 3),
                ZeroPriceLabel(
                  original: original,
                  style: AppText.price.copyWith(fontSize: 22, height: 1.2),
                ),
              ] else if (price != null) ...[
                const SizedBox(height: 3),
                Text(
                  formatAed(price),
                  style: AppText.price.copyWith(fontSize: 22, height: 1.2),
                ),
              ],
              if (campaign != null) ...[
                const SizedBox(height: 5),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    if (campaign.name.isNotEmpty)
                      Text(campaign.name, style: AppText.label),
                    Text(
                      'pkg.campaignSavings'.trParams({
                        'price': formatAed(campaign.savings),
                      }),
                      style: AppText.label.copyWith(color: AppColors.sandInk),
                    ),
                  ],
                ),
              ],
              if (!free)
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    if (original != null && price != null && original > price)
                      Text(
                        '${'pkg.originalPrice'.tr} ${formatAed(original)}',
                        style: AppText.body.copyWith(
                          fontSize: 12,
                          decoration: TextDecoration.lineThrough,
                        ),
                      ),
                    if (saving != null && saving > 0)
                      Text(
                        (campaign == null
                                ? 'pkg.saveAmount'
                                : 'pkg.campaignTotalSavings')
                            .trParams({'price': formatAed(saving)}),
                        style: AppText.label.copyWith(
                          color: AppColors.sandInk,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              if (!free && price != null && plan.visits > 1) ...[
                const SizedBox(height: 4),
                Text(
                  'pkg.perVisit'.trParams({
                    'price': formatAed(price / plan.visits),
                  }),
                  style: AppText.body.copyWith(fontSize: 12),
                ),
              ],
              if (quote == null || _priceLoading) ...[
                const SizedBox(height: 8),
                Text(
                  _priceLoading
                      ? 'pkg.priceLoading'.tr
                      : (_priceError ??
                            (needsLogin
                                ? 'pkg.signInQuote'.tr
                                : 'summary.quoteFailed'.tr)),
                  style: AppText.body.copyWith(fontSize: 12),
                ),
                if (_priceError != null)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: _busy ? null : _loadPrice,
                      child: Text('common.retry'.tr),
                    ),
                  ),
              ],
              const SizedBox(height: 14),
              _PackageUsageRules(validDays: validDays),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _configuration(plan),
        const SizedBox(height: 12),
        BookingDetailCard(
          margin: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _heading('pkg.detailsTitle'.tr),
              PackageFacts(
                visits: plan.visits,
                validDays: validDays,
                services: plan.items.length,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        BookingDetailCard(
          margin: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _heading('pkg.orderSummary'.tr),
              Text(
                'pkg.visitLater'.tr,
                style: AppText.body.copyWith(fontSize: 12),
              ),
              if (quote != null && free) ...[
                const SizedBox(height: 8),
                ZeroPriceTotal(
                  label: 'detail.total'.tr,
                  original: quote.originalTotal,
                ),
              ] else if (quote != null) ...[
                const SizedBox(height: 8),
                if (campaign != null) ...[
                  _line(
                    'pkg.basePriceBeforeCampaign'.tr,
                    campaign.basePackagePrice,
                  ),
                  _line('pkg.campaignDiscount'.tr, -campaign.savings),
                ],
                _line('pkg.subtotalLabel'.tr, quote.subtotal),
                _line('checkout.vat'.tr, quote.tax),
                const Divider(height: 16),
                _line('detail.total'.tr, quote.total, strong: true),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _includedServices(PackagePurchasePlan plan, String description) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, item) in plan.items.indexed) ...[
            if (index > 0) const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.label.isEmpty ? 'orders.service'.tr : item.label,
                          style: AppText.label.copyWith(fontSize: 14),
                        ),
                        if (item.options
                                .where(
                                  (option) =>
                                      option.id == _selections[item.key],
                                )
                                .firstOrNull
                            case final option? when option.label.isNotEmpty)
                          Text(
                            option.label,
                            style: AppText.body.copyWith(fontSize: 12),
                          ),
                      ],
                    ),
                  ),
                  if (item.visits != null) ...[
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 116),
                      child: Text(
                        (item.visits == 1 ? 'meta.visit' : 'meta.visits')
                            .trParams({'count': '${item.visits}'}),
                        textAlign: TextAlign.end,
                        style: AppText.label.copyWith(fontSize: 14),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (description.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            RichHtmlView(description),
          ],
        ],
      );

  Widget _line(String label, num amount, {bool strong = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: HourxAmountRow(
      label: label,
      amount: formatAed(amount),
      labelStyle: strong ? AppText.label : AppText.body,
      amountStyle: strong
          ? AppText.price.copyWith(fontSize: 18)
          : AppText.label,
    ),
  );

  Widget _heading(String title, [String? subtitle]) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: AppText.title.copyWith(
            fontSize: 19,
            fontWeight: FontWeight.w800,
          ),
        ),
        if (subtitle != null && subtitle.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(subtitle, style: AppText.body.copyWith(fontSize: 12)),
        ],
      ],
    ),
  );

  Widget _configuration(PackagePurchasePlan plan) => BookingDetailCard(
    key: const ValueKey('package-inline-options'),
    margin: EdgeInsets.zero,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading('pkg.configureOptions'.tr),
        if (_pending != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const ValueKey('package-edit-options'),
              onPressed: _busy ? null : _changePendingOptions,
              icon: const Icon(Icons.edit_outlined),
              label: Text('pkg.changeOptions'.tr),
            ),
          ),
        PackageOptions(
          key: const ValueKey('package-purchase-options'),
          plan: plan,
          selections: _selections,
          enabled: !_busy && _pending == null,
          initialSeparate: _separateSpecs,
          onModeChanged: (value) => _separateSpecs = value,
          onChanged: (value) {
            if (_busy || _pending != null || mapEquals(value, _selections)) {
              return;
            }
            setState(() => _selections = Map.of(value));
            unawaited(_loadPrice());
          },
        ),
      ],
    ),
  );

  Future<void> _showPackageRules(int? validDays) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: AppColors.paper,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (context) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text('pkg.usageRules'.tr, style: AppText.title),
                    ),
                  ),
                  IconButton(
                    tooltip: MaterialLocalizations.of(context)
                        .closeButtonTooltip,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _PackageUsageRules(validDays: validDays, showTitle: false),
            ],
          ),
        ),
      ),
    );
  }

  Widget _purchaseBar(PackagePriceQuote? quote, int? validDays) {
    final plan = _pending?.plan ?? _plan;
    final choice = _pending?.choice ?? plan?.choiceFor(_selections);
    final selection = plan != null && choice != null
        ? describePackagePurchase(
            plan,
            choice,
          ).map((entry) => entry.value).join(' · ')
        : '';
    final total =
        _pending?.amounts.total ?? (_priceLoading ? null : quote?.total);
    final saving = _pending == null && !_priceLoading ? quote?.saved : null;
    final footer = BookingDetailFooter(
      cartKey: const ValueKey('package-open-cart'),
      bookKey: const ValueKey('package-open-book'),
      cartLabel: 'detail.cart'.tr,
      bookLabel: (_pending == null ? 'pkg.book' : 'orders.continue').tr,
      onCart: _pending != null || !_canPurchase
          ? null
          : () => _checkout(addToCart: true),
      onBook: _busy || (_pending == null && !_canPurchase) ? null : _buy,
      summary: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (selection.isNotEmpty)
            Text(
              selection,
              key: const ValueKey('package-selected-summary'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.body.copyWith(fontSize: 12),
            ),
          Text('detail.total'.tr, style: AppText.body.copyWith(fontSize: 12)),
          const SizedBox(height: 2),
          if (total == 0) ...[
            ZeroPriceLabel(
              original: (_pending?.quote ?? quote)?.originalTotal,
              style: AppText.price.copyWith(fontSize: 18, height: 1.2),
            ),
            Text(
              'pay.noPaymentRequired'.tr,
              style: AppText.body.copyWith(fontSize: 12),
            ),
          ] else
            Text(
              total != null ? formatAed(total) : '—',
              style: AppText.price.copyWith(fontSize: 18, height: 1.2),
            ),
          if (_priceLoading && _pending == null)
            Semantics(
              liveRegion: true,
              child: Text(
                'pkg.priceLoading'.tr,
                style: AppText.body.copyWith(fontSize: 12),
              ),
            ),
          if (total != 0 && saving != null && saving > 0)
            Text(
              'detail.savings'.trParams({'price': formatAed(saving)}),
              style: AppText.body.copyWith(
                fontSize: 12,
                color: AppColors.sandInk,
              ),
            ),
        ],
      ),
    );
    if (plan == null) return footer;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ColoredBox(
          color: AppColors.paper,
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: bookingDetailContentWidth + 32,
              ),
              child: TextButton.icon(
                key: const ValueKey('package-usage-rules-button'),
                onPressed: _busy
                    ? null
                    : () => _showPackageRules(validDays),
                icon: const Icon(Icons.info_outline_rounded, size: 16),
                label: Text(
                  'pkg.howItWorks'.tr,
                  textAlign: TextAlign.start,
                  style: AppText.label.copyWith(fontSize: 12),
                ),
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.ink,
                  minimumSize: const Size.fromHeight(44),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  alignment: AlignmentDirectional.centerStart,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                ),
              ),
            ),
          ),
        ),
        footer,
      ],
    );
  }

  Future<void> _resume(
    _PendingPackage pending,
    bool Function() active, {
    bool review = false,
  }) async {
    final data = await Get.find<ApiClient>().get(
      '/client/order/detail',
      query: {'orderId': apiId(pending.orderId)},
    );
    if (!active()) return;
    if (data is! Map) throw ApiException('summary.quoteFailed'.tr);
    final raw = data.cast<String, dynamic>();
    final returnedId = raw['orderId'] ?? raw['id'];
    if (returnedId != null && '$returnedId' != pending.orderId) {
      throw ApiException('summary.quoteFailed'.tr);
    }
    final order = RemoteOrder.listFrom([
      raw['orderNo'] == null ? {...raw, 'orderId': pending.orderId} : raw,
    ]).firstOrNull;
    if (order?.statusCode == null) throw ApiException('pkg.snapshotFailed'.tr);
    if (order!.statusCode != 0) {
      _pending = null;
      showToast(order.status);
      Get.until(
        (route) => route.settings.name == AppRoutes.shell || route.isFirst,
      );
      if (Get.isRegistered<ShellController>()) {
        Get.find<ShellController>().go(2);
      }
      await refreshOrders();
      return;
    }
    final snapshot = BookingAmounts.fromMap(raw);
    if (snapshot.total == null) throw ApiException('summary.quoteFailed'.tr);
    final services = purchasedPackageServices(
      raw,
      orderId: pending.orderId,
      packageId: widget.packageId,
    );
    if (services == null) throw ApiException('pkg.snapshotFailed'.tr);
    final changed =
        (snapshot.total! - pending.amounts.total!).abs() > 0.005 ||
        (snapshot.subtotal != null &&
            (snapshot.subtotal! - pending.amounts.subtotal!).abs() > 0.005) ||
        (snapshot.tax != null &&
            (snapshot.tax! - pending.amounts.tax!).abs() > 0.005);
    final amounts = BookingAmounts(
      subtotal: changed
          ? snapshot.subtotal
          : (snapshot.subtotal ?? pending.amounts.subtotal),
      tax: changed ? snapshot.tax : (snapshot.tax ?? pending.amounts.tax),
      total: snapshot.total,
    );
    final coupon = OrderCouponPrices.fromPayload(raw['coupon']);
    final voucher = switch ((
      coupon?.code,
      coupon?.discount,
      amounts.subtotal,
      amounts.tax,
      amounts.total,
    )) {
      (
        final code?,
        final discount?,
        final subtotal?,
        final tax?,
        final total?,
      ) =>
        VoucherQuote(
          code: code,
          discount: discount,
          subtotal: subtotal,
          tax: tax,
          total: total,
        ),
      _ => null,
    };
    if (review || changed) {
      if (!mounted) return;
      final accepted = await reviewPackagePurchase(
        context,
        title: pending.card.title,
        plan: pending.plan,
        choice: pending.choice,
        amounts: amounts,
        originalTotal: changed ? null : pending.quote.originalTotal,
        voucher: voucher,
        priceChanged: changed,
        selections: describePurchasedPackageServices(services),
      );
      if (accepted != true || !active()) return;
    }
    final scheduled = savedOrderAppointment(raw);
    await Get.toNamed(
      AppRoutes.confirm,
      arguments: CheckoutDraft(
        mode: 'pay',
        title: pending.card.title,
        spuId: '${services.first['spuId']}',
        imageUrl: pending.card.image,
        skuDetail: {
          'packageMode': true,
          'packageId': widget.packageId,
          'packageServices': services,
        },
        orderId: pending.orderId,
        subtotal: amounts.subtotal,
        tax: amounts.tax,
        total: amounts.total,
        originalSubtotal: changed ? null : pending.quote.original,
        originalTotal: changed ? null : pending.quote.originalTotal,
        voucher: voucher,
        serviceDay: scheduled?.day,
        timeLabel: scheduled?.label,
        addressId: packagePositiveId(raw['addressId']),
        selections: describePurchasedPackageServices(services),
      ),
    );
  }
}

String? _packageValidityLine(BuildContext context, int? validDays) {
  if (validDays == null || validDays < 1) return null;
  if (validDays == 1) return 'pkg.howValidOneDay'.tr;
  return 'pkg.howValidDays'.trParams({
    'days': MaterialLocalizations.of(context).formatDecimal(validDays),
  });
}

class _PackageUsageRules extends StatelessWidget {
  const _PackageUsageRules({required this.validDays, this.showTitle = true});

  final int? validDays;
  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final validity = _packageValidityLine(context, validDays);
    final lines = <String>[
      'pkg.howPayOnce'.tr,
      'pkg.howRescheduleOnce'.tr,
      if (validity != null) validity,
    ];
    return Container(
      key: const ValueKey('package-usage-rules'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.sandSoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showTitle) ...[
            Semantics(
              header: true,
              child: Text(
                'pkg.howItWorks'.tr,
                style: AppText.label.copyWith(color: AppColors.ink),
              ),
            ),
            const SizedBox(height: 8),
          ],
          for (var index = 0; index < lines.length; index++) ...[
            if (index > 0) const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 1),
                  child: Icon(Icons.check_rounded, size: 16, color: AppColors.ink),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    lines[index],
                    style: AppText.body.copyWith(fontSize: 13),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _PendingPackage {
  const _PendingPackage({
    required this.card,
    required this.plan,
    required this.choice,
    required this.quote,
    required this.orderId,
    required this.owner,
    required this.revision,
  });
  final PackageCard card;
  final PackagePurchasePlan plan;
  final PackagePurchaseChoice choice;
  final PackagePriceQuote quote;
  BookingAmounts get amounts => quote.amounts;
  final String orderId;
  final Session owner;
  final int revision;
}
