import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/orders/orders_page.dart';

class ShellController extends GetxController {
  final index = 0.obs;
  final visited = <int>{0};

  Future<void> open(int next) async {
    if ((next == 1 || next == 2) && !await ensureLogin()) return;
    if (!isClosed && index.value != next) go(next);
  }

  void go(int next) {
    if (next < 0 || next > 3) return;
    visited.add(next);
    index.value = next;
  }

  Future<void> openOrders(int kind) async {
    if (!await ensureLogin()) return;
    if (Get.isRegistered<OrdersController>()) {
      Get.find<OrdersController>().selectKind(kind);
    }
    go(2);
  }

  void openServices({
    String categoryId = CatalogCategory.all,
    bool focusSearch = false,
  }) {
    Get.toNamed(AppRoutes.browse, arguments: categoryId);
  }
}
