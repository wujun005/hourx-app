import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/app/theme/hourx_icons.dart';
import 'package:hourx_app/core/analytics/usage_analytics.dart';
import 'package:hourx_app/core/config/app_config.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/ui/catalog_glyph.dart';
import 'package:hourx_app/core/ui/links.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart'
    show showLocalePicker;
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/address/address_book.dart';
import 'package:hourx_app/features/orders/orders_page.dart';
import 'package:hourx_app/features/home/home_widgets.dart';
import 'package:hourx_app/features/home/about_page.dart';
import 'package:hourx_app/features/home/limited_time_deals.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/catalog/live_catalog.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:hourx_app/features/promotions/popup_promotions.dart';
import 'package:hourx_app/features/home/home_hero.dart';
import 'package:hourx_app/features/home/festival_banner.dart';
import 'package:hourx_app/features/home/christmas_decor.dart';
import 'package:hourx_app/features/shell/shell_controller.dart';
import 'package:hourx_app/features/packages/package_purchase.dart'
    show packageVisitCount;
import 'package:hourx_app/features/packages/package_catalog_models.dart';
import 'package:hourx_app/features/packages/package_showcase.dart';

export 'package:hourx_app/features/packages/package_catalog_models.dart';

class HomeController extends GetxController {
  final servicesKey = GlobalKey();
  final scrollController = ScrollController();
  final packageGroups = <PackageGroup>[].obs;
  final limitedTimeDeals = <LimitedTimeDeal>[].obs;
  final homeBanners = <PopupPromotion>[].obs;
  final festivalTheme = Rxn<FestivalTheme>();
  final festivalResolved = false.obs;
  final exclusiveOffers = <PopupPromotion>[].obs;
  final bannerRotationSeconds = 6.obs;
  final accountOpen = false.obs;
  final packagesLoading = false.obs;
  final packagesError = RxnString();
  Worker? _authWorker;
  Worker? _localeWorker;
  Future<void>? _packageLoad;
  Session? _packageSession;
  String? _packageLocale;
  int _packageRevision = -1;
  int _dealLoad = 0;
  int _festivalLoad = 0;

  @override
  void onInit() {
    super.onInit();
    UsageAnalytics.home();
    final auth = Get.find<AuthController>();
    _authWorker = ever(auth.session, (_) {
      packageGroups.clear();
      loadPackages();
      limitedTimeDeals.clear();
      unawaited(loadLimitedTimeDeals());
    });
    _localeWorker = ever(Get.find<LocaleController>().locale, (_) {
      packageGroups.clear();
      unawaited(loadPackages());
      unawaited(loadLimitedTimeDeals());
    });
    unawaited(loadLimitedTimeDeals());
  }

  @override
  void onReady() {
    super.onReady();
    if (packageGroups.isEmpty) unawaited(loadPackages());
  }

  @override
  void onClose() {
    _authWorker?.dispose();
    _localeWorker?.dispose();
    scrollController.dispose();
    super.onClose();
  }

  void reloadDrafts() => loadPackages();

  void search() {
    Get.toNamed(
      AppRoutes.browse,
      arguments: const {'query': '', 'focusSearch': true},
    );
  }

  void scrollToServices() {
    if (Get.isRegistered<ShellController>()) {
      Get.find<ShellController>().go(0);
    }
    void reveal() {
      final section = servicesKey.currentContext;
      if (section != null && section.mounted) {
        unawaited(
          Scrollable.ensureVisible(
            section,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          ),
        );
      } else if (scrollController.hasClients && scrollController.offset != 0) {
        scrollController.jumpTo(0);
        WidgetsBinding.instance.addPostFrameCallback((_) => reveal());
        WidgetsBinding.instance.ensureVisualUpdate();
      }
    }

    WidgetsBinding.instance.addPostFrameCallback((_) => reveal());
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void scrollToTop() {
    if (!scrollController.hasClients) return;
    unawaited(
      scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      ),
    );
  }

  void selectBannerCategory(String? topic) {
    if (topic == null) {
      scrollToServices();
      return;
    }
    final catalog = Get.find<CatalogRepository>();
    if (catalog is! RemoteCatalogRepository) {
      Get.toNamed(AppRoutes.browse, arguments: topic);
      return;
    }
    final matcher = topic == CatalogCategory.ac
        ? RegExp(r'\bac\b|air conditioning|空调', caseSensitive: false)
        : RegExp(
            r'home cleaning|daily cleaning|日常清洁|家庭清洁|居家清洁',
            caseSensitive: false,
          );
    final category = catalog.categories.firstWhereOrNull(
      (candidate) => candidate.nameI18n.values.any(matcher.hasMatch),
    );
    if (category == null) {
      scrollToServices();
    } else {
      Get.toNamed(AppRoutes.browse, arguments: category.id);
    }
  }

  void openBanner(PopupPromotion card, {bool image = false}) =>
      Get.find<PopupPromotions>().openBanner(card, image: image);

  void recordBannerImpression(PopupPromotion card) =>
      unawaited(Get.find<PopupPromotions>().impression(card));

  Future<void> refreshHome() async {
    final catalog = Get.find<CatalogRepository>();
    await Future.wait([
      if (catalog is RemoteCatalogRepository)
        catalog.loadNavigation(force: true),
      loadPackages(force: true),
      loadLimitedTimeDeals(),
      loadFestivalTheme(),
      if (Get.isRegistered<AddressBook>()) Get.find<AddressBook>().syncRemote(),
      if (Get.isRegistered<OrdersController>() &&
          !Get.isPrepared<OrdersController>())
        Get.find<OrdersController>().reload(),
    ]);
  }

  Future<void> loadFestivalTheme() async {
    if (isClosed || !Get.isRegistered<ApiClient>()) return;
    final request = ++_festivalLoad;
    FestivalTheme? theme;
    try {
      final data = await Get.find<ApiClient>().get('/client/festival-theme');
      theme = FestivalTheme.fromPayload(data);
    } catch (_) {
      // The main home page remains available when the theme is unavailable.
    }
    if (!isClosed && request == _festivalLoad) {
      festivalTheme.value = theme;
      festivalResolved.value = true;
    }
  }

  Future<void> loadLimitedTimeDeals() async {
    if (isClosed || !Get.isRegistered<PopupPromotions>()) return;
    final request = ++_dealLoad;
    final promotions = Get.find<PopupPromotions>();
    final auth = Get.find<AuthController>();
    final revision = auth.revision;
    final content = await promotions.loadHomeContent(
      signedIn: auth.isLoggedIn,
      locale: Get.find<LocaleController>().locale.value.languageCode,
    );
    if (isClosed || request != _dealLoad || revision != auth.revision) return;
    homeBanners.assignAll(content.banners);
    exclusiveOffers.assignAll(content.exclusiveOffers);
    bannerRotationSeconds.value = content.rotationSeconds;
    limitedTimeDeals.assignAll(content.deals);
    for (final offer in content.exclusiveOffers) {
      unawaited(promotions.impression(offer));
    }
    for (final deal in content.deals) {
      if (deal.promotion case final card?) {
        unawaited(promotions.impression(card));
      }
    }
  }

  void openLimitedTimeDeal(LimitedTimeDeal deal) =>
      Get.find<PopupPromotions>().openDeal(deal);

  Future<void> loadPackages({bool force = false}) {
    if (isClosed) return Future.value();
    final auth = Get.find<AuthController>();
    final session = auth.session.value;
    if (Get.find<CatalogRepository>() is! RemoteCatalogRepository) {
      packageGroups.clear();
      packagesLoading.value = false;
      packagesError.value = null;
      return Future.value();
    }
    final language = Get.find<LocaleController>().locale.value.toLanguageTag();
    if (_packageLoad != null &&
        identical(_packageSession, session) &&
        _packageRevision == auth.revision &&
        _packageLocale == language) {
      return _packageLoad!;
    }
    _packageSession = session;
    _packageLocale = language;
    _packageRevision = auth.revision;
    final revision = auth.revision;
    final future = _fetchPackages(
      auth,
      session,
      revision,
      language,
      force: force,
    );
    _packageLoad = future;
    future.whenComplete(() {
      if (identical(_packageLoad, future)) _packageLoad = null;
    });
    return future;
  }

  Future<void> _fetchPackages(
    AuthController auth,
    Session? session,
    int revision,
    String language, {
    bool force = false,
  }) async {
    bool current() =>
        !isClosed &&
        revision == auth.revision &&
        identical(session, auth.session.value) &&
        language == Get.find<LocaleController>().locale.value.toLanguageTag();
    packagesLoading.value = true;
    packagesError.value = null;
    try {
      final data = await Get.find<ApiClient>().readPackageDisplay(
        '/client/package/catalog',
        force: force,
      );
      if (current()) packageGroups.assignAll(parsePackageGroups(data));
    } catch (_) {
      if (current()) {
        packageGroups.clear();
        packagesError.value = 'pkg.unavailable';
      }
    } finally {
      if (current()) packagesLoading.value = false;
    }
  }
}

List<PackageGroup> parsePackageGroups(dynamic payload) {
  final rows = mapList(payload);
  final groups = <PackageGroup>[];
  for (final row in rows) {
    final nested = row['packages'];
    final cards = <PackageCard>[];
    if (nested is List) {
      for (final item in nested) {
        if (item is! Map) continue;
        final card = _card(item.cast<String, dynamic>());
        if (card != null) cards.add(card);
      }
    }
    if (cards.isEmpty &&
        (row['salePrice'] != null || row['displaySalePrice'] != null)) {
      final single = _card(row);
      if (single != null) {
        groups.add(
          PackageGroup(id: single.id, name: single.title, cards: [single]),
        );
      }
      continue;
    }
    if (cards.isEmpty) continue;
    groups.add(
      PackageGroup(
        id: (row['categoryId'] ?? row['id'] ?? cards.first.id).toString(),
        name:
            pickI18n(_strings(row['nameI18n'])) ??
            catalogDisplayText(row['categoryName']) ??
            'pkg.homeTitle'.tr,
        cards: cards,
      ),
    );
  }
  return groups;
}

PackageCard? _card(Map<String, dynamic> row) {
  final id = (row['id'] ?? row['packageId'] ?? '').toString();
  if (id.isEmpty) return null;
  final price = row['displaySalePrice'] ?? row['salePrice'] ?? row['minPrice'];
  final amount = price is num ? price : num.tryParse('$price');
  if (amount == null || !amount.isFinite || amount < 0) return null;
  final cover = _packageImageUrls(row['imageUrls']).firstOrNull;
  int? positive(dynamic value) {
    final count = num.tryParse('$value');
    return count != null && count.isFinite && count > 0 && count % 1 == 0
        ? count.toInt()
        : null;
  }

  final items = mapList(row['items']);
  final spus = mapList(row['spus']);
  final services = spus.isNotEmpty ? spus : items;
  final serviceNames = <String>{};
  for (final service in services) {
    final name = catalogText(
      _strings(service['nameI18n'] ?? service['spuNameI18n']),
    );
    if (name.isNotEmpty) serviceNames.add(name);
  }
  final visits = packageVisitCount(row);
  final original = num.tryParse(
    '${row['displayTotalPrice'] ?? row['totalPrice'] ?? row['originalPrice']}',
  );
  return PackageCard(
    id: id,
    title:
        pickI18n(_strings(row['nameI18n'])) ??
        catalogDisplayText(row['packageName']) ??
        catalogDisplayText(row['packageEnglishName']) ??
        'pkg.catalogPackage'.tr,
    price: amount,
    image: cover,
    catalogImages: _packageCatalogImages(services, items, cover),
    summary: catalogText(
      _strings(row['descI18n']),
      row['packageDesc']?.toString() ?? '',
    ),
    visits: visits > 0 ? visits : null,
    validDays: positive(row['validDays']),
    serviceCount: services.isEmpty ? null : services.length,
    originalPrice: original != null && original.isFinite && original > amount
        ? original
        : null,
    serviceNames: serviceNames.toList(growable: false),
  );
}

Iterable<String> _packageImageUrls(Object? value) => value is List
    ? value
          .whereType<String>()
          .map((url) => url.trim())
          .where((url) => url.isNotEmpty)
    : const [];

List<String> _packageCatalogImages(
  List<Map<String, dynamic>> services,
  List<Map<String, dynamic>> items,
  String? cover,
) {
  String identity(Map<String, dynamic> row, int index) {
    final id = num.tryParse('${row['spuId']}');
    if (id != null && id.isFinite && id > 0) return 'spu:$id';
    final name = catalogText(_strings(row['nameI18n'] ?? row['spuNameI18n']));
    return 'name:${name.isNotEmpty ? name : index}';
  }

  final bound = <String, Set<String>>{};
  for (final (index, service) in services.indexed) {
    bound
        .putIfAbsent(identity(service, index), () => <String>{})
        .addAll(_packageImageUrls(service['imageUrls']));
  }
  for (final (index, item) in items.indexed) {
    bound[identity(item, index)]?.addAll(_packageImageUrls(item['imageUrls']));
  }

  final galleries = bound.values.where((images) => images.isNotEmpty);
  final first = galleries.firstOrNull;
  final primary = first?.first;
  if (primary != null && first != null) {
    for (final gallery in galleries.skip(1)) {
      final secondary = gallery.where((url) => url != primary).firstOrNull;
      if (secondary != null) return [primary, secondary];
      final alternative = first
          .where((url) => url != gallery.first)
          .firstOrNull;
      if (alternative != null) return [alternative, gallery.first];
    }
  }
  final fallback = cover ?? primary;
  return fallback == null ? const [] : [fallback];
}

Map<String, String> _strings(dynamic value) {
  if (value is! Map) return const {};
  return {
    for (final entry in value.entries)
      if (entry.value is String && (entry.value as String).trim().isNotEmpty)
        entry.key.toString(): (entry.value as String).trim(),
  };
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  late final HomeController controller = Get.find<HomeController>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(controller.loadFestivalTheme());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (mounted) setState(() {});
    if (state == AppLifecycleState.resumed) {
      unawaited(controller.loadFestivalTheme());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final locale = Get.find<LocaleController>();
    final auth = Get.find<AuthController>();
    final currentRoute = ModalRoute.isCurrentOf(context) != false;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    return Obx(() {
      final festival = controller.festivalTheme.value;
      final christmas = festival == FestivalTheme.christmas;
      return ColoredBox(
        color: AppColors.canvas,
        child: Stack(
          children: [
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: MediaQuery.paddingOf(context).top + 190,
              child: festival == null || christmas
                  ? const SizedBox.shrink()
                  : IgnorePointer(child: FestivalHeaderSkin(theme: festival)),
            ),
            SafeArea(
              bottom: false,
              child: Obx(() {
                locale.locale.value;
                auth.session.value;
                controller.accountOpen.value;
                final catalog = Get.find<CatalogRepository>();
                final homeVisible =
                    currentRoute &&
                    (lifecycle == null ||
                        lifecycle == AppLifecycleState.resumed) &&
                    (!Get.isRegistered<ShellController>() ||
                        Get.find<ShellController>().index.value == 0) &&
                    !controller.accountOpen.value;
                return Stack(
                  children: [
                    Column(
                      children: [
                        _TopBar(
                          auth: auth,
                          locale: locale,
                          controller: controller,
                          festive: festival != null && !christmas,
                          christmas: christmas,
                        ),
                        if (AppConfig.tabbyEnabled && AppConfig.tabbySandbox)
                          Container(
                            width: double.infinity,
                            color: AppColors.sandSoft,
                            padding: const EdgeInsets.all(8),
                            child: Text(
                              'home.tabbySandbox'.tr,
                              textAlign: TextAlign.center,
                              style: AppText.label,
                            ),
                          ),
                        Expanded(
                          child: RefreshIndicator(
                            color: AppColors.mint,
                            onRefresh: controller.refreshHome,
                            child: ListView(
                              controller: controller.scrollController,
                              physics: const AlwaysScrollableScrollPhysics(),
                              padding: const EdgeInsets.only(bottom: 24),
                              children: [
                                Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    const HomeAddressCard(),
                                    Obx(
                                      () => HomeHero(
                                        banners: controller.homeBanners
                                            .toList(),
                                        rotationSeconds: controller
                                            .bannerRotationSeconds
                                            .value,
                                        onCategory:
                                            controller.selectBannerCategory,
                                        onBanner: controller.openBanner,
                                        onImpression:
                                            controller.recordBannerImpression,
                                        festivalOrnament:
                                            festival == null || christmas
                                            ? null
                                            : FestivalOrnament(
                                                theme: festival,
                                                runtime:
                                                    Get.find<
                                                      FestivalIntroRuntime
                                                    >(),
                                                visible: homeVisible,
                                              ),
                                        christmasWeather: christmas
                                            ? ChristmasBannerEffects(
                                                active: homeVisible,
                                              )
                                            : null,
                                      ),
                                    ),
                                    Obx(
                                      () => _ExclusiveOffers(
                                        offers: controller.exclusiveOffers
                                            .toList(),
                                        onOpen: controller.openBanner,
                                      ),
                                    ),
                                    _Services(
                                      key: controller.servicesKey,
                                      catalog: catalog,
                                      christmas: christmas,
                                    ),
                                    Obx(
                                      () => LimitedTimeDeals(
                                        deals: controller.limitedTimeDeals
                                            .toList(),
                                        onOpen: controller.openLimitedTimeDeal,
                                      ),
                                    ),
                                  ],
                                ),
                                _Packages(
                                  controller: controller,
                                  christmas: christmas,
                                ),
                                HomeInfoSections(
                                  onBrowse: controller.scrollToServices,
                                ),
                                const HomeOrderHighlights(),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (controller.accountOpen.value) ...[
                      Positioned.fill(
                        child: GestureDetector(
                          onTap: () => controller.accountOpen.value = false,
                          child: const ColoredBox(color: Color(0x33000000)),
                        ),
                      ),
                      PositionedDirectional(
                        top: 64,
                        end: 16,
                        bottom: 12,
                        child: Align(
                          alignment: AlignmentDirectional.topEnd,
                          child: _AccountMenu(
                            onClose: () => controller.accountOpen.value = false,
                          ),
                        ),
                      ),
                    ],
                  ],
                );
              }),
            ),
          ],
        ),
      );
    });
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.auth,
    required this.locale,
    required this.controller,
    required this.festive,
    required this.christmas,
  });

  final AuthController auth;
  final LocaleController locale;
  final HomeController controller;
  final bool festive;
  final bool christmas;

  @override
  Widget build(BuildContext context) {
    final language = locale.locale.value.languageCode == 'en'
        ? 'EN'
        : locale.languageName;
    final searchLabel = 'services.search'.tr;
    final bar = Container(
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        color: festive ? Colors.transparent : AppColors.paper,
        border: Border(
          bottom: BorderSide(
            color: festive ? Colors.transparent : const Color(0xFFF1F5F9),
          ),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final narrow = constraints.maxWidth < 340;
          final logo = SizedBox(
            width: narrow ? 46 : 51,
            height: 44,
            child: SvgPicture.asset(
              'assets/images/home/hourx-mark.svg',
              semanticsLabel: 'HourX',
            ),
          );
          return Row(
            children: [
              InkWell(
                onTap: controller.scrollToTop,
                child: christmas ? ChristmasLogoHat(child: logo) : logo,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final labelStyle = AppText.body.copyWith(
                      fontSize: 13,
                      height: 1.15,
                    );
                    final label =
                        [
                          if (!narrow) searchLabel,
                          'home.searchAction'.tr,
                        ].where((text) {
                          final width = TextPainter.computeWidth(
                            text: TextSpan(text: text, style: labelStyle),
                            textDirection: Directionality.of(context),
                            textScaler: MediaQuery.textScalerOf(context),
                          );
                          return width + 46 <= constraints.maxWidth;
                        }).firstOrNull;
                    return Tooltip(
                      key: const ValueKey('home-header-search'),
                      message: searchLabel,
                      excludeFromSemantics: true,
                      child: Semantics(
                        label: searchLabel,
                        child: TextButton(
                          onPressed: controller.search,
                          style: TextButton.styleFrom(
                            backgroundColor: AppColors.sandSoft,
                            foregroundColor: AppColors.ink,
                            minimumSize: const Size(0, 44),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                          ),
                          child: ExcludeSemantics(
                            child: Row(
                              mainAxisAlignment: label == null
                                  ? MainAxisAlignment.center
                                  : MainAxisAlignment.start,
                              children: [
                                const Icon(HourxIcons.search, size: 19),
                                if (label != null) ...[
                                  const SizedBox(width: 7),
                                  Expanded(
                                    child: Text(
                                      label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: labelStyle,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 6),
              _Pill(
                key: const ValueKey('home-language'),
                label: language,
                icon: Icons.language_outlined,
                chevron: !narrow,
                maxWidth: narrow ? 80 : 94,
                onTap: () => showLocalePicker(context),
              ),
              const SizedBox(width: 6),
              if (!auth.isLoggedIn)
                _Pill(
                  label: 'home.signIn'.tr,
                  filled: true,
                  maxWidth: narrow ? 88 : 102,
                  onTap: ensureLogin,
                )
              else
                IconButton.filledTonal(
                  style: IconButton.styleFrom(
                    backgroundColor: AppColors.sandSoft,
                    foregroundColor: AppColors.ink,
                    minimumSize: const Size.square(44),
                    padding: EdgeInsets.zero,
                    side: const BorderSide(color: Color(0xFFE3E6E9)),
                  ),
                  tooltip: 'nav.account'.tr,
                  onPressed: () => controller.accountOpen.toggle(),
                  icon: const Icon(Icons.person_outline, size: 19),
                ),
            ],
          );
        },
      ),
    );
    return christmas ? ChristmasHeaderPine(child: bar) : bar;
  }
}

class _AccountMenu extends StatelessWidget {
  const _AccountMenu({required this.onClose});

  final VoidCallback onClose;

  void _open(VoidCallback action) {
    onClose();
    action();
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      elevation: 8,
      clipBehavior: Clip.antiAlias,
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        width: 228,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _row(Icons.receipt_long_outlined, 'orders.listTitle'.tr, () {
                Get.find<ShellController>().openOrders(1);
              }),
              _row(Icons.person_outline, 'account.personal'.tr, () {
                Get.find<ShellController>().go(3);
              }),
              _row(Icons.location_on_outlined, 'account.addresses'.tr, () {
                Get.toNamed(AppRoutes.addresses);
              }),
              _row(Icons.credit_card_outlined, 'account.payment'.tr, () {
                Get.find<ShellController>().go(3);
              }),
              _row(Icons.help_outline, 'account.faqs'.tr, openFaq),
              _row(
                Icons.info_outline,
                'home.aboutHourx'.tr,
                () => Get.toNamed(AppRoutes.about),
              ),
              _row(
                Icons.logout,
                'account.logout'.tr,
                () => Get.find<AuthController>().logout(),
                danger: true,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(
    IconData icon,
    String label,
    VoidCallback action, {
    bool danger = false,
  }) {
    final color = danger ? const Color(0xFFB42318) : AppColors.ink;
    return InkWell(
      onTap: () => _open(action),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 10),
            Expanded(
              child: Text(label, style: AppText.label.copyWith(color: color)),
            ),
          ],
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    super.key,
    required this.label,
    required this.onTap,
    required this.maxWidth,
    this.icon,
    this.chevron = false,
    this.filled = false,
  });

  final String label;
  final IconData? icon;
  final VoidCallback onTap;
  final double maxWidth;
  final bool chevron;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final foreground = filled ? AppColors.paper : AppColors.ink;
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Material(
        color: filled ? AppColors.ink : const Color(0xFFF3F4F5),
        borderRadius: BorderRadius.circular(30),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(30),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: filled ? 12 : 8,
                vertical: 4,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon case final symbol?) ...[
                    Icon(symbol, size: 16, color: foreground),
                    const SizedBox(width: 4),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.label.copyWith(
                        color: foreground,
                        fontSize: 12,
                        height: 1.12,
                      ),
                    ),
                  ),
                  if (chevron)
                    Icon(Icons.expand_more, size: 14, color: foreground),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ExclusiveOffers extends StatelessWidget {
  const _ExclusiveOffers({required this.offers, required this.onOpen});

  final List<PopupPromotion> offers;
  final ValueChanged<PopupPromotion> onOpen;

  @override
  Widget build(BuildContext context) {
    if (offers.isEmpty) return const SizedBox.shrink();
    final language = Get.locale?.languageCode ?? 'en';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 28, 16, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'EXCLUSIVE OFFERS',
            style: AppText.eyebrow.copyWith(
              color: const Color(0xFF0A7A6A),
              fontSize: 12,
              letterSpacing: 1.6,
            ),
          ),
          const SizedBox(height: 4),
          Text('home.exclusiveOffers'.tr, style: AppText.screen),
          const SizedBox(height: 14),
          for (final offer in offers)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Material(
                color: AppColors.ink,
                borderRadius: BorderRadius.circular(16),
                child: Ink(
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [AppColors.ink, Color(0xFF16385F)],
                    ),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: InkWell(
                    onTap: () => onOpen(offer),
                    borderRadius: BorderRadius.circular(16),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 150),
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (offer.copy('eyebrow', language).isNotEmpty)
                            Text(
                              offer.copy('eyebrow', language),
                              style: AppText.eyebrow.copyWith(
                                color: AppColors.heroMuted,
                              ),
                            ),
                          const SizedBox(height: 6),
                          Text(
                            offer.copy('title', language, offer.title),
                            style: AppText.title.copyWith(
                              color: AppColors.paper,
                              fontSize: 22,
                            ),
                          ),
                          const SizedBox(height: 6),
                          if (offer.copy('subtitle', language).isNotEmpty)
                            Text(
                              offer.copy('subtitle', language),
                              style: AppText.body.copyWith(
                                color: AppColors.heroMuted,
                              ),
                            ),
                          if (offer.copy('badge', language).isNotEmpty) ...[
                            const SizedBox(height: 8),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: AppColors.paper,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                child: Text(
                                  offer.copy('badge', language),
                                  style: AppText.label.copyWith(fontSize: 12),
                                ),
                              ),
                            ),
                          ],
                        ],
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
}

class _Services extends StatelessWidget {
  const _Services({super.key, required this.catalog, this.christmas = false});

  final CatalogRepository catalog;
  final bool christmas;

  static const _shortcutCount = 8;
  static const _iconColor = Color(0xFF267F91);
  static const _iconBackgrounds = [
    Color(0xFFE8F4F0),
    Color(0xFFF3EEE2),
    Color(0xFFEAF0F8),
    Color(0xFFF7ECE6),
  ];

  @override
  Widget build(BuildContext context) => Obx(() {
    Get.find<LocaleController>().locale.value;
    if (catalog is RemoteCatalogRepository) {
      (catalog as RemoteCatalogRepository).tick.value;
    }
    final tiles = _tiles(catalog).take(_shortcutCount);
    if (tiles.isEmpty) return const SizedBox.shrink();
    final hasMoreCategories = catalog.categories.length > _shortcutCount;
    final title = Text('home.frequent'.tr, style: AppText.title);
    final viewAllLabel = 'home.seeAll'.tr;
    final viewAll = TextButton(
      onPressed: () => Get.toNamed(AppRoutes.serviceCategories),
      style: TextButton.styleFrom(
        minimumSize: const Size(44, 44),
        padding: EdgeInsets.zero,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: Text(viewAllLabel, style: AppText.label)),
          const SizedBox(width: 4),
          const Icon(HourxIcons.next, size: 14),
        ],
      ),
    );
    Widget heading(Widget header) => Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      children: [header, if (hasMoreCategories) viewAll],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: christmas
                ? LayoutBuilder(
                    builder: (context, constraints) {
                      double widthOf(String text, TextStyle style) =>
                          TextPainter.computeWidth(
                            text: TextSpan(text: text, style: style),
                            textDirection: Directionality.of(context),
                            textScaler: MediaQuery.textScalerOf(context),
                          );
                      final trailingWidth = hasMoreCategories
                          ? (widthOf(viewAllLabel, AppText.label) + 18).clamp(
                                  44.0,
                                  double.infinity,
                                ) +
                                8
                          : 0.0;
                      final available = constraints.maxWidth - trailingWidth;
                      if (available - widthOf(title.data!, AppText.title) <
                          28) {
                        return heading(title);
                      }
                      return heading(
                        SizedBox(
                          width: available,
                          child: ChristmasTitleDecor(
                            packages: false,
                            child: title,
                          ),
                        ),
                      );
                    },
                  )
                : heading(title),
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              const gap = 8.0;
              final width = (constraints.maxWidth - 3 * gap) / 4;
              return Wrap(
                spacing: gap,
                runSpacing: 12,
                children: [
                  for (final (index, tile) in tiles.indexed)
                    SizedBox(
                      width: width,
                      child: Material(
                        type: MaterialType.transparency,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: tile.onTap,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(2, 4, 2, 6),
                            child: Column(
                              children: [
                                Container(
                                  width: 52,
                                  height: 52,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color:
                                        _iconBackgrounds[index %
                                            _iconBackgrounds.length],
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: CatalogGlyph(
                                    url: tile.imageUrl,
                                    size: 26,
                                    color: _iconColor,
                                    fallbackIcon: tile.fallbackIcon,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  tile.label,
                                  textAlign: TextAlign.center,
                                  style: AppText.label.copyWith(
                                    fontSize: 12,
                                    height: 1.3,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  });
}

class _Packages extends StatelessWidget {
  const _Packages({required this.controller, this.christmas = false});
  final HomeController controller;
  final bool christmas;

  @override
  Widget build(BuildContext context) => Obx(() {
    final groups = controller.packageGroups.toList();
    if (groups.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
      child: PackageShowcase(
        groups: groups,
        homeTitleDecor: christmas
            ? (title) => ChristmasTitleDecor(packages: true, child: title)
            : null,
        onViewAll: () => Get.toNamed(AppRoutes.packages),
        onOpen: (card) => Get.toNamed(AppRoutes.packages, arguments: card.id),
      ),
    );
  });
}

class _ServiceTile {
  const _ServiceTile(
    this.label,
    this.imageUrl,
    this.onTap, {
    this.fallbackIcon = Icons.home_repair_service_outlined,
  });

  final String label;
  final String? imageUrl;
  final VoidCallback onTap;
  final IconData fallbackIcon;
}

List<_ServiceTile> _tiles(CatalogRepository catalog) {
  if (catalog.categories.isNotEmpty) {
    return [
      for (final category in catalog.categories)
        _ServiceTile(
          category.label,
          category.imageUrl,
          () => category.id == catalog.packageCategoryId
              ? Get.toNamed(AppRoutes.packages)
              : Get.toNamed(AppRoutes.browse, arguments: category.id),
        ),
    ];
  }
  return [
    for (final service in catalog.services)
      _ServiceTile(
        offeringLabel(service),
        service.imageUrl,
        () => Get.toNamed(AppRoutes.service, arguments: service.id),
        fallbackIcon: switch (service.id) {
          'home-cleaning' ||
          'deep-cleaning' => Icons.cleaning_services_outlined,
          'ac-service' => Icons.air_outlined,
          'salon-home' => Icons.spa_outlined,
          'painting' => Icons.format_paint_outlined,
          'home-repair' => Icons.handyman_outlined,
          'sofa-cleaning' => Icons.weekend_outlined,
          'pest-control' => Icons.pest_control_outlined,
          _ => Icons.home_repair_service_outlined,
        },
      ),
  ];
}
