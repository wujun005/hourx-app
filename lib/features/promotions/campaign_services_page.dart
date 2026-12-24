import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/config/app_config.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/promotions/popup_promotions.dart';
import 'package:hourx_app/features/shell/shell_controller.dart';

class CampaignServicesPage extends StatefulWidget {
  const CampaignServicesPage({
    super.key,
    required this.campaignId,
    this.coupon = '',
  });

  final String campaignId;
  final String coupon;

  @override
  State<CampaignServicesPage> createState() => _CampaignServicesPageState();
}

class _CampaignServicesPageState extends State<CampaignServicesPage> {
  late Future<_CampaignLanding?> _landing;
  late String _coupon;

  @override
  void initState() {
    super.initState();
    _landing = _load();
    _coupon = widget.coupon;
  }

  @override
  void didUpdateWidget(covariant CampaignServicesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.campaignId != oldWidget.campaignId) _landing = _load();
    if (widget.campaignId != oldWidget.campaignId ||
        widget.coupon != oldWidget.coupon) {
      _coupon = widget.coupon;
    }
  }

  Future<_CampaignLanding?> _load() async {
    final id = int.tryParse(widget.campaignId);
    if (id == null || id <= 0) return null;

    try {
      final payload = await Get.find<ApiClient>().post(
        '/client/campaign/services',
        {'id': id},
      );
      // The endpoint returns these fields even for closed campaigns.
      if (payload is! Map ||
          int.tryParse('${payload['campaignId']}') != id ||
          payload['open'] is! bool) {
        throw const FormatException('Invalid campaign response');
      }
      return _CampaignLanding(payload);
    } on ApiException catch (error) {
      if (error.statusCode == 400 ||
          error.statusCode == 404 ||
          error.code == 'CAMPAIGN_NOT_FOUND') {
        return null;
      }
      rethrow;
    }
  }

  void _open(_CampaignItem item) {
    final coupon = _coupon;
    _coupon = '';
    if (Get.isRegistered<PopupPromotions>()) {
      Get.find<PopupPromotions>().openCampaignItem(
        item.id,
        isPackage: item.isPackage,
        coupon: coupon,
      );
    } else {
      Get.toNamed(
        item.isPackage ? AppRoutes.package : AppRoutes.service,
        arguments: item.id,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: FutureBuilder<_CampaignLanding?>(
              future: _landing,
              builder: (context, snapshot) {
                final loading =
                    snapshot.connectionState != ConnectionState.done;
                final landing = loading ? null : snapshot.data;
                final String? status;
                if (loading) {
                  status = 'campaign.loading'.tr;
                } else if (snapshot.hasError) {
                  status = 'campaign.loadFailed'.tr;
                } else if (landing == null) {
                  status = 'campaign.missing'.tr;
                } else if (!landing.open) {
                  status = 'campaign.unavailable'.tr;
                } else if (landing.items.isEmpty) {
                  status = 'campaign.empty'.tr;
                } else {
                  status = null;
                }

                return CustomScrollView(
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      sliver: SliverToBoxAdapter(
                        child: _CampaignHeading(landing: landing),
                      ),
                    ),
                    if (status != null)
                      SliverPadding(
                        padding: const EdgeInsets.all(16),
                        sliver: SliverToBoxAdapter(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (loading) ...[
                                const LinearProgressIndicator(),
                                const SizedBox(height: 10),
                              ],
                              Semantics(
                                liveRegion: true,
                                child: Text(status, style: AppText.body),
                              ),
                              if (snapshot.hasError && !loading) ...[
                                const SizedBox(height: 6),
                                TextButton(
                                  onPressed: () {
                                    final landing = _load();
                                    setState(() {
                                      _landing = landing;
                                    });
                                  },
                                  child: Text('common.retry'.tr),
                                ),
                              ],
                            ],
                          ),
                        ),
                      )
                    else if (landing != null)
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                        sliver: SliverList.separated(
                          itemCount: landing.items.length,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 12),
                          itemBuilder: (context, index) {
                            final item = landing.items[index];
                            return _CampaignCard(
                              item: item,
                              onOpen: () => _open(item),
                            );
                          },
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _CampaignHeading extends StatelessWidget {
  const _CampaignHeading({required this.landing});

  final _CampaignLanding? landing;

  @override
  Widget build(BuildContext context) {
    final name = catalogText(
      landing?.nameI18n ?? const {},
      landing?.name ?? '',
    );
    final subtitle = pickI18n(landing?.subtitleI18n ?? const {});
    final badge = pickI18n(landing?.badgeI18n ?? const {});
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IconButton(
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: () {
            Get.back();
            if (Get.isRegistered<ShellController>() &&
                Get.currentRoute == AppRoutes.shell) {
              Get.find<ShellController>().go(0);
            }
          },
          padding: EdgeInsets.zero,
          alignment: AlignmentDirectional.centerStart,
          icon: const Icon(
            Icons.chevron_left_rounded,
            color: Color(0xFF0A7A6A),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'LIMITED-TIME',
          style: AppText.eyebrow.copyWith(
            color: const Color(0xFF0A7A6A),
            letterSpacing: 1.8,
          ),
        ),
        const SizedBox(height: 6),
        Semantics(
          header: true,
          child: Text(
            name.isEmpty ? 'campaign.title'.tr : name,
            style: AppText.screen.copyWith(fontSize: 26),
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 6),
          Text(subtitle, style: AppText.body),
        ],
        if (badge != null) ...[
          const SizedBox(height: 10),
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(color: const Color(0xFFDAC6A6)),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Text(
                badge,
                style: AppText.label.copyWith(color: const Color(0xFF8A6A32)),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _CampaignCard extends StatelessWidget {
  const _CampaignCard({required this.item, required this.onOpen});

  final _CampaignItem item;
  final VoidCallback onOpen;

  String _price(num amount) => item.isPackage
      ? 'AED ${amount.toStringAsFixed(2)}'
      : 'services.priceFrom'.tr.replaceAll(
          '{price}',
          amount.toStringAsFixed(2),
        );

  @override
  Widget build(BuildContext context) {
    final amount = item.price;
    final original = item.originalPrice;
    final image = item.image;
    final fallback = Center(
      child: Icon(
        item.isPackage ? Icons.inventory_2_outlined : Icons.home_work_outlined,
      ),
    );
    return Material(
      color: AppColors.paper,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        excludeFromSemantics: true,
        onTap: onOpen,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ExcludeSemantics(
              child: SizedBox(
                height: 180,
                child: ColoredBox(
                  color: const Color(0xFFE8EEF5),
                  child: image == null
                      ? fallback
                      : Image.network(
                          image,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => fallback,
                        ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    pickI18n(item.nameI18n) ??
                        catalogDisplayText(item.name) ??
                        'orders.service'.tr,
                    style: AppText.title.copyWith(fontSize: 18),
                  ),
                  const SizedBox(height: 8),
                  if (original != null)
                    Text(
                      _price(original),
                      style: AppText.body.copyWith(
                        fontSize: 12,
                        decoration: TextDecoration.lineThrough,
                      ),
                    ),
                  Text(
                    amount == null
                        ? 'services.priceConsult'.tr
                        : _price(amount),
                    style: AppText.label,
                  ),
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: onOpen,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(44, 44),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      textStyle: AppText.label,
                    ),
                    child: Text('campaign.bookNow'.tr),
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

class _CampaignLanding {
  _CampaignLanding(Map data)
    : name = _text(data['name']),
      nameI18n = _copy(data['nameI18n']),
      subtitleI18n = _copy(data['subtitleI18n']),
      badgeI18n = _copy(data['badgeI18n']),
      open = data['open'] == true,
      items = [
        ..._CampaignItem.read(data['services'], isPackage: false),
        ..._CampaignItem.read(data['packages'], isPackage: true),
      ];

  final String name;
  final Map<String, String> nameI18n;
  final Map<String, String> subtitleI18n;
  final Map<String, String> badgeI18n;
  final bool open;
  final List<_CampaignItem> items;
}

class _CampaignItem {
  const _CampaignItem({
    required this.id,
    required this.name,
    required this.nameI18n,
    required this.isPackage,
    required this.price,
    required this.originalPrice,
    required this.image,
  });

  final String id;
  final String name;
  final Map<String, String> nameI18n;
  final bool isPackage;
  final num? price;
  final num? originalPrice;
  final String? image;

  static Iterable<_CampaignItem> read(
    Object? rows, {
    required bool isPackage,
  }) sync* {
    if (rows is! List) return;
    for (final row in rows.whereType<Map>()) {
      final id = int.tryParse('${row['id']}');
      final names = _copy(row['nameI18n']);
      final name = _text(row['packageName']);
      if (id == null || id <= 0 || (names.isEmpty && name.isEmpty)) continue;

      final sale = _amount(row['salePrice']);
      final offer = _amount(row['campaignPrice']);
      final deal =
          sale != null && offer != null && offer > 0 && sale > offer + 0.009;
      final price = isPackage
          ? (deal ? offer : (sale == 0 ? null : sale))
          : _amount(row['minNotIncTaxPrice']);
      final compare = isPackage
          ? (deal ? sale : null)
          : discountedCompareAt(
              _amount(row['catalogMinNotIncTaxPrice']),
              price,
            );
      yield _CampaignItem(
        id: '$id',
        name: name,
        nameI18n: names,
        isPackage: isPackage,
        price: price,
        originalPrice: compare,
        image: _image(row['imageUrls']),
      );
    }
  }
}

String _text(Object? value) => value is String ? value.trim() : '';

Map<String, String> _copy(Object? value) => value is Map
    ? {
        for (final entry in value.entries)
          if (entry.key is String && _text(entry.value).isNotEmpty)
            entry.key as String: _text(entry.value),
      }
    : const {};

num? _amount(Object? value) {
  final parsed = value is num ? value : num.tryParse(_text(value));
  return parsed != null && parsed.isFinite && parsed >= 0 ? parsed : null;
}

String? _image(Object? value) {
  if (value is! List) return null;
  for (final location in value.whereType<String>()) {
    final path = location.trim();
    if (path.isEmpty) continue;
    final uri = Uri.tryParse(path);
    if (uri == null) continue;
    final resolved = Uri.parse(AppConfig.apiBaseUrl).resolveUri(uri);
    if ((resolved.scheme == 'http' || resolved.scheme == 'https') &&
        resolved.host.isNotEmpty) {
      return resolved.toString();
    }
  }
  return null;
}
