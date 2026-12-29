import 'package:get/get.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/address/address_book.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/auth/referral.dart';
import 'package:hourx_app/features/account/account_deletion.dart';
import 'package:hourx_app/features/booking/booking_store.dart';
import 'package:hourx_app/features/commerce/cart_repository.dart';
import 'package:hourx_app/features/booking/visit_flow.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/home/festival_banner.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:hourx_app/features/orders/order_repository.dart';

void registerDependencies(KeyValueStore store) {
  Get.put<KeyValueStore>(store, permanent: true);
  Get.put(LocaleController(store), permanent: true);
  Get.put(ReferralDraft(store), permanent: true);
  Get.put(AuthController(store), permanent: true);
  Get.put(ApiClient(), permanent: true);
  Get.put(FestivalIntroRuntime(), permanent: true);
  Get.put(AuthRepository(Get.find<ApiClient>()), permanent: true);
  Get.put(
    AccountDeletionRepository(
      Get.find<ApiClient>(),
      Get.find<AuthController>(),
      store,
    ),
    permanent: true,
  );
  Get.put<CatalogRepository>(const LocalCatalogRepository(), permanent: true);
  Get.put(
    BookingStore(store, auth: Get.find<AuthController>()),
    permanent: true,
  );
  Get.put(AddressBook(store, eagerSync: false), permanent: true);
  Get.put(VisitFlow(), permanent: true);
  Get.put(OrderRepository(Get.find<ApiClient>()), permanent: true);
  Get.put(
    CartRepository(Get.find<ApiClient>(), eagerLoad: false),
    permanent: true,
  );
}
