import 'dart:async';
import 'dart:convert';

import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/auth/auth_service.dart';

class BookingDraft {
  const BookingDraft({
    required this.id,
    required this.title,
    required this.priceAed,
    required this.day,
    required this.slot,
    required this.address,
    required this.contact,
    required this.note,
    this.serviceId = '',
    this.totalAed,
  });

  final String id;
  final String title;
  final int priceAed;
  final DateTime day;
  final String slot;
  final String address;
  final String contact;
  final String note;
  final String serviceId;
  final double? totalAed;

  double get charge => totalAed ?? priceAed.toDouble();

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'priceAed': priceAed,
    'day':
        '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}',
    'slot': slot,
    'address': address,
    'contact': contact,
    'note': note,
    'serviceId': serviceId,
    'totalAed': totalAed,
  };

  static BookingDraft? tryParse(Map<String, dynamic> json) {
    final id = json['id']?.toString() ?? '';
    final title = json['title']?.toString() ?? '';
    final day = DateTime.tryParse(json['day']?.toString() ?? '');
    final slot = json['slot']?.toString() ?? '';
    if (id.isEmpty || title.isEmpty || day == null || slot.isEmpty) return null;
    final price = json['priceAed'];
    return BookingDraft(
      id: id,
      title: title,
      priceAed: price is num ? price.toInt() : int.tryParse('$price') ?? 0,
      day: DateTime(day.year, day.month, day.day),
      slot: slot,
      address: json['address']?.toString() ?? '',
      contact: json['contact']?.toString() ?? '',
      note: json['note']?.toString() ?? '',
      serviceId: json['serviceId']?.toString() ?? '',
      totalAed: json['totalAed'] is num
          ? (json['totalAed'] as num).toDouble()
          : double.tryParse('${json['totalAed'] ?? ''}'),
    );
  }
}

class BookingRequest {
  const BookingRequest({required this.title, required this.priceAed});

  final String title;
  final int priceAed;
}

class BookingStore {
  BookingStore(this._store, {AuthController? auth}) : _auth = auth {
    if (auth != null) {
      // Older shared drafts contain contact/address data without an owner.
      unawaited(_store.writeString(storageKey, null).catchError((_) {}));
    }
  }

  final KeyValueStore _store;
  final AuthController? _auth;
  final _writes = <String, Future<void>>{};
  String get _key => _auth == null
      ? storageKey
      : '$storageKey.${Uri.encodeComponent(_auth.sessionIdentity ?? 'guest')}';
  static const storageKey = 'booking.drafts';

  List<BookingDraft> read() {
    final raw = _store.readString(_key);
    if (raw == null) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return [
        for (final item in decoded)
          if (item is Map) BookingDraft.tryParse(item.cast<String, dynamic>()),
      ].whereType<BookingDraft>().toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  Future<void> add(BookingDraft draft) {
    return _write([draft, ...read().where((item) => item.id != draft.id)]);
  }

  Future<void> remove(String id) {
    return _write([
      for (final item in read())
        if (item.id != id) item,
    ]);
  }

  Future<void> _write(List<BookingDraft> drafts) {
    return _writeKey(
      _key,
      drafts.isEmpty
          ? null
          : jsonEncode([for (final item in drafts) item.toJson()]),
    );
  }

  Future<void> clearForIdentity(String identity) =>
      _writeKey('$storageKey.${Uri.encodeComponent(identity)}', null);

  Future<void> _writeKey(String key, String? value) {
    final next = (_writes[key] ?? Future<void>.value())
        .catchError((_) {})
        .then((_) => _store.writeString(key, value));
    _writes[key] = next;
    return next;
  }
}

const bookingSlots = <String>[
  '08:00–10:00',
  '10:00–12:00',
  '12:00–14:00',
  '14:00–16:00',
  '16:00–18:00',
  '18:00–20:00',
];
