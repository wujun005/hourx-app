import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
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
import 'package:hourx_app/features/auth/verification_channel.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';
import 'package:phone_numbers_parser/phone_numbers_parser.dart';

class RegisterController extends GetxController {
  RegisterController() {
    phoneController.addListener(_phoneChanged);
    emailController.addListener(_emailChanged);
  }

  void _phoneChanged() {
    final value = phoneController.text;
    if (value == _observedPhone) return;
    final number = splitAuthPhoneEdit(_observedPhone, value);
    _observedPhone = value;
    if (number != null) {
      phoneRegion.value = number.region;
      rememberAuthPhoneRegion(number.region);
      _observedPhone = number.national;
      replaceAuthPhoneText(phoneController, number.national);
    }
    emailRecommended.value = false;
    status.value = emailDelivered.value ? 'auth.emailCodeSent'.tr : null;
    error.value = null;
  }

  void _emailChanged() {
    final value = emailController.text.trim();
    if (value == _observedEmail) return;
    _observedEmail = value;
    _emailRevision++;
    _timer?.cancel();
    secondsLeft.value = 0;
    codeController.clear();
    emailDelivered.value = false;
    emailRecommended.value = false;
    status.value = null;
    error.value = null;
  }

  void selectPhoneRegion(IsoCode value) {
    if (phoneRegion.value == value) return;
    phoneRegion.value = value;
    rememberAuthPhoneRegion(value);
    if (splitAuthPhone(_observedPhone) case final number?) {
      _observedPhone = number.national;
      replaceAuthPhoneText(phoneController, number.national);
    }
    emailRecommended.value = false;
    status.value = emailDelivered.value ? 'auth.emailCodeSent'.tr : null;
    error.value = null;
  }

  void useEmailCode() {
    if (emailDelivered.value) {
      codeFocus.requestFocus();
    } else {
      emailFocus.requestFocus();
    }
  }

  final phoneController = TextEditingController();
  final emailController = TextEditingController();
  final emailFocus = FocusNode();
  final codeController = TextEditingController();
  final codeFocus = FocusNode();
  final passwordController = TextEditingController();
  final phoneRegion = authPhoneRegion().obs;
  final secondsLeft = 0.obs;
  final sendingCode = false.obs;
  final submitting = false.obs;
  final obscure = true.obs;
  final error = RxnString();
  final status = RxnString();
  final emailDelivered = false.obs;
  final emailRecommended = false.obs;

  Timer? _timer;
  var _observedPhone = '';
  var _observedEmail = '';
  var _emailRevision = 0;

  static final _email = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

  String? get fullPhone => phoneController.text.trim().isEmpty
      ? ''
      : resolveAuthPhone(phoneController.text, phoneRegion.value);

  Future<void> sendCode() async {
    if (secondsLeft.value > 0 || sendingCode.value || isClosed) return;
    final email = emailController.text.trim();
    if (!_email.hasMatch(email)) {
      error.value = 'reg.needEmail'.tr;
      emailFocus.requestFocus();
      return;
    }
    final phone = fullPhone;
    if (phone == null || phone.isEmpty) {
      error.value = 'reg.needPhone'.tr;
      return;
    }
    sendingCode.value = true;
    error.value = null;
    status.value = null;
    emailRecommended.value = false;
    final revision = _emailRevision;
    try {
      final result = await Get.find<AuthRepository>().sendRegisterCode(
        phone: phone,
        email: email,
      );
      if (isClosed || revision != _emailRevision) return;
      emailDelivered.value = true;
      emailRecommended.value = phone == fullPhone && result.preferEmail;
      status.value = emailRecommended.value
          ? result.guidance
          : 'auth.emailCodeSent'.tr;
      _startCooldown();
    } on ApiException catch (exception) {
      if (isClosed || revision != _emailRevision) return;
      if (phone.isNotEmpty &&
          phone == fullPhone &&
          isEmailVerificationRecommended(exception)) {
        secondsLeft.value = 0;
        codeController.clear();
        emailDelivered.value = false;
        emailRecommended.value = true;
        status.value = verificationErrorMessage(exception);
      } else {
        error.value = exception.message;
      }
    } catch (_) {
      if (!isClosed && revision == _emailRevision) {
        error.value = 'reg.codeFailed'.tr;
      }
    } finally {
      if (!isClosed) sendingCode.value = false;
    }
  }

  Future<void> submit() async {
    if (submitting.value || isClosed) return;
    final email = emailController.text.trim();
    final code = normalizeDigits(codeController.text.trim());
    final password = passwordController.text;
    final phone = fullPhone;
    if (phone == null || phone.isEmpty) {
      error.value = 'reg.needPhone'.tr;
      return;
    }
    if (!_email.hasMatch(email)) {
      error.value = 'reg.needEmail'.tr;
      return;
    }
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      error.value = 'reg.needCode'.tr;
      return;
    }
    if (password.trim().length < 6) {
      error.value = 'reg.needPassword'.tr;
      return;
    }
    error.value = null;
    if (!ReferralDraft.current.validate()) return;
    submitting.value = true;
    final auth = Get.find<AuthController>();
    final authRevision = auth.revision;
    try {
      final session = await Get.find<AuthRepository>().register(
        RegisterRequest(
          phone: phone,
          email: email,
          password: password,
          code: code,
        ),
      );
      if (isClosed || auth.revision != authRevision) return;
      await auth.adopt(session);
      if (isClosed) return;
      Get.back(result: true);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => showToast('reg.success'.tr),
      );
    } on ApiException catch (exception) {
      error.value = exception.message;
    } catch (_) {
      error.value = 'reg.failed'.tr;
    } finally {
      if (!isClosed) submitting.value = false;
    }
  }

  void _startCooldown() {
    secondsLeft.value = 60;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (secondsLeft.value <= 1) {
        secondsLeft.value = 0;
        timer.cancel();
        return;
      }
      secondsLeft.value--;
    });
  }

  @override
  void onClose() {
    _timer?.cancel();
    phoneController.dispose();
    emailController.dispose();
    emailFocus.dispose();
    codeController.dispose();
    codeFocus.dispose();
    passwordController.dispose();
    super.onClose();
  }
}

class RegisterBinding extends Bindings {
  @override
  void dependencies() {
    Get.lazyPut(RegisterController.new, fenix: true);
  }
}

class RegisterPage extends GetView<RegisterController> {
  const RegisterPage({super.key});

  @override
  Widget build(BuildContext context) {
    final locale = Get.find<LocaleController>();
    return Obx(() {
      locale.locale.value;
      final waiting = controller.secondsLeft.value;
      return AuthScaffold(
        title: 'reg.title'.tr,
        subtitle: 'reg.emailVerificationNote'.tr,
        accountPrompt: AuthAccountPrompt(
          prompt: 'reg.haveAccount'.tr,
          action: 'reg.login'.tr,
          onPressed: () => Get.back(),
        ),
        onBack: () => Get.back(),
        children: [
          AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AuthField(
                  label: 'reg.email'.tr,
                  child: AuthInput(
                    controller: controller.emailController,
                    focusNode: controller.emailFocus,
                    hint: 'reg.emailHint'.tr,
                    icon: Icons.mail_outline_rounded,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                  ),
                ),
                EmailDomainSuggestions(
                  controller: controller.emailController,
                  focusNode: controller.emailFocus,
                ),
                const SizedBox(height: 20),
                AuthField(
                  label: 'reg.phone'.tr,
                  child: AuthAccountRow(
                    dialCode: AuthPhoneRegionPicker(
                      value: controller.phoneRegion.value,
                      onChanged: controller.submitting.value
                          ? null
                          : controller.selectPhoneRegion,
                    ),
                    input: AuthInput(
                      controller: controller.phoneController,

                      hint: authPhoneHint(controller.phoneRegion.value),
                      icon: Icons.phone_iphone_rounded,
                      keyboardType: TextInputType.phone,
                      autofillHints: const [
                        AutofillHints.telephoneNumberNational,
                      ],
                      borderless: true,
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                AuthField(
                  label: 'auth.password'.tr,
                  child: AuthInput(
                    controller: controller.passwordController,
                    hint: 'reg.passwordHint'.tr,
                    icon: Icons.lock_outline_rounded,
                    obscure: controller.obscure.value,
                    autofillHints: const [AutofillHints.newPassword],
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
                ),
                const SizedBox(height: 20),
                AuthField(
                  label: 'reg.code'.tr,
                  child: AuthCodeRow(
                    input: AuthInput(
                      controller: controller.codeController,
                      focusNode: controller.codeFocus,
                      hint: 'reg.codeHint'.tr,
                      icon: Icons.chat_bubble_outline_rounded,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.done,
                      autofillHints: const [AutofillHints.oneTimeCode],
                      onSubmitted: (_) => controller.submit(),
                    ),
                    label: waiting > 0 ? '${waiting}s' : 'reg.sendCode'.tr,
                    onPressed: waiting > 0 || controller.sendingCode.value
                        ? null
                        : controller.sendCode,
                  ),
                ),
              ],
            ),
          ),
          ReferralField(busy: controller.submitting.value),
          AuthVerificationNotice(
            controller.status.value,
            detail:
                controller.emailRecommended.value &&
                    controller.emailDelivered.value
                ? 'reg.checkEmailCode'.tr
                : null,
            onUseEmail: controller.emailRecommended.value
                ? controller.useEmailCode
                : null,
            emailActionLabel: controller.emailDelivered.value
                ? 'reg.enterEmailCode'.tr
                : null,
          ),
          AuthError(controller.error.value),
          AuthSubmitButton(
            label: controller.submitting.value
                ? 'reg.submitting'.tr
                : 'reg.submit'.tr,
            busy: controller.submitting.value,
            onPressed: controller.submit,
          ),
          AuthLegalNotice(lead: 'reg.agreeLead'.tr),
        ],
      );
    });
  }
}
