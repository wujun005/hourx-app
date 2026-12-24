import 'package:get/get.dart';

abstract final class CatalogCategory {
  static const all = 'all';
  static const cleaning = 'cleaning';
  static const ac = 'ac';
  static const wellness = 'wellness';
  static const repair = 'repair';
  static const ids = [all, cleaning, ac, wellness, repair];
  static const browseIds = [all, cleaning, ac, repair];
}

class ServiceOffering {
  const ServiceOffering({
    required this.id,
    required this.categoryId,
    required this.nameKey,
    required this.summaryKey,
    required this.detailKey,
    required this.timeKey,
    required this.priceFromAed,
    required this.includeKeys,
    this.nameI18n = const {},
    this.summaryI18n = const {},
    this.imageUrl,
    this.hasPrice = true,
    this.compareAtAed,
    this.tags = const [],
  });

  final String id;
  final String categoryId;
  final String nameKey;
  final String summaryKey;
  final String detailKey;
  final String timeKey;
  final num priceFromAed;
  final List<String> includeKeys;
  final Map<String, String> nameI18n;
  final Map<String, String> summaryI18n;
  final String? imageUrl;
  final bool hasPrice;
  final num? compareAtAed;
  final List<CatalogTag> tags;
}

class CatalogTag {
  const CatalogTag({this.nameI18n = const {}, this.name = ''});
  final Map<String, String> nameI18n;
  final String name;
  String get label => pickI18n(nameI18n) ?? catalogDisplayText(name) ?? '';
}

class CarePackage {
  const CarePackage({
    required this.id,
    required this.nameKey,
    required this.summaryKey,
    required this.priceAed,
    required this.compareAtAed,
    required this.visits,
    required this.validDays,
    required this.includeKeys,
    this.nameI18n = const {},
    this.summaryI18n = const {},
    this.imageUrl,
  });

  final String id;
  final String nameKey;
  final String summaryKey;
  final num priceAed;
  final num compareAtAed;
  final int visits;
  final int validDays;
  final List<String> includeKeys;
  final Map<String, String> nameI18n;
  final Map<String, String> summaryI18n;
  final String? imageUrl;
}

class BrowseCategory {
  const BrowseCategory({
    required this.id,
    required this.nameI18n,
    this.name = '',
    this.imageUrl,
    this.bannerTitleI18n = const {},
    this.bannerDescI18n = const {},
    this.bannerTags = const {},
  });

  final String id;
  final Map<String, String> nameI18n;
  final String name;
  final String? imageUrl;
  final Map<String, String> bannerTitleI18n;
  final Map<String, String> bannerDescI18n;
  final Map<String, List<String>> bannerTags;

  String get label =>
      pickI18n(nameI18n) ??
      catalogDisplayText(name) ??
      'home.exploreServices'.tr;
}

/// Shared order for string and legacy list translations returned by the API.
/// A missing Arabic value falls back to the server's English, without translating it.
List<String> catalogLocaleKeys([Iterable<String> available = const []]) {
  final locale = Get.locale;
  final language = locale?.languageCode ?? 'en';
  if (language == 'en') {
    return {
      if (locale != null) locale.toLanguageTag(),
      'en',
      for (final key in available)
        if (_isEnglishTag(key)) key,
    }.toList(growable: false);
  }
  return {
    if (locale != null) locale.toLanguageTag(),
    language,
    if (language == 'zh') 'zh-CN',
    'en',
    'zh',
    'zh-CN',
  }.toList(growable: false);
}

bool _isEnglishTag(String tag) =>
    tag.toLowerCase().replaceAll('_', '-').split('-').first == 'en';

final _hanText = RegExp(
  r'[\u3400-\u9FFF\uF900-\uFAFF\u{20000}-\u{323AF}]',
  unicode: true,
);

/// Filters catalog-provided copy only. Reviews and customer-entered text use
/// their original content.
String? catalogDisplayText(Object? value, {String? language}) {
  if (value is! String) return null;
  final copy = _text(value);
  if (copy == null) return null;
  return _isEnglishTag(language ?? Get.locale?.languageCode ?? 'en') &&
          _hanText.hasMatch(copy)
      ? null
      : copy;
}

String? pickI18n(Map<String, String> i18n) {
  if (i18n.isEmpty) return null;
  for (final key in catalogLocaleKeys(i18n.keys)) {
    final value = catalogDisplayText(i18n[key]);
    if (value != null) return value;
  }
  if ((Get.locale?.languageCode ?? 'en') == 'en') return null;
  for (final value in i18n.values) {
    final text = _text(value);
    if (text != null) return text;
  }
  return null;
}

String catalogText(Map<String, String> i18n, [String key = '']) {
  final picked = pickI18n(i18n);
  if (picked != null) return picked;
  if (key.isEmpty) return '';
  return catalogDisplayText(key.tr) ?? '';
}

String offeringLabel(ServiceOffering item) =>
    pickI18n(item.nameI18n) ??
    catalogDisplayText(item.nameKey.tr) ??
    'orders.service'.tr;

String offeringSummary(ServiceOffering item) =>
    catalogText(item.summaryI18n, item.summaryKey);

String packageLabel(CarePackage item) =>
    pickI18n(item.nameI18n) ??
    catalogDisplayText(item.nameKey.tr) ??
    'pkg.catalogPackage'.tr;

String packageSummary(CarePackage item) =>
    catalogText(item.summaryI18n, item.summaryKey);

String moneyDigits(num value) {
  if (value == value.roundToDouble()) return value.toStringAsFixed(0);
  return value.toStringAsFixed(2);
}

num? discountedCompareAt(num? original, num? current) {
  if (original == null || current == null || original <= current + 0.009) {
    return null;
  }
  return original;
}

List<ServiceOffering> filterOfferings(
  List<ServiceOffering> source, {
  required String categoryId,
  required String query,
  required String Function(String key) translate,
  String? packageCategoryId,
}) {
  final needle = query.trim().toLowerCase();
  return [
    for (final item in source)
      if (categoryId == CatalogCategory.all
          ? packageCategoryId == null || item.categoryId != packageCategoryId
          : item.categoryId == categoryId)
        if (needle.isEmpty ||
            _matches(
              needle,
              offeringLabel(item),
              offeringSummary(item),
              translate(item.nameKey),
              translate(item.summaryKey),
            ))
          item,
  ];
}

bool _matches(String needle, String a, String b, String c, String d) {
  return a.toLowerCase().contains(needle) ||
      b.toLowerCase().contains(needle) ||
      c.toLowerCase().contains(needle) ||
      d.toLowerCase().contains(needle);
}

String? _text(String? value) {
  final text = value?.trim() ?? '';
  return text.isEmpty ? null : text;
}

abstract class CatalogRepository {
  const CatalogRepository();

  List<ServiceOffering> get services;
  List<CarePackage> get packages;
  List<BrowseCategory> get categories => const [];
  List<ServiceOffering> get offers => const [];
  String? get packageCategoryId => null;

  ServiceOffering? serviceById(String id) {
    for (final item in services) {
      if (item.id == id) return item;
    }
    return null;
  }

  CarePackage? packageById(String id) {
    for (final item in packages) {
      if (item.id == id) return item;
    }
    return null;
  }
}

class LocalCatalogRepository extends CatalogRepository {
  const LocalCatalogRepository();

  @override
  List<ServiceOffering> get services => _services;

  @override
  List<CarePackage> get packages => _packages;
}

const _services = <ServiceOffering>[
  ServiceOffering(
    id: 'home-cleaning',
    categoryId: CatalogCategory.cleaning,
    nameKey: 'svc.home.name',
    summaryKey: 'svc.home.summary',
    detailKey: 'svc.home.detail',
    timeKey: 'svc.home.time',
    priceFromAed: 99,
    includeKeys: ['svc.home.i1', 'svc.home.i2', 'svc.home.i3'],
  ),
  ServiceOffering(
    id: 'deep-cleaning',
    categoryId: CatalogCategory.cleaning,
    nameKey: 'svc.deep.name',
    summaryKey: 'svc.deep.summary',
    detailKey: 'svc.deep.detail',
    timeKey: 'svc.deep.time',
    priceFromAed: 250,
    includeKeys: ['svc.deep.i1', 'svc.deep.i2', 'svc.deep.i3'],
  ),
  ServiceOffering(
    id: 'ac-service',
    categoryId: CatalogCategory.ac,
    nameKey: 'svc.ac.name',
    summaryKey: 'svc.ac.summary',
    detailKey: 'svc.ac.detail',
    timeKey: 'svc.ac.time',
    priceFromAed: 149,
    includeKeys: ['svc.ac.i1', 'svc.ac.i2', 'svc.ac.i3'],
  ),
  ServiceOffering(
    id: 'salon-home',
    categoryId: CatalogCategory.wellness,
    nameKey: 'svc.salon.name',
    summaryKey: 'svc.salon.summary',
    detailKey: 'svc.salon.detail',
    timeKey: 'svc.salon.time',
    priceFromAed: 179,
    includeKeys: ['svc.salon.i1', 'svc.salon.i2', 'svc.salon.i3'],
  ),
  ServiceOffering(
    id: 'painting',
    categoryId: CatalogCategory.repair,
    nameKey: 'svc.paint.name',
    summaryKey: 'svc.paint.summary',
    detailKey: 'svc.paint.detail',
    timeKey: 'svc.paint.time',
    priceFromAed: 199,
    includeKeys: ['svc.paint.i1', 'svc.paint.i2', 'svc.paint.i3'],
  ),
  ServiceOffering(
    id: 'home-repair',
    categoryId: CatalogCategory.repair,
    nameKey: 'svc.repair.name',
    summaryKey: 'svc.repair.summary',
    detailKey: 'svc.repair.detail',
    timeKey: 'svc.repair.time',
    priceFromAed: 129,
    includeKeys: ['svc.repair.i1', 'svc.repair.i2', 'svc.repair.i3'],
  ),
  ServiceOffering(
    id: 'sofa-cleaning',
    categoryId: CatalogCategory.cleaning,
    nameKey: 'svc.sofa.name',
    summaryKey: 'svc.sofa.summary',
    detailKey: 'svc.sofa.detail',
    timeKey: 'svc.sofa.time',
    priceFromAed: 150,
    includeKeys: ['svc.sofa.i1', 'svc.sofa.i2', 'svc.sofa.i3'],
  ),
  ServiceOffering(
    id: 'pest-control',
    categoryId: 'pest',
    nameKey: 'svc.pest.name',
    summaryKey: 'svc.pest.summary',
    detailKey: 'svc.pest.detail',
    timeKey: 'svc.pest.time',
    priceFromAed: 180,
    includeKeys: ['svc.pest.i1', 'svc.pest.i2', 'svc.pest.i3'],
  ),
];

const _packages = <CarePackage>[
  CarePackage(
    id: 'monthly-cleaning',
    nameKey: 'pkg.monthly.name',
    summaryKey: 'pkg.monthly.summary',
    priceAed: 900,
    compareAtAed: 900,
    visits: 4,
    validDays: 30,
    includeKeys: ['pkg.monthly.i1', 'pkg.monthly.i2'],
  ),
  CarePackage(
    id: 'ac-care',
    nameKey: 'pkg.ac.name',
    summaryKey: 'pkg.ac.summary',
    priceAed: 600,
    compareAtAed: 600,
    visits: 2,
    validDays: 30,
    includeKeys: ['pkg.ac.i1', 'pkg.ac.i2'],
  ),
  CarePackage(
    id: 'home-refresh',
    nameKey: 'pkg.refresh.name',
    summaryKey: 'pkg.refresh.summary',
    priceAed: 399,
    compareAtAed: 448,
    visits: 2,
    validDays: 45,
    includeKeys: ['pkg.refresh.i1', 'pkg.refresh.i2'],
  ),
];
