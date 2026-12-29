import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/features/auth/auth_layout.dart';
import 'package:hourx_app/features/auth/referral.dart';

/// Only sign-up and first-time verification can attribute a new account.
class ReferralField extends StatefulWidget {
  const ReferralField({super.key, required this.busy});

  final bool busy;

  @override
  State<ReferralField> createState() => _ReferralFieldState();
}

class _ReferralFieldState extends State<ReferralField> {
  final _draft = ReferralDraft.current;
  final _focus = FocusNode();
  late bool _expanded;

  @override
  void initState() {
    super.initState();
    _expanded = _draft.input.text.isNotEmpty;
    _draft.input.addListener(_showPrefill);
  }

  void _showPrefill() {
    // A link can arrive while the user is already entering a verification code.
    if (!_expanded && _draft.input.text.isNotEmpty) {
      setState(() => _expanded = true);
    }
  }

  @override
  void dispose() {
    _draft.input.removeListener(_showPrefill);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_expanded) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: widget.busy
                ? null
                : () {
                    setState(() => _expanded = true);
                    _focus.requestFocus();
                  },
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              textStyle: AppText.label,
            ),
            icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
            label: Text('auth.referralLabel'.tr),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 18),
      child: AuthField(
        label: 'auth.referralLabel'.tr,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ExcludeFocus(
              excluding: widget.busy,
              child: AbsorbPointer(
                absorbing: widget.busy,
                child: AuthInput(
                  controller: _draft.input,
                  focusNode: _focus,
                  hint: 'auth.referralHint'.tr,
                  icon: Icons.group_add_outlined,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _draft.validate(),
                  suffix: IconButton(
                    tooltip: 'auth.clearReferral'.tr,
                    icon: const Icon(Icons.close_rounded, size: 19),
                    onPressed: () {
                      _draft.input.clear();
                      setState(() => _expanded = false);
                    },
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Obx(() {
              final error = _draft.errorKey.value;
              return Semantics(
                liveRegion: true,
                child: Text(
                  (error ?? 'auth.referralNote').tr,
                  style: AppText.body.copyWith(
                    fontSize: 12,
                    color: error == null ? AppColors.mist : AppColors.danger,
                  ),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}
