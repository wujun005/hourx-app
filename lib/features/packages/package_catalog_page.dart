import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/catalog/live_catalog.dart';
import 'package:hourx_app/features/home/home_page.dart';
import 'package:hourx_app/features/packages/package_showcase.dart';
import 'package:hourx_app/features/packages/packages_page.dart';
import 'package:hourx_app/features/shell/shell_controller.dart';

class PackageCatalogPage extends StatefulWidget {
  const PackageCatalogPage({super.key, required this.home});
  final HomeController home;
  @override
  State<PackageCatalogPage> createState() => _PackageCatalogPageState();
}

class _PackageCatalogPageState extends State<PackageCatalogPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && Get.find<CatalogRepository>() is RemoteCatalogRepository) {
        unawaited(widget.home.loadPackages());
      }
    });
  }

  void _goHome() {
    Get.until(
      (route) => route.settings.name == AppRoutes.shell || route.isFirst,
    );
    if (Get.isRegistered<ShellController>()) {
      Get.find<ShellController>().go(0);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.canvas,
    appBar: AppBar(
      automaticallyImplyLeading: false,
      centerTitle: true,
      leading: IconButton(
        tooltip: 'nav.home'.tr,
        onPressed: _goHome,
        icon: const BackButtonIcon(),
      ),
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      title: Text(
        'detail.packagesTitle'.tr,
        style: AppText.label.copyWith(fontSize: 18),
      ),
    ),
    body: Obx(
      () => RefreshIndicator(
        onRefresh: () => widget.home.loadPackages(force: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
          children: [
            PackageShowcase(
              groups: widget.home.packageGroups.toList(),
              loading: widget.home.packagesLoading.value,
              error: widget.home.packagesError.value,
              onRetry: () => widget.home.loadPackages(force: true),
              onOpen: (card) => Get.to(
                () => PackagePurchasePage(
                  packageId: card.id,
                  fallbackTitle: card.title,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
