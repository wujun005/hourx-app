import 'package:get/get.dart';
import 'package:hourx_app/core/analytics/usage_analytics.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/storage/key_value_store.dart';
import 'package:hourx_app/features/address/address_book.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/booking/booking_store.dart';
import 'package:hourx_app/features/booking/visit_flow.dart';

enum AccountDeletionStatus { none, requested, processing, completed }

class AccountDeletionState {
  const AccountDeletionState._({
    required this.status,
    this.requestId,
    this.requestedAt,
    this.completedAt,
    this.reviewWithinBusinessDays,
    required this.completionWithinBusinessDays,
  });

  final AccountDeletionStatus status;
  final String? requestId;
  final DateTime? requestedAt;
  final DateTime? completedAt;
  final int? reviewWithinBusinessDays;
  final int completionWithinBusinessDays;

  factory AccountDeletionState.fromPayload(dynamic payload) {
    Never invalid() => throw ApiException(
      'deletion.invalidResponse'.tr,
      code: 'DELETION_BAD_RESPONSE',
    );
    if (payload is! Map) invalid();
    final status = AccountDeletionStatus.values.firstWhereOrNull(
      (value) => value.name == payload['status'],
    );
    if (status == null) invalid();
    final days = payload['reviewWithinBusinessDays'];
    final completionDays = payload['completionWithinBusinessDays'];
    if (completionDays != 7 || completionDays is! int) invalid();
    final rawId = payload['requestId'];
    final requestId = rawId is String ? rawId.trim() : null;
    final requestedAt = _timestamp(payload['requestedAt']);
    final completedAt = _timestamp(payload['completedAt']);
    if (status != AccountDeletionStatus.none &&
        (requestId == null || requestId.isEmpty || requestedAt == null)) {
      invalid();
    }
    if (status == AccountDeletionStatus.completed &&
        (completedAt == null || completedAt.isBefore(requestedAt!))) {
      invalid();
    }
    return AccountDeletionState._(
      status: status,
      requestId: requestId,
      requestedAt: requestedAt,
      completedAt: completedAt,
      reviewWithinBusinessDays: days is int && days > 0 ? days : null,
      completionWithinBusinessDays: completionDays,
    );
  }

  static DateTime? _timestamp(dynamic value) {
    if (value is! String) return null;
    final match = RegExp(
      r'^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.\d{1,9})?(?:Z|[+-]\d{2}:\d{2})?$',
    ).firstMatch(value);
    if (match == null) return null;
    final parts = [for (var i = 1; i <= 6; i++) int.parse(match.group(i)!)];
    final date = DateTime.utc(
      parts[0],
      parts[1],
      parts[2],
      parts[3],
      parts[4],
      parts[5],
    );
    if (date.year != parts[0] ||
        date.month != parts[1] ||
        date.day != parts[2] ||
        date.hour != parts[3] ||
        date.minute != parts[4] ||
        date.second != parts[5]) {
      return null;
    }
    return DateTime.tryParse(value);
  }
}

class DeletionOwner {
  const DeletionOwner(this.session, this.revision, this.identity);
  final Session session;
  final int revision;
  final String identity;

  bool isCurrent(AuthController auth) =>
      auth.revision == revision && identical(auth.session.value, session);
}

class AccountDeletionReply {
  const AccountDeletionReply(
    this.state, {
    this.signedOutRevision,
    this.localCleanupFailed = false,
  });
  final AccountDeletionState state;
  final int? signedOutRevision;
  final bool localCleanupFailed;
}

class AccountDeletionRepository {
  AccountDeletionRepository(this.api, this.auth, this.store);
  static const path = '/client/user/account-deletion';
  final ApiClient api;
  final AuthController auth;
  final KeyValueStore store;
  Future<AccountDeletionReply>? _submitting;
  DeletionOwner? _submittingOwner;

  DeletionOwner? captureOwner() {
    final session = auth.session.value;
    final identity = auth.sessionIdentity;
    if (session == null || identity == null) return null;
    return DeletionOwner(session, auth.revision, identity);
  }

  void _checkOwner(DeletionOwner owner) {
    if (!owner.isCurrent(auth)) {
      throw ApiException(
        'auth.sessionChanged'.tr,
        code: 'DELETION_OWNER_CHANGED',
      );
    }
  }

  Future<AccountDeletionReply> read(DeletionOwner owner) async {
    _checkOwner(owner);
    final state = AccountDeletionState.fromPayload(
      await api.getForSession(
        path,
        session: owner.session,
        revision: owner.revision,
      ),
    );
    return _reply(owner, state);
  }

  Future<AccountDeletionReply> submit(DeletionOwner owner, String password) {
    _checkOwner(owner);
    if (_submitting != null &&
        _submittingOwner?.revision == owner.revision &&
        identical(_submittingOwner?.session, owner.session)) {
      return _submitting!;
    }
    _submittingOwner = owner;
    final future = _submit(owner, password);
    _submitting = future;
    // Cleanup handlers consume both outcomes without adding an unhandled future.
    void done() {
      if (identical(_submitting, future)) {
        _submitting = null;
        _submittingOwner = null;
      }
    }

    future.then((_) => done(), onError: (Object _, StackTrace _) => done());
    return future;
  }

  Future<AccountDeletionReply> _submit(
    DeletionOwner owner,
    String password,
  ) async {
    AccountDeletionState state;
    try {
      state = AccountDeletionState.fromPayload(
        await api.postForSession(
          path,
          {'password': password, 'confirmation': 'DELETE'},
          session: owner.session,
          revision: owner.revision,
        ),
      );
    } on ApiException catch (error) {
      // A transport failure may follow a committed POST. Query once, never
      // automatically replay the destructive request or infer success from it.
      final status = error.statusCode;
      final explicitRejection =
          const {
            'REAUTH_FAILED',
            'CONFIRMATION_REQUIRED',
            'API_SESSION_CHANGED',
            'DELETION_OWNER_CHANGED',
          }.contains(error.code) ||
          status == 401 ||
          status == 403;
      final uncertain =
          status == 408 ||
          (status != null && status >= 500) ||
          (status == null &&
              (error.code == null || error.code == 'DELETION_BAD_RESPONSE'));
      if (explicitRejection || !uncertain) rethrow;
      _checkOwner(owner);
      try {
        state = AccountDeletionState.fromPayload(
          await api.getForSession(
            path,
            session: owner.session,
            revision: owner.revision,
          ),
        );
      } catch (_) {
        _checkOwner(owner);
        throw ApiException(
          'deletion.uncertain'.tr,
          code: 'DELETION_UNCONFIRMED',
        );
      }
      if (state.status == AccountDeletionStatus.none) {
        throw ApiException(
          'deletion.uncertain'.tr,
          code: 'DELETION_UNCONFIRMED',
        );
      }
    }
    if (state.status == AccountDeletionStatus.none) {
      throw ApiException(
        'deletion.invalidResponse'.tr,
        code: 'DELETION_BAD_RESPONSE',
      );
    }
    return _reply(owner, state);
  }

  Future<AccountDeletionReply> _reply(
    DeletionOwner owner,
    AccountDeletionState state,
  ) async {
    if (state.status != AccountDeletionStatus.completed) {
      _checkOwner(owner);
      return AccountDeletionReply(state);
    }
    // Only an actual completed response erases local account data. Capture the
    // owner before logout switches the address/draft stores to the guest scope.
    final current = owner.isCurrent(auth);
    final logout = current ? auth.logout() : Future<void>.value();
    final signedOutRevision = current ? owner.revision + 1 : null;
    if (current && Get.isRegistered<VisitFlow>()) {
      Get.find<VisitFlow>().clearAfterAccountDeletion();
    }
    var cleanupFailed = false;
    try {
      await Future.wait([
        logout,
        if (Get.isRegistered<AddressBook>())
          Get.find<AddressBook>().clearForIdentity(owner.identity)
        else
          store.writeString(
            '${AddressBook.storageKey}.${Uri.encodeComponent(owner.identity)}',
            null,
          ),
        if (Get.isRegistered<BookingStore>())
          Get.find<BookingStore>().clearForIdentity(owner.identity)
        else
          store.writeString(
            '${BookingStore.storageKey}.${Uri.encodeComponent(owner.identity)}',
            null,
          ),
        if (current) UsageAnalytics.clearLocalIdentity(store),
      ]);
    } catch (_) {
      // The server's completed result remains true even if local disk removal
      // fails. Report that local failure instead of claiming it was cleared.
      cleanupFailed = true;
    }
    return AccountDeletionReply(
      state,
      signedOutRevision: signedOutRevision,
      localCleanupFailed: cleanupFailed,
    );
  }
}
