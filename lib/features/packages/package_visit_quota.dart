/// Only new packages have a single visit limit across all included services.
/// Never infer that counting mode from a legacy aggregate redeemTimes.
int? packageVisitLimit(Map source) {
  final view = source['packageView'];
  final snapshot = source['packageSnapshot'];
  for (final value in [
    if (view is Map) view['visitNumber'],
    source['visitNumber'],
    if (snapshot is Map) snapshot['visitNumber'],
  ]) {
    final count = num.tryParse('$value');
    if (count != null && count.isFinite && count > 0 && count % 1 == 0) {
      return count.toInt();
    }
  }
  return null;
}

/// Called on the flattened order view. Cancelled visits count as occupied.
int? packageRemainingVisits(Map order, int limit) {
  final remaining = int.tryParse('${order['remainingTimes']}');
  if (remaining != null && remaining >= 0) return remaining.clamp(0, limit);
  final occupied = int.tryParse('${order['occupiedTimes']}');
  return occupied != null && occupied >= 0
      ? (limit - occupied).clamp(0, limit)
      : null;
}

/// Older bundles deliver services together, so count the longest line.
/// Package names are only a compatibility fallback for older catalog lists.
int packageVisitCount(Map source) {
  int positive(dynamic value) {
    final n = num.tryParse('$value');
    return n != null && n.isFinite && n > 0 && n % 1 == 0 ? n.toInt() : 0;
  }

  final limit = packageVisitLimit(source);
  if (limit != null) return limit;
  final items = source['items'];
  final counts = (items is List ? items.whereType<Map>() : const <Map>[])
      .map((item) => positive(item['redeemTimes']))
      .where((count) => count > 0)
      .toList();
  if (counts.isNotEmpty) return counts.reduce((a, b) => a > b ? a : b);
  final names = [
    source['packageName'],
    if (source['nameI18n'] is Map) ...(source['nameI18n'] as Map).values,
  ];
  final named = <int>[];
  for (final name in names.whereType<String>()) {
    if (RegExp(r'\beach\b', caseSensitive: false).hasMatch(name) ||
        name.contains('各')) {
      continue;
    }
    final matches = RegExp(
      r'(\d+)\s*(?:visits?|次上门|次)',
      caseSensitive: false,
    ).allMatches(name).toList();
    if (matches.length == 1 && positive(matches.single.group(1)) > 0) {
      named.add(positive(matches.single.group(1)));
    }
  }
  final total = named.isNotEmpty && named.every((count) => count == named.first)
      ? named.first
      : 0;
  final stored = positive(source['redeemTimes']);
  return total > 0 && stored > total ? total : (stored > 0 ? stored : total);
}
