import 'dart:async';

import 'package:get/get.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:hourx_app/features/packages/package_visit_quota.dart';

class SpecOption {
  const SpecOption({
    required this.id,
    required this.nameI18n,
    this.remark = '',
    this.price,
  });

  final String id;
  final Map<String, String> nameI18n;
  final String remark;
  final num? price;

  String get label => catalogText(nameI18n, id);
}

class SpecGroup {
  const SpecGroup({
    required this.id,
    required this.nameI18n,
    required this.options,
    this.priced = false,
  });

  final String id;
  final Map<String, String> nameI18n;
  final List<SpecOption> options;
  final bool priced;

  String get label => catalogText(nameI18n, id);
}

class AddonOption {
  const AddonOption({
    required this.id,
    required this.nameI18n,
    required this.price,
    this.unit = '',
    this.unitI18n = const {},
    this.hasPrice = true,
  });

  final String id;
  final Map<String, String> nameI18n;
  final num price;
  final String unit;
  final Map<String, String> unitI18n;
  final bool hasPrice;

  String get label => catalogText(nameI18n, id);
  String get unitLabel => catalogText(unitI18n, unit);
}

class AddonGroup {
  const AddonGroup({
    required this.id,
    required this.nameI18n,
    required this.options,
  });

  final String id;
  final Map<String, String> nameI18n;
  final List<AddonOption> options;

  String get label => catalogText(nameI18n, '');
}

class ReviewNote {
  const ReviewNote(
    this.title,
    this.body, {
    this.rating = 0,
    this.time = '',
    this.avatarUrl,
  });

  final String title;
  final String body;
  final num rating;
  final String time;
  final String? avatarUrl;
}

class LiveProduct {
  const LiveProduct({
    required this.id,
    required this.nameI18n,
    required this.summary,
    required this.includes,
    required this.notice,
    required this.images,
    required this.specs,
    required this.addons,
    this.addonGroups = const [],
    this.attachModuleTitle = '',
    this.descriptionHtml = '',
    this.contentHtml = '',
    this.noticeHtml = '',
    this.minPrice = 0,
    this.hasCurrentMinPrice = false,
    this.compareAtAed,
    this.reviews = const [],
    this.reportedReviewCount,
    this.reportedRating,
    this.soldCount = 0,
    this.hasMinPrice = true,
    this.tags = const [],
    this.fallbackName = '',
  });

  final String id;
  final Map<String, String> nameI18n;
  final String summary;
  final List<String> includes;
  final String notice;
  final List<String> images;
  final List<SpecGroup> specs;
  final List<AddonOption> addons;
  final List<AddonGroup> addonGroups;
  final String attachModuleTitle;
  final String descriptionHtml;
  final String contentHtml;
  final String noticeHtml;
  final num minPrice;
  final bool hasCurrentMinPrice;
  final num? compareAtAed;
  final List<ReviewNote> reviews;
  final int? reportedReviewCount;
  final double? reportedRating;
  final int soldCount;
  final bool hasMinPrice;
  final List<CatalogTag> tags;
  final String fallbackName;

  String get name =>
      pickI18n(nameI18n) ??
      catalogDisplayText(fallbackName) ??
      'orders.service'.tr;
}

typedef _CatalogScope = ({
  String language,
  AuthController? owner,
  int revision,
  Session? session,
});

class _CatalogCache<T> {
  const _CatalogCache(this.value, this.expiresAt);
  final T value;
  final DateTime expiresAt;
}

/// Public browsing content is cached only in memory. Quotes, inventory and
/// booking capacity never pass through this repository's read caches.
class RemoteCatalogRepository extends CatalogRepository {
  RemoteCatalogRepository(this._client, {DateTime Function()? now})
    : _now = now ?? DateTime.now {
    _scope = _readScope();
    if (Get.isRegistered<AuthController>()) {
      _authWorker = ever(
        Get.find<AuthController>().session,
        (_) => _scopeChanged(),
      );
    }
    if (Get.isRegistered<LocaleController>()) {
      _localeWorker = ever(
        Get.find<LocaleController>().locale,
        (_) => _scopeChanged(),
      );
    }
  }

  final ApiClient _client;
  final DateTime Function() _now;
  final tick = 0.obs;
  final loading = false.obs;
  final failed = false.obs;
  late _CatalogScope _scope;
  int _generation = 0;
  int _activeLoads = 0;
  bool _disposed = false;
  bool _navigationFailed = false;
  DateTime? _navigationExpires;
  _CatalogCache<_CategoryGroup>? _allSnapshot;
  Worker? _authWorker;
  Worker? _localeWorker;
  Future<void>? _navigationInFlight;
  Future<void>? _allInFlight;
  final _categoriesInFlight = <String, Future<void>>{};
  final _productsInFlight = <String, Future<LiveProduct?>>{};
  final _searchesInFlight = <String, Future<List<ServiceOffering>>>{};
  final _groups = <String, _CatalogCache<_CategoryGroup>>{};
  final _products = <String, _CatalogCache<LiveProduct>>{};
  final _searches = <String, _CatalogCache<List<ServiceOffering>>>{};
  final _failedCategories = <String>{};

  List<ServiceOffering> _services = const [];
  List<CarePackage> _packages = const [];
  List<BrowseCategory> _categories = const [];

  _CatalogScope _readScope() {
    final auth = Get.isRegistered<AuthController>()
        ? Get.find<AuthController>()
        : null;
    return (
      language: Get.locale?.toLanguageTag() ?? 'en',
      owner: auth,
      revision: auth?.revision ?? 0,
      session: auth?.session.value,
    );
  }

  bool get _sameScope => _scope == _readScope();
  bool _current(int generation) =>
      !_disposed && generation == _generation && _sameScope;

  void _prepare() {
    final next = _readScope();
    if (next == _scope) return;
    _scope = next;
    _generation++;
    _navigationExpires = null;
    _allSnapshot = null;
    _navigationInFlight = null;
    _allInFlight = null;
    _categoriesInFlight.clear();
    _productsInFlight.clear();
    _searchesInFlight.clear();
    _groups.clear();
    _products.clear();
    _searches.clear();
    _failedCategories.clear();
    _navigationFailed = false;
    _activeLoads = 0;
    _services = const [];
    _packages = const [];
    _categories = const [];
    loading.value = false;
    failed.value = false;
  }

  void _scopeChanged() {
    if (_disposed) return;
    final hadNavigation =
        _navigationExpires != null || _navigationInFlight != null;
    _prepare();
    tick.value++;
    if (hadNavigation) unawaited(loadNavigation());
  }

  /// Called when an explicitly owned repository is discarded (for example tests).
  void dispose() {
    _disposed = true;
    _generation++;
    _authWorker?.dispose();
    _localeWorker?.dispose();
    _groups.clear();
    _products.clear();
    _searches.clear();
  }

  @override
  List<ServiceOffering> get services => _sameScope ? _services : const [];
  @override
  List<CarePackage> get packages => _sameScope ? _packages : const [];
  @override
  List<BrowseCategory> get categories => _sameScope ? _categories : const [];

  @override
  ServiceOffering? serviceById(String id) {
    if (!_sameScope) return null;
    final now = _now();
    for (final search in _searches.values.toList().reversed) {
      if (!search.expiresAt.isAfter(now)) continue;
      for (final item in search.value) {
        if (item.id == id) return item;
      }
    }
    return super.serviceById(id);
  }

  @override
  String? get packageCategoryId => _packageCategory(categories)?.id;

  bool failedFor(String categoryId) =>
      _navigationFailed ||
      (categoryId == CatalogCategory.all
          ? _failedCategories.isNotEmpty
          : _failedCategories.contains(categoryId));

  void _begin() {
    _activeLoads++;
    loading.value = true;
  }

  void _finish(int generation) {
    if (!_current(generation)) return;
    _activeLoads--;
    loading.value = _activeLoads > 0;
    failed.value = _navigationFailed || _failedCategories.isNotEmpty;
    tick.value++;
  }

  /// Home needs navigation only: one lightweight request, without N category reads.
  Future<void> loadNavigation({bool force = false}) {
    _prepare();
    if (_disposed) return Future.value();
    if (_navigationInFlight case final pending?) return pending;
    if (!force && _navigationExpires?.isAfter(_now()) == true) {
      return Future.value();
    }
    final generation = _generation;
    _allSnapshot = null;
    _begin();
    _navigationFailed = false;
    final future = () async {
      try {
        final rows = mapList(
          await _client.get('/client/product/level1Categories'),
        );
        if (!_current(generation)) return;
        _categories = [for (final row in rows) _category(row)]
            .whereType<BrowseCategory>()
            .toList(growable: false);
        final allowed = _categories.map((category) => category.id).toSet();
        _groups.removeWhere((id, _) => !allowed.contains(id));
        _failedCategories.removeWhere((id) => !allowed.contains(id));
        _navigationExpires = _now().add(const Duration(minutes: 5));
        _publishGroups();
      } catch (_) {
        if (_current(generation)) {
          _navigationFailed = true;
          _navigationExpires = null;
        }
      } finally {
        if (_current(generation)) _navigationInFlight = null;
        _finish(generation);
      }
    }();
    _navigationInFlight = future;
    return future;
  }

  /// Legacy/all-services entry point. Only a browse page calls this; its bounded
  /// worker pool publishes each completed category rather than waiting for all.
  Future<void> load({bool force = false}) {
    _prepare();
    if (_disposed) return Future.value();
    if (_allInFlight case final pending?) return pending;
    final snapshot = _allSnapshot;
    if (!force &&
        snapshot?.expiresAt.isAfter(_now()) == true &&
        _navigationExpires?.isAfter(_now()) == true) {
      _services = snapshot!.value.services;
      _packages = snapshot.value.packages;
      tick.value++;
      return Future.value();
    }
    final generation = _generation;
    final future =
        () async {
          await loadNavigation(force: force);
          if (!_current(generation) || _navigationFailed) return;
          final queue = categories
              .map((category) => category.id)
              .toList(growable: false);
          // The active All view must contain every category even when its rows
          // exceed the category-history LRU. This is one short-lived snapshot,
          // not an ever-growing history of previously opened catalogues.
          final completed = <String, _CategoryGroup>{
            for (final entry in _groups.entries) entry.key: entry.value.value,
          };
          var cursor = 0;
          Future<void> worker() async {
            while (_current(generation) && cursor < queue.length) {
              final id = queue[cursor++];
              await loadCategory(id, force: force);
              if (!_current(generation)) return;
              final group = _groups[id]?.value;
              if (group != null) completed[id] = group;
              _publishGroups(source: completed);
            }
          }

          await Future.wait([
            for (var i = 0; i < 3 && i < queue.length; i++) worker(),
          ]);
          if (_current(generation) && _failedCategories.isEmpty) {
            _allSnapshot = _CatalogCache(
              _CategoryGroup(services: _services, packages: _packages),
              _now().add(const Duration(minutes: 2)),
            );
          }
        }().whenComplete(() {
          if (_current(generation)) _allInFlight = null;
        });
    _allInFlight = future;
    return future;
  }

  Future<void> loadCategory(String categoryId, {bool force = false}) {
    if (categoryId == CatalogCategory.all) return load(force: force);
    _prepare();
    if (_disposed) return Future.value();
    if (_categoriesInFlight[categoryId] case final pending?) return pending;
    final cached = _groups.remove(categoryId);
    if (cached != null) _groups[categoryId] = cached;
    if (!force && cached?.expiresAt.isAfter(_now()) == true) {
      return Future.value();
    }
    final generation = _generation;
    _allSnapshot = null;
    _begin();
    _failedCategories.remove(categoryId);
    final future = () async {
      try {
        // Obtain category metadata only if it has not already arrived. Force on
        // a category does not fan out to other category products.
        await loadNavigation();
        if (!_current(generation) || _navigationFailed) return;
        if (!_categories.any((category) => category.id == categoryId)) return;
        final group = await _servicesFor(
          categoryId,
          categoryId == _packageCategory(_categories)?.id,
        );
        if (!_current(generation)) return;
        _groups.remove(categoryId);
        _groups[categoryId] = _CatalogCache(
          group,
          _now().add(const Duration(minutes: 2)),
        );
        while (_groups.length > 24) {
          _groups.remove(_groups.keys.first);
        }
        _publishGroups();
      } catch (_) {
        if (_current(generation)) _failedCategories.add(categoryId);
      } finally {
        if (_current(generation)) _categoriesInFlight.remove(categoryId);
        _finish(generation);
      }
    }();
    _categoriesInFlight[categoryId] = future;
    return future;
  }

  void _publishGroups({Map<String, _CategoryGroup>? source}) {
    final services = <String, ServiceOffering>{};
    final packages = <String, CarePackage>{};
    for (final category in _categories) {
      final group = source == null
          ? _groups[category.id]?.value
          : source[category.id];
      if (group == null) continue;
      for (final service in group.services) {
        services[service.id] = service;
      }
      for (final package in group.packages) {
        packages[package.id] = package;
      }
    }
    _services = services.values.toList(growable: false);
    _packages = packages.values.toList(growable: false);
    tick.value++;
  }

  Future<List<ServiceOffering>> search(String keyword) {
    _prepare();
    final key = keyword.trim();
    if (_disposed || key.isEmpty) return Future.value(const []);
    if (_searchesInFlight[key] case final pending?) return pending;
    final cached = _searches.remove(key);
    if (cached != null && cached.expiresAt.isAfter(_now())) {
      _searches[key] = cached;
      return Future.value(cached.value);
    }
    final generation = _generation;
    final future = () async {
      try {
        final rows = mapList(
          await _client.get('/client/product/search', query: {'keyword': key}),
        );
        if (!_current(generation)) return <ServiceOffering>[];
        final result = [
          for (final row in rows)
            _service(row, categoryId: CatalogCategory.all),
        ].whereType<ServiceOffering>().toList(growable: false);
        _searches[key] = _CatalogCache(
          result,
          _now().add(const Duration(seconds: 20)),
        );
        while (_searches.length > 16) {
          _searches.remove(_searches.keys.first);
        }
        return result;
      } finally {
        if (_current(generation)) _searchesInFlight.remove(key);
      }
    }();
    _searchesInFlight[key] = future;
    return future;
  }

  Future<LiveProduct?> product(String id, {bool force = false}) {
    _prepare();
    if (_disposed) return Future.value(null);
    if (_productsInFlight[id] case final pending?) return pending;
    final cached = _products.remove(id);
    if (cached != null) _products[id] = cached;
    if (!force && cached?.expiresAt.isAfter(_now()) == true) {
      return Future.value(cached!.value);
    }
    final generation = _generation;
    final future = () async {
      try {
        final payload = await _client.get('/client/product/detail/$id');
        if (!_current(generation)) return null;
        final row = _asMap(payload);
        final product = row == null ? null : _product(id, row);
        if (product != null) {
          _products.remove(id);
          _products[id] = _CatalogCache(
            product,
            _now().add(const Duration(seconds: 45)),
          );
          while (_products.length > 24) {
            _products.remove(_products.keys.first);
          }
        }
        return product;
      } finally {
        if (_current(generation)) _productsInFlight.remove(id);
      }
    }();
    _productsInFlight[id] = future;
    return future;
  }

  Future<_CategoryGroup> _servicesFor(String categoryId, bool packages) async {
    final rows = mapList(
      await _client.get(
        '/client/product/onShelfSpus',
        query: {'categoryId': categoryId},
      ),
    );
    return _CategoryGroup(
      packages: packages
          ? [for (final row in rows) _package(row)]
                .whereType<CarePackage>()
                .toList()
          : const [],
      services: [for (final row in rows) _service(row, categoryId: categoryId)]
          .whereType<ServiceOffering>()
          .toList(),
    );
  }
}

class _CategoryGroup {
  const _CategoryGroup({this.services = const [], this.packages = const []});

  final List<ServiceOffering> services;
  final List<CarePackage> packages;
}

List<Map<String, dynamic>> mapList(dynamic payload) {
  if (payload is List) {
    return [
      for (final item in payload)
        if (item is Map) item.cast<String, dynamic>(),
    ];
  }
  final row = _asMap(payload);
  if (row == null) return const [];
  for (final key in ['records', 'list', 'rows', 'data', 'packages']) {
    final value = row[key];
    if (value is List) return mapList(value);
  }
  return const [];
}

BrowseCategory? _category(Map<String, dynamic> row) {
  final nested = _asMap(row['category']);
  final status = nested?['status'] ?? row['status'];
  if (status != null && '$status' != '1') return null;
  final id = _id(nested?['categoryId'] ?? nested?['id'] ?? row['id']);
  if (id == null) return null;
  return BrowseCategory(
    id: id,
    nameI18n: _strings(row['nameI18n']),
    name: _id(nested?['categoryName'] ?? row['categoryName']) ?? '',
    imageUrl: _firstUrl(row['imageUrls']),
    bannerTitleI18n: _strings(row['bannerTitleI18n']),
    bannerDescI18n: _strings(row['bannerDescI18n']),
    bannerTags: _tagMap(row['bannerTagsI18n']),
  );
}

BrowseCategory? _packageCategory(List<BrowseCategory> categories) {
  for (final category in categories) {
    final en = (category.nameI18n['en'] ?? '').toLowerCase();
    final zh = category.nameI18n['zh'] ?? '';
    if (en.contains('package') || zh.contains('套餐')) return category;
  }
  return null;
}

ServiceOffering? _service(
  Map<String, dynamic> row, {
  required String categoryId,
}) {
  final id = _id(row['id']);
  if (id == null) return null;
  final listed = _amount(row['minNotIncTaxPrice']);
  final price = listed ?? _amount(row['minPrice']) ?? 0;
  return ServiceOffering(
    id: id,
    categoryId: categoryId,
    nameKey: _serviceFallbackName(row),
    summaryKey: '',
    detailKey: '',
    timeKey: '',
    priceFromAed: price,
    hasPrice: listed != null,
    compareAtAed: discountedCompareAt(
      _amount(row['catalogMinNotIncTaxPrice']),
      listed,
    ),
    tags: _tags(row['tags']),
    includeKeys: const [],
    nameI18n: _strings(row['nameI18n']),
    summaryI18n: {
      for (final entry in _strings(row['descI18n']).entries)
        entry.key: _plain(entry.value),
    },
    imageUrl: _firstUrl(row['imageUrls']),
  );
}

CarePackage? _package(Map<String, dynamic> row) {
  final id = _id(row['id']);
  if (id == null) return null;
  final price =
      _num(row['salePrice']) ??
      _num(row['minNotIncTaxPrice']) ??
      _num(row['minPrice']) ??
      0;
  return CarePackage(
    id: id,
    nameKey:
        catalogDisplayText(row['packageEnglishName']) ??
        catalogDisplayText(row['packageName']) ??
        '',
    summaryKey: '',
    priceAed: price,
    compareAtAed: _num(row['originalPrice']) ?? price,
    visits: packageVisitCount(row),
    validDays: _num(row['validDays'])?.round() ?? 0,
    includeKeys: const [],
    nameI18n: _strings(row['nameI18n']),
    summaryI18n: {
      for (final entry in _strings(row['descI18n']).entries)
        entry.key: _plain(entry.value),
    },
    imageUrl: _firstUrl(row['imageUrls']),
  );
}

LiveProduct _product(String id, Map<String, dynamic> row) {
  final specNames = _nestedStrings(row['specTypeNameI18n']);
  final specValues = _nestedStrings(row['specValueNameI18n']);
  final specRemarks = _nestedStrings(row['specValueRemarkI18n']);
  final specs = <SpecGroup>[];
  for (final binding in mapList(row['specBindings'])) {
    final typeId = _id(binding['specTypeId']);
    if (typeId == null) continue;
    final priced = _num(_asMap(row['specTypePriced'])?[typeId]) == 1;
    final options = <SpecOption>[
      for (final value in _idList(binding['specValueIds']))
        SpecOption(
          id: value,
          nameI18n: specValues[value] ?? const {},
          price: priced
              ? _finiteNum(
                  _asMap(_asMap(row['specValueNameI18n'])?[value])?['price'],
                )
              : null,
          remark: catalogText(
            specRemarks[value] ??
                _strings(
                  _asMap(
                    _asMap(row['specValueNameI18n'])?[value],
                  )?['remarkI18n'],
                ),
            '',
          ),
        ),
    ];
    if (options.isEmpty) continue;
    specs.add(
      SpecGroup(
        id: typeId,
        nameI18n: specNames[typeId] ?? const {},
        options: options,
        priced: priced,
      ),
    );
  }
  final amounts = _addonPrices(row);
  final addonNames = _nestedStrings(row['attachValueNameI18n']);
  final addonUnits = _nestedStrings(row['attachValueUnitI18n']);
  final addonTypeNames = _nestedStrings(row['attachTypeNameI18n']);
  final addons = <AddonOption>[];
  final addonGroups = <AddonGroup>[];
  final seen = <String>{};
  for (final binding in mapList(row['attachBindings'])) {
    final options = <AddonOption>[];
    for (final value in _idList(binding['attachValueIds'])) {
      if (!seen.add(value)) continue;
      final option = AddonOption(
        id: value,
        nameI18n: addonNames[value] ?? const {},
        price: amounts[value] ?? 0,
        hasPrice: amounts.containsKey(value),
        unit: catalogText(addonUnits[value] ?? const {}, ''),
      );
      options.add(option);
      addons.add(option);
    }
    if (options.isEmpty) continue;
    final typeId = _id(binding['attachTypeId']) ?? 'addons';
    addonGroups.add(
      AddonGroup(
        id: typeId,
        nameI18n: addonTypeNames[typeId] ?? const {},
        options: options,
      ),
    );
  }
  final descriptionHtml = catalogText(_strings(row['descI18n']), '');
  final contentHtml = _contentHtml(row);
  final noticeHtml = catalogText(_strings(row['bookingNoticeI18n']), '');
  final currentMin = _amount(row['minNotIncTaxPrice']);
  final legacyMin = _amount(row['minPrice']);
  final attachModuleTitle = row['attachModuleTitle'];
  return LiveProduct(
    id: id,
    nameI18n: _strings(row['nameI18n']),
    fallbackName: _serviceFallbackName(row),
    summary: _plain(descriptionHtml),
    includes: _lines(contentHtml),
    notice: _plain(noticeHtml),
    noticeHtml: noticeHtml,
    descriptionHtml: descriptionHtml,
    contentHtml: contentHtml,
    minPrice: currentMin ?? legacyMin ?? 0,
    hasMinPrice: currentMin != null || legacyMin != null,
    hasCurrentMinPrice: currentMin != null,
    compareAtAed: discountedCompareAt(
      _amount(row['catalogMinNotIncTaxPrice']),
      currentMin,
    ),
    tags: _tags(row['tags']),
    images: _urls(row['imageUrls']),
    specs: specs,
    addons: addons,
    addonGroups: addonGroups,
    attachModuleTitle: attachModuleTitle is String
        ? attachModuleTitle.trim()
        : '',
    reviews: _reviews(row['reviewList']),
    reportedReviewCount: _amount(row['reviewCount'] ?? row['commentCount'])
        ?.toInt(),
    reportedRating: _amount(
      row['ratingAverage'] ?? row['ratingAvg'] ?? row['rating'],
    )?.toDouble(),
    soldCount:
        (_amount(
                  row['soldCount'] ??
                      row['saleCount'] ??
                      row['salesCount'] ??
                      row['orderCount'],
                ) ??
                0)
            .toInt(),
  );
}

String _serviceFallbackName(Map<String, dynamic> row) =>
    catalogDisplayText(row['spuEnglishName']) ??
    catalogDisplayText(row['spuName']) ??
    catalogDisplayText(row['name']) ??
    '';

num? _amount(dynamic value) {
  if (value == null || (value is String && value.trim().isEmpty)) return null;
  final amount = value is num ? value : num.tryParse('$value');
  return amount != null && amount.isFinite && amount >= 0 ? amount : null;
}

List<CatalogTag> _tags(dynamic value) => [
  for (final row in mapList(value))
    CatalogTag(
      nameI18n: _strings(row['nameI18n']),
      name: _id(row['name']) ?? '',
    ),
];

/// Same fallback precedence as the consumer product-detail price resolver.
Map<String, num> _addonPrices(Map<String, dynamic> row) {
  final prices = <String, num>{};
  void add(dynamic id, dynamic value) {
    final key = _id(id);
    final price = _amount(value);
    if (key == null || price == null) return;
    if (!prices.containsKey(key) || prices[key]! <= 0) prices[key] = price;
  }

  void array(dynamic value) {
    for (final item in mapList(value)) {
      add(
        item['id'] ?? item['attachValueId'] ?? item['valueId'],
        item['price'] ??
            item['amount'] ??
            item['attachPrice'] ??
            item['attachAmount'],
      );
    }
  }

  for (final key in [
    'attachValuePriceMap',
    'attachValueAmountMap',
    'attachPriceMap',
    'attachAmountMap',
    'attachValuePrices',
    'attachValueAmounts',
  ]) {
    final source = _asMap(row[key]);
    source?.forEach(add);
  }
  for (final key in [
    'attachValues',
    'attachValueList',
    'attachValueItems',
    'attachOptions',
    'addons',
    'addonOptions',
  ]) {
    array(row[key]);
  }
  for (final binding in mapList(row['attachBindings'])) {
    for (final value in binding.values) {
      if (value is List) array(value);
    }
  }
  return prices;
}

String _contentHtml(Map<String, dynamic> row) {
  final rich = catalogText(_strings(row['serviceContentTextI18n']), '');
  if (rich.isNotEmpty) return rich;
  final mixed = _localizedValue(row['serviceContentI18n']);
  if (mixed is String && mixed.trim().isNotEmpty) return mixed.trim();
  if (mixed is List) {
    final parts = [for (final item in mixed) '$item'.trim()];
    if (parts.any((item) => item.contains('<'))) return parts.join();
    return parts.where((item) => item.isNotEmpty).join('\n');
  }
  return '';
}

List<ReviewNote> _reviews(dynamic value) {
  if (value is! List) return const [];
  final notes = <ReviewNote>[];
  for (final item in value) {
    final row = _asMap(item);
    if (row == null) continue;
    final user = _asMap(row['user']) ?? const <String, dynamic>{};
    String person(Map<String, dynamic> person) =>
        [person['firstName'], person['lastName']]
            .map((value) => value?.toString().trim() ?? '')
            .where((value) => value.isNotEmpty && value != '-')
            .join(' ');
    final candidates = [
      person(row),
      person(user),
      row['customerName'],
      row['customerFullName'],
      row['fullName'],
      row['reviewerName'],
      row['nickname'],
      row['displayName'],
      user['name'],
      user['nickname'],
      row['name'],
      row['userName'],
      row['commenter'],
    ];
    final title = _plain(
      candidates
          .map((value) => value?.toString().trim() ?? '')
          .firstWhere((value) => value.isNotEmpty, orElse: () => ''),
    );
    final body = _plain(
      '${row['content'] ?? row['comment'] ?? row['reviewContent'] ?? ''}',
    );
    if (title.isEmpty && body.isEmpty) continue;
    notes.add(
      ReviewNote(
        title,
        body,
        rating: (_amount(row['rating']) ?? 0).clamp(0, 5),
        avatarUrl: _id(row['avatarUrl']),
        time: '${row['commentTime'] ?? ''}'.trim(),
      ),
    );
  }
  return notes;
}

List<String> _lines(String html) {
  final text = _plain(html);
  if (text.isEmpty) return const [];
  return [text];
}

dynamic _localizedValue(dynamic value) {
  Object? copy(dynamic item) {
    if (item is! List) return catalogDisplayText(item);
    final lines = item.map(catalogDisplayText).whereType<String>().toList();
    return lines.isEmpty ? null : lines;
  }

  if (value is! Map) return copy(value);
  final translations = value.cast<String, dynamic>();
  for (final key in catalogLocaleKeys(translations.keys)) {
    final candidate = copy(translations[key]);
    if (candidate != null) return candidate;
  }
  if ((Get.locale?.languageCode ?? 'en') != 'en') {
    for (final entry in translations.values) {
      final candidate = copy(entry);
      if (candidate != null) return candidate;
    }
  }
  return null;
}

Map<String, Map<String, String>> _nestedStrings(dynamic value) {
  final row = _asMap(value);
  if (row == null) return const {};
  return {
    for (final entry in row.entries)
      entry.key.toString(): _strings(entry.value),
  };
}

Map<String, String> _strings(dynamic value) {
  final row = _asMap(value);
  if (row == null) return const {};
  final out = <String, String>{};
  for (final entry in row.entries) {
    if (entry.value is String) {
      final text = (entry.value as String).trim();
      if (text.isNotEmpty) out[entry.key.toString()] = text;
    }
  }
  return out;
}

List<String> _idList(dynamic value) {
  if (value is! List) return const [];
  return [for (final item in value) _id(item)].whereType<String>().toList();
}

List<String> _urls(dynamic value) {
  if (value is! List) return const [];
  return [
    for (final item in value)
      if (item != null && item.toString().trim().isNotEmpty)
        item.toString().trim(),
  ];
}

List<String> _splitTags(dynamic value) {
  if (value is List) {
    return [
      for (final item in value)
        if ('$item'.trim().isNotEmpty) '$item'.trim(),
    ];
  }
  if (value is String) {
    return value
        .split('|')
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList();
  }
  return const [];
}

Map<String, List<String>> _tagMap(dynamic value) {
  final row = _asMap(value);
  if (row == null) return const {};
  final out = <String, List<String>>{};
  for (final entry in row.entries) {
    final tags = _splitTags(entry.value);
    if (tags.isNotEmpty) out[entry.key.toString()] = tags;
  }
  return out;
}

String? _firstUrl(dynamic value) {
  final urls = _urls(value);
  return urls.isEmpty ? null : urls.first;
}

String? _id(dynamic value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

num? _finiteNum(dynamic value) {
  final number = _num(value);
  return number != null && number.isFinite ? number : null;
}

num? _num(dynamic value) {
  if (value is num) return value;
  if (value == null) return null;
  return num.tryParse(value.toString());
}

Map<String, dynamic>? _asMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return value.cast<String, dynamic>();
  return null;
}

String _plain(String value) {
  return value
      .replaceAll(RegExp(r'<[^>]*>'), ' ')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

Object apiId(String id) => int.tryParse(id) ?? id;
