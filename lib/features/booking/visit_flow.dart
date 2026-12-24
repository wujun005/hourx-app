import 'dart:async';
import 'dart:convert';

import 'package:get/get.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/features/booking/confirmation_rules.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/catalog/catalog_data.dart';
import 'package:hourx_app/features/catalog/live_catalog.dart';

class ExtraOption {
  const ExtraOption(this.id, this.labelKey, this.priceAed);

  final String id;
  final String labelKey;
  final int priceAed;
}

const visitExtras = <ExtraOption>[
  ExtraOption('oven', 'flow.oven', 40),
  ExtraOption('fridge', 'flow.fridge', 35),
];

class VisitSlot {
  const VisitSlot(
    this.label,
    this.periodKey,
    this.unavailable, {
    this.timeRange,
  });

  final String label;
  final String periodKey;
  final bool unavailable;
  final int? timeRange;
}

const visitSlots = <VisitSlot>[
  VisitSlot('08:00–10:00', 'flow.morning', false),
  VisitSlot('10:00–12:00', 'flow.morning', false),
  VisitSlot('13:00–15:00', 'flow.afternoon', false),
  VisitSlot('15:00–17:00', 'flow.afternoon', true),
];

const homeSizeKeys = ['flow.size1', 'flow.size2', 'flow.size3'];

/// Bounded fallback until the API exposes a compact valid-SKU matrix. Large
/// products check only the selected combination through the live quote endpoint.
const maxSkuProbeCombinations = 64;

bool offeredSkuFlag(dynamic value) {
  if (value == null || value == '') return true;
  if (value is bool) return value;
  final text = '$value'.trim();
  if (text.isEmpty) return false;
  final parsed = num.tryParse(text);
  return parsed == null || !parsed.isFinite || parsed != 0;
}

class VisitFlow extends GetxController {
  ServiceOffering? service;
  CarePackage? package;
  LiveProduct? product;
  Set<String>? offeredKeys;
  final skuOffersReady = false.obs;
  int _offerSerial = 0;
  final homeKind = 'apartment'.obs;
  final sizeKey = homeSizeKeys.first.obs;
  final qty = <String, int>{}.obs;
  final specChoice = <String, String>{}.obs;
  final day = Rx<DateTime>(_initialDay());
  final weekStart = Rx<DateTime>(_monday(_initialDay()));
  final slot = RxnString('10:00–12:00');
  final timeRange = RxnInt();
  final agreed = false.obs;
  final slots = <VisitSlot>[].obs;
  final slotsLoading = false.obs;
  final quoteLoading = false.obs;
  final quotedSubtotal = Rxn<num>();
  final quotedVat = Rxn<num>();
  final quotedTotal = Rxn<num>();
  final quotedOriginalSubtotal = Rxn<num>();
  final quotedOriginalTotal = Rxn<num>();
  final quotedServiceDiscount = Rxn<({num original, num current})>();
  final skuId = RxnString();
  final submitting = false.obs;

  Timer? _quoteTimer;
  var _quoteSerial = 0;
  var _slotSerial = 0;
  Future<bool>? _quoteFuture;
  String? _quotedSignature;
  Object? _quotedScope;
  Worker? _authWorker;

  Object _authScope() {
    final auth = Get.isRegistered<AuthController>()
        ? Get.find<AuthController>()
        : null;
    return (auth, auth?.revision ?? 0, auth?.session.value);
  }

  @override
  void onInit() {
    super.onInit();
    if (!Get.isRegistered<AuthController>()) return;
    _authWorker = ever(Get.find<AuthController>().session, (_) {
      // A public product may remain on screen, but a previous account's quote
      // and SKU probe results must not survive a session change.
      ++_offerSerial;
      offeredKeys = null;
      skuOffersReady.value = product != null;
      if (product != null && service?.id == product?.id) {
        scheduleQuote();
      } else {
        _invalidateQuote();
      }
    });
  }

  bool get ready => service != null || package != null;

  bool get usesLiveProduct => product != null;

  String get titleKey => service?.nameKey ?? package?.nameKey ?? '';

  String get title {
    final current = service;
    if (product != null && product!.id == current?.id) return product!.name;
    if (current != null) return offeringLabel(current);
    final plan = package;
    if (plan != null) return packageLabel(plan);
    return '';
  }

  num get baseAed => service?.priceFromAed ?? package?.priceAed ?? 0;

  num get extrasAed {
    final current = product;
    if (current != null) {
      var sum = 0.0;
      for (final extra in current.addons) {
        sum += (qty[extra.id] ?? 0) * extra.price;
      }
      return sum;
    }
    var sum = 0;
    for (final extra in visitExtras) {
      sum += (qty[extra.id] ?? 0) * extra.priceAed;
    }
    return sum;
  }

  num get subtotal => quotedSubtotal.value ?? baseAed + extrasAed;

  num get vat => quotedVat.value ?? subtotal * 0.05;

  num get total => quotedTotal.value ?? subtotal + vat;

  void beginService(ServiceOffering item) {
    if (service?.id == item.id && package == null && product != null) {
      service = item;
      return;
    }
    _reset(nextService: item);
  }

  void beginPackage(CarePackage item) {
    if (package?.id == item.id && service == null) return;
    _reset(nextPackage: item);
  }

  void useProduct(LiveProduct next) {
    final sameProduct = product?.id == next.id;
    final previousSpecs = sameProduct
        ? Map<String, String>.of(specChoice)
        : <String, String>{};
    final previousQty = sameProduct
        ? Map<String, int>.of(qty)
        : <String, int>{};
    product = next;
    offeredKeys = null;
    skuOffersReady.value = false;
    specChoice.assignAll({
      for (final group in next.specs)
        if (group.options.isNotEmpty)
          group.id:
              group.options.any(
                (option) => option.id == previousSpecs[group.id],
              )
              ? previousSpecs[group.id]!
              : group.options.first.id,
    });
    qty.assignAll({
      for (final addon in next.addons)
        if ((previousQty[addon.id] ?? 0) > 0) addon.id: previousQty[addon.id]!,
    });
    if (!sameProduct) {
      ++_slotSerial;
      slots.clear();
      slot.value = null;
      timeRange.value = null;
    }
    scheduleQuote();
    if (!sameProduct || slots.isEmpty) unawaited(loadTimes());
    unawaited(_loadOfferedSkus());
  }

  void selectSpec(
    String typeId,
    String valueId, {
    bool allowRelatedChanges = false,
  }) {
    final current = product;
    if (current == null) return;
    final groupIndex = current.specs.indexWhere((group) => group.id == typeId);
    if (groupIndex < 0 ||
        !current.specs[groupIndex].options.any(
          (option) => option.id == valueId,
        )) {
      return;
    }
    if (offeredKeys != null &&
        !visibleOptions(
          current.specs[groupIndex],
          allowRelatedChanges: allowRelatedChanges,
        ).any((option) => option.id == valueId)) {
      return;
    }
    if (specChoice[typeId] == valueId) return;
    specChoice[typeId] = valueId;
    if (offeredKeys != null) _reconcileSpecs(typeId);
    scheduleQuote();
  }

  List<SpecOption> visibleOptions(
    SpecGroup group, {
    bool allowRelatedChanges = false,
  }) {
    final current = product;
    final keys = offeredKeys;
    if (current == null || keys == null) return group.options;
    final index = current.specs.indexWhere((item) => item.id == group.id);
    if (index < 0) return group.options;
    final chosen = <String, String>{};
    if (!allowRelatedChanges) {
      for (
        var otherIndex = 0;
        otherIndex < current.specs.length;
        otherIndex++
      ) {
        if (otherIndex == index) continue;
        final groupId = current.specs[otherIndex].id;
        final selected = specChoice[groupId];
        if (selected != null && selected.isNotEmpty) {
          chosen[groupId] = selected;
        }
      }
    }
    return [
      for (final option in group.options)
        if (_comboExists(current.specs, chosen, index, option.id, keys)) option,
    ];
  }

  bool _selectionOffered(LiveProduct current) {
    final keys = offeredKeys;
    if (keys == null) return true;
    if (current.specs.isEmpty) return keys.contains('');
    final ids = [for (final group in current.specs) specChoice[group.id] ?? ''];
    if (ids.any((id) => id.isEmpty)) return false;
    return keys.contains(ids.join(','));
  }

  bool _comboExists(
    List<SpecGroup> groups,
    Map<String, String> chosen,
    int groupIndex,
    String optionId,
    Set<String> keys,
  ) {
    for (final key in keys) {
      final parts = key.split(',');
      if (parts.length != groups.length) continue;
      var matched = true;
      for (var index = 0; index < groups.length; index++) {
        final wanted = index == groupIndex
            ? optionId
            : chosen[groups[index].id];
        if (wanted != null && wanted.isNotEmpty && parts[index] != wanted) {
          matched = false;
          break;
        }
      }
      if (matched) return true;
    }
    return false;
  }

  void _reconcileSpecs(String? lockedTypeId) {
    final current = product;
    final keys = offeredKeys;
    if (current == null || keys == null) return;
    final groups = current.specs;
    final next = <String, String>{};
    final locked = groups.indexWhere((group) => group.id == lockedTypeId);
    final order = locked < 0
        ? List<int>.generate(groups.length, (index) => index)
        : <int>[
            locked,
            for (var index = 0; index < groups.length; index++)
              if (index != locked) index,
          ];
    for (final index in order) {
      final group = groups[index];
      SpecOption? chosen;
      for (final option in group.options) {
        if (!_comboExists(groups, next, index, option.id, keys)) continue;
        chosen ??= option;
        if (option.id == specChoice[group.id]) {
          chosen = option;
          break;
        }
      }
      if (chosen != null) next[group.id] = chosen.id;
    }
    final unchanged =
        next.length == specChoice.length &&
        next.entries.every((entry) => specChoice[entry.key] == entry.value);
    if (unchanged) return;
    specChoice.assignAll(next);
    scheduleQuote();
  }

  List<List<String>> _specCombos(List<SpecGroup> groups) {
    var rows = <List<String>>[[]];
    for (final group in groups) {
      rows = [
        for (final row in rows)
          for (final option in group.options) [...row, option.id],
      ];
    }
    return rows;
  }

  /// Keep current inputs and the selected quote, but give visible navigation
  /// and checkout requests priority over background combination probes.
  void stopSkuPreload() {
    ++_offerSerial;
    if (!skuOffersReady.value) {
      offeredKeys = null;
      skuOffersReady.value = true;
    }
  }

  Future<void> _loadOfferedSkus() async {
    final serial = ++_offerSerial;
    final scope = _authScope();
    final current = product;
    final item = service;
    if (current == null ||
        item == null ||
        current.id != item.id ||
        current.specs.isEmpty ||
        current.specs.any((group) => group.options.isEmpty) ||
        !Get.isRegistered<ApiClient>()) {
      if (serial == _offerSerial && !isClosed) skuOffersReady.value = true;
      return;
    }
    var combinationCount = 1;
    for (final group in current.specs) {
      combinationCount *= group.options.length;
      if (combinationCount > maxSkuProbeCombinations) {
        // Do not materialize an exponential cartesian product or claim unknown
        // combinations are unavailable. The selected SKU still requires a live
        // valid quote, and confirmation revalidates it before any order write.
        offeredKeys = null;
        skuOffersReady.value = true;
        return;
      }
    }
    final combos = _specCombos(current.specs);
    final keys = <String>{};
    var unknown = false;
    var cursor = 0;
    Future<void> worker() async {
      while (!unknown &&
          serial == _offerSerial &&
          !isClosed &&
          scope == _authScope()) {
        final index = cursor;
        cursor += 1;
        if (index >= combos.length) return;
        final ids = combos[index];
        try {
          final data = await Get.find<ApiClient>().post('/client/product/sku', {
            'spuId': apiId(item.id),
            'specValueIds': [for (final id in ids) apiId(id)],
          });
          if (serial != _offerSerial || isClosed || scope != _authScope()) {
            return;
          }
          final row = data is Map ? data.cast<String, dynamic>() : null;
          if (row == null) {
            unknown = true;
          } else if (offeredSkuFlag(row['valid'])) {
            keys.add(ids.join(','));
          }
        } catch (_) {
          unknown = true;
        }
      }
    }

    final width = combos.length < 3 ? combos.length : 3;
    await Future.wait(List.generate(width, (_) => worker()));
    if (serial != _offerSerial || isClosed || product?.id != current.id) return;
    // A partial result cannot prove that an omitted combination is unavailable.
    // Stop probing on unknown data and let the live selected quote decide.
    offeredKeys = unknown || scope != _authScope() ? null : keys;
    skuOffersReady.value = true;
    if (offeredKeys != null) _reconcileSpecs(null);
  }

  void changeQty(String id, int delta) {
    final current = product;
    final valid = current == null
        ? visitExtras.any((extra) => extra.id == id)
        : current.addons.any((extra) => extra.id == id);
    if (!valid) return;
    final next = ((qty[id] ?? 0) + delta).clamp(0, 2147483647);
    if (next == (qty[id] ?? 0)) return;
    if (next == 0) {
      qty.remove(id);
    } else {
      qty[id] = next;
    }
    if (current != null) scheduleQuote();
  }

  void _invalidateQuote() {
    ++_quoteSerial;
    _quoteTimer?.cancel();
    _quoteTimer = null;
    _quoteFuture = null;
    _quotedSignature = null;
    _quotedScope = null;
    quoteLoading.value = false;
    quotedSubtotal.value = null;
    quotedVat.value = null;
    quotedTotal.value = null;
    quotedOriginalSubtotal.value = null;
    quotedOriginalTotal.value = null;
    quotedServiceDiscount.value = null;
    skuId.value = null;
  }

  void scheduleQuote() {
    // Invalidate before the debounce: a previous response may arrive during it.
    _invalidateQuote();
    if (skuPayload() == null) return;
    final serial = _quoteSerial;
    quoteLoading.value = true;
    _quoteTimer = Timer(const Duration(milliseconds: 180), () {
      _quoteTimer = null;
      _quoteFuture = _loadQuote(serial);
    });
  }

  bool get hasValidQuote =>
      !quoteLoading.value &&
      _quotedSignature != null &&
      _quotedSignature == _selectionSignature() &&
      _quotedScope == _authScope() &&
      quotedSubtotal.value != null &&
      quotedVat.value != null &&
      quotedTotal.value != null;

  /// Await the current selection's server quote before carrying prices to checkout.
  Future<bool> ensureQuote() async {
    if (hasValidQuote) return true;
    if (skuPayload() == null || isClosed) return false;
    _quoteTimer?.cancel();
    _quoteTimer = null;
    _quoteFuture ??= _loadQuote(_quoteSerial);
    final result = await _quoteFuture!;
    return result && hasValidQuote;
  }

  Map<String, dynamic>? skuPayload() {
    final current = product;
    final item = service;
    if (current == null || item == null || current.id != item.id) return null;
    if (specChoice.length != current.specs.length) return null;
    if (offeredKeys != null && !_selectionOffered(current)) return null;
    for (final group in current.specs) {
      final selected = specChoice[group.id];
      if (selected == null ||
          !group.options.any((option) => option.id == selected)) {
        return null;
      }
    }
    if (qty.entries.any(
      (entry) =>
          entry.value < 0 ||
          !current.addons.any((extra) => extra.id == entry.key),
    )) {
      return null;
    }
    return {
      'spuId': apiId(item.id),
      'specValueIds': [
        for (final group in current.specs) apiId(specChoice[group.id]!),
      ],
      'attachItems': [
        for (final extra in current.addons)
          {'attachValueId': apiId(extra.id), 'quantity': qty[extra.id] ?? 0},
      ],
    };
  }

  String? _selectionSignature() {
    final payload = skuPayload();
    return payload == null ? null : jsonEncode(payload);
  }

  Future<bool> _loadQuote(int serial) async {
    final payload = skuPayload();
    if (payload == null || !Get.isRegistered<ApiClient>() || isClosed) {
      if (serial == _quoteSerial) quoteLoading.value = false;
      return false;
    }
    final signature = jsonEncode(payload);
    final scope = _authScope();
    quoteLoading.value = true;
    try {
      final data = await Get.find<ApiClient>().post(
        '/client/product/sku',
        payload,
      );
      if (serial != _quoteSerial ||
          isClosed ||
          signature != _selectionSignature() ||
          scope != _authScope()) {
        return false;
      }
      final row = data is Map ? data.cast<String, dynamic>() : null;
      if (row == null || !offeredSkuFlag(row['valid'])) return false;
      final subtotal = _quoteNum(row['totalPrice']);
      final total = _quoteNum(row['totalPriceWithTax']);
      final tax =
          _quoteNum(row['totalTaxPrice']) ??
          (total != null && subtotal != null ? total - subtotal : null);
      if (subtotal == null ||
          total == null ||
          tax == null ||
          tax < 0 ||
          total < subtotal ||
          (total == 0 && tax != 0)) {
        return false;
      }
      quotedSubtotal.value = subtotal;
      quotedVat.value = tax;
      quotedTotal.value = total;
      // Compare the same selection (including add-ons). Unit prices only
      // describe the whole booking when no add-ons were selected.
      final noExtras = !qty.values.any((count) => count > 0);
      quotedOriginalSubtotal.value = discountedCompareAt(
        _quoteNum(
          row['totalOriginalPrice'] ?? (noExtras ? row['originalPrice'] : null),
        ),
        subtotal,
      );
      quotedOriginalTotal.value = discountedCompareAt(
        _quoteNum(
          row['totalOriginalPriceWithTax'] ??
              (noExtras ? row['originalPriceWithTax'] : null),
        ),
        total,
      );
      final current = _quoteNum(row['price']);
      final original = discountedCompareAt(
        _quoteNum(row['originalPrice']),
        current,
      );
      quotedServiceDiscount.value = original != null && current != null
          ? (original: original, current: current)
          : null;
      skuId.value = row['skuId']?.toString();
      _quotedSignature = signature;
      _quotedScope = scope;
      return true;
    } catch (_) {
      return false;
    } finally {
      if (serial == _quoteSerial && !isClosed) {
        quoteLoading.value = false;
        _quoteFuture = null;
      }
    }
  }

  Future<void> loadTimes() async {
    final item = service;
    if (product == null || item == null || !Get.isRegistered<ApiClient>()) {
      return;
    }
    if (isClosed) return;
    final serial = ++_slotSerial;
    final previousRange = timeRange.value;
    final previousLabel = slot.value;
    slotsLoading.value = true;
    slots.clear();
    slot.value = null;
    timeRange.value = null;
    final date = day.value;
    final serviceTime =
        '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    try {
      final data = await Get.find<ApiClient>().get(
        '/client/product/availableSelectTime',
        query: {'spuId': apiId(item.id), 'serviceTime': serviceTime},
      );
      if (serial != _slotSerial || isClosed) return;
      final next = mapList(data).map(_slot).whereType<VisitSlot>().toList();
      slots.assignAll(next);
      VisitSlot? selected;
      for (final option in next) {
        if (option.unavailable) continue;
        selected ??= option;
        if ((previousRange != null && option.timeRange == previousRange) ||
            (previousRange == null && option.label == previousLabel)) {
          selected = option;
          break;
        }
      }
      slot.value = selected?.label;
      timeRange.value = selected?.timeRange;
    } catch (_) {
      if (serial != _slotSerial || isClosed) return;
      slots.clear();
      slot.value = null;
      timeRange.value = null;
    } finally {
      if (serial == _slotSerial && !isClosed) slotsLoading.value = false;
    }
  }

  void selectDay(DateTime value) {
    final today = dubaiToday();
    final next = _dateOnly(value);
    if (next.isBefore(today)) return;
    if (_dateOnly(day.value) == next) return;
    day.value = next;
    if (product != null) {
      slot.value = null;
      timeRange.value = null;
      unawaited(loadTimes());
    }
  }

  void shiftWeek(int direction) {
    weekStart.value = weekStart.value.add(Duration(days: 7 * direction));
  }

  bool get hasAvailableSlot {
    if (_dateOnly(day.value).isBefore(dubaiToday())) return false;
    if (usesLiveProduct && slotsLoading.value) return false;
    final options = usesLiveProduct ? slots : visitSlots;
    return options.any(
      (item) =>
          !item.unavailable &&
          item.label == slot.value &&
          (!usesLiveProduct ||
              (item.timeRange != null && item.timeRange == timeRange.value)),
    );
  }

  void selectSlot(VisitSlot item) {
    if (item.unavailable || (usesLiveProduct && slotsLoading.value)) return;
    final options = usesLiveProduct ? slots : visitSlots;
    final valid = options.any(
      (option) =>
          !option.unavailable &&
          option.label == item.label &&
          (!usesLiveProduct ||
              (option.timeRange != null && option.timeRange == item.timeRange)),
    );
    if (!valid) return;
    slot.value = item.label;
    timeRange.value = item.timeRange;
  }

  @override
  void onClose() {
    ++_offerSerial;
    _authWorker?.dispose();
    ++_slotSerial;
    _invalidateQuote();
    super.onClose();
  }

  void clearAfterAccountDeletion() => _reset();

  void _reset({ServiceOffering? nextService, CarePackage? nextPackage}) {
    _invalidateQuote();
    ++_slotSerial;
    slotsLoading.value = false;
    service = nextService;
    package = nextPackage;
    product = null;
    offeredKeys = null;
    skuOffersReady.value = false;
    ++_offerSerial;
    homeKind.value = 'apartment';
    sizeKey.value = homeSizeKeys.first;
    qty.clear();
    specChoice.clear();
    agreed.value = false;
    quotedSubtotal.value = null;
    quotedVat.value = null;
    quotedTotal.value = null;
    skuId.value = null;
    slots.clear();
    timeRange.value = null;
    final start = _initialDay();
    day.value = start;
    weekStart.value = _monday(start);
    slot.value = '10:00–12:00';
  }
}

VisitSlot? _slot(Map<String, dynamic> row) {
  final label = row['time']?.toString().trim() ?? '';
  if (label.isEmpty) return null;
  final range = row['timeRange'];
  final rangeId =
      range is num && range.isFinite && range == range.roundToDouble()
      ? range.toInt()
      : int.tryParse('$range');
  if (rangeId == null) return null;
  final match = RegExp(r'^(\d{1,2})').firstMatch(label);
  final hour = int.tryParse(match?.group(1) ?? '');
  final available = row['available'] == true || row['avaiable'] == true;
  return VisitSlot(
    label,
    (hour != null && hour >= 12) ? 'flow.afternoon' : 'flow.morning',
    !available,
    timeRange: rangeId,
  );
}

num? _quoteNum(dynamic value) {
  final parsed = value is num ? value : num.tryParse('$value');
  return parsed != null && parsed.isFinite && parsed >= 0 ? parsed : null;
}

DateTime _initialDay() => dubaiToday().add(const Duration(days: 7));

DateTime _dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);

DateTime _monday(DateTime value) =>
    value.subtract(Duration(days: value.weekday - 1));
