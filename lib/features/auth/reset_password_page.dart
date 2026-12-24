import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/core/format/input_digits.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/ui/app_feedback.dart';
import 'package:hourx_app/features/auth/auth_layout.dart';
import 'package:hourx_app/features/auth/auth_phone.dart';
import 'package:hourx_app/features/auth/auth_phone_picker.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/auth/email_domain_suggestions.dart';
import 'package:hourx_app/features/auth/verification_account_controller.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';

class ResetPasswordController extends VerificationAccountController {
  ResetPasswordController({super.initialAccount});

  final password = TextEditingController();
  final confirmation = TextEditingController();
  final submitting = false.obs;

  Future<void> sendCode() => requestCode(
    send: (account) =>
        Get.find<AuthRepository>().sendResetCode(account: account),
    invalidMessage: 'reset.invalidAccount'.tr,
    failedMessage: 'reset.failed'.tr,
  );

  Future<bool> submit() async {
    if (isClosed || submitting.value) return false;
    final destination = verificationDestination;
    final verification = normalizeDigits(codeController.text.trim());
    if (destination == null) {
      error.value = 'reset.invalidAccount'.tr;
      return false;
    }
    if (!RegExp(r'^\d{6}$').hasMatch(verification)) {
      error.value = 'reg.needCode'.tr;
      return false;
    }
    if (password.text.length < 6) {
      error.value = 'security.short'.tr;
      return false;
    }
    if (password.text != confirmation.text) {
      error.value = 'security.mismatch'.tr;
      return false;
    }
    submitting.value = true;
    error.value = null;
    final revision = destinationRevision;
    try {
      await Get.find<AuthRepository>().resetPassword(
        account: destination,
        code: verification,
        newPassword: password.text,
      );
      return !isClosed && revision == destinationRevision;
    } on ApiException catch (exception) {
      if (!isClosed && revision == destinationRevision) {
        error.value = exception.message;
      }
      return false;
    } catch (_) {
      if (!isClosed && revision == destinationRevision) {
        error.value = 'reset.failed'.tr;
      }
      return false;
    } finally {
      if (!isClosed) submitting.value = false;
    }
  }

  @override
  void onClose() {
    password.dispose();
    confirmation.dispose();
    super.onClose();
  }
}

class ResetPasswordPage extends StatefulWidget {
  const ResetPasswordPage({super.key, this.initialAccount = ''});
  final String initialAccount;
  @override
  State<ResetPasswordPage> createState() => _ResetPasswordPageState();
}

class _ResetPasswordPageState extends State<ResetPasswordPage> {
  late final ResetPasswordController controller;
  @override
  void initState() {
    super.initState();
    controller = ResetPasswordController(initialAccount: widget.initialAccount);
  }

  @override
  void dispose() {
    controller.onDelete();
    super.dispose();
  }

  Future<void> _submit() async {
    if (await controller.submit() && mounted) {
      Get.back();
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => showToast('reset.success'.tr),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Obx(() {
    Get.find<LocaleController>().locale.value;
    return AuthScaffold(
      title: 'reset.title'.tr,
      subtitle:
          (controller.emailAccount.value ? 'reset.intro' : 'reset.whatsAppHint')
              .tr,
      onBack: () => Get.back(),
      children: [
        AuthVerificationChannels(
          emailSelected: controller.emailAccount.value,
          onEmail: controller.useEmail,
          onWhatsApp: controller.usePhone,
        ),
        const SizedBox(height: 16),
        AuthAccountRow(
          dialCode: controller.emailAccount.value
              ? null
              : AuthPhoneRegionPicker(
                  value: controller.phoneRegion.value,
                  onChanged: controller.submitting.value
                      ? null
                      : controller.selectPhoneRegion,
                ),
          input: AuthInput(
            controller: controller.accountController,
            focusNode: controller.accountFocus,
            hint: controller.emailAccount.value
                ? 'reg.emailHint'.tr
                : authPhoneHint(controller.phoneRegion.value),
            icon: controller.emailAccount.value
                ? Icons.mail_outline
                : Icons.phone_outlined,
            keyboardType: controller.emailAccount.value
                ? TextInputType.emailAddress
                : TextInputType.phone,
            borderless: true,
          ),
        ),
        if (controller.emailAccount.value)
          EmailDomainSuggestions(
            controller: controller.accountController,
            focusNode: controller.accountFocus,
          ),
        const SizedBox(height: 12),
        if (!controller.emailRecommended.value) ...[
          AuthInput(
            controller: controller.codeController,
            hint: 'reg.codeHint'.tr,
            icon: Icons.sms_outlined,
            keyboardType: TextInputType.number,
            autofillHints: const [AutofillHints.oneTimeCode],
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              onPressed:
                  controller.sendingCode.value ||
                      controller.secondsLeft.value > 0
                  ? null
                  : controller.sendCode,
              child: Text(
                controller.secondsLeft.value > 0
                    ? '${controller.secondsLeft.value}s'
                    : 'auth.sendCode'.tr,
              ),
            ),
          ),
        ],
        AuthVerificationNotice(
          controller.status.value,
          onUseEmail: controller.emailRecommended.value
              ? controller.useEmail
              : null,
        ),
        AuthInput(
          controller: controller.password,
          hint: 'security.next'.tr,
          icon: Icons.lock_outline,
          obscure: true,
          autofillHints: const [AutofillHints.newPassword],
        ),
        const SizedBox(height: 12),
        AuthInput(
          controller: controller.confirmation,
          hint: 'security.repeat'.tr,
          icon: Icons.lock_outline,
          obscure: true,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: 16),
        AuthError(controller.error.value),
        if (!controller.emailRecommended.value)
          AuthSubmitButton(
            label: 'reset.title'.tr,
            busy: controller.submitting.value,
            onPressed: _submit,
          ),
      ],
    );
  });
}
