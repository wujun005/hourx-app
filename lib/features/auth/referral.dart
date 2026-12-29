import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:hourx_app/core/format/input_digits.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:uuid/uuid.dart';

final _code = RegExp(r'^[A-Za-z0-9_-]{1,32}$');
final _trial = RegExp(r'^HX-FREE-(?:[A-Z0-9]{1,12}-)?[A-Z0-9]{12}$');
final _clickIdFormat = RegExp(r'^[a-f0-9]{32}$');

String? _normalize(String value) {
  final trimmed = normalizeDigits(value.trim());
  if (!_code.hasMatch(trimmed)) return null;
  final upper = trimmed.toUpperCase();
  return _trial.hasMatch(upper) ? null : upper;
}

/// Accept a bare channel code, a storefront URL or the H5 hash route. Never
/// interpret freeCode, couponCode, login redirects or arbitrary hosts as refs.
String? parseReferral(String input, {bool appLinkOnly = false}) {
  final value = input.trim();
  if (value.isEmpty || value.length > 4096) return null;
  if (!appLinkOnly && _code.hasMatch(normalizeDigits(value))) {
    return _normalize(value);
  }
  try {
    final uri = Uri.parse(value);
    if (uri.userInfo.isNotEmpty || uri.hasPort) return null;
    final app =
        uri.scheme == 'hourxhome' &&
        uri.host == 'referral' &&
        (uri.path.isEmpty || uri.path == '/') &&
        !uri.hasFragment;
    final web =
        !appLinkOnly &&
        uri.scheme == 'https' &&
        (uri.host == 'hourxhome.com' || uri.host == 'www.hourxhome.com');
    if (!app && !web) return null;
    final refs = [...?uri.queryParametersAll['ref']];
    if (web && uri.fragment.startsWith('/')) {
      final route = Uri.parse(uri.fragment);
      if (route.hasAuthority) return null;
      refs.addAll(route.queryParametersAll['ref'] ?? const []);
    }
    return refs.length == 1 ? _normalize(refs.single) : null;
  } on FormatException {
    return null;
  }
}

/// A draft belongs to the current signed-out visit, not the next person who
/// signs into this installation. Only the random installation ID is persisted.
class ReferralDraft extends GetxService {
  ReferralDraft([this._store]) {
    input.addListener(_edited);
  }

  static ReferralDraft get current => Get.isRegistered<ReferralDraft>()
      ? Get.find<ReferralDraft>()
      : Get.put(ReferralDraft(), permanent: true);

  final input = TextEditingController();
  final errorKey = RxnString();
  final KeyValueStore? _store;
  String? _prefill;
  String? _clickId;
  String _previousText = '';
  String? _device;

  String? get code => parseReferral(input.text);
  String? get clickId => _prefill == input.text ? _clickId : null;

  void _edited() {
    if (input.text == _previousText) return;
    _acceptInitial = false;
    final pasted = input.text.length - _previousText.length > 1;
    _previousText = input.text;
    errorKey.value = null;
    if (input.text != _prefill) {
      _prefill = null;
      _clickId = null;
    }
    if (pasted && input.text.contains('://')) {
      final ref = code;
      if (ref != null) {
        input.value = TextEditingValue(
          text: ref,
          selection: TextSelection.collapsed(offset: ref.length),
        );
      }
    }
  }

  bool validate() {
    final value = code;
    if (value == null && input.text.trim().isNotEmpty) {
      errorKey.value = 'auth.invalidReferral';
      return false;
    }
    if (value != null && value != input.text) input.text = value;
    errorKey.value = null;
    return true;
  }

  void clear() {
    _acceptInitial = false;
    _prefill = null;
    _clickId = null;
    input.clear();
    errorKey.value = null;
  }

  void _receive(String link, bool Function() signedIn) {
    if (isClosed || signedIn()) return;
    // The website already logged the visit. Forward its ID only for an
    // untouched app-link prefill, never for manual entries or pasted URLs.
    _clickId = null;
    final ref = parseReferral(link, appLinkOnly: true);
    if (ref == null || (input.text.isNotEmpty && _prefill == null)) return;
    final ids = Uri.parse(link.trim()).queryParametersAll['clickId'];
    if (ids != null && ids.length == 1 && _clickIdFormat.hasMatch(ids.single)) {
      _clickId = ids.single;
    }
    _prefill = ref;
    input.text = ref;
  }

  static const _channel = MethodChannel('hourx/referral');
  bool _listening = false;
  bool _acceptInitial = false;

  Future<void> listenForLinks({required bool Function() signedIn}) async {
    if (_listening) return;
    _listening = true;
    // A late initial link belongs to the launch session only.
    _acceptInitial = !signedIn() && input.text.isEmpty;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onLink' && call.arguments is String) {
        _acceptInitial = false;
        _receive(call.arguments as String, signedIn);
      }
    });
    try {
      final initial = await _channel.invokeMethod<String>('takeInitialLink');
      if (_acceptInitial && initial != null) _receive(initial, signedIn);
    } on MissingPluginException {
      // Manual entry is available even without a native link handler.
    } on PlatformException {
      // Optional link delivery must never block startup or login.
    }
  }

  static const _key = 'hourx.referral.device';
  static final _deviceFormat = RegExp(r'^[0-9a-f]{32}$');

  String get deviceId {
    if (_device != null) return _device!;
    try {
      final previous = _store?.readString(_key);
      if (previous != null && _deviceFormat.hasMatch(previous)) {
        return _device = previous;
      }
    } catch (_) {
      // Continue with an in-memory ID if local storage is unavailable.
    }
    final id = _device = const Uuid().v4().replaceAll('-', '');
    final store = _store;
    if (store != null) {
      unawaited(
        Future.sync(() => store.writeString(_key, id)).catchError((_) {}),
      );
    }
    return id;
  }

  @override
  void onClose() {
    if (_listening) _channel.setMethodCallHandler(null);
    input.dispose();
    super.onClose();
  }
}
