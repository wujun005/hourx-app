import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/features/auth/auth_phone.dart';
import 'package:hourx_app/features/auth/verification_channel.dart';
import 'package:phone_numbers_parser/phone_numbers_parser.dart';

/// Owns the editable destination and its verification code for sign-in and reset.
abstract class VerificationAccountController extends GetxController {
  VerificationAccountController({
    String initialAccount = '',
    bool defaultEmail = true,
  }) {
    _observedAccount = initialAccount.trim();
    emailAccount.value = _observedAccount.isEmpty
        ? defaultEmail
        : _observedAccount.contains('@');
    if (splitAuthPhone(_observedAccount) case final number?
        when !emailAccount.value) {
      phoneRegion.value = number.region;
      _observedAccount = number.national;
    }
    accountController.text = _observedAccount;
    accountController.addListener(_accountChanged);
  }

  final accountController = TextEditingController();
  final accountFocus = FocusNode();
  final codeController = TextEditingController();
  final emailAccount = true.obs;
  final phoneRegion = authPhoneRegion().obs;
  final sendingCode = false.obs;
  final secondsLeft = 0.obs;
  final error = RxnString();
  final status = RxnString();
  final emailRecommended = false.obs;

  final _drafts = <bool, String>{};
  late String _observedAccount;
  int _destinationRevision = 0;
  Timer? _timer;

  static final emailPattern = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

  bool get usesPhoneEntry => !emailAccount.value;
  int get destinationRevision => _destinationRevision;

  String? get verificationDestination {
    final raw = accountController.text.trim();
    if (emailAccount.value) return emailPattern.hasMatch(raw) ? raw : null;
    return resolveAuthPhone(raw, phoneRegion.value);
  }

  void selectPhoneRegion(IsoCode value) {
    if (phoneRegion.value == value) return;
    phoneRegion.value = value;
    rememberAuthPhoneRegion(value);
    if (splitAuthPhone(_observedAccount) case final number?) {
      _observedAccount = number.national;
      replaceAuthPhoneText(accountController, number.national);
    }
    _resetDestination();
  }

  void _accountChanged() {
    final value = accountController.text.trim();
    if (value == _observedAccount) return;
    final number = usesPhoneEntry
        ? splitAuthPhoneEdit(_observedAccount, value)
        : null;
    _observedAccount = value;
    if (number != null) {
      phoneRegion.value = number.region;
      rememberAuthPhoneRegion(number.region);
      _observedAccount = number.national;
      replaceAuthPhoneText(accountController, number.national);
    }
    _resetDestination();
  }

  void _resetDestination() {
    _destinationRevision++;
    _timer?.cancel();
    secondsLeft.value = 0;
    codeController.clear();
    error.value = null;
    status.value = null;
    emailRecommended.value = false;
  }

  void useEmail() => selectChannel(email: true);
  void usePhone() => selectChannel(email: false);

  void selectChannel({
    required bool email,
    bool preserveCurrent = false,
    bool? previousEmail,
  }) {
    // iOS keeps the old keyboard type on an active input connection.
    // Reconnect only after the field has rebuilt with the new channel.
    accountFocus.unfocus();
    final raw = accountController.text.trim();
    _drafts[previousEmail ?? emailAccount.value] = raw;
    _resetDestination();
    emailAccount.value = email;
    final draft = preserveCurrent ? raw : _drafts[email] ?? '';
    _observedAccount = draft;
    accountController.value = TextEditingValue(
      text: draft,
      selection: TextSelection.collapsed(offset: draft.length),
    );
    if (accountFocus.context == null) return;
    final revision = _destinationRevision;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (isClosed || revision != _destinationRevision) return;
      final context = accountFocus.context;
      if (context == null || !context.mounted) return;
      accountFocus.requestFocus();
    });
  }

  void _recommendEmail(String message) {
    _resetDestination();
    status.value = message;
    emailRecommended.value = true;
    accountFocus.unfocus();
  }

  Future<void> requestCode({
    required Future<VerificationCodeResult> Function(String) send,
    required String invalidMessage,
    required String failedMessage,
  }) async {
    if (isClosed || sendingCode.value || secondsLeft.value > 0) return;
    final account = verificationDestination;
    if (account == null) {
      error.value = invalidMessage;
      return;
    }
    sendingCode.value = true;
    error.value = null;
    status.value = null;
    emailRecommended.value = false;
    final revision = _destinationRevision;
    final email = emailAccount.value;
    try {
      final result = await send(account);
      if (isClosed || revision != _destinationRevision) return;
      if (!email && result.preferEmail) {
        _recommendEmail(result.guidance);
        return;
      }
      status.value = result.message(email: email);
      secondsLeft.value = 60;
      _timer?.cancel();
      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        secondsLeft.value--;
        if (secondsLeft.value == 0) timer.cancel();
      });
    } on ApiException catch (exception) {
      if (isClosed || revision != _destinationRevision) return;
      if (!email && isEmailVerificationRecommended(exception)) {
        _recommendEmail(verificationErrorMessage(exception));
      } else {
        error.value = exception.message;
      }
    } catch (_) {
      if (!isClosed && revision == _destinationRevision) {
        error.value = failedMessage;
      }
    } finally {
      if (!isClosed) sendingCode.value = false;
    }
  }

  @override
  void onClose() {
    _timer?.cancel();
    accountController.dispose();
    accountFocus.dispose();
    codeController.dispose();
    super.onClose();
  }
}
