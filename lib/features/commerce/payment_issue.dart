import 'dart:async';

import 'package:get/get.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/features/auth/auth_service.dart';

/// PaymentSheet doesn't expose which wallet the customer selected. Report
/// only the gateway and fixed stage, never the raw exception or payment data.
enum PaymentIssue {
  place,
  create,
  present,
  authenticate,
  canceled,
  verify,
  mismatch,
  pending,
  reconcile;

  void report({bool hosted = false}) {
    if (!Get.isRegistered<ApiClient>() || !Get.isRegistered<AuthController>()) {
      return;
    }
    final auth = Get.find<AuthController>();
    final session = auth.session.value;
    if (session == null || !auth.isLoggedIn) return;
    final client = Get.find<ApiClient>();
    final revision = auth.revision;
    unawaited(() async {
      try {
        await client.postForSession(
          '/client/payment/issue',
          {'stage': name, 'paymentChannel': hosted ? 'other' : 'stripe'},
          session: session,
          revision: revision,
        );
      } catch (_) {
        // Diagnostics must not change checkout behavior.
      }
    }());
  }
}
