import 'dart:async';

import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/core/config/app_config.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/core/ui/app_feedback.dart';
import 'package:hourx_app/core/ui/links.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/orders/order_repository.dart';
import 'package:hourx_app/features/shell/shell_controller.dart';

typedef CampaignPromotionTarget = ({String id, String coupon});

class PopupPromotion {
  PopupPromotion(this._data);

  final Map<Object?, Object?> _data;

  int get id => _number('id');
  int get frequency => _number('popupFrequency', fallback: 1);
  int get linkType => _number('linkType');
  Duration get delay => Duration(
    seconds: _number('popupTrigger') == 2
        ? _number('popupDelaySeconds', fallback: 3).clamp(0, 120)
        : 0,
  );

  String get title => _text('title');
  String get couponCode => _text('couponCode');
  bool get imageOnly => _number('cardStyle') == 2;
  String get imageLink => _text('imageLink');

  String copy(String key, String locale, [String fallback = '']) =>
      _localized(_data['${key}I18n'], locale, fallback);

  String imageUrl(String language) {
    final candidates = [
      if (language == 'zh') 'mobileImageUrlZh',
      'mobileImageUrl',
      if (language == 'zh') 'pcImageUrlZh',
      'pcImageUrl',
    ];
    for (final key in candidates) {
      final image = _imageUrl(_data[key]);
      if (image != null) return image;
    }
    return '';
  }

  int _number(String key, {int fallback = 0}) =>
      int.tryParse('${_data[key]}') ?? fallback;

  String _text(String key) {
    final value = _data[key];
    return value is String ? value.trim() : '';
  }
}

class LimitedTimeDeal {
  const LimitedTimeDeal._({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.image,
    this.price,
    this.originalPrice,
    this.remainingQuota,
    this.promotion,
    this.serviceId,
    this.packageId,
    this.campaignId,
  });

  final String id;
  final String title;
  final String subtitle;
  final String badge;
  final String? image;
  final num? price;
  final num? originalPrice;
  final int? remainingQuota;
  final PopupPromotion? promotion;
  final int? serviceId;
  final int? packageId;
  final int? campaignId;
  bool get containArtwork => promotion?._number('cardStyle') == 2;

  static LimitedTimeDeal? _campaign(Map row, String locale) {
    final id = int.tryParse('${row['campaignId']}');
    final serviceId = int.tryParse('${row['spuId']}');
    final packageId = int.tryParse('${row['packageId']}');
    final rawTitle = _clean(row['name']);
    final names = row['nameI18n'];
    final localized = _localized(names, locale, rawTitle);
    final hasTitle =
        rawTitle.isNotEmpty ||
        (names is Map && names.values.any((text) => _clean(text).isNotEmpty));
    if (id == null || id <= 0 || !hasTitle) return null;
    final price = _validAmount(row['campaignPrice']);
    final original = _validAmount(row['originalPrice']);
    final quota = int.tryParse('${row['remainingQuota']}');
    final copy = _preferWrittenLanguage(
      localized.isEmpty ? 'promotion.title'.tr : localized,
      _localized(row['subtitleI18n'], locale),
      locale,
    );
    return LimitedTimeDeal._(
      id: 'campaign-$id',
      campaignId: id,
      serviceId: serviceId != null && serviceId > 0 ? serviceId : null,
      packageId: packageId != null && packageId > 0 ? packageId : null,
      title: copy.title,
      subtitle: copy.subtitle,
      badge: _localized(row['badgeI18n'], locale),
      image: _imageUrl(row['coverImage']),
      price: price,
      originalPrice: price != null && original != null && original > price
          ? original
          : null,
      remainingQuota: quota != null && quota >= 0 ? quota : null,
    );
  }

  static LimitedTimeDeal? _configured(Map row, String locale) {
    final card = PopupPromotion(Map<Object?, Object?>.from(row));
    final title = card.copy(
      'title',
      locale,
      catalogDisplayText(card.title, language: locale) ??
          card.copy('alt', locale),
    );
    if (card.id <= 0 || (title.isEmpty && card.title.isEmpty)) return null;
    final image = card.imageUrl(locale);
    final copy = _preferWrittenLanguage(
      title.isEmpty ? 'promotion.title'.tr : title,
      card.copy('subtitle', locale),
      locale,
    );
    return LimitedTimeDeal._(
      id: 'promotion-${card.id}',
      promotion: card,
      title: copy.title,
      subtitle: copy.subtitle,
      badge: card.copy('badge', locale, card.copy('eyebrow', locale)),
      image: image.isEmpty ? null : image,
    );
  }
}

class PopupPromotions {
  PopupPromotions(this._client, this._store, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final ApiClient _client;
  final KeyValueStore _store;
  final DateTime Function() _now;
  final _impressions = <int>{};
  final _dismissed = <int, String>{};
  final _pendingFeed = <(String, bool, int?), Future<Map<Object?, Object?>>>{};
  String? _pendingVoucher;

  Future<Map<Object?, Object?>> _loadFeed(
    String page, {
    required bool signedIn,
  }) {
    final revision = Get.isRegistered<AuthController>()
        ? Get.find<AuthController>().revision
        : null;
    final key = (page, signedIn, revision);
    return _pendingFeed.putIfAbsent(key, () async {
      try {
        final data = await _fetchFeed(page, signedIn: signedIn);
        return data is Map ? Map<Object?, Object?>.from(data) : const {};
      } catch (_) {
        return const {};
      } finally {
        _pendingFeed.remove(key);
      }
    });
  }

  Future<dynamic> _fetchFeed(String page, {required bool signedIn}) async =>
      _client.post('/client/promotion/home', {
        'device': 'mobile',
        'page': page,
        if (!signedIn) 'visitor': 'guest',
      });

  Future<PopupPromotion?> load(String page, {required bool signedIn}) async {
    final result = await _loadFeed(page, signedIn: signedIn);
    final popups = result['popups'];
    if (popups is! List || popups.isEmpty || popups.first is! Map) return null;
    final card = PopupPromotion(Map<Object?, Object?>.from(popups.first));
    return canShow(card) ? card : null;
  }

  Future<List<LimitedTimeDeal>> loadLimitedTimeDeals({
    required bool signedIn,
    required String locale,
  }) async => (await loadHomeContent(signedIn: signedIn, locale: locale)).deals;

  Future<
    ({
      List<PopupPromotion> banners,
      List<PopupPromotion> exclusiveOffers,
      List<LimitedTimeDeal> deals,
      int rotationSeconds,
    })
  >
  loadHomeContent({required bool signedIn, required String locale}) async {
    final result = await _loadFeed('home', signedIn: signedIn);
    final deals = <LimitedTimeDeal>[];
    final ids = <String>{};
    final configured = result['limitedServiceCards'];
    final campaigns = result['limitedTimeDeals'];
    void add(LimitedTimeDeal? deal) {
      if (deal != null && ids.add(deal.id)) deals.add(deal);
    }

    if (configured is List) {
      for (final row in configured.whereType<Map>()) {
        add(LimitedTimeDeal._configured(row, locale));
      }
    }
    if (campaigns is List) {
      for (final row in campaigns.whereType<Map>()) {
        add(LimitedTimeDeal._campaign(row, locale));
      }
    }
    return (
      banners: _promotionCards(result['banners']),
      exclusiveOffers: _promotionCards(result['exclusiveOffers']),
      deals: deals,
      rotationSeconds: (int.tryParse('${result['bannerAutoplaySeconds']}') ?? 6)
          .clamp(3, 120),
    );
  }

  List<PopupPromotion> _promotionCards(dynamic data) {
    if (data is! List) return const [];
    return [
      for (final row in data.whereType<Map>())
        PopupPromotion(Map<Object?, Object?>.from(row)),
    ];
  }

  void openBanner(PopupPromotion card, {bool image = false}) {
    unawaited(click(card));
    if (image && card.imageLink.isNotEmpty) {
      _openLocation(card.imageLink);
    } else {
      open(card);
    }
  }

  void openDeal(LimitedTimeDeal deal) {
    if (deal.promotion case final card?) {
      unawaited(click(card));
      open(card);
    } else if (deal.packageId case final packageId?) {
      _go(AppRoutes.package, '$packageId');
    } else if (deal.serviceId case final serviceId?) {
      _go(AppRoutes.service, '$serviceId');
    } else if (deal.campaignId case final campaignId?) {
      _go(AppRoutes.campaign, '$campaignId');
    }
  }

  void openCampaignItem(
    String id, {
    required bool isPackage,
    String coupon = '',
  }) {
    _go(isPackage ? AppRoutes.package : AppRoutes.service, id, coupon: coupon);
  }

  bool canShow(PopupPromotion card) {
    try {
      if (card.id <= 0) return false;
      if (card.frequency == 2) return true;
      final date = _dismissed[card.id] ?? _store.readString(_storageKey(card));
      return date == null || (card.frequency == 3 && date != _dubaiDay);
    } catch (_) {
      return false;
    }
  }

  Future<void> seen(PopupPromotion card) async {
    final date = _dubaiDay;
    _dismissed[card.id] = date;
    try {
      await _store.writeString(_storageKey(card), date);
    } catch (_) {
      // The in-memory value still applies for the current app session.
    }
  }

  Future<void> impression(PopupPromotion card) async {
    if (_impressions.add(card.id)) await _track(card.id, 1);
  }

  Future<void> click(PopupPromotion card) => _track(card.id, 2);

  Future<void> _track(int id, int eventType) async {
    try {
      await _client.post('/client/promotion/track', {
        'id': id,
        'eventType': eventType,
      });
    } catch (_) {
      // Tracking never blocks the popup or its destination.
    }
  }

  String get _dubaiDay => _now()
      .toUtc()
      .add(const Duration(hours: 4))
      .toIso8601String()
      .split('T')
      .first;

  String _storageKey(PopupPromotion card) => 'hourx.promotion.popup.${card.id}';

  String? takeVoucher() {
    final code = _pendingVoucher;
    _pendingVoucher = null;
    return code;
  }

  void open(PopupPromotion card) {
    final service = card._number('spuId');
    final category = card._number('categoryId');
    final campaign = card._number('campaignId');
    final coupon = card.couponCode;
    switch (card.linkType) {
      case 3 || 5 when service > 0:
        _go(AppRoutes.service, '$service', coupon: coupon);
      case 4 when category > 0:
        _go(AppRoutes.browse, '$category', coupon: coupon);
      case 6 when card._text('externalUrl').isNotEmpty:
        _openLocation(card._text('externalUrl'), coupon: coupon);
      case 7 when campaign > 0:
        _openCampaign('$campaign', coupon);
      default:
        final page = card._text('pageCode');
        if (page.isEmpty) {
          unawaited(_showShellTab(0, coupon));
        } else {
          _openLocation(page, coupon: coupon);
        }
    }
  }

  void _openLocation(String raw, {String coupon = ''}) {
    final url = Uri.tryParse(raw);
    if (url == null) return;
    if (url.hasScheme || url.hasAuthority) {
      if (!_isWebUri(url)) return;
      if (!{'hourxhome.com', 'www.hourxhome.com'}.contains(url.host)) {
        openExternal(url.toString());
        return;
      }
    }
    final location = url.fragment.startsWith('/')
        ? Uri.tryParse(url.fragment)
        : url;
    if (location == null) return;
    final segments = [
      for (final segment in location.pathSegments)
        if (segment.isNotEmpty) segment,
    ];
    if (segments.firstOrNull == 'h5') segments.removeAt(0);
    switch (segments) {
      case [] || ['home']:
        unawaited(_showShellTab(0, coupon));
      case ['cart'] || ['orders', 'confirm']:
        unawaited(_showShellTab(1, coupon));
      case ['orders'] || ['orders', 'success']:
        unawaited(_showShellTab(2, coupon));
      case ['orders', 'addons']:
        final orderNo = location.queryParameters['orderNo'];
        final orderId = location.queryParameters['orderId'];
        unawaited(_openOrder(orderNo: orderNo, orderId: orderId, addOns: true));
      case ['orders', final orderNo]:
        unawaited(_openOrder(orderNo: orderNo));
      case ['profile']:
        unawaited(_showShellTab(3, coupon));
      case ['profile', 'security']:
        unawaited(_openSecurity());
      case ['about']:
        _go(AppRoutes.about, null, coupon: coupon);
      case ['join-us'] || ['join-us', 'apply']:
        _go(AppRoutes.partner, null, coupon: coupon);
      case ['login']:
        _go(AppRoutes.login, null, coupon: coupon);
      case ['register']:
        _go(AppRoutes.register, null, coupon: coupon);
      case ['terms']:
        _go(AppRoutes.terms, null, coupon: coupon);
      case ['privacy']:
        _go(AppRoutes.privacy, null, coupon: coupon);
      case ['faq']:
        _go(AppRoutes.faq, null, coupon: coupon);
      case ['data-deletion']:
        _go(AppRoutes.dataDeletion, null, coupon: coupon);
      case ['services', 'detail', final id]:
        _go(AppRoutes.service, id, coupon: coupon);
      case ['services'] ||
          ['services', 'search'] ||
          ['services', 'daily-cleaning']:
        final keyword = location.queryParameters['keyword']?.trim() ?? '';
        _go(
          AppRoutes.browse,
          keyword.isEmpty
              ? location.queryParameters['categoryId']
              : {'query': keyword},
          coupon: coupon,
        );
      case ['packages']:
        _go(AppRoutes.packages, null, coupon: coupon);
      case ['packages', final id]:
        _go(AppRoutes.package, id, coupon: coupon);
      case ['campaigns', final id] when (int.tryParse(id) ?? 0) > 0:
        _openCampaign(id, coupon);
      default:
        showToast('common.openFailed'.tr);
    }
  }

  Future<void> _openSecurity() async {
    if (await ensureLogin()) _go(AppRoutes.security, null);
  }

  Future<void> _openOrder({
    String? orderNo,
    String? orderId,
    bool addOns = false,
  }) async {
    if (!await ensureLogin()) return;
    final auth = Get.find<AuthController>();
    final revision = auth.revision;
    bool current() =>
        auth.revision == revision &&
        Get.isRegistered<AuthController>() &&
        identical(auth, Get.find<AuthController>());
    final reference = orderNo?.trim() ?? '';
    final id = orderId?.trim() ?? '';
    if (reference.isEmpty && id.isEmpty) {
      await _showShellTab(2, '');
      return;
    }
    try {
      final repository = Get.find<OrderRepository>();
      final detail = reference.isNotEmpty
          ? await repository.detail(reference)
          : await repository.detailById(id);
      if (!current()) return;
      final order = RemoteOrder.listFrom([detail]).firstOrNull;
      if (order != null) {
        _go(addOns ? AppRoutes.orderAddons : AppRoutes.bookingDetail, order);
        return;
      }
    } catch (_) {
      if (!current()) return;
    }
    showToast('common.openFailed'.tr);
  }

  void _openCampaign(String id, String coupon) {
    final CampaignPromotionTarget target = (id: id, coupon: coupon);
    _go(AppRoutes.campaign, target);
  }

  Future<void> _showShellTab(int index, String coupon) async {
    final shell = Get.isRegistered<ShellController>()
        ? Get.find<ShellController>()
        : null;
    if ((index == 1 || index == 2) &&
        (shell == null || !await ensureLogin() || shell.isClosed)) {
      return;
    }
    if (coupon.isNotEmpty) _pendingVoucher = coupon;
    if (Get.currentRoute != AppRoutes.shell) {
      Get.until((route) => route.isFirst);
    }
    shell?.go(index);
  }

  void _go(String route, Object? argument, {String coupon = ''}) {
    if (coupon.isNotEmpty) _pendingVoucher = coupon;
    if (Get.currentRoute != route) {
      Get.toNamed(route, arguments: argument);
    } else if (Get.arguments != argument) {
      Get.offNamed(route, arguments: argument, preventDuplicates: false);
    }
  }
}

bool _isWebUri(Uri uri) =>
    (uri.scheme == 'https' || uri.scheme == 'http') && uri.host.isNotEmpty;

String _localized(dynamic map, String locale, [String fallback = '']) {
  if (map is Map) {
    for (final language in _contentLanguages(locale)) {
      final text = catalogDisplayText(
        _i18nValue(map, language),
        language: locale,
      );
      if (text != null) return text;
    }
  }
  return catalogDisplayText(fallback, language: locale) ?? '';
}

/// Campaign names were saved as one English string for both languages, while
/// the Chinese line lives in the subtitle. On a Chinese screen that line is
/// the title, and it is not repeated underneath.
({String title, String subtitle}) _preferWrittenLanguage(
  String title,
  String subtitle,
  String locale,
) {
  final chinese = locale.toLowerCase().split(RegExp(r'[-_]')).first == 'zh';
  if (chinese &&
      subtitle.isNotEmpty &&
      !_han.hasMatch(title) &&
      _han.hasMatch(subtitle)) {
    return (title: subtitle, subtitle: '');
  }
  return (title: title, subtitle: subtitle);
}

List<String> _contentLanguages(String locale) {
  final language = locale.toLowerCase().split(RegExp(r'[-_]')).first;
  if (language == 'zh') {
    return const ['zh', 'zh-cn', 'zh_cn', 'zh-hans', 'zh-hant', 'en'];
  }
  if (language == 'ar') {
    return const ['ar', 'ar-ae', 'ar_ae', 'ar-sa', 'en'];
  }
  return const ['en', 'en-us', 'en_us', 'en-gb'];
}

Object? _i18nValue(Map map, String language) {
  final wanted = language.toLowerCase();
  for (final entry in map.entries) {
    if ('${entry.key}'.toLowerCase() == wanted) return entry.value;
  }
  return null;
}

final _han = RegExp(r'[\u3400-\u9fff]');

String _clean(dynamic value) => value is String ? value.trim() : '';

String? _imageUrl(dynamic value) {
  final text = _clean(value);
  final uri = Uri.tryParse(text);
  if (text.isEmpty || uri == null) return null;
  final resolved = Uri.parse(AppConfig.apiBaseUrl).resolveUri(uri);
  return _isWebUri(resolved) ? resolved.toString() : null;
}

num? _validAmount(dynamic value) {
  final amount = value is num ? value : num.tryParse('$value');
  return amount != null && amount.isFinite && amount >= 0 ? amount : null;
}
