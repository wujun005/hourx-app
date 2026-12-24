import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/ui/app_feedback.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';
import 'package:hourx_app/features/account/account_banner.dart';
import 'package:hourx_app/features/address/address_book.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/booking/booking_availability.dart';
import 'package:hourx_app/features/booking/booking_policy_panel.dart';
import 'package:hourx_app/features/booking/booking_store.dart';
import 'package:hourx_app/features/booking/confirmation_rules.dart';
import 'package:hourx_app/features/catalog/live_catalog.dart';
import 'package:hourx_app/features/commerce/checkout.dart';
import 'package:hourx_app/features/commerce/zero_price.dart';
import 'package:hourx_app/features/commerce/tabby_checkout.dart';
import 'package:hourx_app/features/commerce/tabby_checkout_page.dart';
import 'package:hourx_app/features/home/home_page.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:hourx_app/features/orders/booking_detail_page.dart'
    show OrderDetailTarget;
import 'package:hourx_app/features/orders/order_repository.dart';
import 'package:hourx_app/features/orders/order_extras_cta.dart';
import 'package:hourx_app/features/orders/order_review_dialog.dart';
import 'package:hourx_app/features/orders/package_order_visit.dart';
import 'package:intl/intl.dart';

class OrdersController extends GetxController {
  OrdersController({this.eagerLoad = true, DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final bool eagerLoad;
  final DateTime Function() _now;
  static const navigationFreshness = Duration(seconds: 20);
  DateTime? _loadedAt;
  bool _active = false;
  final drafts = <BookingDraft>[].obs;
  final remote = <RemoteOrder>[].obs;
  final loading = false.obs;
  final loadingMore = false.obs;
  final error = RxnString();
  final segment = 0.obs;
  final activeTotal = 0.obs;
  final historyTotal = 0.obs;
  int activePage = 1;
  int historyPage = 1;
  bool _historyExcludesCancelled = false;
  final query = ''.obs;
  final orderType = RxnInt();
  final searchController = TextEditingController();
  Worker? _authWorker;
  Worker? _localeWorker;
  Worker? _queryWorker;
  Worker? _typeWorker;
  Timer? _searchTimer;
  Future<void>? _reloadFuture;
  var _generation = 0;

  bool get hasMoreHistory =>
      orderType.value != 2 &&
      historyPage * OrderRepository.pageSize < historyTotal.value;

  bool _isVisibleHistory(RemoteOrder order) =>
      !order.isUpcoming && !order.isCancelled;

  int? get historyCount {
    if (_historyExcludesCancelled) return historyTotal.value;
    // Older servers count cancellations in total. Only show the count when
    // all pages have been loaded and the visible total is known.
    if (hasMoreHistory) return null;
    return remote.where(_isVisibleHistory).length;
  }

  Future<void> selectSegment(int value) async {
    segment.value = value;
    await _loadEmptyHistory();
  }

  Future<void> _loadEmptyHistory() async {
    if (segment.value == 1 &&
        hasMoreHistory &&
        !remote.any(_isVisibleHistory)) {
      await loadMore();
    }
  }

  @override
  void onClose() {
    _authWorker?.dispose();
    _localeWorker?.dispose();
    _queryWorker?.dispose();
    _typeWorker?.dispose();
    _searchTimer?.cancel();
    _generation++;
    searchController.dispose();
    super.onClose();
  }

  @override
  void onInit() {
    super.onInit();
    _authWorker = ever(
      Get.find<AuthController>().session,
      (_) => _sessionChanged(),
    );
    _sessionChanged();
    _queryWorker = ever(query, (_) => _filtersChanged());
    _typeWorker = ever(orderType, (_) => _filtersChanged(immediate: true));
    if (Get.isRegistered<LocaleController>()) {
      _localeWorker = ever(Get.find<LocaleController>().locale, (_) {
        // Home still renders the order cache even when the Orders tab is offscreen.
        final shouldReload =
            eagerLoad || _active || _loadedAt != null || _reloadFuture != null;
        _generation++;
        _reloadFuture = null;
        _loadedAt = null;
        _searchTimer?.cancel();
        remote.clear();
        loading.value = false;
        loadingMore.value = false;
        if (shouldReload) unawaited(reload());
      });
    }
  }

  /// Used only for returning to a tab; pull-to-refresh and every mutation still
  /// use reload(), which always obtains the current server state.
  Future<void> ensureFresh() {
    drafts.assignAll(Get.find<BookingStore>().read());
    if (_loadedAt != null &&
        error.value == null &&
        !_now().isBefore(_loadedAt!) &&
        _now().difference(_loadedAt!) < navigationFreshness) {
      return Future.value();
    }
    return reload();
  }

  Future<void> setActive(bool active) {
    _active = active;
    return active ? ensureFresh() : Future.value();
  }

  void selectKind(int kind) {
    segment.value = 0;
    if (orderType.value == null && query.value.isEmpty) {
      searchController.clear();
      return;
    }
    searchController.clear();
    query.value = '';
    orderType.value = null;
  }

  void searchNow() {
    _searchTimer?.cancel();
    unawaited(reload());
  }

  void _filtersChanged({bool immediate = false}) {
    _generation++;
    _reloadFuture = null;
    _loadedAt = null;
    remote.clear();
    activeTotal.value = 0;
    historyTotal.value = 0;
    _historyExcludesCancelled = false;
    loadingMore.value = false;
    _searchTimer?.cancel();
    if (!Get.find<AuthController>().isLoggedIn) return;
    loading.value = true;
    _searchTimer = Timer(
      immediate ? Duration.zero : const Duration(milliseconds: 300),
      () => unawaited(reload()),
    );
  }

  void _sessionChanged() {
    _generation++;
    _reloadFuture = null;
    _loadedAt = null;
    remote.clear();
    drafts.clear();
    activeTotal.value = 0;
    historyTotal.value = 0;
    _historyExcludesCancelled = false;
    activePage = 1;
    historyPage = 1;
    query.value = '';
    orderType.value = null;
    _searchTimer?.cancel();
    loadingMore.value = false;
    searchController.clear();
    segment.value = 0;
    error.value = null;
    loading.value = false;
    drafts.assignAll(Get.find<BookingStore>().read());
    if (eagerLoad || _active) unawaited(reload());
  }

  Future<void> reload() {
    _searchTimer?.cancel();
    _searchTimer = null;
    final auth = Get.find<AuthController>();
    final session = auth.session.value;
    final revision = auth.revision;
    final keyword = query.value.trim();
    final type = orderType.value;
    drafts.assignAll(Get.find<BookingStore>().read());
    if (!auth.isLoggedIn) return Future.value();
    if (_reloadFuture != null) return _reloadFuture!;
    // A first-page refresh supersedes any earlier pagination response.
    final generation = ++_generation;
    loadingMore.value = false;
    bool current() =>
        !isClosed &&
        generation == _generation &&
        revision == auth.revision &&
        identical(session, auth.session.value);
    loading.value = true;
    error.value = null;
    final future = () async {
      try {
        final repository = Get.find<OrderRepository>();
        List<RemoteOrder> orders;
        int activeCount;
        int historyCount;
        bool historyExcludesCancelled = false;
        if (type == 2) {
          orders = (await repository.fetchPackages(keyWord: keyword))
              .where((order) => !order.isCancelled)
              .toList(growable: false);
          activeCount = orders
              .where((order) => order.packageState == PackageOrderState.active)
              .length;
          historyCount = orders.length - activeCount;
        } else if (keyword.isEmpty && type == null) {
          orders = await repository.fetch();
          activeCount = repository.activeTotal;
          historyCount = repository.historyTotal;
          historyExcludesCancelled = repository.historyExcludesCancelled;
        } else {
          final pages = await Future.wait([
            repository.fetchFiltered(
              tab: 'ACTIVE',
              pageNum: 1,
              keyWord: keyword,
              orderType: type,
            ),
            repository.fetchFiltered(
              tab: 'HISTORY',
              pageNum: 1,
              keyWord: keyword,
              orderType: type,
            ),
          ]);
          orders = OrderRepository.mergeTabs(pages[0].orders, pages[1].orders);
          activeCount = pages[0].total;
          historyCount = pages[1].total;
          historyExcludesCancelled = pages[1].excludeCancelledApplied;
        }
        if (current()) {
          remote.assignAll(orders.where((order) => !order.isCancelled));
          _historyExcludesCancelled = historyExcludesCancelled;
          activeTotal.value = activeCount;
          historyTotal.value = historyCount;
          activePage = 1;
          historyPage = 1;
          _loadedAt = _now();
        }
      } catch (_) {
        if (current()) error.value = 'orders.loadFailed'.tr;
      } finally {
        if (!isClosed &&
            generation == _generation &&
            identical(session, auth.session.value)) {
          loading.value = false;
          _reloadFuture = null;
          if (error.value == null) await _loadEmptyHistory();
        }
      }
    }();
    _reloadFuture = future;
    return future;
  }

  Future<void> loadMore() async {
    if (loadingMore.value || loading.value) return;
    if (orderType.value == 2) return;
    final auth = Get.find<AuthController>();
    if (!auth.isLoggedIn) return;
    final owner = auth.session.value;
    final revision = auth.revision;
    final generation = _generation;
    final keyword = query.value.trim();
    final type = orderType.value;
    bool current() =>
        !isClosed &&
        generation == _generation &&
        revision == auth.revision &&
        identical(owner, auth.session.value);
    final historyTab = segment.value == 1;
    if (historyTab
        ? !hasMoreHistory
        : remote.where((order) => order.isUpcoming).length >=
              activeTotal.value) {
      return;
    }
    loadingMore.value = true;
    try {
      final repository = Get.find<OrderRepository>();
      final seen = remote.map((order) => order.id).toSet();
      final tab = historyTab ? 'HISTORY' : 'ACTIVE';
      do {
        final requested = (historyTab ? historyPage : activePage) + 1;
        final next = type == null
            ? await repository.fetchTab(
                tab: tab,
                pageNum: requested,
                keyWord: keyword,
              )
            : await repository.fetchFiltered(
                tab: tab,
                pageNum: requested,
                keyWord: keyword,
                orderType: type,
              );
        if (!current()) return;
        final added = next.orders
            .where(
              (order) =>
                  (historyTab ? _isVisibleHistory(order) : order.isUpcoming) &&
                  seen.add(order.id),
            )
            .toList(growable: false);
        remote.addAll(added);
        if (!historyTab) {
          activePage = next.pageNum;
          activeTotal.value = next.total;
          break;
        }
        // Count server pages, including pages that contained only cancellations.
        historyPage = next.pageNum < requested ? requested : next.pageNum;
        _historyExcludesCancelled = next.excludeCancelledApplied;
        historyTotal.value = next.total;
        if (added.isNotEmpty) break;
      } while (hasMoreHistory && segment.value == 1);
    } catch (_) {
      if (current()) error.value = 'orders.loadFailed'.tr;
    } finally {
      if (current()) loadingMore.value = false;
    }
  }

  Future<void> removeDraft(String id) async {
    await Get.find<BookingStore>().remove(id);
    drafts.assignAll(Get.find<BookingStore>().read());
  }
}

Future<void> refreshOrders({bool syncAddress = true}) async {
  final tasks = <Future<void>>[];
  if (Get.isRegistered<OrdersController>()) {
    tasks.add(Get.find<OrdersController>().reload());
  }
  if (syncAddress && Get.isRegistered<AddressBook>()) {
    tasks.add(Get.find<AddressBook>().syncRemote());
  }
  if (Get.isRegistered<HomeController>()) {
    Get.find<HomeController>().reloadDrafts();
  }
  await Future.wait(tasks);
}

class OrdersPage extends GetView<OrdersController> {
  const OrdersPage({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = Get.find<AuthController>();
    return ColoredBox(
      color: AppColors.canvas,
      child: SafeArea(
        bottom: false,
        child: Obx(() {
          final session = auth.session.value;
          final username = session?.username?.trim() ?? '';
          final bannerName =
              username.isNotEmpty &&
                  !username.contains('@') &&
                  !RegExp(r'^\+?[\d\s-]+$').hasMatch(username)
              ? username
              : 'account.bannerName'.tr;
          // Service bookings and packages are both orders. One list, split
          // only by whether the order is still open.
          final visible = controller.remote
              .where((order) => !order.isCancelled)
              .toList(growable: false);
          final active = visible
              .where((order) => order.isUpcoming)
              .toList(growable: false);
          final history = visible
              .where((order) => !order.isUpcoming)
              .toList(growable: false);
          final orders = controller.segment.value == 0 ? active : history;
          final canLoadMore = controller.segment.value == 0
              ? controller.activeTotal.value > active.length
              : controller.hasMoreHistory;
          int tabCount(int total, int visible) =>
              total > visible ? total : visible;
          return RefreshIndicator(
            onRefresh: controller.reload,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 28),
              children: [
                AccountBanner(
                  name: bannerName,
                  details: ['account.bannerDescription'.tr],
                ),
                const SizedBox(height: 22),
                Text(
                  'orders.myOrders'.tr,
                  style: AppText.screen.copyWith(fontSize: 26),
                ),
                const SizedBox(height: 6),
                Text('orders.bookingsSubtitle'.tr, style: AppText.body),
                const SizedBox(height: 16),
                if (!auth.isLoggedIn)
                  HourxButton(label: 'orders.signIn'.tr, onPressed: ensureLogin)
                else ...[
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: const Color(0xFFEFECE6),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: _StatusTab(
                                label: 'orders.active'.tr,
                                count: tabCount(
                                  controller.activeTotal.value,
                                  active.length,
                                ),
                                selected: controller.segment.value == 0,
                                onTap: () => controller.selectSegment(0),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: _StatusTab(
                                label: 'orders.history'.tr,
                                count: controller.historyCount,
                                selected: controller.segment.value == 1,
                                onTap: () => controller.selectSegment(1),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: controller.searchController,
                    onChanged: (value) => controller.query.value = value,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => controller.searchNow(),
                    decoration: InputDecoration(
                      hintText: 'orders.search'.tr,
                      prefixIcon: const Icon(
                        Icons.search,
                        size: 20,
                        color: AppColors.mist,
                      ),
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsetsDirectional.only(end: 12),
                      hintStyle: AppText.body.copyWith(fontSize: 13),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: AppColors.line),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: AppColors.line),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (controller.loading.value && orders.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 28),
                      child: Center(
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  if (controller.error.value != null)
                    Text(
                      controller.error.value!,
                      style: AppText.body.copyWith(color: AppColors.danger),
                    ),
                  if (!controller.loading.value &&
                      !controller.loadingMore.value &&
                      !canLoadMore &&
                      orders.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 28,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.line),
                      ),
                      child: Text(
                        'orders.none'.tr,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Color(0x800F172A),
                          fontSize: 13,
                        ),
                      ),
                    ),
                  for (final order in orders) _OrderCard(order: order),
                  if (canLoadMore)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: OutlinedButton(
                        onPressed: controller.loadingMore.value
                            ? null
                            : controller.loadMore,
                        child: Text(
                          controller.loadingMore.value
                              ? 'orders.loadingMore'.tr
                              : 'orders.loadMore'.tr,
                        ),
                      ),
                    ),
                ],
              ],
            ),
          );
        }),
      ),
    );
  }
}

List<Widget> _orderActions(
  BuildContext context,
  RemoteOrder order, {
  bool includeDetails = false,
  bool includePackageVisit = true,
  bool? allowReschedule,
  VoidCallback? onChanged,
  ValueChanged<RescheduledAppointment>? onRescheduled,
  VoidCallback? onViewRescheduled,
}) {
  Future<void> run(FutureOr<void> Function() action) async {
    await action();
    onChanged?.call();
  }

  return <Widget>[
    if (includeDetails)
      _OrderButton(
        'bookings.view'.tr,
        filled: false,
        onTap: () => Get.toNamed(AppRoutes.bookingDetail, arguments: order),
      ),
    if (order.canContinue)
      _OrderButton(
        order.isFree ? 'confirm.title'.tr : 'orders.continue'.tr,
        filled: true,
        onTap: () => run(() => _continue(context, order)),
      ),
    if (includePackageVisit && order.canBookVisit)
      SchedulePackageVisitButton(order: order, onChanged: onChanged),
    if (order.canManage &&
        ((allowReschedule ?? order.canReschedule) || _canCancelService(order)))
      _OrderButton(
        'orders.manage'.tr,
        filled: true,
        onTap: () => _manage(
          context,
          order,
          allowReschedule: allowReschedule,
          onRefundChanged: onChanged,
          onRescheduled: onRescheduled,
          onViewRescheduled: onViewRescheduled,
        ),
      ),
    if (order.canReview)
      _OrderButton(
        'orders.shareFeedback'.tr,
        filled: false,
        onTap: () => run(() => showOrderReview(context, order)),
      ),
    if (order.canRebook)
      _OrderButton(
        'orders.rebook'.tr,
        filled: true,
        onTap: () => run(() async {
          await Get.toNamed(
            order.isPackage ? AppRoutes.package : AppRoutes.service,
            arguments: order.isPackage ? order.packageId : order.spuId,
          );
        }),
      ),
  ];
}

class OrderActionBar extends StatelessWidget {
  const OrderActionBar({
    super.key,
    required this.order,
    this.onChanged,
    this.includePackageVisit = true,
    this.allowReschedule,
    this.onRescheduled,
    this.onViewRescheduled,
  });
  final RemoteOrder order;
  final VoidCallback? onChanged;
  final bool includePackageVisit;
  final bool? allowReschedule;
  final ValueChanged<RescheduledAppointment>? onRescheduled;
  final VoidCallback? onViewRescheduled;
  @override
  Widget build(BuildContext context) => _OrderActionsLayout(
    _orderActions(
      context,
      order,
      includePackageVisit: includePackageVisit,
      allowReschedule: allowReschedule,
      onChanged: onChanged,
      onRescheduled: onRescheduled,
      onViewRescheduled: onViewRescheduled,
    ),
  );
}

class SchedulePackageVisitButton extends StatelessWidget {
  const SchedulePackageVisitButton({
    super.key,
    required this.order,
    this.visitNumber,
    this.onChanged,
  });

  final RemoteOrder order;
  final int? visitNumber;
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) => _OrderButton(
    visitNumber == null
        ? 'orders.bookNextVisit'.tr
        : 'fulfillment.scheduleVisit'.trParams({'count': '$visitNumber'}),
    filled: true,
    onTap: () async {
      await _visit(order, expectedVisit: visitNumber);
      onChanged?.call();
    },
  );
}

class _OrderActionsLayout extends StatelessWidget {
  const _OrderActionsLayout(this.actions);
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    if (actions.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final stack =
            actions.length == 1 ||
            constraints.maxWidth < 240 ||
            MediaQuery.textScalerOf(context).scale(12) >= 18;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            for (int i = 0; i < actions.length; i += stack ? 1 : 2)
              if (stack || i + 1 == actions.length)
                actions[i]
              else
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: actions[i]),
                      const SizedBox(width: 8),
                      Expanded(child: actions[i + 1]),
                    ],
                  ),
                ),
          ],
        );
      },
    );
  }
}

String packageServiceTimes(PackageServiceLine line) {
  final parts = <String>[];
  void add(String key, int? count) {
    if (count == null) return;
    parts.add(key.trParams({'count': '$count'}));
  }

  add('orders.visitTotal', line.total);
  add('orders.visitCompleted', line.completed);
  if ((line.cancelled ?? 0) > 0) add('orders.visitCancelled', line.cancelled);
  add('orders.visitInProgress', line.inProgress);
  add('orders.visitRemaining', line.remaining);
  return parts.join(' · ');
}

String? packageCancellationLabel(RemoteOrder order) {
  final count = order.packageVisitCancelled;
  if (count == null || count <= 0) return null;
  final key = order.visitNumber == null && order.packageServices.length != 1
      ? 'orders.packageServiceCancellations'
      : 'orders.packageVisitCancellations';
  return key.trParams({'count': '$count'});
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({required this.order});

  final RemoteOrder order;

  @override
  Widget build(BuildContext context) {
    final badge =
        order.showsPackageProgress &&
            order.packageState == PackageOrderState.expired
        ? (const Color(0xFFF3E9DE), const Color(0xFF8A5A28))
        : _badgeColors(order.progressStatusCode);
    final visitTotal = order.packageVisitTotal;
    final visitCompleted = order.packageVisitCompleted;
    final visitRemaining = order.packageVisitRemaining;
    final cancellations = packageCancellationLabel(order);
    final expiryDate = formatDubaiDay(order.validUntil);
    final actions = _orderActions(context, order, includeDetails: true);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: AppColors.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Get.toNamed(AppRoutes.bookingDetail, arguments: order),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${'receipt.reference'.tr} ${order.id}',
                        style: AppText.label.copyWith(fontSize: 11),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 140),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: badge.$1,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          order.displayStatus,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: badge.$2,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox(
                        width: 68,
                        height: 76,
                        child: order.imageUrl == null
                            ? const _OrderImagePlaceholder()
                            : Image.network(
                                order.imageUrl!,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) =>
                                    const _OrderImagePlaceholder(),
                              ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            order.title,
                            style: AppText.label.copyWith(
                              fontSize: 14,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            order.isPackage
                                ? 'orders.packageKind'.tr
                                : 'orders.regularKind'.tr,
                            style: AppText.body.copyWith(fontSize: 10),
                          ),
                          if (order.isPackage &&
                              order.packageServices.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              order.packageServices
                                  .map((service) => service.name)
                                  .where((name) => name.isNotEmpty)
                                  .join(' · '),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.body.copyWith(fontSize: 11),
                            ),
                          ],
                          if (order.isPackage &&
                              visitTotal != null &&
                              visitTotal > 0 &&
                              visitCompleted != null) ...[
                            const SizedBox(height: 9),
                            if (cancellations == null) ...[
                              LinearProgressIndicator(
                                value: (visitCompleted / visitTotal).clamp(
                                  0,
                                  1,
                                ),
                                minHeight: 5,
                                borderRadius: BorderRadius.circular(3),
                                backgroundColor: AppColors.line,
                                color: AppColors.mint,
                              ),
                              const SizedBox(height: 5),
                            ],
                            Text(
                              'orders.packageProgress'.trParams({
                                'done': '$visitCompleted',
                                'total': '$visitTotal',
                              }),
                              style: AppText.body.copyWith(fontSize: 11),
                            ),
                          ],
                          if (order.isPackage && cancellations != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              cancellations,
                              style: AppText.body.copyWith(fontSize: 11),
                            ),
                          ],
                          if (order.canBookVisit &&
                              visitRemaining != null &&
                              visitRemaining > 0) ...[
                            const SizedBox(height: 4),
                            Text(
                              visitRemaining == 1
                                  ? 'orders.packageRemainingOne'.tr
                                  : 'orders.packageRemainingMany'.trParams({
                                      'count': '$visitRemaining',
                                    }),
                              style: AppText.body.copyWith(fontSize: 11),
                            ),
                          ],
                          if (order.packageWaitingForPreviousVisit) ...[
                            const SizedBox(height: 4),
                            Text(
                              'orders.finishCurrentVisit'.tr,
                              style: AppText.body.copyWith(fontSize: 11),
                            ),
                          ],
                          if (order.isPackage && expiryDate != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              'orders.packageLastServiceDay'.trParams({
                                'date': expiryDate,
                              }),
                              style: AppText.body.copyWith(fontSize: 11),
                            ),
                          ],
                          if (order.when.isNotEmpty) ...[
                            const SizedBox(height: 5),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(
                                  Icons.schedule,
                                  size: 13,
                                  color: AppColors.mist,
                                ),
                                const SizedBox(width: 4),
                                Expanded(
                                  child: Text(
                                    order.when,
                                    style: AppText.body.copyWith(fontSize: 11),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          if (order.amount.isNotEmpty) ...[
                            const SizedBox(height: 7),
                            if (order.isFree)
                              ZeroPriceLabel(
                                original: order.originalTotal,
                                style: AppText.label.copyWith(fontSize: 15),
                              )
                            else
                              Text(
                                order.amount,
                                style: AppText.label.copyWith(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                          ],
                          if (order.addOns.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              order.addOns.join(' · '),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.body.copyWith(
                                fontSize: 11,
                                color: AppColors.mintInk,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                if (order.canAddExtras) ...[
                  const SizedBox(height: 14),
                  OrderExtrasCta(
                    order: order,
                    onChanged: () => refreshOrders(syncAddress: false),
                  ),
                ],
                const SizedBox(height: 14),
                _OrderActionsLayout(actions),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OrderImagePlaceholder extends StatelessWidget {
  const _OrderImagePlaceholder();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: AppColors.canvas,
      child: Center(
        child: Icon(
          Icons.home_repair_service_outlined,
          color: AppColors.mist,
          size: 26,
        ),
      ),
    );
  }
}

(Color, Color) _badgeColors(int? code) {
  return switch (code) {
    1 => (const Color(0xFFE7F3FF), const Color(0xFF237ABA)),
    2 || 5 => (AppColors.mintSoft, AppColors.mint),
    0 || 4 => (const Color(0xFFFFF4D6), const Color(0xFFA85B00)),
    3 || 6 => (const Color(0xFFFFECEF), const Color(0xFFD35C6F)),
    _ => (AppColors.canvas, AppColors.mist),
  };
}

class _StatusTab extends StatelessWidget {
  const _StatusTab({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int? count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.ink : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    color: selected ? Colors.white : AppColors.mist,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ),
              if (count != null) ...[
                const SizedBox(width: 7),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? const Color(0x22FFFFFF)
                        : const Color(0xFFEDF1F5),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '$count',
                    style: TextStyle(
                      color: selected ? Colors.white : AppColors.mist,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _OrderButton extends StatefulWidget {
  const _OrderButton(this.label, {required this.filled, required this.onTap});

  final String label;
  final bool filled;
  final FutureOr<void> Function() onTap;

  @override
  State<_OrderButton> createState() => _OrderButtonState();
}

class _OrderButtonState extends State<_OrderButton> {
  var _busy = false;

  Future<void> _activate() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.onTap();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: !_busy,
      label: widget.label,
      onTap: _busy ? null : _activate,
      excludeSemantics: true,
      child: Material(
        color: widget.filled ? AppColors.mint : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(
            color: widget.filled
                ? AppColors.mint
                : AppColors.ink.withValues(alpha: 0.6),
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: _busy ? null : _activate,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
            child: _busy
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: widget.filled ? Colors.white : AppColors.ink,
                    ),
                  )
                : Text(
                    widget.label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: widget.filled ? Colors.white : AppColors.ink,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

Future<void> _continue(BuildContext context, RemoteOrder order) async {
  final auth = Get.find<AuthController>();
  final owner = auth.session.value;
  final revision = auth.revision;
  bool current() =>
      auth.isLoggedIn &&
      revision == auth.revision &&
      identical(owner, auth.session.value);
  if (!current()) return;
  try {
    final repository = Get.find<OrderRepository>();
    final raw = await repository.detail(order.id);
    if (!current()) return;
    final reference = raw['orderNo']?.toString().trim();
    if (reference != null && reference.isNotEmpty && reference != order.id) {
      throw ApiException('summary.quoteFailed'.tr);
    }
    final receipt = OrderReceipt.fromMap(raw, order);
    if (!receipt.order.canContinue) {
      showToast(receipt.order.displayStatus);
      await refreshOrders();
      return;
    }
    if (receipt.amounts.total == null ||
        (!receipt.order.isPackage && receipt.order.spuId.isEmpty)) {
      throw ApiException('summary.quoteFailed'.tr);
    }
    var orderId = receipt.order.orderId;
    if (orderId.isEmpty) {
      orderId = await repository.lookupOrderId(order.id) ?? '';
    }
    if (!current()) return;
    if (orderId.isEmpty) throw ApiException('pay.missing'.tr);
    final tabby = receipt.amounts.total == 0
        ? null
        : TabbyCheckout.forOrder(orderId);
    if (tabby != null) {
      final availability = await tabby.availability();
      if (!current() || !context.mounted) return;
      if (availability.active) {
        await recoverTabbyPayment(
          context,
          tabby,
          availability: availability,
          reviewedAmount: receipt.amounts.total,
        );
        if (current()) await refreshOrders();
        return;
      }
    }
    final packageData = receipt.order.isPackage
        ? packageOrderBookingData(
            order: receipt.order,
            detail: raw,
            orderId: orderId,
          )
        : null;
    if (receipt.order.isPackage && packageData == null) {
      throw ApiException('pkg.unavailable'.tr);
    }
    final packageServices =
        packageData?['packageServices'] as List<Map<String, dynamic>>?;
    final appointment = savedOrderAppointment(raw);
    final scheduled = receipt.order.scheduledAt?.toUtc().add(
      const Duration(hours: 4),
    );
    final range = raw['timeRange'];
    await Get.toNamed(
      AppRoutes.confirm,
      arguments: CheckoutDraft(
        mode: 'pay',
        title: receipt.order.title,
        spuId: packageServices == null
            ? receipt.order.spuId
            : '${packageServices.first['spuId']}',
        imageUrl: receipt.order.imageUrl,
        skuDetail: packageData ?? const {},
        orderId: orderId,
        subtotal: receipt.amounts.subtotal,
        tax: receipt.amounts.tax,
        total: receipt.amounts.total,
        originalSubtotal: num.tryParse('${raw['originalAmountWithoutTax']}'),
        originalTotal: num.tryParse('${raw['originalAmountWithTax']}'),
        serviceDay:
            appointment?.day ??
            (scheduled == null
                ? null
                : DateTime(scheduled.year, scheduled.month, scheduled.day)),
        timeRange: range is num ? range.toInt() : int.tryParse('$range'),
        timeLabel: appointment?.label,
        addressId: raw['addressId']?.toString(),
        selections: [
          for (final option in receipt.options)
            CheckoutSelection(label: 'receipt.options'.tr, value: option),
          for (final extra in receipt.addOns)
            CheckoutSelection(label: 'receipt.extras'.tr, value: extra),
        ],
      ),
    );
    if (current()) await refreshOrders();
  } on ApiException catch (error) {
    if (current()) showToast(error.message);
  }
}

Future<void> _visit(RemoteOrder order, {int? expectedVisit}) async {
  final auth = Get.find<AuthController>();
  final owner = auth.session.value;
  final revision = auth.revision;
  bool current() =>
      auth.isLoggedIn &&
      revision == auth.revision &&
      identical(owner, auth.session.value);
  if (!current()) return;
  try {
    await schedulePackageVisit(order, expectedVisit: expectedVisit);
    if (current()) await refreshOrders(syncAddress: false);
  } on ApiException catch (error) {
    if (current()) showToast(error.message);
  }
}

bool _canCancelService(RemoteOrder order) =>
    !order.isPackage &&
    order.statusCode == 1 &&
    !const {1, 2, 3}.contains(order.supplierServiceStatus);

Future<void> _manage(
  BuildContext context,
  RemoteOrder order, {
  bool? allowReschedule,
  VoidCallback? onRefundChanged,
  ValueChanged<RescheduledAppointment>? onRescheduled,
  VoidCallback? onViewRescheduled,
}) async {
  final canChangeTime = allowReschedule ?? order.canReschedule;
  final action = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (context) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('orders.manage'.tr, style: AppText.title),
            const SizedBox(height: 8),
            if (canChangeTime)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.edit_calendar_outlined),
                title: Text('bookings.reschedule'.tr),
                onTap: () => Navigator.pop(context, 'time'),
              ),
            if (_canCancelService(order))
              ListTile(
                contentPadding: EdgeInsets.zero,
                iconColor: AppColors.danger,
                textColor: AppColors.danger,
                leading: const Icon(Icons.cancel_outlined),
                title: Text('orders.cancelBooking'.tr),
                onTap: () => Navigator.pop(context, 'refund'),
              ),
          ],
        ),
      ),
    ),
  );
  if (!context.mounted || action == null) return;
  if (action == 'time') {
    await rescheduleOrder(
      context,
      order,
      onRescheduled: onRescheduled,
      onViewRescheduled: onViewRescheduled,
    );
  } else {
    await _refund(context, order);
    if (context.mounted) onRefundChanged?.call();
  }
}

class RescheduledAppointment {
  const RescheduledAppointment({
    required this.day,
    required this.label,
    required this.range,
    this.fulfillmentNo,
  });

  final DateTime day;
  final String label;
  final int range;
  final String? fulfillmentNo;

  String dateLabel(BuildContext context) =>
      MaterialLocalizations.of(context).formatFullDate(day);

  String when(BuildContext context) =>
      '${dateLabel(context)} · $label · ${'flow.dubaiTime'.tr}';

  bool matches({
    String? scheduledDay,
    int? scheduledRange,
    String? appointment,
  }) {
    if (scheduledDay != _stamp(day)) return false;
    if (scheduledRange != null) return scheduledRange == range;
    final expected = bookingStartMinutes(label, allowPrefix: true);
    return expected != null &&
        expected == bookingStartMinutes(appointment ?? '', allowPrefix: true);
  }
}

typedef _RescheduleSelection = ({DateTime day, String label, int range});

Future<void> rescheduleOrder(
  BuildContext context,
  RemoteOrder order, {
  OrderFulfillment? visit,
  DateTime Function() now = DateTime.now,
  ValueChanged<RescheduledAppointment>? onRescheduled,
  VoidCallback? onViewRescheduled,
}) async {
  final auth = Get.find<AuthController>();
  final owner = auth.session.value;
  final revision = auth.revision;
  final origin = ModalRoute.of(context);
  // The route stays mounted if a refreshed list replaces the card that opened this editor.
  final routeContext = origin?.subtreeContext ?? context;
  bool current() =>
      routeContext.mounted &&
      auth.isLoggedIn &&
      revision == auth.revision &&
      identical(owner, auth.session.value);
  if (owner == null ||
      !current() ||
      origin?.isCurrent != true ||
      (order.isPackage ? visit == null : !order.canReschedule)) {
    return;
  }
  if (visit?.rescheduleBlockReason(now: now()) case final reason?) {
    showToast(reason);
    return;
  }
  if (!routeContext.mounted) return;
  final result = await showModalBottomSheet<RescheduledAppointment>(
    context: routeContext,
    isScrollControlled: true,
    useSafeArea: true,
    enableDrag: false,
    builder: (context) => _RescheduleSheet(
      order: order,
      now: now,
      spuId: visit?.spuId,
      needsLaterVisitLead:
          order.isPackage && visit?.requiresLaterVisitLead == true,
      fulfillmentNo: visit == null || visit.reference.trim().isEmpty
          ? null
          : visit.reference.trim(),
      currentAppointment: visit?.when ?? order.when,
      currentDay: visit == null ? order.scheduledDay : visit.scheduledDay,
      currentRange: visit == null ? order.scheduledRange : visit.scheduledRange,
      isCurrent: current,
      onSubmit: (selection) async {
        final repository = Get.find<OrderRepository>();
        final serviceDay = _stamp(selection.day);
        if (visit != null) {
          if (visit.rescheduleBlockReason(now: now()) case final reason?) {
            throw ApiException(reason);
          }
          await repository.rescheduleVisit(
            fulfillmentNo: visit.reference,
            serviceDate: serviceDay,
            timeRange: selection.range,
            session: owner,
            revision: revision,
          );
          return RescheduledAppointment(
            day: selection.day,
            label: selection.label,
            range: selection.range,
            fulfillmentNo: visit.reference,
          );
        }
        final response = await repository.reschedule(
          orderNo: order.id,
          serviceTime: serviceDay,
          timeRange: selection.range,
          session: owner,
          revision: revision,
        );
        final date = response['serviceTime']?.toString().trim() ?? '';
        final parsed = DateTime.tryParse(date);
        final label = response['timeRangeLabel']?.toString().trim();
        return RescheduledAppointment(
          day: parsed != null && date == _stamp(parsed)
              ? parsed
              : selection.day,
          label: label != null && label.isNotEmpty ? label : selection.label,
          range: int.tryParse('${response['timeRange']}') ?? selection.range,
        );
      },
    ),
  );
  if (result == null ||
      !routeContext.mounted ||
      !current() ||
      origin?.isCurrent != true) {
    return;
  }
  onRescheduled?.call(result);
  unawaited(refreshOrders(syncAddress: false));
  final view = await showDialog<bool>(
    context: routeContext,
    builder: (context) => AlertDialog(
      key: const ValueKey('reschedule-success'),
      scrollable: true,
      icon: const Icon(Icons.check_circle, color: AppColors.success, size: 44),
      title: Text('orders.rescheduled'.tr),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            'orders.newAppointment'.tr,
            style: AppText.body,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            result.when(context),
            key: const ValueKey('reschedule-success-appointment'),
            style: AppText.label,
            textAlign: TextAlign.center,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(MaterialLocalizations.of(context).closeButtonLabel),
        ),
        FilledButton(
          key: const ValueKey('reschedule-view-updated'),
          onPressed: () => Navigator.pop(context, true),
          child: Text(
            'orders.viewUpdatedBooking'.tr,
            textAlign: TextAlign.center,
          ),
        ),
      ],
    ),
  );
  if (view != true || !current() || origin?.isCurrent != true) return;
  if (onViewRescheduled != null) {
    if (context.mounted) onViewRescheduled();
  } else {
    await Get.toNamed(
      AppRoutes.bookingDetail,
      arguments: OrderDetailTarget(
        order: order,
        fulfillmentNo: result.fulfillmentNo,
        rescheduledAppointment: result,
      ),
    );
  }
}

class _RescheduleSheet extends StatefulWidget {
  const _RescheduleSheet({
    required this.order,
    required this.now,
    required this.currentAppointment,
    required this.isCurrent,
    required this.onSubmit,
    this.currentDay,
    this.currentRange,
    this.spuId,
    this.needsLaterVisitLead = false,
    this.fulfillmentNo,
  });

  final RemoteOrder order;
  final DateTime Function() now;
  final String currentAppointment;
  final String? currentDay;
  final int? currentRange;
  final String? spuId;
  final bool needsLaterVisitLead;
  final String? fulfillmentNo;
  final bool Function() isCurrent;
  final Future<RescheduledAppointment> Function(_RescheduleSelection) onSubmit;

  @override
  State<_RescheduleSheet> createState() => _RescheduleSheetState();
}

class _RescheduleSheetState extends State<_RescheduleSheet>
    with WidgetsBindingObserver {
  static const _dateCount = 14;
  double get _dateExtent =>
      MediaQuery.textScalerOf(context).scale(42).clamp(42.0, 100.0).toDouble() +
      20;
  final _dateScroll = ScrollController();
  late DateTime _firstDay;
  Timer? _cutoffTimer;
  DateTime? _rejectedThrough;
  late final DateTime? _lastServiceDay;
  late DateTime _day;

  DateTime get _quickDateHorizon =>
      _firstDay.add(const Duration(days: _dateCount - 1));
  DateTime get _lastCalendarDay => _lastServiceDay ?? _quickDateHorizon;
  bool get _hasDateRange => !_lastCalendarDay.isBefore(_firstDay);

  int get _visibleDateCount {
    final days = _lastCalendarDay.difference(_firstDay).inDays + 1;
    return days.clamp(0, _dateCount);
  }

  var _slots = <({String label, int range})>[];
  ({String label, int range})? _selection;
  var _loading = true;
  var _failed = false;
  DateTime? _searchedThrough;
  var _request = 0;
  var _submitting = false;
  String? _submitError;

  bool _sameAppointment(int range, String label, DateTime day) {
    if (_stamp(day) != widget.currentDay) return false;
    if (range == widget.currentRange) return true;
    final start = bookingStartMinutes(
      widget.currentAppointment,
      allowPrefix: true,
    );
    return start != null && start == bookingStartMinutes(label);
  }

  bool get _laterVisit =>
      widget.needsLaterVisitLead || _rejectedThrough != null;

  DateTime _earliestDay() {
    final day = firstPackageBookingDay(
      laterVisit: _laterVisit,
      now: widget.now(),
    );
    return DateTime.utc(day.year, day.month, day.day);
  }

  void _watchCutoff() {
    _cutoffTimer?.cancel();
    if (_slots.isEmpty) return;
    final deadline = packageSlotDeadline(
      _day,
      _slots.first.label,
      laterVisit: _laterVisit,
    )!;
    // Equality is allowed. Arm one timer just past the earliest slot's cutoff.
    _cutoffTimer = Timer(
      deadline.difference(widget.now()) + const Duration(milliseconds: 1),
      _refreshLeadTime,
    );
  }

  void _refreshLeadTime() {
    if (!mounted || _loading || _submitting || !widget.isCurrent()) {
      return;
    }
    final first = _earliestDay();
    final now = widget.now();
    final remaining = _slots
        .where(
          (slot) => meetsPackageLeadTime(
            _day,
            slot.label,
            laterVisit: _laterVisit,
            now: now,
          ),
        )
        .toList();
    if (first.isAfter(_firstDay) || remaining.length != _slots.length) {
      setState(() {
        if (first.isAfter(_firstDay)) _firstDay = first;
        if (_day.isBefore(_firstDay)) _day = _firstDay;
        _slots = remaining;
        if (!_slots.contains(_selection)) _selection = null;
      });
      if (_slots.isEmpty && _hasDateRange) {
        unawaited(_load(suggest: false));
        return;
      }
    }
    _watchCutoff();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshLeadTime();
  }

  void _selectSlot(({String label, int range}) slot) {
    if (!widget.isCurrent() || _submitting) return;
    _refreshLeadTime();
    if (!_slots.contains(slot)) return;
    setState(() {
      _selection = slot;
      _submitError = null;
    });
  }

  Future<void> _submit() async {
    final slot = _selection;
    final route = ModalRoute.of(context);
    if (slot == null ||
        _submitting ||
        _sameAppointment(slot.range, slot.label, _day) ||
        !widget.isCurrent() ||
        route?.isCurrent != true) {
      return;
    }
    // An open sheet can outlive the lead-time cutoff. Refresh the proposed
    // appointment and require another confirmation instead of submitting it.
    _refreshLeadTime();
    if (slot != _selection) return;
    _cutoffTimer?.cancel();
    setState(() {
      _submitting = true;
      _submitError = null;
    });
    try {
      final result = await widget.onSubmit((
        day: _day,
        range: slot.range,
        label: slot.label,
      ));
      if (!mounted || route?.isCurrent != true) return;
      Navigator.of(context).pop(widget.isCurrent() ? result : null);
    } catch (error) {
      if (!mounted || route?.isCurrent != true) return;
      if (!widget.isCurrent()) {
        Navigator.of(context).pop();
        return;
      }
      // The server may cross the cutoff while the request is in flight.
      // Older APIs return the localized business message without a code.
      if (widget.order.isPackage &&
          error is ApiException &&
          (error.code == 'PACKAGE_LATER_VISIT_LEAD_TIME' ||
              error.message.contains('at least 21 hours after the request') ||
              error.message.contains('至少21小时之后'))) {
        _rejectedThrough = packageSlotDeadline(
          _day,
          slot.label,
          laterVisit: true,
        );
        await _load(suggest: false);
        return;
      }
      setState(
        () => _submitError =
            error is ApiException && error.message.trim().isNotEmpty
            ? error.message
            : 'orders.rescheduleFailed'.tr,
      );
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
        if (route?.isCurrent == true) _refreshLeadTime();
      }
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _firstDay = _earliestDay();
    final expiry = widget.order.isPackage ? widget.order.validUntil : null;
    if (expiry == null) {
      _lastServiceDay = null;
    } else {
      final last = dubaiToday(expiry);
      _lastServiceDay = DateTime.utc(last.year, last.month, last.day);
    }
    _day = _firstDay;
    if (_hasDateRange) {
      unawaited(_load());
    } else {
      _loading = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cutoffTimer?.cancel();
    _dateScroll.dispose();
    super.dispose();
  }

  Future<void> _pickCalendarDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: _firstDay,
      currentDate: dubaiToday(widget.now()),
      lastDate: _lastCalendarDay,
      initialEntryMode: DatePickerEntryMode.calendarOnly,
    );
    if (!mounted || picked == null) return;
    final day = DateTime.utc(picked.year, picked.month, picked.day);
    _revealDate(day);
    _selectDate(day);
  }

  void _revealDate(DateTime day) {
    if (_dateScroll.hasClients) {
      final offset = day.difference(_firstDay).inDays * _dateExtent;
      _dateScroll.jumpTo(
        offset.clamp(0.0, _dateScroll.position.maxScrollExtent),
      );
    }
  }

  void _selectDate(DateTime day) {
    if (_day == day ||
        _submitting ||
        day.isBefore(_firstDay) ||
        day.isAfter(_lastCalendarDay)) {
      return;
    }
    _day = day;
    _submitError = null;
    unawaited(_load());
  }

  Future<Iterable<BookingSlot>> _availableTimes(
    String spuId,
    String visitNo,
    DateTime day,
  ) async {
    final client = Get.find<ApiClient>();
    if (widget.order.isPackage) {
      return loadBookingAvailability(
        client,
        spuIds: [spuId],
        fulfillmentNo: visitNo,
        serviceDate: _stamp(day),
      );
    }
    // Older service orders may use a non-numeric ID or a wrapped slot list.
    final data = await client.get(
      '/client/product/availableSelectTime',
      query: {
        'spuId': apiId(spuId),
        'serviceTime': _stamp(day),
        if (visitNo.isNotEmpty) 'fulfillmentNo': visitNo,
      },
    );
    if (data is List) return parseBookingSlots(data).values;
    if (data is Map) {
      for (final key in const ['records', 'list', 'rows', 'data']) {
        final rows = data[key];
        if (rows is List) return parseBookingSlots(rows).values;
      }
    }
    throw const FormatException('Invalid availability');
  }

  Future<void> _findAvailableTime(
    String spuId,
    String visitNo,
    int request,
    bool suggest,
  ) async {
    final start = _day;
    for (var offset = 0; offset <= nextDateSearchDays; offset++) {
      final day = start.add(Duration(days: offset));
      if (day.isAfter(_lastCalendarDay)) break;
      final available = await _availableTimes(spuId, visitNo, day);
      if (!mounted || request != _request || !widget.isCurrent()) return;
      final knownRanges = <int>{};
      final slots = [
        for (final slot in eligibleBookingSlots(
          available,
          day,
          laterVisit: _laterVisit,
          now: widget.now(),
        ))
          if (!_sameAppointment(slot.timeRange!, slot.label, day) &&
              (_rejectedThrough == null ||
                  packageSlotDeadline(
                    day,
                    slot.label,
                    laterVisit: true,
                  )!.isAfter(_rejectedThrough!)) &&
              (widget.order.isPackage || knownRanges.add(slot.timeRange!)))
            (label: slot.label, range: slot.timeRange!),
      ];
      if (slots.isEmpty) {
        _searchedThrough = day;
        continue;
      }
      setState(() {
        if (widget.order.isPackage && start == _firstDay) _firstDay = day;
        _day = day;
        _slots = slots;
        _selection = suggest && (widget.order.isPackage || day != start)
            ? slots.first
            : null;
      });
      _watchCutoff();
      if (day != start) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && request == _request) _revealDate(day);
        });
      }
      return;
    }
  }

  Future<void> _load({bool suggest = true}) async {
    if (!widget.isCurrent()) return;
    _cutoffTimer?.cancel();
    final request = ++_request;
    setState(() {
      final first = _earliestDay();
      if (first.isAfter(_firstDay)) _firstDay = first;
      if (_day.isBefore(_firstDay)) _day = _firstDay;
      _loading = true;
      _failed = false;
      _selection = null;
      _searchedThrough = null;
      _slots = [];
    });
    try {
      if (!_hasDateRange) return;
      final serviceId = widget.spuId?.trim();
      final spuId = serviceId != null && serviceId.isNotEmpty
          ? serviceId
          : widget.order.spuId;
      if (spuId.isEmpty) {
        throw ApiException('orders.slotsFailed'.tr);
      }
      final visitNo = widget.fulfillmentNo?.trim() ?? '';
      await _findAvailableTime(spuId, visitNo, request, suggest);
    } catch (_) {
      if (mounted && request == _request) setState(() => _failed = true);
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final localizations = MaterialLocalizations.of(context);
    final dateLabel = localizations.formatMediumDate(_day);
    final weekdayFormat = DateFormat.E(
      Localizations.localeOf(context).toString(),
    );
    final groups = <String?, List<({String label, int range})>>{};
    for (final slot in _slots) {
      groups.putIfAbsent(_slotPeriod(slot.label), () => []).add(slot);
    }
    return PopScope(
      canPop: !_submitting,
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.84,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 4, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'bookings.reschedule'.tr,
                        style: AppText.title,
                      ),
                    ),
                    IconButton(
                      tooltip: localizations.closeButtonTooltip,
                      onPressed: _submitting
                          ? null
                          : () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  key: const ValueKey('reschedule-content'),
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_lastServiceDay case final lastDay?) ...[
                        Text(
                          'orders.packageLastServiceDay'.trParams({
                            'date': _stamp(lastDay),
                          }),
                          style: AppText.label,
                        ),
                        const SizedBox(height: 8),
                      ],
                      if (widget.currentAppointment.trim().isNotEmpty) ...[
                        Text(
                          'orders.currentAppointment'.tr,
                          style: AppText.body.copyWith(fontSize: 12),
                        ),
                        Text(widget.currentAppointment, style: AppText.label),
                        const SizedBox(height: 14),
                      ],
                      if (!_hasDateRange)
                        Text(
                          'orders.packageNoRescheduleSlots'.tr,
                          style: AppText.body,
                        )
                      else ...[
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'orders.newDate'.tr,
                                    style: AppText.label,
                                  ),
                                  Text(dateLabel, style: AppText.body),
                                ],
                              ),
                            ),
                            IconButton(
                              key: const ValueKey('reschedule-calendar'),
                              tooltip: 'confirm.date'.tr,
                              onPressed: _submitting ? null : _pickCalendarDate,
                              icon: const Icon(Icons.calendar_month_outlined),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          height:
                              28 + MediaQuery.textScalerOf(context).scale(38),
                          child: ListView.builder(
                            key: const ValueKey('reschedule-date'),
                            controller: _dateScroll,
                            scrollDirection: Axis.horizontal,
                            itemCount: _visibleDateCount,
                            itemExtent: _dateExtent,
                            itemBuilder: (context, index) {
                              final day = _firstDay.add(Duration(days: index));
                              return Padding(
                                padding: const EdgeInsetsDirectional.only(
                                  end: 6,
                                ),
                                child: Tooltip(
                                  message: localizations.formatFullDate(day),
                                  child: ChoiceChip(
                                    key: ValueKey(
                                      'reschedule-day-${_stamp(day)}',
                                    ),
                                    labelPadding: EdgeInsets.zero,
                                    padding: const EdgeInsets.all(4),
                                    showCheckmark: false,
                                    selected: day == _day,
                                    side: BorderSide(
                                      color: day == _day
                                          ? AppColors.sandInk
                                          : AppColors.line,
                                    ),
                                    onSelected: _submitting
                                        ? null
                                        : (_) => _selectDate(day),
                                    label: Center(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            weekdayFormat.format(day),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: AppText.body.copyWith(
                                              fontSize: 11,
                                            ),
                                          ),
                                          Text(
                                            localizations.formatDecimal(
                                              day.day,
                                            ),
                                            style: AppText.label.copyWith(
                                              fontSize: 16,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text('orders.availableSlots'.tr, style: AppText.label),
                        Text('confirm.dubaiTime'.tr, style: AppText.body),
                        const SizedBox(height: 10),
                        if (_loading)
                          const Center(child: CircularProgressIndicator())
                        else if (_failed) ...[
                          Text('orders.slotsFailed'.tr, style: AppText.body),
                          TextButton(
                            onPressed: _submitting ? null : _load,
                            child: Text('common.retry'.tr),
                          ),
                        ] else if (_slots.isEmpty &&
                            _lastServiceDay != null &&
                            _searchedThrough == _lastServiceDay)
                          Text(
                            'orders.packageNoRescheduleSlots'.tr,
                            style: AppText.body,
                          )
                        else if (_slots.isEmpty)
                          Text(
                            _searchedThrough == null
                                ? 'orders.noSlots'.tr
                                : 'confirm.noUpcomingTimes'.trParams({
                                    'date': _stamp(_searchedThrough!),
                                  }),
                            style: AppText.body,
                          )
                        else
                          Column(
                            key: const ValueKey('reschedule-time'),
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final period in [
                                'flow.morning',
                                'flow.afternoon',
                                'flow.evening',
                                null,
                              ])
                                if (groups[period] case final slots?) ...[
                                  if (period != null)
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 4),
                                      child: Text(
                                        period.tr,
                                        style: AppText.body,
                                      ),
                                    ),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    children: [
                                      for (final slot in slots)
                                        ChoiceChip(
                                          label: Text(slot.label),
                                          selected: _selection == slot,
                                          showCheckmark: false,
                                          side: BorderSide(
                                            color: _selection == slot
                                                ? AppColors.sandInk
                                                : AppColors.line,
                                          ),
                                          onSelected: _submitting
                                              ? null
                                              : (_) => _selectSlot(slot),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                ],
                            ],
                          ),
                      ],
                    ],
                  ),
                ),
              ),
              Container(
                key: const ValueKey('reschedule-footer'),
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: AppColors.line)),
                ),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_selection case final slot?)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          '$dateLabel · ${slot.label}',
                          style: AppText.label,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    if (_submitError case final error?)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            error,
                            key: const ValueKey('reschedule-submit-error'),
                            textAlign: TextAlign.center,
                            style: AppText.body.copyWith(
                              color: AppColors.danger,
                            ),
                          ),
                        ),
                      ),
                    HourxButton(
                      label: 'orders.confirmReschedule'.tr,
                      busy: _submitting,
                      onPressed: _selection == null ? null : _submit,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String? _slotPeriod(String label) {
  final start = bookingStartMinutes(label, allowPrefix: true);
  if (start == null) return null;
  return start < 12 * 60
      ? 'flow.morning'
      : start < 18 * 60
      ? 'flow.afternoon'
      : 'flow.evening';
}

Future<void> _refund(BuildContext context, RemoteOrder order) async {
  final auth = Get.find<AuthController>();
  final owner = auth.session.value;
  final revision = auth.revision;
  bool current() =>
      auth.isLoggedIn &&
      revision == auth.revision &&
      identical(owner, auth.session.value);
  if (!current()) return;
  final repository = Get.find<OrderRepository>();
  late final List<RefundReason> reasons;
  late final CancellationQuote quote;
  try {
    quote = await repository.cancellationQuote(order.id);
    if (!current()) return;
    reasons = await repository.refundReasons();
  } on ApiException catch (error) {
    if (current()) showToast(error.message);
    return;
  }
  if (!context.mounted || reasons.isEmpty || !current()) return;
  var selected = reasons.first;
  var agreed = false;
  var remark = '';
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => Dialog(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('orders.cancelTitle'.tr, style: AppText.title),
              const SizedBox(height: 16),
              if (quote.refund) ...[
                _RefundAmountRow(
                  'orders.handlingFee'.tr,
                  formatAed(quote.handlingFee!),
                ),
                _RefundAmountRow(
                  'orders.estimatedRefund'.tr,
                  formatAed(quote.amount!),
                ),
                const SizedBox(height: 12),
              ],
              for (final reason in reasons)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    selected.code == reason.code
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                  ),
                  title: Text(reason.label),
                  onTap: () => setState(() => selected = reason),
                ),
              if (selected.remarkRequired)
                TextFormField(
                  initialValue: remark,
                  decoration: InputDecoration(labelText: 'orders.reason'.tr),
                  onChanged: (value) => setState(() => remark = value),
                ),
              if (!quote.refund) ...[
                const SizedBox(height: 8),
                Text(
                  'orders.noRefundCancel'.tr,
                  style: AppText.body.copyWith(fontSize: 13, height: 1.4),
                ),
              ],
              const SizedBox(height: 12),
              BookingPolicyConsent(
                agreed: agreed,
                onAgreed: (value) => setState(() => agreed = value),
              ),
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(
                  'orders.keepBooking'.tr,
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 8),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.danger,
                  disabledBackgroundColor: AppColors.line,
                  foregroundColor: Colors.white,
                  disabledForegroundColor: AppColors.mist,
                ),
                onPressed:
                    !agreed ||
                        (selected.remarkRequired && remark.trim().isEmpty)
                    ? null
                    : () => Navigator.pop(context, true),
                child: Text(
                  'orders.confirmCancel'.tr,
                  textAlign: TextAlign.center,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  if (ok != true || !current()) return;
  final note = remark.trim();
  try {
    if (quote.refund) {
      await repository.refund(
        orderNo: order.id,
        reason: selected.code,
        remark: note,
      );
    } else {
      await repository.cancel(
        orderNo: order.id,
        reason: [
          selected.label,
          note,
        ].where((part) => part.isNotEmpty).join(': '),
      );
    }
    if (!current()) return;
    showToast(quote.refund ? 'orders.refunded'.tr : 'orders.cancelled'.tr);
    await refreshOrders();
  } on ApiException catch (error) {
    if (current()) showToast(error.message);
  }
}

class _RefundAmountRow extends StatelessWidget {
  const _RefundAmountRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: HourxAmountRow(label: label, amount: value),
  );
}

Future<void> showOrderReview(
  BuildContext context,
  RemoteOrder order, {
  bool fromPush = false,
}) async {
  final auth = Get.find<AuthController>();
  final owner = auth.session.value;
  final revision = auth.revision;
  bool current() =>
      auth.isLoggedIn &&
      revision == auth.revision &&
      identical(owner, auth.session.value);
  if (!current()) return;
  final ok = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => OrderReviewDialog(
      orderNo: order.id,
      serviceName: fromPush ? order.title : null,
    ),
  );
  if (ok == true && current()) {
    showToast('orders.reviewed'.tr);
    await refreshOrders();
  }
}

String _stamp(DateTime day) {
  final month = day.month.toString().padLeft(2, '0');
  final date = day.day.toString().padLeft(2, '0');
  return '${day.year}-$month-$date';
}
