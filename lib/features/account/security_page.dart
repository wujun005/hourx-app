import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/core/network/api_client.dart';
import 'package:hourx_app/core/ui/app_feedback.dart';
import 'package:hourx_app/features/auth/auth_layout.dart';
import 'package:hourx_app/features/auth/auth_service.dart';
import 'package:hourx_app/features/auth/reset_password_page.dart';

class SecurityPage extends StatefulWidget {
  const SecurityPage({super.key});

  @override
  State<SecurityPage> createState() => _SecurityPageState();
}

class _SecurityPageState extends State<SecurityPage> {
  final _old = TextEditingController();
  final _next = TextEditingController();
  final _repeat = TextEditingController();
  var _busy = false;

  @override
  void dispose() {
    _old.dispose();
    _next.dispose();
    _repeat.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    final auth = Get.find<AuthController>();
    final revision = auth.revision;
    final session = auth.session.value;
    if (session == null) return;
    if (_old.text.trim().isEmpty) {
      showToast('auth.needPassword'.tr);
      return;
    }
    if (_next.text.trim().length < 6) {
      showToast('security.short'.tr);
      return;
    }
    if (_next.text != _repeat.text) {
      showToast('security.mismatch'.tr);
      return;
    }
    setState(() => _busy = true);
    try {
      await Get.find<AuthRepository>().changePassword(
        account: session.account,
        oldPassword: _old.text,
        newPassword: _next.text,
      );
      if (!mounted ||
          revision != auth.revision ||
          !identical(session, auth.session.value)) {
        return;
      }
      showToast('security.done'.tr);
      Get.back();
    } on ApiException catch (error) {
      if (mounted && revision == auth.revision) showToast(error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      appBar: AppBar(
        backgroundColor: AppColors.paper,
        centerTitle: true,
        title: Text(
          'security.title'.tr,
          style: AppText.title.copyWith(fontSize: 22),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _SecurityCard(
            children: [
              Text(
                'security.intro'.tr,
                style: AppText.body.copyWith(fontSize: 13),
              ),
              const SizedBox(height: 18),
              AuthField(
                label: 'security.old'.tr,
                child: AuthInput(
                  controller: _old,
                  hint: 'security.old'.tr,
                  icon: Icons.lock_outline,
                  obscure: true,
                  autofillHints: const [AutofillHints.password],
                ),
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  onPressed: () => Get.to(
                    () => ResetPasswordPage(
                      initialAccount:
                          Get.find<AuthController>().session.value?.account ??
                          '',
                    ),
                  ),
                  child: Text('auth.forgot'.tr),
                ),
              ),
              AuthField(
                label: 'security.next'.tr,
                child: AuthInput(
                  controller: _next,
                  hint: 'security.next'.tr,
                  icon: Icons.lock_outline,
                  obscure: true,
                  autofillHints: const [AutofillHints.newPassword],
                ),
              ),
              const SizedBox(height: 14),
              AuthField(
                label: 'security.repeat'.tr,
                child: AuthInput(
                  controller: _repeat,
                  hint: 'security.repeat'.tr,
                  icon: Icons.lock_outline,
                  obscure: true,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submit(),
                ),
              ),
              const SizedBox(height: 18),
              AuthSubmitButton(
                label: 'security.submit'.tr,
                busy: _busy,
                onPressed: _submit,
              ),
            ],
          ),
          const SizedBox(height: 20),
          _SecurityCard(
            children: [
              Text(
                'deletion.title'.tr,
                style: AppText.title.copyWith(fontSize: 18),
              ),
              const SizedBox(height: 8),
              Text(
                'deletion.intro'.tr,
                style: AppText.body.copyWith(fontSize: 13),
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero),
                  onPressed: () => Get.toNamed(AppRoutes.accountDeletion),
                  child: Text('deletion.submit'.tr),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SecurityCard extends StatelessWidget {
  const _SecurityCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 393),
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: AppColors.paper,
          border: Border.all(color: AppColors.line),
          borderRadius: BorderRadius.circular(16),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ),
  );
}
