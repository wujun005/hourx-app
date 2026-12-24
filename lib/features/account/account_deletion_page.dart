import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/features/account/account_deletion.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/auth/reset_password_page.dart';

class AccountDeletionPage extends StatefulWidget {
  const AccountDeletionPage({super.key});

  @override
  State<AccountDeletionPage> createState() => _AccountDeletionPageState();
}

class _AccountDeletionPageState extends State<AccountDeletionPage> {
  final _password = TextEditingController();
  late final AccountDeletionRepository _repository;
  late final AuthController _auth;
  DeletionOwner? _owner;
  AccountDeletionState? _state;
  Worker? _authWorker;
  bool _busy = false;
  bool _agreed = false;
  bool _invalidOwner = false;
  bool _uncertain = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repository = Get.find<AccountDeletionRepository>();
    _auth = Get.find<AuthController>();
    _owner = _repository.captureOwner();
    _authWorker = ever(_auth.session, (_) {
      _password.clear();
      if (mounted && _owner?.isCurrent(_auth) != true) {
        setState(() => _invalidOwner = true);
      }
    });
    _refresh();
  }

  @override
  void dispose() {
    _authWorker?.dispose();
    _password.clear();
    _password.dispose();
    super.dispose();
  }

  bool get _current => mounted && _owner?.isCurrent(_auth) == true;

  void _apply(AccountDeletionReply reply) {
    if (!mounted) return;
    final completedHere =
        reply.state.status == AccountDeletionStatus.completed &&
        reply.signedOutRevision == _auth.revision &&
        _auth.session.value == null;
    if (!_current && !completedHere) return;
    setState(() {
      _state = reply.state;
      _invalidOwner = false;
      _uncertain = false;
      _error = reply.localCleanupFailed
          ? 'deletion.localCleanupFailed'.tr
          : null;
      if (reply.state.status != AccountDeletionStatus.none) {
        _password.clear();
        _agreed = false;
      }
    });
  }

  String _message(ApiException error) => switch (error.code) {
    'REAUTH_FAILED' => 'deletion.wrongPassword'.tr,
    'CONFIRMATION_REQUIRED' => 'deletion.confirmationRequired'.tr,
    'DELETION_UNCONFIRMED' => 'deletion.uncertain'.tr,
    _ when error.statusCode == 404 || error.statusCode == 503 =>
      'deletion.unavailable'.tr,
    _ => 'deletion.failed'.tr,
  };

  Future<void> _refresh() async {
    final owner = _owner;
    if (_busy || owner == null || !_current) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      _apply(await _repository.read(owner));
    } on ApiException catch (error) {
      if (_current) setState(() => _error = _message(error));
    } catch (_) {
      if (_current) setState(() => _error = 'deletion.failed'.tr);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    final owner = _owner;
    if (_busy ||
        owner == null ||
        !_current ||
        _uncertain ||
        _state?.status != AccountDeletionStatus.none) {
      return;
    }
    if (!_agreed || _password.text.trim().isEmpty) {
      setState(() => _error = 'deletion.completeFields'.tr);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final route = ModalRoute.of(context);
      var answered = false;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) {
          void answer(bool value) {
            if (answered) return;
            answered = true;
            Navigator.of(context).pop(value);
          }

          return AlertDialog(
            scrollable: true,
            title: Text('deletion.confirmTitle'.tr),
            content: Text('deletion.confirmBody'.tr),
            actions: [
              TextButton(
                key: const ValueKey('deletion-cancel'),
                onPressed: () => answer(false),
                child: Text('account.cancel'.tr),
              ),
              FilledButton(
                key: const ValueKey('deletion-confirm'),
                onPressed: () => answer(true),
                child: Text('deletion.submit'.tr),
              ),
            ],
          );
        },
      );
      if (confirmed != true || !_current || route?.isCurrent != true) return;
      final password = _password.text;
      _password.clear();
      _apply(await _repository.submit(owner, password));
    } on ApiException catch (error) {
      if (_current) {
        setState(() {
          _uncertain = error.code == 'DELETION_UNCONFIRMED';
          _error = _message(error);
        });
      }
    } catch (_) {
      if (_current) setState(() => _error = 'deletion.failed'.tr);
    } finally {
      if (mounted) {
        _password.clear();
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = _state?.status;
    final completed =
        status == AccountDeletionStatus.completed && !_invalidOwner;
    return PopScope(
      canPop: !completed,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && completed) Get.offAllNamed(AppRoutes.shell);
      },
      child: Scaffold(
        backgroundColor: AppColors.canvas,
        appBar: AppBar(
          centerTitle: true,
          title: Text(
            'deletion.title'.tr,
            style: AppText.title.copyWith(fontSize: 22),
          ),
          leading: completed
              ? IconButton(
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => Get.offAllNamed(AppRoutes.shell),
                )
              : null,
        ),
        body: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.all(16),
          children: [
            if (_owner == null || _invalidOwner)
              Text('auth.sessionChanged'.tr, style: AppText.body)
            else ...[
              Text('deletion.explanation'.tr, style: AppText.body),
              const SizedBox(height: 16),
              Text('deletion.retention'.tr, style: AppText.body),
              const SizedBox(height: 20),
              if (_state != null) ...[
                Text(
                  'deletion.status.${status!.name}'.tr,
                  key: const ValueKey('deletion-status'),
                  style: AppText.title,
                ),
                if (status == AccountDeletionStatus.requested ||
                    status == AccountDeletionStatus.processing) ...[
                  const SizedBox(height: 10),
                  Text(
                    'deletion.review'.trParams({
                      'days': '${_state!.completionWithinBusinessDays}',
                    }),
                    style: AppText.body,
                  ),
                  Text('deletion.keepSession'.tr, style: AppText.body),
                  if (_state!.requestId?.isNotEmpty == true)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: SelectableText(
                        'deletion.requestId'.trParams({
                          'id': _state!.requestId!,
                        }),
                        style: AppText.body,
                      ),
                    ),
                ],
                if (status == AccountDeletionStatus.none && !_uncertain) ...[
                  const SizedBox(height: 16),
                  TextField(
                    key: const ValueKey('deletion-password'),
                    controller: _password,
                    obscureText: true,
                    enableSuggestions: false,
                    autocorrect: false,
                    enabled: !_busy,
                    decoration: InputDecoration(
                      labelText: 'deletion.password'.tr,
                    ),
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton(
                      onPressed: _busy
                          ? null
                          : () => Get.to(
                              () => ResetPasswordPage(
                                initialAccount: _owner!.session.account,
                              ),
                            ),
                      child: Text('auth.forgot'.tr),
                    ),
                  ),
                  CheckboxListTile(
                    key: const ValueKey('deletion-agree'),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: _agreed,
                    onChanged: _busy
                        ? null
                        : (value) => setState(() => _agreed = value == true),
                    title: Text('deletion.agree'.tr, style: AppText.body),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    key: const ValueKey('deletion-submit'),
                    onPressed: _busy ? null : _submit,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.danger,
                      padding: const EdgeInsets.symmetric(
                        vertical: 15,
                        horizontal: 16,
                      ),
                    ),
                    child: Text(
                      'deletion.submit'.tr,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ],
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(
                    _error!,
                    key: const ValueKey('deletion-error'),
                    style: AppText.body.copyWith(color: AppColors.danger),
                  ),
                ),
              const SizedBox(height: 16),
              if (_busy) const Center(child: CircularProgressIndicator()),
              if (!completed)
                OutlinedButton(
                  key: const ValueKey('deletion-refresh'),
                  onPressed: _busy ? null : _refresh,
                  child: Text('deletion.refresh'.tr),
                ),
              if (completed)
                FilledButton(
                  onPressed: () => Get.offAllNamed(AppRoutes.shell),
                  child: Text('deletion.returnHome'.tr),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
