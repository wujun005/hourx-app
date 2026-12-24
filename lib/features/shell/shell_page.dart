import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/app/theme/hourx_icons.dart';
import 'package:hourx_app/core/config/app_config.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/account/account_page.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/commerce/cart_page.dart';
import 'package:hourx_app/features/commerce/cart_repository.dart';
import 'package:hourx_app/features/commerce/tabby_checkout.dart';
import 'package:hourx_app/features/commerce/tabby_checkout_page.dart';
import 'package:hourx_app/features/home/christmas_intro.dart';
import 'package:hourx_app/features/home/festival_banner.dart';
import 'package:hourx_app/features/home/home_page.dart';
import 'package:hourx_app/features/home/home_widgets.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:hourx_app/features/orders/orders_page.dart';
import 'package:hourx_app/features/promotions/promotion_popup.dart';
import 'package:hourx_app/features/services/services_page.dart';
import 'package:hourx_app/features/shell/shell_controller.dart';

class ShellBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut(ShellController.new, fenix: true);
    Get.lazyPut(HomeController.new, fenix: true);
    Get.lazyPut(ServicesController.new, fenix: true);
    Get.lazyPut(() => OrdersController(eagerLoad: false), fenix: true);
  }
}

class ShellPage extends StatefulWidget {
  const ShellPage({super.key});

  @override
  State<ShellPage> createState() => _ShellPageState();
}

class _ShellPageState extends State<ShellPage> with WidgetsBindingObserver {
  late final ShellController controller;
  late final List<Widget> pages;
  Worker? _tabWorker;
  Timer? _homeOrderRefresh;

  @override
  void initState() {
    super.initState();
    controller = Get.find<ShellController>();
    pages = const [
      HomePage(key: ValueKey('tab-home')),
      CartPage(key: ValueKey('tab-cart')),
      OrdersPage(key: ValueKey('tab-orders')),
      AccountPage(key: ValueKey('tab-account')),
    ];
    WidgetsBinding.instance.addObserver(this);
    _tabWorker = ever(controller.index, _refreshVisibleTab);
    _refreshVisibleTab(controller.index.value);
    if (AppConfig.tabbyEnabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_restoreTabbyPayment());
      });
    }
  }

  Future<void> _restoreTabbyPayment() async {
    if (!Get.isRegistered<KeyValueStore>() ||
        !Get.isRegistered<AuthController>() ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final orderId = TabbyCheckout.pendingOrder(
      Get.find<KeyValueStore>(),
      Get.find<AuthController>(),
    );
    final checkout = orderId == null ? null : TabbyCheckout.forOrder(orderId);
    if (checkout == null) return;
    final paid = await recoverTabbyPayment(
      context,
      checkout,
      availability: const TabbyAvailability(available: false, active: true),
    );
    if (paid && mounted && checkout.current) {
      unawaited(refreshOrders(syncAddress: false));
    }
  }

  @override
  void dispose() {
    _tabWorker?.dispose();
    _homeOrderRefresh?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _updateHomeOrderRefresh();
  }

  void _updateHomeOrderRefresh() {
    _homeOrderRefresh?.cancel();
    _homeOrderRefresh = null;
    final state = WidgetsBinding.instance.lifecycleState;
    if (controller.index.value != 0 ||
        (state != null && state != AppLifecycleState.resumed)) {
      return;
    }
    _refreshUpcomingOrder();
    _homeOrderRefresh = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _refreshUpcomingOrder(),
    );
  }

  void _refreshUpcomingOrder() {
    if (Get.currentRoute != AppRoutes.shell ||
        !Get.isRegistered<OrdersController>() ||
        Get.isPrepared<OrdersController>()) {
      return;
    }
    final orders = Get.find<OrdersController>();
    if (upcomingHomeOrder(orders.remote) != null) unawaited(orders.reload());
  }

  void _refreshVisibleTab(int index) {
    if (index == 0 &&
        Get.isRegistered<HomeController>() &&
        !Get.isPrepared<HomeController>()) {
      unawaited(Get.find<HomeController>().loadLimitedTimeDeals());
    }
    if (Get.isRegistered<CartRepository>()) {
      unawaited(Get.find<CartRepository>().setActive(index == 1));
    }
    // Do not instantiate the lazy order controller for a home-screen badge.
    if (index == 2 ||
        (Get.isRegistered<OrdersController>() &&
            !Get.isPrepared<OrdersController>())) {
      unawaited(Get.find<OrdersController>().setActive(index == 2));
    }
    _updateHomeOrderRefresh();
  }

  @override
  Widget build(BuildContext context) {
    final routeVisible = ModalRoute.isCurrentOf(context) != false;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        final navigator = Navigator.of(context);
        if (navigator.canPop()) {
          navigator.pop();
          return;
        }
        if (controller.index.value != 0) {
          controller.go(0);
          return;
        }
        SystemNavigator.pop();
      },
      child: Obx(() {
        final current = controller.index.value;
        final home =
            Get.isRegistered<HomeController>() &&
                (current == 0 || !Get.isPrepared<HomeController>())
            ? Get.find<HomeController>()
            : null;
        final theme = home?.festivalTheme.value;
        final visible =
            routeVisible && current == 0 && home?.accountOpen.value != true;
        return ChristmasIntroHost(
          enabled: theme == FestivalTheme.christmas,
          visible: visible,
          ready: home?.festivalResolved.value ?? true,
          builder: (suspendPromotion) => Scaffold(
            backgroundColor: AppColors.paper,
            body: PromotionPopupHost(
              suspended: current == 0 && suspendPromotion,
              page: switch (current) {
                0 => 'home',
                1 => 'cart',
                2 => 'orders',
                3 => 'profile',
                _ => null,
              },
              child: IndexedStack(
                index: current,
                children: [
                  for (var i = 0; i < pages.length; i++)
                    controller.visited.contains(i)
                        ? pages[i]
                        : const SizedBox.shrink(),
                ],
              ),
            ),
            bottomNavigationBar: Obx(() {
              Get.find<LocaleController>().locale.value;
              final count = Get.isRegistered<CartRepository>()
                  ? Get.find<CartRepository>().items.length
                  : 0;
              return _TabBar(
                index: controller.index.value,
                count: count,
                onSelect: controller.open,
                onOrders: () => controller.openOrders(1),
              );
            }),
          ),
        );
      }),
    );
  }
}

class _TabBar extends StatelessWidget {
  const _TabBar({
    required this.index,
    required this.count,
    required this.onSelect,
    required this.onOrders,
  });

  final int index;
  final int count;
  final ValueChanged<int> onSelect;
  final VoidCallback onOrders;

  static const _destinations = [
    (index: 0, icon: HourxIcons.home, label: 'nav.home', orders: false),
    (index: 1, icon: HourxIcons.cart, label: 'nav.cart', orders: false),
    (index: 2, icon: HourxIcons.services, label: 'nav.packages', orders: true),
    (index: 3, icon: HourxIcons.profile, label: 'nav.account', orders: false),
  ];

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: AppColors.paper,
        border: Border(top: BorderSide(color: Color(0xFFE5E7EB))),
        boxShadow: [
          BoxShadow(
            color: Color(0x140F172A),
            blurRadius: 30,
            offset: Offset(0, -10),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.center,
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: SizedBox(
              height: 58 + (scale - 1).clamp(0, 2) * 18,
              child: Row(
                children: [
                  for (final item in _destinations)
                    Expanded(
                      child: Semantics(
                        selected: index == item.index,
                        button: true,
                        label: item.label.tr,
                        excludeSemantics: true,
                        child: InkWell(
                          onTap: item.orders
                              ? onOrders
                              : () => onSelect(item.index),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Badge(
                                  isLabelVisible: item.index == 1 && count > 0,
                                  backgroundColor: const Color(0xFFEF4444),
                                  label: Text(
                                    count > 99 ? '99+' : '$count',
                                    style: const TextStyle(
                                      fontSize: 8,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  child: Icon(
                                    item.icon,
                                    size: 20,
                                    color: _color(item.index),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Flexible(
                                  child: Text(
                                    item.label.tr,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppText.label.copyWith(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: _color(item.index),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Color _color(int destination) {
    return index == destination ? AppColors.ink : const Color(0xFF94A3B8);
  }
}
