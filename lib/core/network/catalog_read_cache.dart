class CatalogReadScopeChanged implements Exception {
  const CatalogReadScopeChanged();
}

/// Bounded, short-lived memory for public display JSON only. Quotes, inventory,
/// availability, orders, payments and contact details must never enter here.
class CatalogReadCache {
  CatalogReadCache({
    this.maxEntries = 24,
    this.maxEstimatedBytes = 2 << 20,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;
  final int maxEntries;
  final int maxEstimatedBytes;
  final DateTime Function() _now;
  final _entries = <String, _CatalogEntry>{};
  final _pending = <String, Future<dynamic>>{};
  Object? _scope;
  int _generation = 0;
  int _bytes = 0;
  int get entryCount => _entries.length;
  int get estimatedBytes => _bytes;

  void clear() {
    _generation++;
    _entries.clear();
    _pending.clear();
    _bytes = 0;
  }

  Future<dynamic> read(
    String key, {
    required Object scope,
    required Object Function() currentScope,
    required Future<dynamic> Function() fetch,
    required Duration ttl,
    bool force = false,
  }) {
    if (_scope != scope) {
      clear();
      _scope = scope;
    }
    final entry = _entries.remove(key);
    if (entry != null) {
      _bytes -= entry.bytes;
      if (!force && _now().isBefore(entry.expiresAt)) {
        _entries[key] = entry;
        _bytes += entry.bytes;
        return Future.value(entry.value);
      }
    }
    final existing = _pending[key];
    if (existing != null) return existing;
    final generation = _generation;
    late final Future<dynamic> pending;
    pending = Future<dynamic>.sync(fetch)
        .then((data) {
          if (generation != _generation || currentScope() != scope) {
            throw const CatalogReadScopeChanged();
          }
          final value = _freeze(data);
          final bytes = _estimate(value);
          if (ttl > Duration.zero &&
              maxEntries > 0 &&
              bytes <= maxEstimatedBytes) {
            while (_entries.isNotEmpty &&
                (_entries.length >= maxEntries ||
                    _bytes + bytes > maxEstimatedBytes)) {
              _bytes -= _entries.remove(_entries.keys.first)!.bytes;
            }
            _entries[key] = _CatalogEntry(value, _now().add(ttl), bytes);
            _bytes += bytes;
          }
          return value;
        })
        .whenComplete(() {
          if (identical(_pending[key], pending)) _pending.remove(key);
        });
    _pending[key] = pending;
    return pending;
  }
}

class _CatalogEntry {
  const _CatalogEntry(this.value, this.expiresAt, this.bytes);
  final dynamic value;
  final DateTime expiresAt;
  final int bytes;
}

dynamic _freeze(dynamic value) {
  if (value is Map) {
    return Map<String, dynamic>.unmodifiable({
      for (final entry in value.entries) '${entry.key}': _freeze(entry.value),
    });
  }
  if (value is List) return List<dynamic>.unmodifiable(value.map(_freeze));
  return value;
}

int _estimate(dynamic value) {
  if (value is String) return 32 + value.length * 2;
  if (value is Map) {
    return 64 +
        value.entries.fold<int>(
          0,
          (sum, entry) => sum + _estimate(entry.key) + _estimate(entry.value),
        );
  }
  if (value is List) {
    return 32 + value.fold<int>(0, (sum, item) => sum + 8 + _estimate(item));
  }
  return 16;
}
