import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/ui/catalog_glyph.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/catalog/live_catalog.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/promotions/promotion_popup.dart';

class ServicesController extends GetxController {
  final queryController = TextEditingController();
  final focusNode = FocusNode();
  final query = ''.obs;
  final categoryId = CatalogCategory.all.obs;
  final visible = <ServiceOffering>[].obs;
  final searching = false.obs;
  final searchError = RxnString();

  late final Worker _queryWorker;
  late final Worker _localeWorker;
  Worker? _catalogWorker;
  Worker? _authWorker;
  var _searchSerial = 0;

  @override
  void onInit() {
    super.onInit();
    final args = Get.arguments;
    if (args is String && args.isNotEmpty) categoryId.value = args;
    if (args is Map && args['query'] is String) {
      queryController.text = (args['query'] as String).trim();
      query.value = queryController.text;
    }
    _updateVisible();
    _queryWorker = debounce<String>(
      query,
      (_) => applyFilter(),
      time: const Duration(milliseconds: 160),
    );
    _localeWorker = ever(
      Get.find<LocaleController>().locale,
      (_) => applyFilter(),
    );
    final catalog = Get.find<CatalogRepository>();
    if (catalog is RemoteCatalogRepository) {
      // A partial catalog update changes rows, not the user's search intent.
      // Reissuing a search for every category completion multiplied requests.
      _catalogWorker = ever(catalog.tick, (_) {
        if (query.value.trim().isEmpty) _updateVisible();
      });
      if (Get.isRegistered<AuthController>()) {
        _authWorker = ever(
          Get.find<AuthController>().session,
          (_) => applyFilter(),
        );
      }
    }
    queryController.addListener(_onQuery);
    applyFilter();
  }

  void _onQuery() {
    final next = queryController.text;
    if (next == query.value) return;
    ++_searchSerial;
    searchError.value = null;
    query.value = next;
    if (next.trim().isEmpty) {
      applyFilter();
    } else if (Get.find<CatalogRepository>() is RemoteCatalogRepository) {
      // The remote search endpoint searches all categories.
      categoryId.value = CatalogCategory.all;
      searching.value = true;
    }
  }

  void selectCategory(String id) {
    if (id == Get.find<CatalogRepository>().packageCategoryId) {
      Get.toNamed(AppRoutes.packages);
      return;
    }
    categoryId.value = id;
    if (queryController.text.isNotEmpty) {
      queryController.clear();
    }
    applyFilter();
  }

  List<({String id, String label})> get chips {
    final catalog = Get.find<CatalogRepository>();
    if (catalog.categories.isEmpty) {
      if (catalog is RemoteCatalogRepository) {
        return [(id: CatalogCategory.all, label: 'cat.all'.tr)];
      }
      return [
        for (final id in CatalogCategory.browseIds)
          (id: id, label: 'cat.$id'.tr),
      ];
    }
    return [
      (id: CatalogCategory.all, label: 'cat.all'.tr),
      for (final category in catalog.categories)
        (id: category.id, label: category.label),
    ];
  }

  Future<void> applyFilter({bool force = false}) async {
    if (isClosed) return;
    searchError.value = null;
    final catalog = Get.find<CatalogRepository>();
    final needle = query.value.trim();
    if (catalog is RemoteCatalogRepository && needle.isNotEmpty) {
      final serial = ++_searchSerial;
      searching.value = true;
      try {
        final next = await catalog.search(needle);
        if (serial != _searchSerial || isClosed) return;
        visible.assignAll(next);
      } catch (error) {
        if (serial != _searchSerial || isClosed) return;
        visible.clear();
        searchError.value = error is ApiException
            ? error.message
            : 'detail.missing'.tr;
      } finally {
        if (serial == _searchSerial && !isClosed) searching.value = false;
      }
      return;
    }
    final serial = ++_searchSerial;
    searching.value = false;
    _updateVisible();
    if (catalog is RemoteCatalogRepository) {
      final target = categoryId.value;
      await catalog.loadCategory(target, force: force);
      if (isClosed || serial != _searchSerial) return;
      _updateVisible();
    }
  }

  void _updateVisible() {
    if (isClosed) return;
    if (query.value.trim().isNotEmpty &&
        Get.find<CatalogRepository>() is RemoteCatalogRepository) {
      return;
    }
    final catalog = Get.find<CatalogRepository>();
    final next = filterOfferings(
      catalog.services,
      categoryId: categoryId.value,
      query: query.value.trim(),
      translate: (key) => key.tr,
      packageCategoryId: catalog.packageCategoryId,
    );
    if (_sameItems(visible, next)) return;
    visible.assignAll(next);
  }

  bool _sameItems(List<ServiceOffering> current, List<ServiceOffering> next) {
    if (current.length != next.length) return false;
    for (var i = 0; i < current.length; i++) {
      if (!identical(current[i], next[i])) return false;
    }
    return true;
  }

  @override
  void onClose() {
    ++_searchSerial;
    _queryWorker.dispose();
    _localeWorker.dispose();
    _catalogWorker?.dispose();
    _authWorker?.dispose();
    queryController.removeListener(_onQuery);
    queryController.dispose();
    focusNode.dispose();
    super.onClose();
  }
}

class ServicesPage extends GetView<ServicesController> {
  const ServicesPage({super.key});

  @override
  Widget build(BuildContext context) {
    return LocaleRefresh(
      builder: (context) => ColoredBox(
        color: AppColors.canvas,
        child: SafeArea(
          bottom: false,
          child: Obx(() {
            final catalog = Get.find<CatalogRepository>();
            if (catalog is RemoteCatalogRepository) catalog.tick.value;
            final query = controller.query.value.trim();
            final category = catalog.categories.firstWhereOrNull(
              (candidate) => candidate.id == controller.categoryId.value,
            );
            final categoryId = controller.categoryId.value;
            final searchMode = query.isNotEmpty;
            final pageTitle = searchMode
                ? 'browse.searchResults'.tr
                : category?.label ??
                      (categoryId == CatalogCategory.all
                          ? 'home.exploreServices'.tr
                          : 'cat.$categoryId'.tr);
            final heroTitle = category == null
                ? pageTitle
                : catalogText(category.bannerTitleI18n, pageTitle);
            final heroCopy = searchMode
                ? 'browse.matches'.trParams({'query': query})
                : catalogText(category?.bannerDescI18n ?? const {});
            final sectionTitle = searchMode
                ? pageTitle
                : 'browse.chooseType'.tr;
            final tags = _heroTags(category);
            final searching = controller.searching.value;
            final catalogLoading =
                catalog is RemoteCatalogRepository && catalog.loading.value;
            final searchError = controller.searchError.value;
            final catalogError =
                catalog is RemoteCatalogRepository &&
                catalog.failedFor(categoryId);
            final services = controller.visible.toList();
            return Column(
              children: [
                _ServiceTop(
                  controller: controller,
                  title: pageTitle,
                  searching: searching,
                ),
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 760),
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(16, 24, 16, 40),
                        children: [
                          _ServiceHero(
                            title: heroTitle,
                            eyebrow: heroTitle != pageTitle ? pageTitle : '',
                            description: heroCopy,
                            tags: tags,
                          ),
                          const SizedBox(height: 30),
                          Text(
                            sectionTitle,
                            style: AppText.screen.copyWith(fontSize: 24),
                          ),
                          const SizedBox(height: 20),
                          if (searching || (catalogLoading && services.isEmpty))
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 24),
                              child: Column(
                                children: [
                                  const SizedBox(
                                    width: 24,
                                    height: 24,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    'browse.searching'.tr,
                                    style: AppText.body,
                                  ),
                                ],
                              ),
                            )
                          else if (searchError != null ||
                              (catalogError && services.isEmpty))
                            Column(
                              children: [
                                Text(
                                  searchError ?? 'services.loadFailed'.tr,
                                  textAlign: TextAlign.center,
                                  style: AppText.body,
                                ),
                                TextButton(
                                  onPressed: () =>
                                      controller.applyFilter(force: true),
                                  child: Text('common.retry'.tr),
                                ),
                              ],
                            )
                          else if (services.isEmpty)
                            Container(
                              padding: const EdgeInsets.all(24),
                              decoration: BoxDecoration(
                                color: AppColors.paper,
                                border: Border.all(color: AppColors.line),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Text(
                                'browse.noResults'.tr,
                                textAlign: TextAlign.center,
                                style: AppText.body,
                              ),
                            )
                          else
                            for (final service in services)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 16),
                                child: _ServiceCard(service: service),
                              ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            );
          }),
        ),
      ),
    );
  }

  List<String> _heroTags(BrowseCategory? category) {
    final tags = category?.bannerTags ?? const <String, List<String>>{};
    final localized =
        [
              for (final key in catalogLocaleKeys(tags.keys)) ?tags[key],
              if ((Get.locale?.languageCode ?? 'en') != 'en') ...tags.values,
            ]
            .map(
              (labels) =>
                  labels.map(catalogDisplayText).whereType<String>().toList(),
            )
            .where((labels) => labels.isNotEmpty)
            .firstOrNull;
    return (localized ??
            [
              'browse.clearDetails'.tr,
              'browse.onlineBooking'.tr,
              'browse.acrossDubai'.tr,
            ])
        .take(3)
        .toList();
  }
}

class _ServiceTop extends StatelessWidget {
  const _ServiceTop({
    required this.controller,
    required this.title,
    required this.searching,
  });

  final ServicesController controller;
  final String title;
  final bool searching;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: AppColors.paper,
        border: Border(bottom: BorderSide(color: AppColors.line)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 56),
              child: Row(
                children: [
                  SizedBox(
                    width: 48,
                    child: IconButton(
                      tooltip: MaterialLocalizations.of(context)
                          .backButtonTooltip,
                      onPressed: Get.back,
                      icon: const Icon(Icons.chevron_left, size: 24),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.title.copyWith(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 48),
                ],
              ),
            ),
            Material(
              color: AppColors.paper,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(13),
                side: const BorderSide(color: Color(0xFFD7E2EE)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('h5-browse-search'),
                      controller: controller.queryController,
                      focusNode: controller.focusNode,
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => controller.applyFilter(),
                      style: AppText.body.copyWith(
                        color: AppColors.ink,
                        fontSize: 13,
                      ),
                      decoration: InputDecoration(
                        hintText: 'services.search'.tr,
                        hintStyle: AppText.body.copyWith(fontSize: 13),
                        filled: false,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 12,
                        ),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                      ),
                    ),
                  ),
                  Container(
                    decoration: const BoxDecoration(
                      color: Color(0xFFF4F7FA),
                      border: BorderDirectional(
                        start: BorderSide(color: Color(0xFFE5EDF6)),
                      ),
                    ),
                    child: IconButton(
                      tooltip: 'services.search'.tr,
                      style: IconButton.styleFrom(
                        fixedSize: const Size(44, 44),
                        padding: EdgeInsets.zero,
                      ),
                      onPressed: searching ? null : controller.applyFilter,
                      icon: searching
                          ? const SizedBox(
                              height: 16,
                              width: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(
                              Icons.search,
                              size: 18,
                              color: Color(0xFF526176),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ServiceHero extends StatelessWidget {
  const _ServiceHero({
    required this.title,
    required this.eyebrow,
    required this.description,
    required this.tags,
  });

  final String title;
  final String eyebrow;
  final String description;
  final List<String> tags;

  @override
  Widget build(BuildContext context) {
    const icons = [
      Icons.fact_check_outlined,
      Icons.schedule,
      Icons.location_on_outlined,
    ];
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: ColoredBox(
        color: AppColors.ink,
        child: CustomPaint(
          painter: const _ServiceHeroGrid(),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (eyebrow.isNotEmpty) ...[
                  Text(
                    eyebrow.toUpperCase(),
                    style: AppText.eyebrow.copyWith(
                      color: AppColors.sand,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                Text(
                  title,
                  style: AppText.screen.copyWith(
                    color: AppColors.paper,
                    fontSize: 28,
                  ),
                ),
                if (description.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    description,
                    style: AppText.body.copyWith(color: AppColors.heroMuted),
                  ),
                ],
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var index = 0; index < tags.length; index++)
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: const Color(0x29FFFFFF),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                icons[index],
                                size: 12,
                                color: AppColors.heroMuted,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  tags[index],
                                  style: AppText.label.copyWith(
                                    color: AppColors.heroMuted,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ServiceHeroGrid extends CustomPainter {
  const _ServiceHeroGrid();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0x14B89A72);
    for (var x = 0.0; x < size.width; x += 48) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (var y = 0.0; y < size.height; y += 48) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(_ServiceHeroGrid oldDelegate) => false;
}

class _ServiceCard extends StatelessWidget {
  const _ServiceCard({required this.service});

  final ServiceOffering service;

  @override
  Widget build(BuildContext context) {
    final summary = offeringSummary(service);
    final original = service.compareAtAed;
    final tags = service.tags
        .map((tag) => tag.label)
        .where((label) => label.isNotEmpty)
        .toSet()
        .toList();
    void open() => Get.toNamed(AppRoutes.service, arguments: service.id);
    return Material(
      color: AppColors.paper,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.line),
      ),
      child: InkWell(
        onTap: open,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: 180,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _ServiceImage(url: service.imageUrl),
                  if (tags.isNotEmpty)
                    PositionedDirectional(
                      bottom: 12,
                      start: 16,
                      end: 16,
                      child: Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          for (final label in [
                            ...tags.take(3),
                            if (tags.length > 3) '+${tags.length - 3}',
                          ])
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: const Color(0xE006182F),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                child: Text(
                                  label,
                                  style: AppText.label.copyWith(
                                    color: AppColors.paper,
                                    fontSize: 11,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    offeringLabel(service),
                    style: AppText.title.copyWith(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (summary.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      summary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.body,
                    ),
                  ],
                  const SizedBox(height: 12),
                  const Divider(height: 1, color: AppColors.line),
                  const SizedBox(height: 12),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final price = Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (original != null)
                            Text(
                              'services.priceFrom'.tr.replaceAll(
                                '{price}',
                                original.toStringAsFixed(2),
                              ),
                              style: AppText.label.copyWith(
                                color: const Color(0xFF8B97A8),
                                fontSize: 14,
                                decoration: TextDecoration.lineThrough,
                              ),
                            ),
                          Text(
                            service.hasPrice
                                ? 'services.priceFrom'.tr.replaceAll(
                                    '{price}',
                                    service.priceFromAed.toStringAsFixed(2),
                                  )
                                : 'services.priceConsult'.tr,
                            style: AppText.title.copyWith(fontSize: 18),
                          ),
                        ],
                      );
                      final cta = FilledButton(
                        onPressed: open,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 44),
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Text(
                          'browse.bookNow'.tr,
                          textAlign: TextAlign.center,
                        ),
                      );
                      final largeText =
                          MediaQuery.textScalerOf(context).scale(14) > 17;
                      if (constraints.maxWidth < 280 || largeText) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [price, const SizedBox(height: 12), cta],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(child: price),
                          const SizedBox(width: 12),
                          cta,
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ServiceImage extends StatelessWidget {
  const _ServiceImage({required this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final address = url?.trim() ?? '';
    final svg =
        Uri.tryParse(address)?.path.toLowerCase().endsWith('.svg') == true;
    return ColoredBox(
      color: AppColors.sandSoft,
      child: address.isEmpty || svg
          ? Center(child: CatalogGlyph(url: url, size: 46, tint: false))
          : LayoutBuilder(
              builder: (context, constraints) => Image.network(
                address,
                fit: BoxFit.cover,
                cacheWidth:
                    (constraints.maxWidth *
                            MediaQuery.devicePixelRatioOf(context))
                        .round()
                        .clamp(160, 1200),
                errorBuilder: (_, _, _) => const Center(
                  child: Icon(
                    Icons.home_repair_service_outlined,
                    color: AppColors.ink,
                  ),
                ),
              ),
            ),
    );
  }
}

class ServiceBrowsePage extends StatefulWidget {
  const ServiceBrowsePage({super.key});

  @override
  State<ServiceBrowsePage> createState() => _ServiceBrowsePageState();
}

class _ServiceBrowsePageState extends State<ServiceBrowsePage> {
  @override
  void initState() {
    super.initState();
    final args = Get.arguments;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!Get.isRegistered<ServicesController>()) return;
      final controller = Get.find<ServicesController>();
      if (args is Map && args['query'] is String) {
        final target = (args['query'] as String).trim();
        controller.categoryId.value = CatalogCategory.all;
        if (controller.queryController.text != target) {
          controller.queryController.text = target;
        }
        // onInit already consumes route arguments. Never clear the search here
        // or briefly load every category before restoring the same query.
        unawaited(controller.applyFilter());
        if (args['focusSearch'] == true && mounted) {
          controller.focusNode.requestFocus();
        }
      } else if (args is String &&
          args.isNotEmpty &&
          controller.categoryId.value != args) {
        controller.selectCategory(args);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = Get.find<ServicesController>();
    return Scaffold(
      backgroundColor: AppColors.paper,
      body: Obx(() {
        final category = controller.categoryId.value;
        return PromotionPopupHost(
          page: category == CatalogCategory.all
              ? 'services'
              : 'category:$category',
          child: const ServicesPage(),
        );
      }),
    );
  }
}
