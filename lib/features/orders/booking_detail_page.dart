import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/ui/app_feedback.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/ui/links.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';
import 'package:hourx_app/features/booking/booking_store.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/booking/visit_flow.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/commerce/zero_price.dart';
import 'package:hourx_app/features/notifications/customer_push.dart';
import 'package:hourx_app/features/notifications/visible_booking.dart';
import 'package:hourx_app/features/orders/package_order_visit.dart';
import 'package:hourx_app/features/orders/package_visit_progress.dart';
import 'package:hourx_app/features/orders/order_repository.dart';
import 'package:hourx_app/features/orders/orders_page.dart';
import 'package:hourx_app/features/orders/order_extras_cta.dart';

enum OrderDetailFocus {
  manage,
  firstVisit,
  retryPayment,
  visitChanged,
  visit,
  refund,
  refundHelp,
}

class OrderDetailTarget {
  const OrderDetailTarget({
    required this.order,
    this.details,
    this.fulfillmentId,
    this.fulfillmentNo,
    this.focus,
    this.rescheduledAppointment,
  });

  final RemoteOrder order;
  final Map<String, dynamic>? details;
  final String? fulfillmentId;
  final String? fulfillmentNo;
  final OrderDetailFocus? focus;
  final RescheduledAppointment? rescheduledAppointment;
}

class BookingDetailPage extends StatefulWidget {
  const BookingDetailPage({super.key});

  @override
  State<BookingDetailPage> createState() => _BookingDetailPageState();
}

class _BookingDetailPageState extends State<BookingDetailPage> {
  late final String? _identity;

  @override
  void initState() {
    super.initState();
    _identity = Get.isRegistered<AuthController>()
        ? Get.find<AuthController>().sessionIdentity
        : null;
  }

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<AuthController>()) return _buildDetails(context);
    final auth = Get.find<AuthController>();
    return Obx(() {
      auth.session.value;
      if (auth.sessionIdentity != _identity) return const MissingScaffold();
      return _buildDetails(context);
    });
  }

  Widget _buildDetails(BuildContext context) {
    final args = Get.arguments;
    if (args is RemoteOrder) return _RemoteDetail(order: args);
    if (args is OrderDetailTarget) {
      return _RemoteDetail(order: args.order, target: args);
    }
    final id = args?.toString() ?? '';
    final draft = Get.find<BookingStore>()
        .read()
        .where((item) => item.id == id)
        .firstOrNull;
    if (draft == null) return const MissingScaffold();
    return Scaffold(
      backgroundColor: AppColors.paper,
      appBar: AppBar(
        backgroundColor: AppColors.paper,
        centerTitle: true,
        title: Text(
          'bookings.detail'.tr,
          style: AppText.label.copyWith(fontSize: 16),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: AppColors.successSoft,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              'flow.savedHere'.tr,
              style: AppText.label.copyWith(color: AppColors.success),
            ),
          ),
          const SizedBox(height: 12),
          Text(draft.title, style: AppText.screen.copyWith(fontSize: 26)),
          const SizedBox(height: 16),
          Text(
            'bookings.visit'.tr,
            style: AppText.label.copyWith(fontSize: 16),
          ),
          const SizedBox(height: 8),
          Text(
            '${draft.day.year}-${draft.day.month.toString().padLeft(2, '0')}-${draft.day.day.toString().padLeft(2, '0')}',
            style: AppText.body,
          ),
          Text('${draft.slot} · ${'flow.dubaiTime'.tr}', style: AppText.body),
          const SizedBox(height: 8),
          Text(
            draft.address,
            style: AppText.body.copyWith(color: AppColors.ink),
          ),
          const SizedBox(height: 18),
          Text(
            'bookings.payment'.tr,
            style: AppText.label.copyWith(fontSize: 16),
          ),
          const SizedBox(height: 8),
          Text(
            formatAed(draft.charge),
            style: AppText.screen.copyWith(fontSize: 22),
          ),
          Text('flow.savedHere'.tr, style: AppText.body),
          const SizedBox(height: 12),
          Text('bookings.policyNote'.tr, style: AppText.body),
          TextButton(
            onPressed: openBookingPolicy,
            child: Text('flow.policy'.tr),
          ),
          const SizedBox(height: 8),
          Text(
            'bookings.manage'.tr,
            style: AppText.label.copyWith(fontSize: 16),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: () {
              final catalog = Get.find<CatalogRepository>();
              final service = catalog.serviceById(draft.serviceId);
              final packageItem = catalog.packageById(draft.serviceId);
              final flow = Get.find<VisitFlow>();
              if (service != null) {
                flow.beginService(service);
              } else if (packageItem != null) {
                flow.beginPackage(packageItem);
              } else {
                return;
              }
              Get.toNamed(AppRoutes.booking);
            },
            child: Text('bookings.reschedule'.tr),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () async {
              await Get.find<BookingStore>().remove(draft.id);
              await refreshOrders();
              showToast('bookings.cancelled'.tr);
              Get.back();
            },
            child: Text(
              'bookings.cancel'.tr,
              style: AppText.label.copyWith(color: AppColors.danger),
            ),
          ),
        ],
      ),
    );
  }
}

class _RemoteDetail extends StatefulWidget {
  const _RemoteDetail({required this.order, this.target});
  final RemoteOrder order;
  final OrderDetailTarget? target;
  @override
  State<_RemoteDetail> createState() => _RemoteDetailState();
}

class _RemoteDetailState extends State<_RemoteDetail> {
  Map<String, dynamic> _raw = const {};
  final _scroll = ScrollController();
  RescheduledAppointment? _recentReschedule;
  var _rescheduleNeedsRefresh = false;
  late final AppLifecycleListener _lifecycle;
  StreamSubscription<PushOrderLink>? _pushUpdates;
  VisibleBooking? _pushView;
  var _loading = true;
  var _failed = false;
  var _request = 0;
  var _scheduling = false;
  var _cancellingVisit = false;
  var _receiptBusy = false;
  final _rescheduledVisits = <String>{};

  @override
  void initState() {
    super.initState();
    _recentReschedule = widget.target?.rescheduledAppointment;
    if (_recentReschedule?.fulfillmentNo case final reference?) {
      _rescheduledVisits.add(reference);
    }
    _rescheduleNeedsRefresh = _recentReschedule != null;
    _lifecycle = AppLifecycleListener(onResume: _refreshIfVisible);
    if (Get.isRegistered<CustomerPush>()) {
      _pushUpdates = Get.find<CustomerPush>().foregroundOrders.listen((link) {
        if (_pushView?.matches(link) == true) _refreshIfVisible();
      });
    }
    final details = widget.target?.details;
    if (details == null) {
      unawaited(_load());
    } else {
      _raw = details;
      _loading = false;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _registerPushView();
  }

  void _registerPushView() {
    _pushView?.dispose();
    _pushView = VisibleBooking.register(
      context,
      _raw.isEmpty
          ? widget.order
          : OrderReceipt.fromMap(_raw, widget.order).order,
      refresh: _refreshIfVisible,
      isDetail: true,
    );
  }

  @override
  void dispose() {
    _pushView?.dispose();
    _scroll.dispose();
    _lifecycle.dispose();
    unawaited(_pushUpdates?.cancel());
    super.dispose();
  }

  void _refreshIfVisible() {
    if (mounted &&
        !_cancellingVisit &&
        ModalRoute.of(context)?.isCurrent == true) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    if (!mounted) return;
    final auth = Get.find<AuthController>();
    final owner = auth.session.value;
    final revision = auth.revision;
    final request = ++_request;
    if (!auth.isLoggedIn) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    bool current() =>
        mounted &&
        request == _request &&
        revision == auth.revision &&
        identical(owner, auth.session.value);
    try {
      final raw = await Get.find<OrderRepository>().detail(widget.order.id);
      if (!current()) return;
      if (raw.isEmpty) throw ApiException('receipt.loadFailed'.tr);
      final reference = raw['orderNo']?.toString().trim();
      if (reference != null &&
          reference.isNotEmpty &&
          reference != widget.order.id) {
        throw ApiException('receipt.loadFailed'.tr);
      }
      setState(() {
        _raw = raw;
        final recent = _recentReschedule;
        if (_rescheduleNeedsRefresh && recent != null) {
          final receipt = OrderReceipt.fromMap(raw, widget.order);
          final visit = recent.fulfillmentNo == null
              ? null
              : receipt.fulfillments
                    .where((visit) => visit.reference == recent.fulfillmentNo)
                    .firstOrNull;
          _rescheduleNeedsRefresh = recent.fulfillmentNo != null
              ? !recent.matches(
                  scheduledDay: visit?.scheduledDay,
                  scheduledRange: visit?.scheduledRange,
                  appointment: visit?.when,
                )
              : !recent.matches(
                  scheduledDay: receipt.order.scheduledDay,
                  scheduledRange: receipt.order.scheduledRange,
                  appointment: receipt.order.when,
                );
        }
      });
      // The detail response can identify a package missing from the list row.
      _registerPushView();
    } catch (_) {
      if (current()) setState(() => _failed = true);
    } finally {
      if (current()) setState(() => _loading = false);
    }
  }

  void _recordReschedule(RescheduledAppointment result) {
    if (!mounted) return;
    setState(() {
      _recentReschedule = result;
      if (result.fulfillmentNo case final reference?) {
        _rescheduledVisits.add(reference);
      }
      _rescheduleNeedsRefresh = true;
    });
    unawaited(_load());
  }

  void _viewRescheduled() {
    if (_rescheduleNeedsRefresh && !_loading) unawaited(_load());
    if (_scroll.hasClients) {
      unawaited(
        _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        ),
      );
    }
  }

  Future<void> _openReceipt(RemoteOrder order) async {
    if (_receiptBusy) return;
    setState(() => _receiptBusy = true);
    try {
      final preview = await Get.find<OrderRepository>().previewReceiptEmail(
        orderNo: order.id,
        orderId: order.orderId,
      );
      if (!mounted) return;
      final sent = await showDialog<String>(
        context: context,
        builder: (context) => _ReceiptEmailDialog(
          preview: preview,
          orderNo: order.id,
          orderId: order.orderId,
        ),
      );
      if (!mounted || sent == null || sent.isEmpty) return;
      showToast('receipt.emailSent'.trParams({'email': sent}));
    } on ApiException catch (error) {
      if (mounted) showToast(error.message);
    } finally {
      if (mounted) setState(() => _receiptBusy = false);
    }
  }

  Future<void> _schedule(RemoteOrder order, int number) async {
    if (_loading || _failed || _scheduling || _cancellingVisit) return;
    setState(() => _scheduling = true);
    try {
      await schedulePackageVisit(
        order,
        expectedVisit: number,
        isCurrent: () => mounted && ModalRoute.of(context)?.isCurrent == true,
      );
      if (mounted) await _load();
    } on ApiException catch (error) {
      if (!mounted) return;
      showToast(error.message);
      await _load();
    } finally {
      if (mounted) setState(() => _scheduling = false);
    }
  }

  Future<void> _cancelVisit(OrderFulfillment visit, int number) async {
    if (_loading || _failed || _scheduling || _cancellingVisit) return;
    final auth = Get.find<AuthController>();
    final owner = auth.session.value;
    final revision = auth.revision;
    bool current() =>
        mounted &&
        auth.isLoggedIn &&
        revision == auth.revision &&
        identical(owner, auth.session.value);
    if (owner == null || !current()) return;
    setState(() => _cancellingVisit = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => _CancelEnRouteDialog(number: number),
      );
      if (confirmed != true || !current()) return;
      await Get.find<OrderRepository>().cancelVisit(
        fulfillmentNo: visit.reference,
        session: owner,
        revision: revision,
      );
      if (!current()) return;
      showToast('fulfillment.visitCancelled'.tr);
      await _load();
      if (current()) await refreshOrders(syncAddress: false);
    } on ApiException catch (error) {
      if (!current()) return;
      showToast(error.message);
      await _load();
    } finally {
      if (mounted) setState(() => _cancellingVisit = false);
    }
  }

  @override
  Widget build(BuildContext context) => LocaleRefresh(
    builder: (context) {
      final receipt = OrderReceipt.fromMap(_raw, widget.order);
      final order = receipt.order;
      final plan = order.isPackage ? PackageVisitPlan(receipt, _raw) : null;
      final lastPackageServiceDay = formatDubaiDay(order.validUntil);
      final nextVisit = plan?.nextVisit;
      final cancellations = packageCancellationLabel(order);
      final summaryOnly = receipt.fulfillments.isEmpty && cancellations != null;
      final target = widget.target;
      final focus = target?.focus;
      final detailLoaded = !_loading && !_failed;
      final ready = detailLoaded && !_rescheduleNeedsRefresh;
      final recentReschedule = _recentReschedule;
      final focusedVisitNo =
          recentReschedule?.fulfillmentNo ?? target?.fulfillmentNo;
      final focusedVisitId = recentReschedule?.fulfillmentNo != null
          ? null
          : target?.fulfillmentId;
      final hasPackageVisits =
          order.isPackage && receipt.fulfillments.isNotEmpty;
      final notesOutsideVisits = _notesOutsideVisits(receipt);
      final visitFromNotification = receipt.fulfillments.where((visit) {
        return (focusedVisitNo != null && visit.reference == focusedVisitNo) ||
            (focusedVisitId != null && visit.id == focusedVisitId);
      }).firstOrNull;
      final currentVisits = receipt.fulfillments.where(
        (visit) => const {
          VisitStatus.scheduled,
          VisitStatus.completed,
        }.contains(visit.state),
      );
      final ordinaryVisit = order.isPackage
          ? null
          : currentVisits.contains(visitFromNotification)
          ? visitFromNotification
          : currentVisits.length == 1
          ? currentVisits.single
          : null;
      final showCurrentService = const {1, 2}.contains(order.statusCode);
      final serviceStage = showCurrentService
          ? receipt.serviceStage ?? ordinaryVisit?.serviceStage
          : null;
      final headlineStage = order.headlineServiceStage(serviceStage);
      final serviceTimeline = _customerServiceTimeline(
        receipt.serviceStage != null
            ? receipt.serviceTimeline
            : ordinaryVisit?.timeline ?? receipt.serviceTimeline,
      );
      final canChangeTime =
          order.canReschedule &&
          serviceStage?.hasStarted != true &&
          !receipt.fulfillments.any((visit) => visit.supplierHasStarted);
      final visitChanged = focus == OrderDetailFocus.visitChanged;
      final showVisitFirst = focus == OrderDetailFocus.visit || visitChanged;
      final showActionsFirst =
          (focus == OrderDetailFocus.retryPayment && order.canContinue) ||
          (focus == OrderDetailFocus.manage && order.canManage);
      final showRefundFirst =
          focus == OrderDetailFocus.refund ||
          focus == OrderDetailFocus.refundHelp;
      final showSupportFirst =
          showVisitFirst || focus == OrderDetailFocus.refundHelp;
      final scheduleFirstVisit =
          ready &&
          focus == OrderDetailFocus.firstVisit &&
          nextVisit == 1 &&
          plan?.states[1] == null;
      // Customers should be able to book again from the bottom of the receipt.
      final followUpVisit =
          ready &&
              plan != null &&
              (plan.completed > 0 ||
                  (cancellations != null && (nextVisit ?? 0) > 1))
          ? nextVisit
          : null;
      final previousVisitOpen = ready && order.packageWaitingForPreviousVisit;
      final refund = receipt.refund;
      Future<void> rescheduleVisit(OrderFulfillment visit) async {
        await rescheduleOrder(
          context,
          order,
          visit: visit,
          onRescheduled: _recordReschedule,
          onViewRescheduled: _viewRescheduled,
        );
      }

      Widget visitCard(OrderFulfillment visit, {bool highlighted = false}) {
        final planned = plan?.numbers[visit];
        // Cancelled bookings keep their own sequence so the card can say which
        // visit was cancelled, even when that number is outside the remaining quota.
        final number = planned != null && planned > 0
            ? planned
            : (visit.sequence > 0 ? visit.sequence : null);
        return _VisitCard(
          key: ValueKey(
            visit.reference.isEmpty
                ? 'visit-${visit.sequence}'
                : visit.reference,
          ),
          includes: number == null
              ? const []
              : packageServicesOnVisit(order.packageServices, number),
          visit: visit,
          appointmentOverride:
              _rescheduleNeedsRefresh &&
                  recentReschedule?.fulfillmentNo == visit.reference
              ? recentReschedule?.when(context)
              : null,
          number: number,
          initiallyExpanded:
              highlighted ||
              (visit.state != VisitStatus.completed &&
                  visit.state != VisitStatus.cancelled),
          // A successful read can still show the old time for a changed
          // visit. Its local marker protects it without locking siblings.
          onReschedule:
              detailLoaded &&
                  !_cancellingVisit &&
                  order.statusCode == 1 &&
                  visit.showRescheduleOptions
              ? () => rescheduleVisit(visit)
              : null,
          rescheduledHere: _rescheduledVisits.contains(visit.reference),
          onCancel:
              ready &&
                  !_scheduling &&
                  !_cancellingVisit &&
                  order.isPackage &&
                  order.statusCode == 1 &&
                  visit.state == VisitStatus.scheduled &&
                  visit.reference.isNotEmpty
              ? () => _cancelVisit(visit, number ?? visit.sequence)
              : null,
        );
      }

      final support = OutlinedButton.icon(
        onPressed: () => openOrderWhatsApp(
          orderNo: order.id,
          service: visitFromNotification?.service ?? order.title,
          when: visitFromNotification?.when ?? order.when,
        ),
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.mint,
          side: const BorderSide(color: AppColors.mint),
        ),
        icon: const Icon(Icons.chat_outlined),
        label: Text(
          (showSupportFirst ? 'push.contactHourx' : 'receipt.contact').tr,
          textAlign: TextAlign.center,
        ),
      );
      final actions = Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: OrderActionBar(
          order: order,
          includePackageVisit: false,
          allowReschedule: canChangeTime,
          onChanged: () => unawaited(_load()),
          onRescheduled: _recordReschedule,
          onViewRescheduled: _viewRescheduled,
        ),
      );
      return Scaffold(
        backgroundColor: AppColors.canvas,
        bottomNavigationBar: followUpVisit == null
            ? null
            : Material(
                color: Colors.white,
                elevation: 8,
                child: SafeArea(
                  top: false,
                  minimum: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: HourxButton(
                    key: const ValueKey('package-visit-schedule'),
                    label: 'fulfillment.scheduleVisit'.trParams({
                      'count': MaterialLocalizations.of(context)
                          .formatDecimal(followUpVisit),
                    }),
                    busy: _scheduling || _cancellingVisit,
                    onPressed: () => _schedule(order, followUpVisit),
                  ),
                ),
              ),
        body: SafeArea(
          child: RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: Get.back,
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    icon: const BackButtonIcon(),
                    label: Text('receipt.backToBookings'.tr),
                  ),
                ),
                const SizedBox(height: 8),
                _BookingHero(order: order, serviceStage: headlineStage),
                const SizedBox(height: 12),
                if (recentReschedule != null)
                  _ReceiptSection(
                    key: const ValueKey('updated-booking-appointment'),
                    title: 'orders.rescheduled'.tr,
                    children: [
                      _ReceiptFact(
                        Icons.check_circle_outline,
                        'orders.newAppointment'.tr,
                        recentReschedule.when(context),
                      ),
                      if (_rescheduleNeedsRefresh && !_loading) ...[
                        Text(
                          'orders.rescheduleSavedRefreshFailed'.tr,
                          style: AppText.body,
                        ),
                        TextButton(
                          key: const ValueKey('reschedule-detail-retry'),
                          onPressed: _load,
                          child: Text('common.retry'.tr),
                        ),
                      ],
                    ],
                  ),
                _BookingProgress(order: order, serviceStage: headlineStage),
                if (ready && showActionsFirst) actions,
                if (ready && visitChanged && canChangeTime)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: HourxButton(
                      label: 'push.reselectTime'.tr,
                      onPressed: () => rescheduleOrder(
                        context,
                        order,
                        onRescheduled: _recordReschedule,
                        onViewRescheduled: _viewRescheduled,
                      ),
                    ),
                  ),
                if (scheduleFirstVisit)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: HourxButton(
                      label: 'push.scheduleFirstVisit'.tr,
                      busy: _scheduling,
                      onPressed: () => _schedule(order, 1),
                    ),
                  ),
                if (showRefundFirst && refund != null)
                  _ReceiptSection(children: [_RefundDetails(refund: refund)]),
                if (!order.isPackage &&
                    (serviceStage != null || serviceTimeline.isNotEmpty))
                  _ReceiptSection(
                    title: 'fulfillment.progress'.tr,
                    children: [
                      if (serviceStage case final stage?)
                        _ProgressStatus(
                          stage: stage,
                          time: serviceTimeline[stage.labelKey],
                        ),
                      ..._serviceTimeline(
                        serviceTimeline,
                        current: serviceStage,
                      ),
                    ],
                  ),
                if (order.isPackage && visitFromNotification != null)
                  visitCard(visitFromNotification, highlighted: true),
                if (ready && showSupportFirst)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: support,
                  ),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 12),
                    child: LinearProgressIndicator(minHeight: 2),
                  ),
                if (_failed && !_rescheduleNeedsRefresh)
                  _ReceiptSection(
                    children: [
                      Text('receipt.loadFailed'.tr, style: AppText.body),
                      TextButton(
                        onPressed: _load,
                        child: Text('common.retry'.tr),
                      ),
                    ],
                  ),
                if (!_loading && !_failed && order.canAddExtras)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: OrderExtrasCta(
                      order: order,
                      onChanged: () async {
                        await _load();
                        await refreshOrders(syncAddress: false);
                      },
                    ),
                  ),
                _ReceiptSection(
                  title: 'receipt.bookedService'.tr,
                  children: [
                    Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: SizedBox.square(
                            dimension: 60,
                            child: order.imageUrl == null
                                ? const _ServicePlaceholder()
                                : Image.network(
                                    order.imageUrl!,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) =>
                                        const _ServicePlaceholder(),
                                  ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            order.title,
                            style: AppText.title.copyWith(fontSize: 17),
                          ),
                        ),
                      ],
                    ),
                    if (receipt.options.isNotEmpty || receipt.addOns.isNotEmpty)
                      const Divider(height: 24),
                    if (receipt.options.isNotEmpty)
                      _ReceiptFact(
                        Icons.tune,
                        'receipt.options'.tr,
                        receipt.options.join('\n'),
                      ),
                    if (receipt.addOns.isNotEmpty)
                      _ReceiptFact(
                        Icons.add_circle_outline,
                        'receipt.extras'.tr,
                        receipt.addOns.join('\n'),
                      ),
                  ],
                ),
                if (plan != null) ...[
                  if (lastPackageServiceDay != null ||
                      order.packageServices.isNotEmpty)
                    _ReceiptSection(
                      title: 'fulfillment.services'.tr,
                      children: [
                        if (lastPackageServiceDay != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFF1D6),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: const Color(0xFFE4C48A),
                              ),
                            ),
                            child: Text(
                              'orders.packageLastServiceDay'.trParams({
                                'date': lastPackageServiceDay,
                              }),
                              style: AppText.label.copyWith(
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: const Color(0xFF8A4B12),
                              ),
                            ),
                          ),
                        for (final line in order.packageServices)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(line.name, style: AppText.label),
                                if (line.spec.isNotEmpty)
                                  Text(line.spec, style: AppText.body),
                                if (packageServiceTimes(line).isNotEmpty)
                                  Text(
                                    packageServiceTimes(line),
                                    style: AppText.body.copyWith(fontSize: 12),
                                  ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  if ((plan.total > 0 || cancellations != null) &&
                      (receipt.fulfillments.isNotEmpty ||
                          (!_loading && !_failed)))
                    _ReceiptSection(
                      title: 'fulfillment.packageVisits'.tr,
                      children: [
                        PackageVisitProgress(
                          total: plan.total,
                          states: plan.states,
                          summary: cancellations,
                          showTimeline: !summaryOnly,
                          nextVisit: nextVisit,
                          onSchedule: !_loading && !_failed && nextVisit != null
                              ? () => _schedule(order, nextVisit)
                              : null,
                          busy: _scheduling || _cancellingVisit || _loading,
                          unavailable: plan.unavailable,
                          showScheduleAction:
                              !scheduleFirstVisit && followUpVisit == null,
                        ),
                        _VisitInclusions(
                          services: order.packageServices,
                          total: plan.total,
                        ),
                        if (previousVisitOpen) ...[
                          const SizedBox(height: 12),
                          Text(
                            'orders.finishCurrentVisit'.tr,
                            style: AppText.body,
                          ),
                        ],
                        if (receipt.fulfillments.isEmpty && !summaryOnly) ...[
                          const SizedBox(height: 14),
                          Text('fulfillment.none'.tr, style: AppText.body),
                        ],
                      ],
                    )
                  else if (receipt.fulfillments.isEmpty &&
                      !_loading &&
                      !_failed)
                    _ReceiptSection(
                      title: 'fulfillment.history'.tr,
                      children: [
                        Text('fulfillment.none'.tr, style: AppText.body),
                      ],
                    ),
                  for (final visit
                      in [...receipt.fulfillments]..sort((left, right) {
                        final leftNumber = plan.numbers[left] ?? left.sequence;
                        final rightNumber =
                            plan.numbers[right] ?? right.sequence;
                        final order = leftNumber.compareTo(rightNumber);
                        if (order != 0) return order;
                        final leftCancelled =
                            left.state == VisitStatus.cancelled;
                        final rightCancelled =
                            right.state == VisitStatus.cancelled;
                        if (leftCancelled != rightCancelled) {
                          return leftCancelled ? -1 : 1;
                        }
                        return (left.id ?? '').compareTo(right.id ?? '');
                      }))
                    if (visit != visitFromNotification) visitCard(visit),
                ],
                // Each package visit has its own schedule. The order header
                // can still hold the original time after a visit is rescheduled.
                if (!hasPackageVisits &&
                    !summaryOnly &&
                    (order.when.isNotEmpty ||
                        (!order.isPackage && recentReschedule != null) ||
                        order.address.isNotEmpty ||
                        receipt.notes != null))
                  _ReceiptSection(
                    title: 'confirm.when'.tr,
                    children: [
                      if (order.when.isNotEmpty ||
                          (!order.isPackage && recentReschedule != null))
                        _ReceiptFact(
                          Icons.schedule,
                          'orders.serviceTime'.tr,
                          !order.isPackage &&
                                  _rescheduleNeedsRefresh &&
                                  recentReschedule != null
                              ? recentReschedule.when(context)
                              : '${order.when} · ${'flow.dubaiTime'.tr}',
                        ),
                      if (order.address.isNotEmpty)
                        _ReceiptFact(
                          Icons.location_on_outlined,
                          'orders.addressLabel'.tr,
                          order.address,
                        ),
                      if (receipt.notes case final notes?)
                        _ReceiptFact(Icons.notes, 'book.note'.tr, notes),
                    ],
                  )
                else if (notesOutsideVisits case final notes?)
                  _ReceiptSection(
                    children: [
                      _ReceiptFact(Icons.notes, 'book.note'.tr, notes),
                    ],
                  ),
                _ReceiptSection(
                  title: 'receipt.paymentSummary'.tr,
                  children: [
                    if (receipt.paymentSummary case final summary?) ...[
                      for (final row in summary.rows)
                        _ReceiptMoney(row.label, formatAed(row.amount)),
                      if ((summary.savedAmount ?? 0) > 0)
                        _ReceiptMoney.saving(
                          [
                            'receipt.voucher'.tr,
                            ?summary.voucherCode,
                            ?summary.voucherOffer,
                          ].join(' · '),
                          summary.savedAmount!,
                        ),
                    ] else ...[
                      _ReceiptDiscounts(receipt: receipt),
                      for (final line in receipt.chargeLines)
                        _ReceiptMoney(line.label, formatAed(line.amount)),
                      if (receipt.amounts.subtotal != null)
                        _ReceiptMoney(
                          'confirm.subtotal'.tr,
                          formatAed(receipt.amounts.subtotal!),
                        ),
                    ],
                    if ((receipt.paymentSummary?.vat ?? receipt.amounts.tax)
                        case final tax?)
                      _ReceiptMoney('flow.vat'.tr, formatAed(tax)),
                    if (receipt.paymentSummary?.total != null ||
                        receipt.amounts.total != null ||
                        order.amount.isNotEmpty) ...[
                      if (receipt.paymentSummary != null ||
                          receipt.amounts.tax != null ||
                          receipt.amounts.subtotal != null ||
                          receipt.chargeLines.isNotEmpty)
                        const Divider(height: 16),
                      if ((receipt.paymentSummary?.total ??
                                  receipt.amounts.total) ==
                              0 &&
                          order.isFree)
                        ZeroPriceTotal(
                          label: 'summary.totalInclTax'.tr,
                          original: order.originalTotal,
                        )
                      else
                        _ReceiptMoney(
                          'summary.totalInclTax'.tr,
                          receipt.paymentSummary?.total != null
                              ? formatAed(receipt.paymentSummary!.total!)
                              : receipt.amounts.total != null
                              ? formatAed(receipt.amounts.total!)
                              : order.amount,
                          strong: true,
                        ),
                    ],
                    if (refund != null && !showRefundFirst)
                      _RefundDetails(refund: refund),
                    if ((refund?.amount == null || refund?.currency == null) &&
                        receipt.refundedAmount != null)
                      _ReceiptMoney(
                        'orders.refundAmount'.tr,
                        formatAed(receipt.refundedAmount!),
                      ),
                    if (receipt.refundHandlingFee != null)
                      _ReceiptMoney(
                        'orders.deductedAmount'.tr,
                        formatAed(receipt.refundHandlingFee!),
                      ),
                    if (receipt.paymentMethod != null)
                      _ReceiptFact(
                        Icons.credit_card_outlined,
                        'receipt.paymentMethod'.tr,
                        receipt.paymentMethod!,
                      ),
                    if (!_loading && !_failed && order.progressStatusCode == 2)
                      TextButton.icon(
                        onPressed: _receiptBusy
                            ? null
                            : () => _openReceipt(order),
                        style: TextButton.styleFrom(padding: EdgeInsets.zero),
                        icon: const Icon(Icons.receipt_long_outlined, size: 18),
                        label: Text('receipt.receipt'.tr),
                      ),
                  ],
                ),
                if (ready && !showActionsFirst) actions,
                _ReceiptSection(
                  title: 'flow.policy'.tr,
                  children: [
                    Text(
                      order.isFree
                          ? 'receipt.freePolicy'.tr
                          : 'receipt.policySummary'.tr,
                      style: AppText.body.copyWith(fontSize: 12),
                    ),
                    TextButton.icon(
                      onPressed: openBookingPolicy,
                      style: TextButton.styleFrom(padding: EdgeInsets.zero),
                      icon: const Icon(Icons.open_in_new, size: 16),
                      label: Text('flow.policy'.tr),
                    ),
                  ],
                ),
                if (!showSupportFirst || !ready) support,
              ],
            ),
          ),
        ),
      );
    },
  );
}

Map<String, String> _customerServiceTimeline(Map<String, String> events) => {
  for (final event in events.entries)
    if (event.key != ServiceStage.departed.labelKey &&
        event.key != ServiceStage.arrived.labelKey)
      event.key: event.value,
};

List<Widget> _serviceTimeline(
  Map<String, String> events, {
  ServiceStage? current,
  Set<String> hidden = const {},
}) {
  final hiddenStages = {
    ...hidden,
    if (current != null)
      ...ServiceStage.values.skip(current.index).map((stage) => stage.labelKey),
  };
  return [
    for (final event in events.entries)
      if (!hiddenStages.contains(event.key))
        _ReceiptFact(
          Icons.history,
          event.key.tr,
          '${event.value} · ${'flow.dubaiTime'.tr}',
        ),
  ];
}

class _ProgressStatus extends StatelessWidget {
  const _ProgressStatus({required this.stage, this.time});
  final ServiceStage stage;
  final String? time;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(stage.labelKey.tr, style: AppText.label.copyWith(fontSize: 16)),
        if (time case final stamp?)
          Text(
            '$stamp · ${'flow.dubaiTime'.tr}',
            style: AppText.body.copyWith(fontSize: 12),
          ),
      ],
    ),
  );
}

class _RefundDetails extends StatelessWidget {
  const _RefundDetails({required this.refund});

  final OrderRefundInfo refund;

  @override
  Widget build(BuildContext context) {
    final amount = refund.amount;
    final currency = refund.currency;
    final estimate = refund.estimatedBusinessDays;
    final number = MaterialLocalizations.of(context).formatDecimal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ReceiptFact(
          Icons.payments_outlined,
          'push.refundStatus'.tr,
          refund.status.labelKey.tr,
        ),
        if (amount != null && currency != null)
          _ReceiptMoney(
            'orders.refundAmount'.tr,
            currency == 'AED'
                ? formatAed(amount)
                : '$currency ${amount.toStringAsFixed(2)}',
          ),
        if (refund.originalPaymentMethod)
          _ReceiptFact(
            Icons.credit_card_outlined,
            'push.refundDestination'.tr,
            'push.originalPaymentMethod'.tr,
          ),
        if (estimate != null)
          _ReceiptFact(
            Icons.schedule_outlined,
            'push.refundBankEstimate'.tr,
            'push.refundBusinessDays'.trParams({
              'days': estimate.min == estimate.max
                  ? number(estimate.min)
                  : '${number(estimate.min)}–${number(estimate.max)}',
            }),
          ),
      ],
    );
  }
}

class _VisitInclusions extends StatelessWidget {
  const _VisitInclusions({required this.services, required this.total});

  final List<PackageServiceLine> services;
  final int total;

  @override
  Widget build(BuildContext context) {
    final number = MaterialLocalizations.of(context).formatDecimal;
    final separator = switch (Localizations.localeOf(context).languageCode) {
      'zh' => '、',
      'ar' => '، ',
      _ => ', ',
    };
    final rows = [
      for (var visit = 1; visit <= total; visit++)
        if (packageServicesOnVisit(services, visit) case final lines
            when lines.isNotEmpty)
          (
            'fulfillment.visit'.trParams({'count': number(visit)}),
            lines.join(separator),
          ),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    if (total > 1 &&
        rows.length == total &&
        rows.every((row) => row.$2 == rows.first.$2)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Divider(height: 24),
          Text(
            'fulfillment.eachVisitIncludes'.tr,
            style: AppText.body.copyWith(fontSize: 12),
          ),
          const SizedBox(height: 4),
          Text(rows.first.$2, style: AppText.label),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 24),
        for (final (index, row) in rows.indexed) ...[
          if (index != 0) const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(row.$1, style: AppText.body.copyWith(fontSize: 12)),
              ),
              const SizedBox(width: 8),
              Expanded(flex: 3, child: Text(row.$2, style: AppText.label)),
            ],
          ),
        ],
      ],
    );
  }
}

String? _notesOutsideVisits(OrderReceipt receipt) {
  final notes = receipt.notes;
  if (notes == null ||
      !receipt.order.isPackage ||
      receipt.fulfillments.isEmpty) {
    return notes;
  }
  final visitNoteLines = {
    for (final visit in receipt.fulfillments)
      if (visit.notes case final text?)
        for (final line in LineSplitter.split(text))
          if (line.trim().isNotEmpty) line.trim(),
  };
  final remaining = LineSplitter.split(notes)
      .where((line) => !visitNoteLines.contains(line.trim()))
      .join('\n')
      .trim();
  return remaining.isEmpty ? null : remaining;
}

class _VisitCard extends StatefulWidget {
  const _VisitCard({
    super.key,
    required this.visit,
    this.appointmentOverride,
    required this.number,
    required this.initiallyExpanded,
    required this.rescheduledHere,
    this.onReschedule,
    this.onCancel,
    this.includes = const [],
  });
  final OrderFulfillment visit;
  final String? appointmentOverride;
  final int? number;
  final bool initiallyExpanded;
  final bool rescheduledHere;
  final VoidCallback? onReschedule;
  final VoidCallback? onCancel;
  final List<String> includes;

  @override
  State<_VisitCard> createState() => _VisitCardState();
}

class _VisitCardState extends State<_VisitCard> {
  late bool _expanded = widget.initiallyExpanded;
  Timer? _deadlineTimer;

  @override
  void initState() {
    super.initState();
    _watchDeadline();
  }

  @override
  void didUpdateWidget(_VisitCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _watchDeadline();
  }

  void _watchDeadline() {
    _deadlineTimer?.cancel();
    if (widget.onReschedule == null || widget.rescheduledHere) return;
    final remaining = widget.visit.rescheduleDeadline?.difference(
      DateTime.now(),
    );
    if (remaining == null ||
        remaining.isNegative ||
        !widget.visit.canReschedule) {
      return;
    }
    // Exactly two hours before the original time is still eligible.
    _deadlineTimer = Timer(
      remaining + const Duration(milliseconds: 1),
      () => setState(() {}),
    );
  }

  @override
  void dispose() {
    _deadlineTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final visit = widget.visit;
    final rescheduleBlock = widget.rescheduledHere
        ? 'fulfillment.rescheduleUsed'.tr
        : visit.rescheduleBlockReason();
    final number = widget.number;
    final stage = visit.serviceStage;
    final timeline = _customerServiceTimeline(visit.timeline);
    return _ReceiptSection(
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                number == null
                    ? visit.service
                    : 'fulfillment.visit'.trParams({'count': '$number'}),
                style: AppText.title.copyWith(fontSize: 17),
              ),
            ),
            IconButton(
              key: number == null ? null : ValueKey('visit-$number-toggle'),
              tooltip:
                  (_expanded ? 'fulfillment.collapse' : 'fulfillment.expand')
                      .tr,
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              padding: EdgeInsets.zero,
              alignment: AlignmentDirectional.centerEnd,
              onPressed: () => setState(() => _expanded = !_expanded),
              icon: Icon(_expanded ? Icons.expand_less : Icons.expand_more),
            ),
          ],
        ),
        if (number != null && widget.includes.isEmpty)
          Text(visit.service, style: AppText.label),
        if (widget.includes.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            'fulfillment.visitIncludes'.tr,
            style: AppText.body.copyWith(fontSize: 12),
          ),
          for (final service in widget.includes)
            Text(service, style: AppText.label.copyWith(fontSize: 13)),
        ],
        const SizedBox(height: 12),
        _VisitStatusPanel(
          key: number == null ? null : ValueKey('visit-$number-status'),
          visit: visit,
          time: visit.state == VisitStatus.cancelled
              ? (visit.when.trim().isNotEmpty
                    ? visit.when
                    : timeline['orders.status3'])
              : timeline[stage?.labelKey],
        ),
        if (_expanded) ...[
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Divider(height: 1, color: AppColors.line),
          ),
          if (widget.appointmentOverride != null || visit.when.isNotEmpty)
            _ReceiptFact(
              Icons.schedule,
              'orders.serviceTime'.tr,
              widget.appointmentOverride ??
                  '${visit.when} · ${'flow.dubaiTime'.tr}',
            ),
          if (visit.address.isNotEmpty)
            _ReceiptFact(
              Icons.location_on_outlined,
              'orders.addressLabel'.tr,
              visit.address,
            ),
          if (visit.contact.isNotEmpty)
            _ReceiptFact(
              Icons.person_outline,
              'book.contact'.tr,
              visit.contact,
            ),
          if (visit.notes case final notes?)
            _ReceiptFact(Icons.notes, 'book.note'.tr, notes),
          ..._serviceTimeline(
            timeline,
            current: stage,
            hidden: visit.state == VisitStatus.cancelled
                ? const {'orders.status3'}
                : const {},
          ),
          if (widget.onReschedule != null)
            Text(
              rescheduleBlock ?? 'fulfillment.rescheduleRule'.tr,
              style: AppText.body.copyWith(fontSize: 12),
            ),
          if ((widget.onReschedule != null && rescheduleBlock == null) ||
              widget.onCancel != null)
            Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                if (widget.onReschedule != null && rescheduleBlock == null)
                  TextButton(
                    onPressed: widget.onReschedule,
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    child: Text(
                      'fulfillment.freeReschedule'.tr,
                      textAlign: TextAlign.center,
                    ),
                  ),
                if (widget.onCancel != null)
                  TextButton(
                    onPressed: widget.onCancel,
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      padding: EdgeInsets.zero,
                    ),
                    child: Text(
                      'fulfillment.cancelVisit'.tr,
                      textAlign: TextAlign.center,
                    ),
                  ),
              ],
            ),
        ],
      ],
    );
  }
}

class _CancelEnRouteDialog extends StatelessWidget {
  const _CancelEnRouteDialog({required this.number});

  final int number;

  @override
  Widget build(BuildContext context) {
    final count = '$number';
    return Dialog(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: const BoxDecoration(
                color: Color(0xFFF8E8E6),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.priority_high,
                color: Color(0xFFB42318),
                size: 22,
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'fulfillment.cancelVisitTitle'.trParams({'count': count}),
              textAlign: TextAlign.center,
              style: AppText.title,
            ),
            const SizedBox(height: 10),
            Text(
              [
                'fulfillment.cancelVisitOnly'.trParams({'count': count}),
                'fulfillment.cancelVisitRemaining'.tr,
                'fulfillment.cancelVisitNoReschedule'.tr,
              ].join('\n'),
              textAlign: TextAlign.center,
              style: AppText.body,
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  backgroundColor: const Color(0xFFB42318),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  'fulfillment.cancelVisitYes'.trParams({'count': count}),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () => Navigator.of(context).pop(false),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 48),
                  foregroundColor: const Color(0xFF1A1A1A),
                  side: const BorderSide(color: Color(0xFFD7D7D2)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: Text(
                  'fulfillment.keepVisit'.tr,
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VisitStatusPanel extends StatelessWidget {
  const _VisitStatusPanel({super.key, required this.visit, required this.time});

  final OrderFulfillment visit;
  final String? time;

  @override
  Widget build(BuildContext context) {
    final stage = visit.serviceStage;
    final (icon, background, accent) = switch (stage) {
      ServiceStage.departed => (
        Icons.directions_car_filled_rounded,
        const Color(0xFFDBECFF),
        const Color(0xFF1556A4),
      ),
      ServiceStage.arrived => (
        Icons.location_on_outlined,
        const Color(0xFFDCF2F0),
        const Color(0xFF176861),
      ),
      ServiceStage.completed => (
        Icons.check_circle_outline_rounded,
        AppColors.successSoft,
        const Color(0xFF196C50),
      ),
      ServiceStage.accepted => (
        Icons.assignment_turned_in_outlined,
        const Color(0xFFEAF1FA),
        const Color(0xFF315885),
      ),
      null when visit.state == VisitStatus.cancelled => (
        Icons.cancel_outlined,
        const Color(0xFFF9E8E7),
        AppColors.danger,
      ),
      _ => (Icons.calendar_today_outlined, AppColors.sandSoft, AppColors.ink),
    };
    final label = stage?.labelKey.tr ?? visit.status;
    final stamp = time == null ? null : '$time · ${'flow.dubaiTime'.tr}';

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: AppColors.paper, size: 25),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: AppText.pageTitle.copyWith(fontSize: 20)),
                if (stamp != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    stamp,
                    style: AppText.body.copyWith(
                      color: AppColors.ink,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BookingHero extends StatelessWidget {
  const _BookingHero({required this.order, this.serviceStage});

  final RemoteOrder order;
  final ServiceStage? serviceStage;

  @override
  Widget build(BuildContext context) {
    final statusColor = switch (order.progressStatusCode) {
      5 when order.refundStatus == null => (AppColors.sandSoft, AppColors.ink),
      2 || 5 => (const Color(0xFFDFF7E8), const Color(0xFF128340)),
      0 || 4 => (const Color(0xFFFFF0C7), const Color(0xFFA65B00)),
      3 => (const Color(0xFFE8EDF3), const Color(0xFF526174)),
      6 => (const Color(0xFFFEE2E2), const Color(0xFFB91C1C)),
      1 when order.fulfilmentStatus == BookingFulfilmentStatus.unableToFulfil =>
        (const Color(0xFFFFF0C7), const Color(0xFFA65B00)),
      _ => (AppColors.sandSoft, AppColors.ink),
    };
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.ink,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'HOURX HOME SERVICES',
            style: AppText.label.copyWith(
              color: AppColors.sand,
              fontSize: 11,
              letterSpacing: 1.4,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'bookings.detail'.tr,
            style: AppText.screen.copyWith(color: AppColors.paper),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '${'receipt.reference'.tr}:',
                style: AppText.body.copyWith(color: AppColors.heroMuted),
              ),
              SelectableText(
                order.id,
                style: AppText.body.copyWith(color: AppColors.heroMuted),
              ),
            ],
          ),
          const SizedBox(height: 12),
          DecoratedBox(
            decoration: BoxDecoration(
              color: statusColor.$1,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Text(
                serviceStage?.labelKey.tr ?? order.displayStatus,
                textAlign: TextAlign.center,
                style: AppText.label.copyWith(
                  color: statusColor.$2,
                  fontSize: 12,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BookingProgress extends StatelessWidget {
  const _BookingProgress({required this.order, this.serviceStage});

  final RemoteOrder order;
  final ServiceStage? serviceStage;

  @override
  Widget build(BuildContext context) {
    final status = order.progressStatusCode;
    final packageProgress = order.showsPackageProgress;
    final packageExpired =
        packageProgress && order.packageState == PackageOrderState.expired;
    final fulfilment = order.fulfilmentStatus;
    final current = serviceStage;
    final statusLabel = current?.labelKey.tr ?? order.displayStatus;
    final messageKey = switch (current) {
      ServiceStage.departed => 'receipt.statusDeparted',
      ServiceStage.arrived => 'receipt.statusArrived',
      _ => order.statusMessageKey,
    };
    final active = switch (status) {
      2 || 3 => 2,
      1 when packageExpired => 2,
      5 when order.refundStatus == OrderRefundStatus.succeeded => 2,
      1
          when order.isPackage ||
              fulfilment == BookingFulfilmentStatus.confirmed ||
              fulfilment == BookingFulfilmentStatus.unableToFulfil ||
              current != null =>
        1,
      4 || 5 || 6 => 1,
      _ => 0,
    };
    final labels = [
      (status == 0 ? 'orders.status0' : 'pay.confirmedTitle').tr,
      switch (status) {
        4 || 5 => 'receipt.stepRefunding'.tr,
        6 => 'push.refundFailed'.tr,
        3 => 'receipt.stepCancelled'.tr,
        1 when fulfilment == BookingFulfilmentStatus.unableToFulfil =>
          'orders.unableToFulfil'.tr,
        1 when current != null => current.labelKey.tr,
        _ when packageProgress => 'orders.packageActive'.tr,
        _ => 'receipt.stepConfirmed'.tr,
      },
      switch (status) {
        4 || 5 || 6 => 'receipt.stepRefunded'.tr,
        3 => 'receipt.stepClosed'.tr,
        _ when packageExpired => 'orders.packageEnded'.tr,
        2 when packageProgress && (order.packageVisitCancelled ?? 0) > 0 =>
          'receipt.stepClosed'.tr,
        _ when packageProgress => 'receipt.stepPackageVisits'.tr,
        _ => 'receipt.stepCompleted'.tr,
      },
    ];
    return _ReceiptSection(
      children: [
        Semantics(
          label: 'receipt.progress'.tr,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var index = 0; index < labels.length; index++)
                Expanded(
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: index == 0
                                ? const SizedBox.shrink()
                                : Divider(
                                    color: index <= active
                                        ? AppColors.ink
                                        : AppColors.line,
                                  ),
                          ),
                          CircleAvatar(
                            radius: 16,
                            backgroundColor: index <= active
                                ? AppColors.ink
                                : AppColors.sandSoft,
                            foregroundColor: index <= active
                                ? AppColors.paper
                                : AppColors.mist,
                            child: index < active
                                ? const Icon(Icons.check, size: 16)
                                : Text(
                                    '${index + 1}',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                          ),
                          Expanded(
                            child: index == labels.length - 1
                                ? const SizedBox.shrink()
                                : Divider(
                                    color: index < active
                                        ? AppColors.ink
                                        : AppColors.line,
                                  ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: Text(
                          labels[index],
                          textAlign: TextAlign.center,
                          style: AppText.label.copyWith(fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.sandSoft,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${'receipt.statusLabel'.tr}: $statusLabel',
                style: AppText.label,
              ),
              if (messageKey case final message?) ...[
                const SizedBox(height: 4),
                Text(message.tr, style: AppText.body.copyWith(fontSize: 12)),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _ServicePlaceholder extends StatelessWidget {
  const _ServicePlaceholder();

  @override
  Widget build(BuildContext context) => const ColoredBox(
    color: AppColors.sandSoft,
    child: Icon(Icons.home_repair_service_outlined, color: AppColors.ink),
  );
}

class _ReceiptSection extends StatelessWidget {
  const _ReceiptSection({super.key, this.title, required this.children});
  final String? title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(
        color: AppColors.line,
        strokeAlign: BorderSide.strokeAlignOutside,
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null) ...[
          Text(title!, style: AppText.title.copyWith(fontSize: 17)),
          const SizedBox(height: 12),
        ],
        ...children,
      ],
    ),
  );
}

class _ReceiptFact extends StatelessWidget {
  const _ReceiptFact(this.icon, this.label, this.value);
  final IconData icon;
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: MediaQuery.textScalerOf(context).scale(12) * 1.5,
          width: 20,
          child: Icon(icon, size: 18, color: AppColors.mist),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: AppText.body.copyWith(fontSize: 12)),
              const SizedBox(height: 3),
              Text(value, style: AppText.label.copyWith(height: 1.5)),
            ],
          ),
        ),
      ],
    ),
  );
}

class _ReceiptDiscounts extends StatelessWidget {
  const _ReceiptDiscounts({required this.receipt});

  final OrderReceipt receipt;

  @override
  Widget build(BuildContext context) {
    final campaign = receipt.campaign;
    final coupon = receipt.coupon;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (campaign != null) ...[
          if (campaign.original case final original?)
            _ReceiptMoney('receipt.beforeDeal'.tr, formatAed(original)),
          if ((campaign.discount ?? 0) > 0)
            _ReceiptMoney.saving(
              ['receipt.deal'.tr, ?campaign.name, ?campaign.offer].join(' · '),
              campaign.discount!,
            ),
        ],
        if (coupon != null) ...[
          if (coupon.lines.isNotEmpty) ...[
            Text('receipt.voucherBreakdown'.tr, style: AppText.label),
            for (final line in coupon.lines) ...[
              const Divider(height: 16),
              Text(line.name ?? 'receipt.voucherItem'.tr, style: AppText.label),
              if (line.original case final original?)
                _ReceiptMoney('receipt.lineOriginal'.tr, formatAed(original)),
              if (line.discounted case final discounted?)
                _ReceiptMoney(
                  'receipt.lineDiscounted'.tr,
                  formatAed(discounted),
                ),
              if ((line.discount ?? 0) > 0)
                _ReceiptMoney.saving('receipt.lineSaving'.tr, line.discount!),
            ],
            const Divider(height: 16),
          ] else if (coupon.original case final original?)
            _ReceiptMoney('receipt.originalBeforeTax'.tr, formatAed(original)),
          if (coupon.beforeDiscount case final amount?)
            _ReceiptMoney('receipt.beforeVoucher'.tr, formatAed(amount)),
          if ((coupon.discount ?? 0) > 0)
            _ReceiptMoney.saving(
              ['receipt.voucher'.tr, ?coupon.code, ?coupon.offer].join(' · '),
              coupon.discount!,
            ),
        ],
      ],
    );
  }
}

class _ReceiptMoney extends StatelessWidget {
  const _ReceiptMoney(this.label, this.value, {this.strong = false})
    : isSaving = false;

  _ReceiptMoney.saving(this.label, num amount)
    : value = '− ${formatAed(amount)}',
      strong = false,
      isSaving = true;

  final String label;
  final String value;
  final bool strong;
  final bool isSaving;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: HourxAmountRow(
      label: label,
      amount: value,
      labelStyle: strong ? AppText.label.copyWith(fontSize: 14) : AppText.body,
      amountStyle: AppText.label.copyWith(
        fontSize: strong ? 19 : 14,
        fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
        color: isSaving ? AppColors.success : null,
      ),
    ),
  );
}

class _ReceiptEmailDialog extends StatefulWidget {
  const _ReceiptEmailDialog({
    required this.preview,
    required this.orderNo,
    required this.orderId,
  });
  final ReceiptEmail preview;
  final String orderNo;
  final String orderId;

  @override
  State<_ReceiptEmailDialog> createState() => _ReceiptEmailDialogState();
}

class _ReceiptEmailDialogState extends State<_ReceiptEmailDialog> {
  late final TextEditingController _email = TextEditingController(
    text: widget.preview.email,
  );
  var _sending = false;

  bool get _busy => _sending;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_busy) return;
    final email = _email.text.trim();
    final problem = receiptEmailProblem(email);
    if (problem != null) {
      showToast(problem);
      return;
    }
    setState(() => _sending = true);
    try {
      final sent = await Get.find<OrderRepository>().sendReceiptEmail(
        email: email,
        orderNo: widget.orderNo,
        orderId: widget.orderId,
      );
      if (!mounted) return;
      Navigator.pop(context, sent.email.isEmpty ? email : sent.email);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _sending = false);
      showToast(error.message);
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('receipt.emailTitle'.tr, style: AppText.title),
              ),
              IconButton(
                tooltip: 'account.cancel'.tr,
                onPressed: _busy ? null : () => Navigator.pop(context),
                icon: const Icon(Icons.close, size: 21),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'receipt.emailHint'.tr,
            style: AppText.body.copyWith(color: AppColors.ink),
          ),
          if (widget.preview.count > 0) ...[
            const SizedBox(height: 8),
            Text(
              'receipt.emailCount'.trParams({
                'count': '${widget.preview.count}',
              }),
              style: AppText.body,
            ),
          ],
          const SizedBox(height: 16),
          TextField(
            controller: _email,
            enabled: !_busy,
            scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 84),
            textDirection: TextDirection.ltr,
            textAlign: Directionality.of(context) == TextDirection.rtl
                ? TextAlign.right
                : TextAlign.left,
            keyboardType: TextInputType.emailAddress,
            autofocus: widget.preview.email.isEmpty,
            decoration: InputDecoration(labelText: 'receipt.emailLabel'.tr),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _send,
            child: Text('receipt.send'.tr, textAlign: TextAlign.center),
          ),
        ],
      ),
    ),
  );
}
