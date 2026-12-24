import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/app/theme/hourx_icons.dart';
import 'package:hourx_app/core/ui/catalog_glyph.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/catalog/live_catalog.dart';

class ServiceCategoriesPage extends StatefulWidget {
  const ServiceCategoriesPage({super.key});

  @override
  State<ServiceCategoriesPage> createState() => _ServiceCategoriesPageState();
}

class _ServiceCategoriesPageState extends State<ServiceCategoriesPage> {
  final _catalog = Get.find<CatalogRepository>();

  @override
  void initState() {
    super.initState();
    if (_catalog case final RemoteCatalogRepository catalog) {
      unawaited(catalog.loadNavigation());
    }
  }

  List<BrowseCategory> get _categories {
    final categories = _catalog.categories;
    if (categories.isNotEmpty || _catalog is RemoteCatalogRepository) {
      return categories;
    }
    final ids = _catalog.services.map((service) => service.categoryId).toSet();
    return [
      for (final id in ids)
        if (id != CatalogCategory.all)
          BrowseCategory(id: id, nameI18n: const {}, name: 'cat.$id'.tr),
    ];
  }

  @override
  Widget build(BuildContext context) => LocaleRefresh(
    builder: (context) {
      final remote = _catalog is RemoteCatalogRepository ? _catalog : null;
      remote?.tick.value;
      final categories = _categories;
      return Scaffold(
        appBar: AppBar(centerTitle: true, title: Text('categories.title'.tr)),
        body: SafeArea(
          top: false,
          child: Center(
            child: categories.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(24),
                    child: _emptyState(remote),
                  )
                : ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: categories.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final category = categories[index];
                        return Material(
                          color: AppColors.paper,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: const BorderSide(color: AppColors.line),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: ListTile(
                            minTileHeight: 60,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                            ),
                            leading: CatalogGlyph(
                              url: category.imageUrl,
                              size: 24,
                            ),
                            title: Text(category.label, style: AppText.label),
                            trailing: const Icon(HourxIcons.next, size: 16),
                            onTap: () =>
                                category.id == _catalog.packageCategoryId
                                ? Get.toNamed(AppRoutes.packages)
                                : Get.toNamed(
                                    AppRoutes.browse,
                                    arguments: category.id,
                                  ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ),
      );
    },
  );

  Widget _emptyState(RemoteCatalogRepository? remote) {
    if (remote?.loading.value == true) {
      return const CircularProgressIndicator();
    }
    if (remote != null && remote.failedFor(CatalogCategory.all)) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('categories.loadFailed'.tr, textAlign: TextAlign.center),
          TextButton(
            onPressed: () => remote.loadNavigation(force: true),
            child: Text('common.retry'.tr),
          ),
        ],
      );
    }
    return Text('categories.empty'.tr, textAlign: TextAlign.center);
  }
}
