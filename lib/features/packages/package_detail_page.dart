import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/analytics/usage_analytics.dart';
import 'package:hourx_app/core/widgets/booking_detail_widgets.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';
import 'package:hourx_app/features/booking/visit_flow.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/catalog/live_catalog.dart';
import 'package:hourx_app/features/packages/package_presentation.dart';
import 'package:hourx_app/features/packages/packages_page.dart';
import 'package:hourx_app/features/packages/package_purchase.dart';

class PackageDetailController extends GetxController {
  final group = 'cleaning'.obs;

  @override
  void onInit() {
    super.onInit();
    final id = Get.arguments;
    if (id == 'ac-care') group.value = 'ac';
    final target = id?.toString().trim() ?? '';
    if (target.isNotEmpty) UsageAnalytics.serviceDetail('package:$target');
  }
}

class PackageDetailBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut(PackageDetailController.new, fenix: true);
  }
}

class PackageDetailPage extends GetView<PackageDetailController> {
  const PackageDetailPage({super.key});

  @override
  Widget build(BuildContext context) {
    final target = Get.arguments?.toString().trim() ?? '';
    if (packagePositiveId(target) != null) {
      return PackagePurchasePage(packageId: target);
    }
    final catalog = Get.find<CatalogRepository>();
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        centerTitle: true,
        backgroundColor: Colors.white,
        title: Text('detail.packagesTitle'.tr),
      ),
      body: Obx(() {
        if (catalog is RemoteCatalogRepository) catalog.tick.value;
        final packages = catalog.packages;
        final live = packages.any((item) => int.tryParse(item.id) != null);
        final group = controller.group.value;
        final visible = [
          for (final item in packages)
            if (live ||
                (group == 'ac' ? item.id == 'ac-care' : item.id != 'ac-care'))
              item,
        ];
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
          children: [
            Text('pkg.catalogEyebrow'.tr, style: AppText.eyebrow),
            const SizedBox(height: 8),
            Text(
              'packages.title'.tr,
              style: AppText.title.copyWith(fontSize: 27),
            ),
            const SizedBox(height: 8),
            Text('pkg.catalogSubtitle'.tr, style: AppText.body),
            const SizedBox(height: 16),
            if (!live)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  HourxChip(
                    label: 'packages.cleaning'.tr,
                    selected: group == 'cleaning',
                    onTap: () => controller.group.value = 'cleaning',
                  ),
                  HourxChip(
                    label: 'packages.ac'.tr,
                    selected: group == 'ac',
                    onTap: () => controller.group.value = 'ac',
                  ),
                ],
              ),
            const SizedBox(height: 16),
            for (var i = 0; i < visible.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _PlanCard(item: visible[i]),
              ),
          ],
        );
      }),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({required this.item});

  final CarePackage item;

  @override
  Widget build(BuildContext context) {
    return BookingDetailCard(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PackageArtwork(url: item.imageUrl, height: 150, radius: 10),
          const SizedBox(height: 12),
          Text(
            'pkg.catalogPackage'.tr,
            style: AppText.label.copyWith(
              fontSize: 11,
              color: AppColors.sandInk,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  packageLabel(item),
                  style: AppText.label.copyWith(
                    color: BookingDetailPalette.ink,
                    fontSize: 18,
                    height: 1.35,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 110),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: BookingDetailPalette.priceBg,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    (item.visits == 1 ? 'meta.visit' : 'meta.visits').trParams({
                      'count': '${item.visits}',
                    }),
                    style: AppText.label.copyWith(
                      color: BookingDetailPalette.teal,
                      fontSize: 12,
                      height: 1.4,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          if (packageSummary(item).isNotEmpty)
            Text(
              packageSummary(item),
              style: AppText.body.copyWith(color: BookingDetailPalette.muted),
            ),
          const SizedBox(height: 14),
          BookingDetailPrice(
            label: 'pkg.priceLabel'.tr,
            amount: item.priceAed,
            original: item.compareAtAed,
            saving: item.compareAtAed > item.priceAed
                ? item.compareAtAed - item.priceAed
                : null,
          ),
          const SizedBox(height: 12),
          for (final key in item.includeKeys)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                children: [
                  const Icon(
                    Icons.check_rounded,
                    size: 16,
                    color: BookingDetailPalette.teal,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      key.tr,
                      style: AppText.body.copyWith(
                        color: BookingDetailPalette.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          HourxButton(
            label: 'packages.choose'.tr,
            tone: HourxButtonTone.ink,
            onPressed: () {
              if (int.tryParse(item.id) != null) {
                Get.toNamed(AppRoutes.packages, arguments: item.id);
                return;
              }
              Get.find<VisitFlow>().beginPackage(item);
              Get.toNamed(AppRoutes.booking);
            },
          ),
        ],
      ),
    );
  }
}
