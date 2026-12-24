import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:hourx_app/features/notifications/push_platform.dart';

class PushOrderLink {
  const PushOrderLink({
    required this.orderNo,
    required this.isPackage,
    required this.event,
    required this.notificationId,
    this.fulfillmentId,
    this.fulfillmentNo,
  });

  final String orderNo;
  final bool isPackage;
  final String event;
  final String notificationId;
  final String? fulfillmentId;
  final String? fulfillmentNo;

  bool get requestsReview => event == 'REVIEW_REQUESTED';

  static PushOrderLink? parse(Map<String, dynamic> data) {
    final orderNo = _identifier(data['orderNo']);
    final kind = data['kind'];
    final event = _identifier(data['event']);
    final id = _identifier(data['notificationId']);
    if (orderNo == null || event == null || id == null) return null;
    if (kind != 'booking' && kind != 'package') return null;
    return PushOrderLink(
      orderNo: orderNo,
      isPackage: kind == 'package',
      event: event,
      notificationId: id,
      fulfillmentId: _identifier(data['fulfillmentId']),
      fulfillmentNo: _identifier(data['fulfillmentNo']),
    );
  }

  static final _safeId = RegExp(r'^[A-Za-z0-9_.:-]{1,128}$');

  static String? _identifier(Object? input) =>
      input is String && _safeId.hasMatch(input) ? input : null;
}

enum PushStatus { off, connecting, active, blocked, retry }

typedef OpenPushOrder = Future<void> Function(PushOrderLink link);
typedef ShowForegroundOrder = void Function(
  PushOrderLink link,
  bool Function() isCurrent,
);

class CustomerPush extends GetxController with WidgetsBindingObserver {
  CustomerPush({
    required this._platform,
    required this._api,
    required this._auth,
    required this._locales,
    required this._store,
    required this._openOrder,
    this._notifyForeground,
  });

  static const _devices = '/api/client/notifications/devices';
  static const _bindingKey = 'push.binding';
  static const _retryDelays = [2, 5, 15, 30];

  final PushPlatform _platform;
  final ApiClient _api;
  final AuthController _auth;
  final LocaleController _locales;
  final KeyValueStore _store;
  final OpenPushOrder _openOrder;
  final ShowForegroundOrder? _notifyForeground;

  final enabled = false.obs;
  final saving = false.obs;
  final status = PushStatus.off.obs;
  final _opened = <String>{};
  final _received = <String>{};
  final _foregroundOrders = StreamController<PushOrderLink>.broadcast();
  Stream<PushOrderLink> get foregroundOrders => _foregroundOrders.stream;

  Session? _owner;
  String? _identity;
  ({String identity, String token})? _binding;
  ({String token, String locale, int revision})? _registered;
  Session? _bindingOwner;
  StreamSubscription<String>? _tokenChanges;
  StreamSubscription<Map<String, dynamic>>? _tapEvents;
  StreamSubscription<Map<String, dynamic>>? _foregroundEvents;
  Worker? _sessionChanges;
  Worker? _localeChanges;
  Future<void> _operations = Future.value();
  Timer? _retryTimer;
  int _retries = 0;
  bool _rotating = false;
  bool _mustRotate = false;

  String _preferenceKey(String identity) => 'push.enabled.$identity';

  @override
  void onInit() {
    super.onInit();
    _restoreBinding();
    _owner = _auth.session.value;
    _identity = _auth.sessionIdentity;
    if (_binding?.identity == _identity) _bindingOwner = _owner;
    _loadPreference();
    WidgetsBinding.instance.addObserver(this);
    _sessionChanges = ever(_auth.session, (_) => _sessionChanged());
    _localeChanges = ever(_locales.locale, (_) => unawaited(syncDevice()));
    _tokenChanges = _platform.tokenChanges.listen((_) {
      if (!_rotating && enabled.value) unawaited(syncDevice());
    });
    _tapEvents = _platform.opened.listen(
      (data) => unawaited(_handleOpen(data)),
    );
    _foregroundEvents = _platform.foreground.listen(_handleForeground);
    unawaited(_handleInitialOpen());
    unawaited(syncDevice(requestPermission: enabled.value));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(syncDevice());
  }

  void _sessionChanged() {
    final priorIdentity = _identity;
    _owner = _auth.session.value;
    _identity = _auth.sessionIdentity;
    _registered = null;
    final changedAccount = priorIdentity != _identity;
    if (changedAccount) {
      if (priorIdentity != null) _mustRotate = true;
      _loadPreference();
      unawaited(_clearDelivered());
    }
    unawaited(syncDevice(requestPermission: changedAccount && enabled.value));
  }

  Future<void> _clearDelivered() async {
    try {
      await _platform.clearDelivered();
    } catch (_) {
      // The backend and Firebase revocation still run.
    }
  }

  void _loadPreference() {
    final identity = _identity;
    enabled.value =
        identity != null &&
        _store.readString(_preferenceKey(identity)) != 'false';
    status.value = enabled.value ? PushStatus.connecting : PushStatus.off;
  }

  void _restoreBinding() {
    final raw = _store.readString(_bindingKey);
    if (raw == null) return;
    try {
      final row = jsonDecode(raw);
      if (row is Map && row['identity'] is String && row['token'] is String) {
        _binding = (
          identity: row['identity'] as String,
          token: row['token'] as String,
        );
      }
    } on FormatException {
      // Treat an invalid row as absent.
    }
  }

  Future<void> setEnabled(bool value) async {
    final identity = _identity;
    if (identity == null || saving.value) return;
    saving.value = true;
    try {
      await _store.writeString(_preferenceKey(identity), '$value');
      if (_identity != identity) return;
      enabled.value = value;
      status.value = value ? PushStatus.connecting : PushStatus.off;
      if (!value) await _clearDelivered();
      await syncDevice(requestPermission: value);
    } catch (_) {
      if (_identity == identity) status.value = PushStatus.retry;
    } finally {
      saving.value = false;
    }
  }

  Future<void> openSettings() async {
    try {
      await _platform.openSettings();
    } catch (_) {
      status.value = PushStatus.retry;
    }
  }

  Future<void> syncDevice({bool requestPermission = false}) {
    _retryTimer?.cancel();
    _retries = 0;
    final permissionOwner = requestPermission ? _owner : null;
    return _queue(() => _reconcile(permissionOwner));
  }

  Future<void> _queue(Future<void> Function() run) {
    return _operations = _operations.then((_) async {
      if (isClosed) return;
      try {
        await run();
      } catch (_) {
        status.value = PushStatus.retry;
        _scheduleRetry();
      }
    });
  }

  Future<void> _reconcile(Session? permissionOwner) async {
    final owner = _owner;
    final identity = _identity;
    final revision = _auth.revision;
    bool current() =>
        revision == _auth.revision && identical(owner, _auth.session.value);
    final prior = _binding;
    if (prior != null &&
        (_mustRotate || prior.identity != identity || !enabled.value)) {
      if (!await _retire(prior.token)) return;
    }
    _mustRotate = false;
    if (!current()) return;
    if (identity == null ||
        owner == null ||
        !owner.isActive ||
        !enabled.value) {
      status.value = PushStatus.off;
      return;
    }

    var permission = await _platform.permission();
    if (!current() || !enabled.value) return;
    if (permission == PushPermission.requestable &&
        identical(permissionOwner, owner)) {
      permission = await _platform.permission(request: true);
    }
    if (!current() || !enabled.value) return;
    if (permission != PushPermission.allowed) {
      if (_binding case (token: final tokenValue, identity: _)) {
        if (!await _retire(tokenValue)) return;
      }
      if (current() && enabled.value) status.value = PushStatus.blocked;
      return;
    }

    final token = await _platform.token();
    if (!current() || !enabled.value) return;
    if (token == null || token.isEmpty) {
      status.value = _retries >= _retryDelays.length
          ? PushStatus.retry
          : PushStatus.connecting;
      _scheduleRetry();
      return;
    }
    final locale = _locales.locale.value.languageCode;
    if (_registered == (token: token, locale: locale, revision: revision)) {
      status.value = PushStatus.active;
      return;
    }
    final oldToken = _binding?.token;
    if (oldToken != null && oldToken != token) {
      await _revokeBackend(oldToken, _bindingOwner);
    }
    if (!current() || !enabled.value) return;
    // Persist before sending the request so logout can revoke even if its
    // response is lost, or the process ends while registration is in flight.
    _binding = (identity: identity, token: token);
    _bindingOwner = owner;
    await _store.writeString(
      _bindingKey,
      jsonEncode({'identity': identity, 'token': token}),
    );
    try {
      await _api.putForSession(
        _devices,
        {'token': token, 'platform': _platform.name, 'locale': locale},
        session: owner,
        revision: revision,
      );
    } on ApiException catch (error) {
      if (error.code != 'PUSH_REGISTRATION_STALE') rethrow;
      if (await _retire(token)) _scheduleRetry();
      return;
    }
    if (current() && enabled.value) {
      _registered = (token: token, locale: locale, revision: revision);
      status.value = PushStatus.active;
    }
  }

  Future<bool> _retire(String token) async {
    _registered = null;
    _rotating = true;
    final backend = _revokeBackend(token, _bindingOwner);
    try {
      // Also invalidate the FCM token when the session is expired or the
      // backend is unreachable. A new account obtains a new device token.
      await _platform.deleteToken().timeout(const Duration(seconds: 8));
      await backend;
      await _store.writeString(_bindingKey, null);
      _binding = null;
      _bindingOwner = null;
      return true;
    } catch (_) {
      await backend;
      status.value = PushStatus.retry;
      _scheduleRetry();
      return false;
    } finally {
      _rotating = false;
    }
  }

  Future<void> _revokeBackend(String token, Session? owner) async {
    if (owner == null) return;
    try {
      await _api.revokePushDevice(token, owner);
    } catch (_) {
      // Firebase token invalidation handles cleanup if authorization expired.
    }
  }

  void _scheduleRetry() {
    if (_retryTimer?.isActive == true || _retries >= _retryDelays.length) {
      return;
    }
    _retryTimer = Timer(Duration(seconds: _retryDelays[_retries++]), () {
      unawaited(_queue(() => _reconcile(null)));
    });
  }

  Future<void> _handleInitialOpen() async {
    try {
      final data = await _platform.initialOpen();
      if (data != null) await _handleOpen(data);
    } catch (_) {
      // Opening the app remains available if the provider cannot read the tap.
    }
  }

  Future<void> _handleOpen(Map<String, dynamic> data) async {
    final link = PushOrderLink.parse(data);
    if (link == null || isClosed || !_opened.add(link.notificationId)) return;
    if (_opened.length > 50) _opened.remove(_opened.first);
    await _openOrder(link);
  }

  void _handleForeground(Map<String, dynamic> data) {
    final owner = _owner;
    final revision = _auth.revision;
    bool current() =>
        !isClosed &&
        enabled.value &&
        status.value == PushStatus.active &&
        _registered?.revision == revision &&
        _auth.revision == revision &&
        owner?.isActive == true &&
        identical(owner, _auth.session.value);

    final link = PushOrderLink.parse(data);
    if (link == null || !current() || !_received.add(link.notificationId)) {
      return;
    }
    if (_received.length > 50) _received.remove(_received.first);
    _foregroundOrders.add(link);
    try {
      _notifyForeground?.call(link, current);
    } catch (_) {
      // The order can still be opened and the foreground view refreshed.
    }
  }

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    _retryTimer?.cancel();
    _sessionChanges?.dispose();
    _localeChanges?.dispose();
    unawaited(_tokenChanges?.cancel());
    unawaited(_tapEvents?.cancel());
    unawaited(_foregroundEvents?.cancel());
    unawaited(_foregroundOrders.close());
    super.onClose();
  }
}
