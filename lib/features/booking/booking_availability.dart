import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/features/booking/confirmation_rules.dart';

const nextDateSearchDays = 7;

typedef BookingSlot = ({String label, int? timeRange, bool open});

String normalizedBookingTime(String value) => value
    .trim()
    .replaceAll(RegExp('[–—]'), '-')
    .replaceAll(RegExp(r'\s+'), '')
    .replaceAllMapped(RegExp(r'\b(\d):'), (m) => '0${m[1]}:');

String? bookingPositiveId(Object? value) {
  final text = value?.toString().trim() ?? '';
  if (!RegExp(r'^[1-9]\d*$').hasMatch(text)) return null;
  final number = int.tryParse(text);
  return number != null && number <= 9007199254740991 ? text : null;
}

/// Package slots must be available for every included service. Missing rows,
/// inconsistent duplicates, or failed requests never create availability.
Future<List<BookingSlot>> loadBookingAvailability(
  ApiClient client, {
  Iterable<String> spuIds = const [],
  String? packageId,
  String? orderNo,
  String? fulfillmentNo,
  required String serviceDate,
}) async {
  final ids = spuIds.toSet().toList()..sort();
  final catalogPackage = bookingPositiveId(packageId);
  if ((packageId != null && catalogPackage == null) ||
      ids.any((id) => bookingPositiveId(id) == null) ||
      (ids.isEmpty && catalogPackage == null)) {
    throw const FormatException('Invalid booking services');
  }
  final purchasedOrderNo = orderNo?.trim() ?? '';
  final visitNo = fulfillmentNo?.trim() ?? '';
  final packageValue = catalogPackage == null
      ? null
      : int.parse(catalogPackage);
  Map<String, dynamic> query({int? spuId}) => {
    'serviceTime': serviceDate,
    'spuId': ?spuId,
    'packageId': ?packageValue,
    if (purchasedOrderNo.isNotEmpty) 'orderNo': purchasedOrderNo,
    if (visitNo.isNotEmpty) 'fulfillmentNo': visitNo,
  };
  final results = await Future.wait([
    if (ids.isEmpty)
      client.get('/client/product/availableSelectTime', query: query()),
    for (final id in ids)
      client.get(
        '/client/product/availableSelectTime',
        query: query(spuId: int.parse(id)),
      ),
  ]);
  final groups = <Map<String, BookingSlot>>[];
  for (final result in results) {
    if (result is! List) throw const FormatException('Invalid availability');
    groups.add(parseBookingSlots(result));
  }
  return [
    for (final entry in groups.first.entries)
      if (entry.value.open &&
          groups.every((group) => group[entry.key]?.open == true))
        entry.value,
  ];
}

/// A conflicting availability flag or duplicate must never open a closed slot.
Map<String, BookingSlot> parseBookingSlots(List<dynamic> rows) {
  final slots = <String, BookingSlot>{};
  for (final row in rows) {
    if (row is! Map || row['time'] is! String) continue;
    final label = (row['time'] as String).trim();
    final range = bookingPositiveId(row['timeRange']);
    if (label.isEmpty || range == null) continue;
    final flags = [row['available'], row['avaiable']].nonNulls;
    final open =
        flags.isNotEmpty &&
        flags.every((raw) => raw == true || raw == 1 || raw == '1');
    final key = '$range:${normalizedBookingTime(label)}';
    slots[key] = (
      label: label,
      timeRange: int.parse(range),
      open: open && (slots[key]?.open ?? true),
    );
  }
  return slots;
}

/// Standard bookings and first package visits share the same Dubai cutoff.
/// Use the start time for suggestions, regardless of API order or range ID.
List<BookingSlot> eligibleBookingSlots(
  Iterable<BookingSlot> available,
  DateTime day, {
  required bool laterVisit,
  DateTime? now,
}) {
  final instant = now ?? DateTime.now();
  final slots = available
      .where(
        (slot) =>
            slot.open &&
            slot.timeRange != null &&
            meetsPackageLeadTime(
              day,
              slot.label,
              laterVisit: laterVisit,
              now: instant,
            ),
      )
      .toList();
  return slots..sort(
    (a, b) =>
        bookingStartMinutes(a.label)!.compareTo(bookingStartMinutes(b.label)!),
  );
}
