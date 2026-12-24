import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/ui/links.dart';
import 'package:hourx_app/core/widgets/hourx_widgets.dart';

class AuthScaffold extends StatelessWidget {
  const AuthScaffold({
    super.key,
    required this.title,
    this.subtitle,
    this.accountPrompt,
    required this.onBack,
    required this.children,
  });

  final String title;
  final String? subtitle;
  final Widget? accountPrompt;
  final VoidCallback onBack;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.canvas,
      body: SafeArea(
        bottom: false,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 36),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 450),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: onBack,
                        style: _authToolStyle,
                        icon: const Icon(Icons.arrow_back_ios_new, size: 15),
                        label: Text(
                          MaterialLocalizations.of(context).backButtonTooltip,
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => showLocalePicker(context),
                        style: _authToolStyle,
                        icon: const Icon(Icons.language, size: 16),
                        label: Text(switch (Localizations.localeOf(context)
                            .languageCode) {
                          'zh' => '中',
                          'ar' => 'العربية',
                          _ => 'EN',
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 40),
                  Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: AppText.screen.copyWith(fontSize: 30),
                    ),
                  ),
                  ?accountPrompt,
                  if (subtitle case final subtitle?) ...[
                    const SizedBox(height: 8),
                    Text(subtitle, style: AppText.body),
                  ],
                  const SizedBox(height: 20),
                  ...children,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final _authToolStyle = OutlinedButton.styleFrom(
  backgroundColor: AppColors.paper,
  foregroundColor: AppColors.ink,
  side: const BorderSide(color: AppColors.line),
  minimumSize: const Size(0, 40),
  padding: const EdgeInsets.symmetric(horizontal: 14),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
  textStyle: AppText.label.copyWith(fontSize: 14),
);

class AuthField extends StatelessWidget {
  const AuthField({
    super.key,
    required this.label,
    required this.child,
    this.action,
  });

  final String label;
  final Widget child;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          Text(label, style: AppText.label.copyWith(fontSize: 14)),
          ?action,
        ],
      ),
      const SizedBox(height: 8),
      child,
    ],
  );
}

class AuthVerificationChannels extends StatelessWidget {
  const AuthVerificationChannels({
    super.key,
    required this.emailSelected,
    required this.onEmail,
    required this.onWhatsApp,
    this.whatsAppFirst = false,
  });

  final bool? emailSelected;
  final VoidCallback onEmail;
  final VoidCallback onWhatsApp;
  final bool whatsAppFirst;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: AppColors.sandSoft,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Padding(
      padding: const EdgeInsets.all(4),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _tab(email: !whatsAppFirst),
            const SizedBox(width: 4),
            _tab(email: whatsAppFirst),
          ],
        ),
      ),
    ),
  );

  Widget _tab({required bool email}) {
    final selected = emailSelected == email;
    return Expanded(
      child: Semantics(
        selected: selected,
        child: TextButton(
          onPressed: selected ? null : (email ? onEmail : onWhatsApp),
          style: TextButton.styleFrom(
            foregroundColor: AppColors.ink,
            disabledForegroundColor: AppColors.paper,
            disabledBackgroundColor: AppColors.ink,
            minimumSize: const Size.fromHeight(44),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(9),
            ),
            textStyle: AppText.label.copyWith(fontSize: 13),
          ),
          child: Text(
            (email ? 'auth.emailOtpTab' : 'auth.whatsAppOtpTab').tr,
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}

class AuthCodeRow extends StatelessWidget {
  const AuthCodeRow({
    required this.input,
    super.key,
    required this.label,
    required this.onPressed,
  });

  final AuthInput input;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final button = OutlinedButton(
      onPressed: onPressed,
      style: _authToolStyle.copyWith(
        backgroundColor: const WidgetStatePropertyAll(AppColors.sandSoft),
        minimumSize: const WidgetStatePropertyAll(Size(0, 48)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        ),
      ),
      child: Text(label, textAlign: TextAlign.center),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        // Reserve enough space for the code even when the action grows.
        if (constraints.maxWidth <
            MediaQuery.textScalerOf(context).scale(14) * 16) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [input, button],
          );
        }
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Expanded(child: input),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth * .45,
                ),
                child: button,
              ),
            ],
          ),
        );
      },
    );
  }
}

class AuthAccountRow extends StatelessWidget {
  const AuthAccountRow({super.key, this.dialCode, required this.input});

  final Widget? dialCode;
  final AuthInput input;

  @override
  Widget build(BuildContext context) => Focus(
    child: Builder(
      builder: (context) {
        final focused = Focus.of(context).hasFocus;
        return Container(
          padding: EdgeInsetsDirectional.only(
            start: dialCode == null ? 6 : 4,
            end: 8,
          ),
          decoration: BoxDecoration(
            color: AppColors.paper,
            border: Border.all(color: focused ? AppColors.ink : AppColors.line),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              if (dialCode case final code?) ...[
                code,
                const SizedBox(width: 8),
              ],
              Expanded(child: input),
            ],
          ),
        );
      },
    ),
  );
}

class AuthInput extends StatelessWidget {
  const AuthInput({
    super.key,
    required this.controller,
    required this.hint,
    required this.icon,
    this.obscure = false,
    this.keyboardType,
    this.textInputAction = TextInputAction.next,
    this.onSubmitted,
    this.suffix,
    this.autofillHints,
    this.focusNode,
    this.borderless = false,
  });

  final TextEditingController controller;
  final String hint;
  final IconData icon;
  final bool obscure;
  final TextInputType? keyboardType;
  final TextInputAction textInputAction;
  final ValueChanged<String>? onSubmitted;
  final Widget? suffix;
  final Iterable<String>? autofillHints;
  final FocusNode? focusNode;
  final bool borderless;

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.all(Radius.circular(12));
    return TextField(
      controller: controller,
      focusNode: focusNode,
      textDirection: TextDirection.ltr,
      obscureText: obscure,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      autofillHints: autofillHints,
      autocorrect: false,
      enableSuggestions: !obscure,
      onSubmitted: onSubmitted,
      style: AppText.body.copyWith(color: AppColors.ink, fontSize: 14),
      decoration: InputDecoration(
        hintText: hint,
        hintTextDirection: keyboardType == TextInputType.phone
            ? TextDirection.ltr
            : Directionality.of(context),
        hintStyle: AppText.body.copyWith(fontSize: 14),
        prefixIcon: Icon(icon, size: 19, color: AppColors.mist),
        prefixIconConstraints: BoxConstraints(minWidth: borderless ? 30 : 43),
        suffixIcon: suffix,
        filled: !borderless,
        fillColor: Colors.white.withValues(alpha: 0.9),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 15,
        ),
        border: borderless
            ? InputBorder.none
            : const OutlineInputBorder(
                borderRadius: radius,
                borderSide: BorderSide(color: AppColors.line),
              ),
        enabledBorder: borderless
            ? InputBorder.none
            : const OutlineInputBorder(
                borderRadius: radius,
                borderSide: BorderSide(color: AppColors.line),
              ),
        focusedBorder: borderless
            ? InputBorder.none
            : const OutlineInputBorder(
                borderRadius: radius,
                borderSide: BorderSide(color: AppColors.ink),
              ),
      ),
    );
  }
}

class AuthDialCode extends StatelessWidget {
  const AuthDialCode({
    super.key,
    required this.value,
    required this.codes,
    required this.onChanged,
  });

  final String value;
  final List<String> codes;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsetsDirectional.only(start: 8, end: 5),
      decoration: BoxDecoration(
        color: AppColors.sandSoft,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: AppColors.line),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: value,
          borderRadius: BorderRadius.circular(12),
          icon: const Icon(Icons.expand_more_rounded, size: 18),
          style: AppText.label.copyWith(fontSize: 12),
          items: [
            for (final code in codes)
              DropdownMenuItem(
                value: code,
                child: Text(code, textDirection: TextDirection.ltr),
              ),
          ],
          onChanged: onChanged,
        ),
      ),
    );
  }
}

class AuthSubmitButton extends StatelessWidget {
  const AuthSubmitButton({
    super.key,
    required this.label,
    required this.busy,
    required this.onPressed,
  });

  final String label;
  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        onPressed: busy ? null : onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.ink,
          disabledBackgroundColor: AppColors.ink.withValues(alpha: 0.6),
          disabledForegroundColor: Colors.white,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: AppText.label.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
        child: busy
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox.square(
                    dimension: 15,
                    child: CircularProgressIndicator(
                      color: Colors.white,
                      strokeWidth: 2,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Flexible(child: Text(label, textAlign: TextAlign.center)),
                ],
              )
            : Text(label, textAlign: TextAlign.center),
      ),
    );
  }
}

class AuthAccountPrompt extends StatelessWidget {
  const AuthAccountPrompt({
    super.key,
    required this.prompt,
    required this.action,
    required this.onPressed,
  });

  final String prompt;
  final String action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.start,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(prompt, style: AppText.body.copyWith(fontSize: 14)),
        TextButton(
          onPressed: onPressed,
          style: TextButton.styleFrom(
            foregroundColor: AppColors.ink,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            textStyle: AppText.label.copyWith(
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          child: Text(action),
        ),
      ],
    );
  }
}

class AuthDivider extends StatelessWidget {
  const AuthDivider({super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Expanded(child: Divider()),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15),
          child: Text('auth.or'.tr, style: AppText.body.copyWith(fontSize: 11)),
        ),
        const Expanded(child: Divider()),
      ],
    );
  }
}

class AuthLegalNotice extends StatelessWidget {
  const AuthLegalNotice({super.key, required this.lead});

  final String lead;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            lead,
            style: AppText.body.copyWith(fontSize: 13),
            textAlign: TextAlign.center,
          ),
          _link('auth.termsLink'.tr, openTerms),
          Text('auth.and'.tr, style: AppText.body.copyWith(fontSize: 13)),
          _link('auth.privacyLink'.tr, openPrivacy),
        ],
      ),
    );
  }

  Widget _link(String text, VoidCallback onPressed) => TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(
      foregroundColor: AppColors.ink,
      padding: const EdgeInsets.symmetric(horizontal: 3),
      minimumSize: const Size(0, 36),
      textStyle: AppText.label.copyWith(
        fontSize: 13,
        decoration: TextDecoration.underline,
      ),
    ),
    child: Text(text),
  );
}

class AuthVerificationNotice extends StatelessWidget {
  const AuthVerificationNotice(
    this.message, {
    super.key,
    this.detail,
    this.onUseEmail,
    this.emailActionLabel,
  });

  final String? message;
  final String? detail;
  final VoidCallback? onUseEmail;
  final String? emailActionLabel;

  @override
  Widget build(BuildContext context) {
    if (message == null) return const SizedBox.shrink();
    if (onUseEmail case final useEmail?) {
      return Container(
        padding: const EdgeInsets.all(14),
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: AppColors.sandSoft,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppColors.line),
        ),
        child: Semantics(
          liveRegion: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('auth.emailFallbackTitle'.tr, style: AppText.label),
              const SizedBox(height: 6),
              Text(message!, style: AppText.body),
              if (detail != null) ...[
                const SizedBox(height: 4),
                Text(detail!, style: AppText.body),
              ],
              const SizedBox(height: 12),
              AuthSubmitButton(
                key: const ValueKey('verification-use-email'),
                label: emailActionLabel ?? 'auth.useEmail'.tr,
                busy: false,
                onPressed: useEmail,
              ),
            ],
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        liveRegion: true,
        child: Column(
          children: [
            Text(message!, style: AppText.body, textAlign: TextAlign.center),
            if (detail != null) ...[
              const SizedBox(height: 4),
              Text(detail!, style: AppText.body, textAlign: TextAlign.center),
            ],
          ],
        ),
      ),
    );
  }
}

class AuthError extends StatelessWidget {
  const AuthError(this.message, {super.key});

  final String? message;

  @override
  Widget build(BuildContext context) {
    if (message == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        liveRegion: true,
        child: Text(
          message!,
          style: AppText.body.copyWith(color: AppColors.danger, fontSize: 12),
        ),
      ),
    );
  }
}
