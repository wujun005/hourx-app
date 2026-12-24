import 'dart:async';
import 'dart:convert';

import 'package:get/get.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/catalog/live_catalog.dart';

class MapPlace {
  const MapPlace(this.id, this.titleKey, this.subtitleKey, this.x, this.y);

  final String id;
  final String titleKey;
  final String subtitleKey;
  final double x;
  final double y;
}

const mapPlaces = <MapPlace>[
  MapPlace('marina', 'place.marina', 'place.marinaSub', 0, 0),
  MapPlace('residence', 'place.residence', 'place.residenceSub', 36, 28),
  MapPlace('mall', 'place.mall', 'place.mallSub', -78, 36),
  MapPlace('walk', 'place.walk', 'place.walkSub', 72, -16),
  MapPlace('jbr', 'place.jbr', 'place.jbrSub', 18, -96),
  MapPlace('ain', 'place.ain', 'place.ainSub', -36, -150),
];

class SavedAddress {
  const SavedAddress({
    required this.id,
    required this.label,
    required this.title,
    required this.line,
    required this.building,
    required this.unit,
    required this.firstName,
    required this.lastName,
    required this.phone,
    required this.access,
    required this.placeId,
    this.community = '',
    this.dialCode = '+971',
    this.latitude,
    this.longitude,
  });

  final String id;
  final String label;
  final String title;
  final String line;
  final String building;
  final String unit;
  final String firstName;
  final String lastName;
  final String phone;
  final String access;
  final String placeId;
  final String community;
  final String dialCode;
  final double? latitude;
  final double? longitude;

  String get contactName {
    final name = [
      firstName.trim(),
      lastName.trim(),
    ].where((part) => part.isNotEmpty && part != '-').join(' ');
    return name.isEmpty ? title : name;
  }

  String get formattedLine {
    final seen = <String>{};
    final parts = <String>[];
    for (final part in [community, line, building, unit]) {
      final text = part.trim();
      if (text.isEmpty || !seen.add(text)) continue;
      parts.add(text);
    }
    return parts.join(', ');
  }

  String get phoneLabel {
    final raw = phone.trim();
    if (raw.isEmpty) return '';
    if (raw.startsWith('+') || raw.startsWith(dialCode)) return raw;
    return '$dialCode $raw';
  }

  String get category {
    if (label == 'office') return 'office';
    if (label == 'other' || label == 'others') return 'other';
    return 'home';
  }

  SavedAddress copyWith({String? id}) {
    return SavedAddress(
      id: id ?? this.id,
      label: label,
      title: title,
      line: line,
      building: building,
      unit: unit,
      firstName: firstName,
      lastName: lastName,
      phone: phone,
      access: access,
      placeId: placeId,
      community: community,
      dialCode: dialCode,
      latitude: latitude,
      longitude: longitude,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'title': title,
    'line': line,
    'building': building,
    'unit': unit,
    'firstName': firstName,
    'lastName': lastName,
    'phone': phone,
    'access': access,
    'placeId': placeId,
    'community': community,
    'dialCode': dialCode,
    'latitude': latitude,
    'longitude': longitude,
  };

  static SavedAddress? tryParse(Map<String, dynamic> json) {
    final id = json['id']?.toString() ?? '';
    final title = json['title']?.toString() ?? '';
    if (id.isEmpty || title.isEmpty) return null;
    return SavedAddress(
      id: id,
      label: json['label']?.toString() ?? 'home',
      title: title,
      line: json['line']?.toString() ?? '',
      building: json['building']?.toString() ?? '',
      unit: json['unit']?.toString() ?? '',
      firstName: json['firstName']?.toString() ?? '',
      lastName: json['lastName']?.toString() ?? '',
      phone: json['phone']?.toString() ?? '',
      access: json['access']?.toString() ?? '',
      placeId: json['placeId']?.toString() ?? 'marina',
      community: json['community']?.toString() ?? '',
      dialCode: json['dialCode']?.toString() ?? '+971',
      latitude: _coord(json['latitude']),
      longitude: _coord(json['longitude']),
    );
  }
}

class AddressBook extends GetxController {
  AddressBook(this._store, {this.eagerSync = true, DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final KeyValueStore _store;
  final bool eagerSync;
  final DateTime Function() _now;
  static const navigationFreshness = Duration(seconds: 20);
  DateTime? _loadedAt;
  static const storageKey = 'address.book';
  final saved = <SavedAddress>[].obs;
  final selectedId = RxnString();
  final pinId = 'marina'.obs;
  final loading = false.obs;
  final error = RxnString();
  final deleting = <String>{}.obs;
  Worker? _authWorker;
  String? _identity;
  var _epoch = 0;
  var _dataRevision = 0;
  Future<void>? _syncTask;
  final _writes = <String, Future<void>>{};

  AuthController? get _auth =>
      Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;
  String get _scopedKey =>
      '$storageKey.${Uri.encodeComponent(_identity ?? 'guest')}';

  @override
  void onInit() {
    super.onInit();
    _restoreScope();
    final auth = _auth;
    if (auth != null) {
      _authWorker = ever(auth.session, (_) {
        _restoreScope();
        if (eagerSync) unawaited(syncRemote());
      });
    }
    // The old shared cache has no owner information. Never import another
    // account's contacts into the current account or the guest address book.
    unawaited(_store.writeString(storageKey, null).catchError((_) {}));
    if (eagerSync) unawaited(syncRemote());
  }

  void _restoreScope() {
    _epoch++;
    _dataRevision++;
    _syncTask = null;
    _loadedAt = null;
    loading.value = false;
    error.value = null;
    deleting.clear();
    _identity = _auth?.sessionIdentity;
    saved.clear();
    selectedId.value = null;
    pinId.value = 'marina';
    final raw = _store.readString(_scopedKey);
    if (raw == null) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final pin = decoded['pin']?.toString();
      if (mapPlaces.any((place) => place.id == pin)) pinId.value = pin!;
      final items = decoded['items'];
      if (items is! List) return;
      saved.assignAll(
        [
          for (final item in items)
            if (item is Map)
              SavedAddress.tryParse(item.cast<String, dynamic>()),
        ].whereType<SavedAddress>(),
      );
      final selected = decoded['selected']?.toString();
      selectedId.value = saved.any((item) => item.id == selected)
          ? selected
          : saved.firstOrNull?.id;
    } catch (_) {
      saved.clear();
    }
  }

  /// Navigation may show a recent list; booking keeps using syncRemote(), which
  /// always refreshes the authoritative list before selecting an address.
  Future<void> ensureFresh() {
    if (_loadedAt != null &&
        error.value == null &&
        !_now().isBefore(_loadedAt!) &&
        _now().difference(_loadedAt!) < navigationFreshness) {
      return Future.value();
    }
    return syncRemote();
  }

  void _invalidateRemote() {
    _dataRevision++;
    _syncTask = null;
    _loadedAt = null;
    loading.value = false;
  }

  Future<void> syncRemote() {
    if (_auth?.isLoggedIn != true || !Get.isRegistered<ApiClient>()) {
      return Future.value();
    }
    return _syncTask ??= _loadRemote(_epoch, _dataRevision);
  }

  Future<void> _loadRemote(int epoch, int dataRevision) async {
    loading.value = true;
    error.value = null;
    try {
      final data = await Get.find<ApiClient>().get('/client/address/list');
      if (epoch != _epoch || dataRevision != _dataRevision || isClosed) return;
      final list = data is List
          ? data
          : data is Map
          ? data['records'] ?? data['list'] ?? data['rows'] ?? data['data']
          : null;
      if (list is! List) throw ApiException('addr.loadFailed'.tr);
      final addresses = [for (final row in mapList(list)) _savedFromApi(row)]
          .whereType<SavedAddress>()
          .toList();
      if (addresses.isEmpty && list.isNotEmpty) {
        throw ApiException('addr.loadFailed'.tr);
      }
      // The server list is authoritative, including an empty list or a remote
      // deletion. Merging it with stale cache entries resurrects old addresses.
      saved.assignAll(addresses);
      if (!saved.any((item) => item.id == selectedId.value)) {
        selectedId.value = saved.firstOrNull?.id;
      }
      await _persist();
      if (epoch == _epoch && dataRevision == _dataRevision && !isClosed) {
        _loadedAt = _now();
      }
    } catch (exception) {
      if (epoch == _epoch && dataRevision == _dataRevision && !isClosed) {
        error.value = exception is ApiException
            ? exception.message
            : 'addr.loadFailed'.tr;
      }
    } finally {
      if (epoch == _epoch && dataRevision == _dataRevision && !isClosed) {
        loading.value = false;
        _syncTask = null;
      }
    }
  }

  void _checkEpoch(int epoch) {
    if (epoch != _epoch || isClosed) throw ApiException('auth.failed'.tr);
  }

  Future<SavedAddress> upload(SavedAddress address) async {
    final epoch = _epoch;
    final data = await Get.find<ApiClient>().post(
      '/client/address/add',
      _addressPayload(address),
    );
    _checkEpoch(epoch);
    final rawId = data is num || data is String
        ? data
        : data is Map
        ? data['id']
        : null;
    final id = rawId?.toString().trim();
    if (id == null || id.isEmpty) throw ApiException('addr.saveFailed'.tr);
    return address.copyWith(id: id);
  }

  Future<void> create(SavedAddress address) async {
    final epoch = _epoch;
    final next = _auth?.isLoggedIn == true ? await upload(address) : address;
    _checkEpoch(epoch);
    await add(next);
  }

  Future<void> saveChanges(SavedAddress address) async {
    final epoch = _epoch;
    if (_auth?.isLoggedIn == true && Get.isRegistered<ApiClient>()) {
      await Get.find<ApiClient>().post('/client/address/update', {
        ..._addressPayload(address),
        'id': int.tryParse(address.id) ?? address.id,
      });
    }
    _checkEpoch(epoch);
    _invalidateRemote();
    final index = saved.indexWhere((item) => item.id == address.id);
    if (index >= 0) {
      saved[index] = address;
    } else {
      saved.insert(0, address);
    }
    selectedId.value = address.id;
    await _persist();
  }

  MapPlace get pin => mapPlaces.firstWhere(
    (place) => place.id == pinId.value,
    orElse: () => mapPlaces.first,
  );

  SavedAddress? get selected =>
      saved.firstWhereOrNull((item) => item.id == selectedId.value);

  String displayTitle() => selected?.title ?? pin.titleKey.tr;
  String displayLine() {
    final current = selected;
    return current != null && current.line.isNotEmpty
        ? current.line
        : pin.subtitleKey.tr;
  }

  Future<void> setPin(String id) async {
    if (!mapPlaces.any((place) => place.id == id)) return;
    pinId.value = id;
    await _persist();
  }

  Future<void> add(SavedAddress address) async {
    _invalidateRemote();
    saved.removeWhere((item) => item.id == address.id);
    saved.insert(0, address);
    selectedId.value = address.id;
    if (mapPlaces.any((place) => place.id == address.placeId)) {
      pinId.value = address.placeId;
    }
    await _persist();
  }

  Future<void> remove(String id) async {
    if (deleting.contains(id)) return;
    final epoch = _epoch;
    deleting.add(id);
    try {
      if (_auth?.isLoggedIn == true && Get.isRegistered<ApiClient>()) {
        await Get.find<ApiClient>().post('/client/address/delete', {
          'id': int.tryParse(id) ?? id,
        });
      }
      _checkEpoch(epoch);
      _invalidateRemote();
      saved.removeWhere((item) => item.id == id);
      if (selectedId.value == id) selectedId.value = saved.firstOrNull?.id;
      await _persist();
    } finally {
      if (epoch == _epoch) deleting.remove(id);
    }
  }

  Future<void> select(String id) async {
    final current = saved.firstWhereOrNull((item) => item.id == id);
    if (current == null) return;
    selectedId.value = id;
    if (mapPlaces.any((place) => place.id == current.placeId)) {
      pinId.value = current.placeId;
    }
    await _persist();
  }

  Future<void> _writeKey(String key, String? value) {
    final next = (_writes[key] ?? Future<void>.value())
        .catchError((_) {})
        .then((_) => _store.writeString(key, value));
    _writes[key] = next;
    return next;
  }

  /// A completed account deletion must remove the captured owner's disk data,
  /// after any writes already queued for that owner, without touching a guest
  /// or another account that is now active.
  Future<void> clearForIdentity(String identity) {
    if (_identity == identity) {
      _epoch++;
      _invalidateRemote();
      saved.clear();
      selectedId.value = null;
    }
    return _writeKey('$storageKey.${Uri.encodeComponent(identity)}', null);
  }

  Future<void> _persist() => _writeKey(
    _scopedKey,
    jsonEncode({
      'pin': pinId.value,
      'selected': selectedId.value,
      'items': [for (final item in saved) item.toJson()],
    }),
  );

  @override
  void onClose() {
    _epoch++;
    _authWorker?.dispose();
    super.onClose();
  }
}

SavedAddress? _savedFromApi(Map<String, dynamic> row) {
  final id = row['id']?.toString() ?? '';
  if (id.isEmpty) return null;
  final fullName = (row['fullName'] ?? '').toString().trim();
  final rawFirst = (row['firstName'] ?? '').toString().trim();
  final rawLast = (row['lastName'] ?? '').toString().trim();
  final names = fullName.isNotEmpty
      ? _splitName(fullName)
      : (first: rawFirst, last: rawLast == '-' ? '' : rawLast);
  final building = (row['building'] ?? '').toString().trim();
  final address = (row['address'] ?? '').toString().trim();
  final community = (row['community'] ?? row['district'] ?? '')
      .toString()
      .trim();
  final title = building.isNotEmpty
      ? building
      : (address.isNotEmpty ? address : community);
  if (title.isEmpty) return null;
  final category = (row['category'] ?? 'home').toString();
  return SavedAddress(
    id: id,
    label: category == 'others' ? 'other' : category,
    title: title,
    line: address,
    building: building.isEmpty ? title : building,
    unit: (row['roomNo'] ?? '').toString(),
    firstName: names.first,
    lastName: names.last,
    phone: (row['phone'] ?? '').toString(),
    access: (row['additionalNotes'] ?? '').toString(),
    placeId: 'marina',
    community: community,
    dialCode: (row['phoneCountryCode'] ?? '+971').toString(),
    latitude: _coord(row['latitude']),
    longitude: _coord(row['longitude']),
  );
}

Map<String, dynamic> _addressPayload(SavedAddress address) {
  final names = address.firstName.trim().isEmpty
      ? _splitName(address.contactName)
      : (first: address.firstName.trim(), last: address.lastName.trim());
  final fullName = [
    names.first,
    names.last,
  ].where((part) => part.isNotEmpty && part != '-').join(' ');
  return {
    'fullName': fullName.isEmpty ? address.title : fullName,
    'firstName': names.first.isEmpty ? address.title : names.first,
    'lastName': names.last.isEmpty ? '-' : names.last,
    'phoneCountryCode': address.dialCode,
    'phone': address.phone,
    'address': address.line.isEmpty ? address.title : address.line,
    'building': address.building,
    'roomNo': address.unit,
    'community': address.community,
    if (address.latitude != null) 'latitude': address.latitude,
    if (address.longitude != null) 'longitude': address.longitude,
    'additionalNotes': address.access,
    'category': address.label == 'other' ? 'others' : address.label,
  };
}

double? _coord(dynamic value) {
  if (value is num) return value.toDouble();
  return double.tryParse('${value ?? ''}');
}

({String first, String last}) _splitName(String full) {
  final parts = full
      .trim()
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty)
      .toList();
  if (parts.length < 2) return (first: full.trim(), last: '');
  return (first: parts.first, last: parts.sublist(1).join(' '));
}
