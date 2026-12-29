import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/hourx_app.dart';
import 'package:hourx_app/bootstrap.dart';
import 'package:hourx_app/core/config/app_config.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/catalog/live_catalog.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/auth/referral.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:hourx_app/features/notifications/customer_push.dart';
import 'package:hourx_app/features/notifications/push_navigation.dart';
import 'package:hourx_app/features/notifications/push_platform.dart';
import 'package:hourx_app/features/promotions/popup_promotions.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final pushInitialization = _initializePush();
  final cache = PaintingBinding.instance.imageCache;
  cache.maximumSize = 80;
  cache.maximumSizeBytes = 40 << 20;
  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.portraitUp,
  ]);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
      systemNavigationBarColor: Color(0xFFFFFFFF),
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );
  final storage = AppConfig.tabbySandbox
      ? await GetStorageStore.open(container: 'hourx-tabby-sandbox')
      : await GetStorageStore.open();
  registerDependencies(storage);
  unawaited(
    ReferralDraft.current.listenForLinks(
      signedIn: () => Get.find<AuthController>().isLoggedIn,
    ),
  );
  Get.put(PopupPromotions(Get.find<ApiClient>(), storage), permanent: true);
  await Get.delete<CatalogRepository>(force: true);
  final catalog = RemoteCatalogRepository(Get.find<ApiClient>());
  Get.put<CatalogRepository>(catalog, permanent: true);
  final pushPlatform = await pushInitialization;
  runApp(const HourxApp());
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (pushPlatform != null) {
      Get.put(
        CustomerPush(
          platform: pushPlatform,
          api: Get.find<ApiClient>(),
          auth: Get.find<AuthController>(),
          locales: Get.find<LocaleController>(),
          store: storage,
          openOrder: openPushOrder,
          notifyForeground: notifyForegroundOrder,
        ),
        permanent: true,
      );
    }
    unawaited(catalog.loadNavigation());
  });
}

Future<PushPlatform?> _initializePush() async {
  try {
    return await FirebasePushPlatform.initialize().timeout(
      const Duration(seconds: 4),
    );
  } catch (_) {
    // Booking and order access must remain available without push transport.
    return null;
  }
}
