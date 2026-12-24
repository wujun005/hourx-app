import 'package:get/get.dart';
import 'package:hourx_app/core/network/api_client.dart';

/// Mirrors the web verification response, including successful email guidance.
class VerificationCodeResult {
  const VerificationCodeResult({
    this.preferEmail = false,
    this.whatsappReachable,
    this.hintEn,
    this.hintZh,
    this.messageText,
  });

  factory VerificationCodeResult.fromPayload(dynamic payload) {
    final root = payload is Map ? payload : const <String, dynamic>{};
    final body = root['data'] is Map
        ? root['data'] as Map
        : const <String, dynamic>{};
    return VerificationCodeResult(
      preferEmail: root['success'] == true && body['preferEmail'] == true,
      whatsappReachable: body['whatsappReachable'] is bool
          ? body['whatsappReachable'] as bool
          : null,
      hintEn: _hint(body['hintEn']),
      hintZh: _hint(body['hintZh']),
      messageText: _hint(root['message']),
    );
  }

  final bool preferEmail;
  final bool? whatsappReachable;
  final String? hintEn;
  final String? hintZh;
  final String? messageText;

  String get guidance {
    if (!preferEmail) return '';
    return messageText ?? localizedHint;
  }

  String get localizedHint {
    final language = Get.locale?.languageCode ?? 'en';
    if (language == 'zh') return hintZh ?? 'auth.preferEmail'.tr;
    return hintEn ?? 'auth.preferEmail'.tr;
  }

  String message({required bool email}) => preferEmail
      ? guidance
      : (email ? 'auth.emailCodeSent'.tr : 'auth.codeSent'.tr);

  static String? _hint(dynamic value) {
    if (value is! String) return null;
    return value.trim().isEmpty ? null : value.trim();
  }
}

const _preferEmailCode = 'WHATSAPP_UNREACHABLE_PREFER_EMAIL';

bool isEmailVerificationRecommended(ApiException error) {
  final root = error.data;
  if (root is! Map) return error.code == _preferEmailCode;
  final nested = root['data'];
  return root['errorCode'] == _preferEmailCode ||
      (nested is Map && nested['errorCode'] == _preferEmailCode);
}

String verificationErrorMessage(ApiException error) {
  if (!isEmailVerificationRecommended(error)) return error.message;
  if (error.data is Map) {
    final result = VerificationCodeResult.fromPayload(error.data);
    return result.messageText ?? result.localizedHint;
  }
  final message = VerificationCodeResult._hint(error.message);
  return message != null && message != 'Request failed'
      ? message
      : 'auth.preferEmail'.tr;
}
