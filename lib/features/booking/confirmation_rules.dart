/// Calendar dates and lead time use the service city's clock, not the phone's.
DateTime dubaiToday([DateTime? now]) {
  final value = (now ?? DateTime.now()).toUtc().add(const Duration(hours: 4));
  return DateTime(value.year, value.month, value.day);
}

int? bookingStartMinutes(String label, {bool allowPrefix = false}) {
  final match = RegExp(
    r'(\d{1,2}):([0-5]\d)(?!\d)\s*([ap]m)?',
    caseSensitive: false,
  ).firstMatch(label.trim());
  if (match == null || (!allowPrefix && match.start != 0)) return null;
  final hour = int.tryParse(match.group(1) ?? '');
  final minutes = int.tryParse(match.group(2) ?? '');
  final meridiem = match.group(3)?.toLowerCase();
  if (hour == null ||
      minutes == null ||
      hour > 23 ||
      (meridiem != null && (hour < 1 || hour > 12))) {
    return null;
  }
  final start = meridiem == null
      ? hour
      : hour % 12 + (meridiem == 'pm' ? 12 : 0);
  return start * 60 + minutes;
}

const _laterVisitLeadHours = 21;

// Later visits have a rolling cutoff across midnight. First visits only have
// the two-hour restriction on the current Dubai calendar day.
DateTime firstPackageBookingDay({required bool laterVisit, DateTime? now}) {
  final clock = now ?? DateTime.now();
  return dubaiToday(
    laterVisit ? clock.add(const Duration(hours: _laterVisitLeadHours)) : clock,
  );
}

/// Last instant the customer can submit this slot, inclusive, in UTC.
DateTime? packageSlotDeadline(
  DateTime day,
  String label, {
  required bool laterVisit,
}) {
  final minutes = bookingStartMinutes(label);
  if (minutes == null) return null;
  final midnight = DateTime.utc(
    day.year,
    day.month,
    day.day,
  ).subtract(const Duration(hours: 4));
  final deadline = midnight
      .add(Duration(minutes: minutes))
      .subtract(Duration(hours: laterVisit ? _laterVisitLeadHours : 2));
  // First visits before 02:00 are still bookable until Dubai midnight.
  if (!laterVisit && deadline.isBefore(midnight)) {
    return midnight.subtract(const Duration(microseconds: 1));
  }
  return deadline;
}

bool meetsPackageLeadTime(
  DateTime day,
  String label, {
  required bool laterVisit,
  DateTime? now,
}) {
  final deadline = packageSlotDeadline(day, label, laterVisit: laterVisit);
  return deadline != null && !(now ?? DateTime.now()).isAfter(deadline);
}

bool meetsBookingLeadTime(DateTime day, String label, {DateTime? now}) =>
    meetsPackageLeadTime(day, label, laterVisit: false, now: now);
