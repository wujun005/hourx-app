import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/format/input_digits.dart';
import 'package:hourx_app/core/ui/app_feedback.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/features/auth/auth_layout.dart';
import 'package:hourx_app/features/auth/auth_phone.dart';
import 'package:hourx_app/features/auth/auth_phone_picker.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/auth/email_domain_suggestions.dart';
import 'package:hourx_app/features/auth/referral.dart';
import 'package:hourx_app/features/auth/referral_field.dart';
import 'package:hourx_app/features/auth/reset_password_page.dart';
import 'package:hourx_app/features/auth/verification_account_controller.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';

class LoginController extends VerificationAccountController {
  LoginController({super.initialAccount}) : super(defaultEmail: false) {
    accountController.addListener(() {
      if (passwordMode.value) {
        final input = accountController.text.trim();
        if (input.isNotEmpty) {
          passwordUsesEmail.value = !isValidPhoneInput(input);
        }
      }
    });
  }

  final passwordController = TextEditingController();
  final obscure = true.obs;
  final submitting = false.obs;
  final passwordMode = false.obs;
  final passwordUsesEmail = true.obs;

  @override
  bool get usesPhoneEntry => passwordMode.value || super.usesPhoneEntry;

  void usePassword() {
    if (submitting.value) return;
    passwordUsesEmail.value = emailAccount.value;
    passwordMode.value = true;
    selectChannel(email: emailAccount.value, preserveCurrent: true);
  }

  @override
  void useEmail() {
    if (submitting.value) return;
    final previousEmail = passwordMode.value ? passwordUsesEmail.value : null;
    passwordMode.value = false;
    selectChannel(email: true, previousEmail: previousEmail);
  }

  @override
  void usePhone() {
    if (submitting.value) return;
    final previousEmail = passwordMode.value ? passwordUsesEmail.value : null;
    passwordMode.value = false;
    selectChannel(email: false, previousEmail: previousEmail);
  }

  String resolvedAccount() {
    final value = accountController.text.trim();
    return resolveAuthPhone(value, phoneRegion.value) ?? value;
  }

  Future<void> submit() async {
    if (submitting.value || isClosed) return;
    final account = resolvedAccount();
    final password = passwordController.text;
    if (account.isEmpty) {
      error.value = 'auth.needAccount'.tr;
      return;
    }
    if (password.trim().isEmpty) {
      error.value = 'auth.needPassword'.tr;
      return;
    }
    submitting.value = true;
    error.value = null;
    final auth = Get.find<AuthController>();
    final authRevision = auth.revision;
    final revision = destinationRevision;
    try {
      final session = await Get.find<AuthRepository>().login(
        account: account,
        password: password,
      );
      if (isClosed ||
          auth.revision != authRevision ||
          revision != destinationRevision) {
        return;
      }
      await auth.adopt(session);
      if (isClosed) return;
      Get.back(result: true);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => showToast('auth.success'.tr),
      );
    } on ApiException catch (exception) {
      if (!isClosed && revision == destinationRevision) {
        error.value = exception.message;
      }
    } catch (_) {
      if (!isClosed && revision == destinationRevision) {
        error.value = 'auth.failed'.tr;
      }
    } finally {
      if (!isClosed) submitting.value = false;
    }
  }

  Future<void> sendCode() => requestCode(
    send: (account) =>
        Get.find<AuthRepository>().sendLoginCode(account: account),
    invalidMessage: (emailAccount.value ? 'reg.needEmail' : 'reg.needPhone').tr,
    failedMessage: 'auth.codeFailed'.tr,
  );

  Future<void> submitCode() async {
    if (submitting.value || isClosed) return;
    final account = verificationDestination;
    final code = normalizeDigits(codeController.text.trim());
    if (account == null) {
      error.value = (emailAccount.value ? 'reg.needEmail' : 'reg.needPhone').tr;
      return;
    }
    if (!RegExp(r'^\d{4,8}$').hasMatch(code)) {
      error.value = 'auth.needCode'.tr;
      return;
    }
    error.value = null;
    if (!ReferralDraft.current.validate()) return;
    submitting.value = true;
    final auth = Get.find<AuthController>();
    final authRevision = auth.revision;
    final revision = destinationRevision;
    try {
      final session = await Get.find<AuthRepository>().loginByCode(
        account: account,
        code: code,
      );
      if (isClosed ||
          auth.revision != authRevision ||
          revision != destinationRevision) {
        return;
      }
      await auth.adopt(session);
      if (isClosed) return;
      Get.back(result: true);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => showToast('auth.success'.tr),
      );
    } on ApiException catch (exception) {
      if (!isClosed && revision == destinationRevision) {
        error.value = exception.message;
      }
    } catch (_) {
      if (!isClosed && revision == destinationRevision) {
        error.value = 'auth.failed'.tr;
      }
    } finally {
      if (!isClosed) submitting.value = false;
    }
  }

  @override
  void onClose() {
    passwordController.dispose();
    super.onClose();
  }
}

class LoginBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut(LoginController.new, fenix: true);
  }
}

class LoginPage extends GetView<LoginController> {
  const LoginPage({super.key});

  @override
  Widget build(BuildContext context) {
    final locale = Get.find<LocaleController>();
    return Obx(() {
      locale.locale.value;
      final codeMode = !controller.passwordMode.value;
      final emailAccount = codeMode
          ? controller.emailAccount.value
          : controller.passwordUsesEmail.value;
      final waiting = controller.secondsLeft.value;
      final phoneUnavailable = codeMode && controller.emailRecommended.value;
      return AuthScaffold(
        title: 'auth.signIn'.tr,
        subtitle: codeMode
            ? (emailAccount ? 'auth.emailLoginNote' : 'auth.otpNote').tr
            : null,
        accountPrompt: AuthAccountPrompt(
          prompt: 'auth.noAccount'.tr,
          action: 'auth.create'.tr,
          onPressed: () async {
            await Get.toNamed(AppRoutes.register);
            if (Get.find<AuthController>().isLoggedIn) {
              Get.back(result: true);
            }
          },
        ),
        onBack: () => Get.back(),
        children: [
          AuthVerificationChannels(
            emailSelected: codeMode ? emailAccount : null,
            onEmail: controller.useEmail,
            onWhatsApp: controller.usePhone,
            whatsAppFirst: true,
          ),
          const SizedBox(height: 16),
          AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AuthField(
                  label:
                      (codeMode
                              ? (emailAccount ? 'reg.email' : 'reg.phone')
                              : 'auth.account')
                          .tr,
                  child: AuthAccountRow(
                    dialCode: emailAccount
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
                      hint: (codeMode
                          ? (emailAccount
                                ? 'reg.emailHint'.tr
                                : authPhoneHint(controller.phoneRegion.value))
                          : 'auth.accountHint'.tr),
                      icon: emailAccount
                          ? Icons.mail_outline
                          : Icons.phone_outlined,
                      keyboardType: codeMode && !emailAccount
                          ? TextInputType.phone
                          : TextInputType.emailAddress,
                      autofillHints: [
                        if (!codeMode)
                          AutofillHints.username
                        else if (emailAccount)
                          AutofillHints.email
                        else
                          AutofillHints.telephoneNumberNational,
                      ],
                      borderless: true,
                    ),
                  ),
                ),
                if (emailAccount)
                  EmailDomainSuggestions(
                    controller: controller.accountController,
                    focusNode: controller.accountFocus,
                  ),
                const SizedBox(height: 20),
                if (!codeMode)
                  AuthField(
                    label: 'auth.password'.tr,
                    action: TextButton(
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, 32),
                        textStyle: AppText.label.copyWith(fontSize: 13),
                      ),
                      onPressed: () => Get.to(
                        () => ResetPasswordPage(
                          initialAccount: controller.resolvedAccount(),
                        ),
                      ),
                      child: Text('auth.forgot'.tr),
                    ),
                    child: AuthInput(
                      controller: controller.passwordController,
                      hint: 'auth.passwordHint'.tr,
                      icon: Icons.lock_outline_rounded,
                      obscure: controller.obscure.value,
                      textInputAction: TextInputAction.done,
                      autofillHints: const [AutofillHints.password],
                      onSubmitted: (_) => controller.submit(),
                      suffix: IconButton(
                        onPressed: controller.obscure.toggle,
                        tooltip: controller.obscure.value
                            ? 'auth.showPassword'.tr
                            : 'auth.hidePassword'.tr,
                        icon: Icon(
                          controller.obscure.value
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                          color: AppColors.mist,
                          size: 20,
                        ),
                      ),
                    ),
                  )
                else if (!phoneUnavailable)
                  AuthField(
                    label: 'auth.code'.tr,
                    child: AuthCodeRow(
                      input: AuthInput(
                        controller: controller.codeController,
                        hint: 'auth.codeHint'.tr,
                        icon: Icons.chat_bubble_outline_rounded,
                        keyboardType: TextInputType.number,
                        textInputAction: TextInputAction.done,
                        autofillHints: const [AutofillHints.oneTimeCode],
                        onSubmitted: (_) => controller.submitCode(),
                      ),
                      label: waiting > 0 ? '${waiting}s' : 'auth.sendCode'.tr,
                      onPressed: controller.sendingCode.value || waiting > 0
                          ? null
                          : controller.sendCode,
                    ),
                  ),
              ],
            ),
          ),
          if (codeMode && !phoneUnavailable)
            ReferralField(busy: controller.submitting.value)
          else
            const SizedBox(height: 20),
          AuthVerificationNotice(
            controller.status.value,
            onUseEmail:
                controller.emailRecommended.value &&
                    controller.status.value != null
                ? controller.useEmail
                : null,
          ),
          AuthError(controller.error.value),
          if (!phoneUnavailable)
            AuthSubmitButton(
              label: controller.submitting.value
                  ? 'auth.signingIn'.tr
                  : 'auth.signIn'.tr,
              busy: controller.submitting.value,
              onPressed: codeMode ? controller.submitCode : controller.submit,
            ),
          if (codeMode) ...[
            const SizedBox(height: 16),
            const AuthDivider(),
            const SizedBox(height: 8),
            TextButton(
              onPressed: controller.usePassword,
              child: Text('auth.usePassword'.tr, textAlign: TextAlign.center),
            ),
          ],
          AuthLegalNotice(lead: 'auth.agreeLead'.tr),
        ],
      );
    });
  }
}
