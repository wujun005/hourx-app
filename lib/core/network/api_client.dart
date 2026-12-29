import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:get/get.dart' hide FormData, Response;
import 'package:hourx_app/core/config/app_config.dart';
import 'package:hourx_app/core/network/catalog_read_cache.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/auth/referral.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';

const _sessionSnapshotKey = 'hourx.boundSessionSnapshot';
// Only these two calls can create a new customer. Sending a verification
// code, signing in with a password and checking out never assign a channel.
const _registrationPaths = {
  '/api/client/auth/loginByVerifyCode',
  '/api/client/auth/registerByEmailPhone',
};
const _trialPaths = {
  '/client/coupon/verify',
  '/client/order/coupon',
  '/client/order/place',
  '/client/order/placePackage',
  '/client/cart/checkout',
  '/client/payment/create',
};
const _nonTabbyPaymentPaths = {
  '/client/payment/create',
  '/client/payment/setup-intent',
  '/client/cart/checkout',
  '/client/order/addon/payment',
};

class ApiException implements Exception {
  ApiException(this.message, {this.statusCode, this.code, this.data});

  final String message;
  final int? statusCode;
  final String? code;
  final dynamic data;

  @override
  String toString() => message;
}

class _ApiSessionSnapshot {
  const _ApiSessionSnapshot(this.auth, this.session, this.revision);
  final AuthController auth;
  final Session session;
  final int revision;

  bool get current =>
      Get.isRegistered<AuthController>() &&
      identical(Get.find<AuthController>(), auth) &&
      auth.revision == revision &&
      identical(auth.session.value, session) &&
      session.isActive;

  void bind(RequestOptions options) {
    final type = session.tokenType?.trim();
    options.headers['Authorization'] =
        '${type == null || type.isEmpty ? 'Bearer' : type} ${session.token}';
    options.extra['hourx.authRevision'] = revision;
    options.extra['hourx.authToken'] = session.token;
  }
}

ApiException _changedSession() =>
    ApiException('auth.sessionChanged'.tr, code: 'API_SESSION_CHANGED');

/// An async interceptor can pause after initial authentication. Guard the
/// adapter boundary as well, before any session-bound bytes reach the network.
class _SessionBoundAdapter implements HttpClientAdapter {
  _SessionBoundAdapter(this.delegate);
  final HttpClientAdapter delegate;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    final snapshot = options.extra[_sessionSnapshotKey];
    if (snapshot is _ApiSessionSnapshot) {
      if (!snapshot.current) {
        return Future.error(
          DioException(
            requestOptions: options,
            type: DioExceptionType.cancel,
            error: _changedSession(),
          ),
        );
      }
      snapshot.bind(options);
    }
    return delegate.fetch(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) => delegate.close(force: force);
}

class ApiClient {
  ApiClient({Dio? dio, String? baseUrl}) : _dio = dio ?? _create(baseUrl) {
    if (_dio.httpClientAdapter is! _SessionBoundAdapter) {
      _dio.httpClientAdapter = _SessionBoundAdapter(_dio.httpClientAdapter);
    }
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final sandboxOnly =
              AppConfig.tabbySandbox &&
              options.method != 'GET' &&
              _nonTabbyPaymentPaths.contains(options.path);
          // Keep status reconciliation available for existing transactions.
          final disabledCheckout =
              !AppConfig.tabbyEnabled &&
              (options.path == '/client/payment/tabby/availability' ||
                  options.path == '/client/payment/tabby/session');
          if (sandboxOnly || disabledCheckout) {
            handler.reject(
              DioException(
                requestOptions: options,
                error: ApiException(
                  (AppConfig.tabbyEnabled
                          ? 'pay.tabbySandboxOnly'
                          : 'pay.missing')
                      .tr,
                  code: sandboxOnly
                      ? 'TABBY_SANDBOX_ONLY'
                      : 'PAYMENT_METHOD_DISABLED',
                ),
              ),
            );
            return;
          }
          final snapshot = options.extra[_sessionSnapshotKey];
          if (snapshot is _ApiSessionSnapshot) {
            if (!snapshot.current) {
              handler.reject(
                DioException(
                  requestOptions: options,
                  type: DioExceptionType.cancel,
                  error: _changedSession(),
                ),
              );
              return;
            }
            snapshot.bind(options);
          } else if (!options.headers.containsKey('Authorization') &&
              Get.isRegistered<AuthController>()) {
            final session = Get.find<AuthController>().session.value;
            if (session != null && session.isActive) {
              final type = session.tokenType?.trim();
              final scheme = (type == null || type.isEmpty) ? 'Bearer' : type;
              options.headers['Authorization'] = '$scheme ${session.token}';
              options.extra['hourx.authRevision'] =
                  Get.find<AuthController>().revision;
              options.extra['hourx.authToken'] = session.token;
            }
          }
          if (options.method == 'POST' &&
              _trialPaths.contains(options.path) &&
              Get.isRegistered<ReferralDraft>()) {
            options.headers['X-Device-Id'] = ReferralDraft.current.deviceId;
          }
          options.headers['language'] = _languageCode;
          handler.next(options);
        },
      ),
    );
  }

  final Dio _dio;
  final _catalogReads = CatalogReadCache();

  static String get _languageCode => Get.isRegistered<LocaleController>()
      ? Get.find<LocaleController>().locale.value.languageCode
      : Get.locale?.languageCode ?? 'en';
  static final _han = RegExp(r'\p{Script=Han}', unicode: true);

  Object _catalogScope() => (
    Get.isRegistered<LocaleController>()
        ? Get.find<LocaleController>().locale.value.toLanguageTag()
        : Get.locale?.toLanguageTag() ?? 'en',
    Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null,
    Get.isRegistered<AuthController>()
        ? Get.find<AuthController>().revision
        : 0,
    Get.isRegistered<AuthController>()
        ? Get.find<AuthController>().session.value
        : null,
  );

  /// An allowlist prevents transaction/private reads entering a TTL cache.
  Future<dynamic> readPackageDisplay(String path, {bool force = false}) {
    if (path != '/client/package/catalog' &&
        !RegExp(r'^/client/package/detail/[1-9][0-9]*$').hasMatch(path)) {
      throw ArgumentError.value(
        path,
        'path',
        'Only package display reads may be cached',
      );
    }
    return _catalogReads.read(
      path,
      scope: _catalogScope(),
      currentScope: _catalogScope,
      fetch: () => get(path),
      force: force,
      ttl: Duration(seconds: path.endsWith('/catalog') ? 60 : 45),
    );
  }

  static Dio _create(String? baseUrl) {
    return Dio(
      BaseOptions(
        baseUrl: baseUrl ?? AppConfig.apiBaseUrl,
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 20),
        sendTimeout: const Duration(seconds: 20),
        responseType: ResponseType.json,
        headers: const {'Accept': 'application/json'},
      ),
    );
  }

  Future<dynamic> get(String path, {Map<String, dynamic>? query}) {
    return _send(() => _dio.get(path, queryParameters: query));
  }

  Future<dynamic> post(String path, Map<String, dynamic> body) {
    // Snapshot before Dio runs asynchronous interceptors. A later edit or
    // app link must not change the channel on a registration already sent.
    Options? options;
    if (_registrationPaths.contains(path) &&
        Get.isRegistered<ReferralDraft>() &&
        !(Get.isRegistered<AuthController>() &&
            Get.find<AuthController>().isLoggedIn)) {
      final draft = ReferralDraft.current;
      options = Options(
        headers: {
          'X-Referral-Code': ?draft.code,
          'X-Referral-Click-Id': ?draft.clickId,
          'X-Device-Id': draft.deviceId,
        },
      );
    }
    return _send(() => _dio.post(path, data: body, options: options));
  }

  Future<dynamic> postEnvelope(String path, Map<String, dynamic> body) {
    return _send(() => _dio.post(path, data: body), keepEnvelope: true);
  }

  /// Stripe receipt PDFs are downloaded before the email is sent.
  Future<dynamic> postLong(String path, Map<String, dynamic> body) {
    return _send(
      () => _dio.post(
        path,
        data: body,
        options: Options(
          sendTimeout: const Duration(seconds: 60),
          receiveTimeout: const Duration(seconds: 60),
        ),
      ),
    );
  }

  Options _sessionOptions(Session session, int revision) {
    if (!Get.isRegistered<AuthController>()) throw _changedSession();
    final snapshot = _ApiSessionSnapshot(
      Get.find<AuthController>(),
      session,
      revision,
    );
    if (!snapshot.current) throw _changedSession();
    return Options(extra: {_sessionSnapshotKey: snapshot});
  }

  Future<dynamic> getForSession(
    String path, {
    required Session session,
    required int revision,
    Map<String, dynamic>? query,
  }) => _send(
    () => _dio.get(
      path,
      queryParameters: query,
      options: _sessionOptions(session, revision),
    ),
  );

  Future<dynamic> postForSession(
    String path,
    Map<String, dynamic> body, {
    required Session session,
    required int revision,
  }) => _send(
    () => _dio.post(
      path,
      data: body,
      options: _sessionOptions(session, revision),
    ),
  );

  Future<dynamic> upload(String path, FormData data) {
    return _send(
      () => _dio.post(
        path,
        data: data,
        options: Options(
          sendTimeout: const Duration(seconds: 180),
          receiveTimeout: const Duration(seconds: 60),
        ),
      ),
    );
  }

  Future<dynamic> put(String path, Map<String, dynamic> body) {
    return _send(() => _dio.put(path, data: body));
  }

  Future<dynamic> putForSession(
    String path,
    Map<String, dynamic> body, {
    required Session session,
    required int revision,
  }) => _send(
    () =>
        _dio.put(path, data: body, options: _sessionOptions(session, revision)),
  );

  Future<dynamic> delete(String path) {
    return _send(() => _dio.delete(path));
  }

  // Cleanup can finish after the local session ends. Authenticate with only
  // the captured session so a failed cleanup cannot affect the new account.
  Future<void> revokePushDevice(String token, Session session) async {
    final type = session.tokenType?.trim();
    final scheme = (type == null || type.isEmpty) ? 'Bearer' : type;
    await _send(
      () => _dio.delete(
        '/api/client/notifications/devices',
        data: {'token': token},
        options: Options(
          headers: {'Authorization': '$scheme ${session.token}'},
          receiveTimeout: const Duration(seconds: 8),
          sendTimeout: const Duration(seconds: 8),
        ),
      ),
    );
  }

  Future<dynamic> _send(
    Future<Response<dynamic>> Function() run, {
    bool keepEnvelope = false,
  }) async {
    RequestOptions? options;
    try {
      final response = await run();
      options = response.requestOptions;
      final value = _unwrap(response.data, options.path);
      return keepEnvelope ? response.data : value;
    } on ApiException catch (error) {
      if (error.statusCode == 401) await _expireSession(options);
      rethrow;
    } on DioException catch (error) {
      final cause = error.error;
      if (cause is ApiException &&
          (cause.code == 'API_SESSION_CHANGED' ||
              cause.code == 'PAYMENT_METHOD_DISABLED' ||
              cause.code == 'TABBY_SANDBOX_ONLY')) {
        throw cause;
      }
      if (error.response?.statusCode == 401) {
        await _expireSession(error.requestOptions);
      }
      throw ApiException(
        _dioMessage(error),
        statusCode: error.response?.statusCode,
        code: _errorCode(error.response?.data),
        data: error.response?.data,
      );
    }
  }

  dynamic _unwrap(dynamic payload, String path) {
    if (payload is! Map) return payload;
    final success = payload['success'];
    final code = int.tryParse('${payload['code'] ?? ''}');
    if (code != null &&
        code >= 500 &&
        code < 600 &&
        (_nonTabbyPaymentPaths.contains(path) ||
            path.startsWith('/client/order/') ||
            const {502, 503, 504}.contains(code))) {
      throw ApiException(
        _unavailable(path),
        statusCode: code,
        code: _errorCode(payload),
      );
    }
    if (success is bool && !success) {
      throw ApiException(
        _responseMessage(payload),
        statusCode: code,
        code: _errorCode(payload),
        data: payload,
      );
    }
    if (code != null && code != 0 && code != 200) {
      throw ApiException(
        _responseMessage(payload),
        statusCode: code,
        code: _errorCode(payload),
        data: payload,
      );
    }
    if (payload.containsKey('data') && (success is bool || code != null)) {
      return payload['data'];
    }
    return payload;
  }

  Future<void> _expireSession(RequestOptions? options) async {
    if (options == null || !Get.isRegistered<AuthController>()) return;
    final auth = Get.find<AuthController>();
    // A request started by a previous session must never sign out a new one.
    if (options.extra['hourx.authToken'] != auth.session.value?.token ||
        options.extra['hourx.authRevision'] != auth.revision ||
        !options.extra.containsKey('hourx.authToken')) {
      return;
    }
    try {
      await auth.logout();
    } catch (_) {
      // Memory is already cleared; keep the server error as the useful cause.
    }
  }

  String _unavailable(String path) {
    if (path.startsWith('/client/order/place') ||
        path == '/client/order/saveContactAddress') {
      return 'pay.bookingUncertain'.tr;
    }
    if (_nonTabbyPaymentPaths.contains(path)) return 'pay.verifyFailed'.tr;
    return 'common.connectionError'.tr;
  }

  String _dioMessage(DioException error) {
    final data = error.response?.data;
    final status = error.response?.statusCode;
    if (status == null || status >= 500 || data is! Map) {
      return _unavailable(error.requestOptions.path);
    }
    return _responseMessage(data);
  }

  String _responseMessage(Map<dynamic, dynamic> data) {
    final messages = [_text(data['message']), _text(data['msg'])].nonNulls;
    if (messages.isNotEmpty) {
      for (final message in messages) {
        if (_languageCode != 'en' || !_han.hasMatch(message)) {
          if (!AppConfig.tabbyEnabled &&
              AppConfig.tabbyName.hasMatch(message)) {
            // Keep legacy payment and refund guidance, without editing names
            // or other unrelated errors that happen to contain the same word.
            return message
                .replaceAll(
                  RegExp(
                    r'\bTabby\s+(?=(?:payment|order)\b)|\s*Tabby\s*(?=支付|订单)',
                    caseSensitive: false,
                  ),
                  '',
                )
                .replaceAllMapped(
                  RegExp(r'(دفع|طلب)\s+(?:تابي|Tabby)', caseSensitive: false),
                  (match) => match[1]!,
                );
          }
          return message;
        }
      }
    }
    return 'Request failed';
  }

  String? _text(dynamic value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  String? _errorCode(dynamic payload) {
    if (payload is! Map) return null;
    final errorCode = _text(payload['errorCode']);
    if (errorCode != null) return errorCode;
    final data = payload['data'];
    final nested = data is Map ? _text(data['errorCode']) : null;
    if (nested != null) return nested;
    final code = _text(payload['code']);
    return code != null && int.tryParse(code) == null ? code : null;
  }
}
