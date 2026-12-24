import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/features/locale/locale_controller.dart';

enum HourxButtonTone { ink, light, ghost }

/// Keep the amount on the trailing edge, including when the page reads RTL.
/// A currency code and its value should stay together on compact receipts.
class HourxAmountRow extends StatelessWidget {
  const HourxAmountRow({
    super.key,
    required this.label,
    required this.amount,
    this.labelStyle = AppText.body,
    this.amountStyle = AppText.label,
  });

  final String label;
  final String amount;
  final TextStyle labelStyle;
  final TextStyle amountStyle;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final style = DefaultTextStyle.of(context).style
        .merge(amountStyle)
        .copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    final caption = Text(label, style: labelStyle);
    final value = Text(
      amount,
      textDirection: TextDirection.ltr,
      textAlign: rtl ? TextAlign.left : TextAlign.right,
      style: style,
    );
    return SizedBox(
      width: double.infinity,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final painter = TextPainter(
            text: TextSpan(text: amount, style: style),
            textDirection: TextDirection.ltr,
            textScaler: MediaQuery.textScalerOf(context),
            locale: Localizations.maybeLocaleOf(context),
          )..layout();
          final amountWidth = painter.width.ceilToDouble();
          painter.dispose();
          if (amountWidth > constraints.maxWidth * .55) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                caption,
                const SizedBox(height: 4),
                Align(alignment: AlignmentDirectional.centerEnd, child: value),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(child: caption),
              const SizedBox(width: 12),
              value,
            ],
          );
        },
      ),
    );
  }
}

class HourxButton extends StatelessWidget {
  const HourxButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.tone = HourxButtonTone.ink,
    this.expand = true,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool busy;
  final HourxButtonTone tone;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final spinnerColor = tone == HourxButtonTone.ink
        ? Colors.white
        : AppColors.ink;
    final child = busy
        ? SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: spinnerColor,
            ),
          )
        : Text(label, textAlign: TextAlign.center);
    final action = busy ? null : onPressed;

    final button = switch (tone) {
      HourxButtonTone.ghost => TextButton(onPressed: action, child: child),
      HourxButtonTone.light => ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.paper,
          foregroundColor: AppColors.ink,
          elevation: 0,
          shadowColor: Colors.transparent,
          minimumSize: const Size(0, 52),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          side: const BorderSide(color: AppColors.line),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(16)),
          ),
          textStyle: AppText.button,
        ),
        onPressed: action,
        child: child,
      ),
      HourxButtonTone.ink => ElevatedButton(onPressed: action, child: child),
    };

    if (!expand || tone == HourxButtonTone.ghost) return button;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: SizedBox(width: double.infinity, child: button),
    );
  }
}

class HourxField extends StatelessWidget {
  const HourxField({
    super.key,
    required this.controller,
    required this.label,
    this.hint,
    this.obscure = false,
    this.keyboardType,
    this.textInputAction,
    this.suffix,
    this.autofillHints,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final bool obscure;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final Widget? suffix;
  final Iterable<String>? autofillHints;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppText.label),
        const SizedBox(height: 8),
        TextField(
          controller: controller,
          obscureText: obscure,
          keyboardType: keyboardType,
          textInputAction: textInputAction,
          autofillHints: autofillHints,
          autocorrect: false,
          enableSuggestions: !obscure,
          onSubmitted: onSubmitted,
          decoration: InputDecoration(hintText: hint, suffixIcon: suffix),
        ),
      ],
    );
  }
}

class HourxChip extends StatelessWidget {
  const HourxChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? AppColors.ink : AppColors.paper,
        shape: StadiumBorder(
          side: BorderSide(color: selected ? AppColors.ink : AppColors.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          customBorder: const StadiumBorder(),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: AppText.label.copyWith(
                    color: selected ? Colors.white : AppColors.ink,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final zh = Get.locale?.languageCode == 'zh';
    return Text(zh ? text : text.toUpperCase(), style: AppText.eyebrow);
  }
}

Future<void> showLocalePicker(BuildContext context) async {
  final controller = Get.find<LocaleController>();
  final selected = await showModalBottomSheet<Locale>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('account.language'.tr, style: AppText.title),
            ),
            for (final locale in LocaleController.supportedLocales)
              ListTile(
                key: ValueKey('locale-${locale.languageCode}'),
                contentPadding: EdgeInsets.zero,
                title: Text(
                  LocaleController.nameFor(locale.languageCode),
                  textAlign: Directionality.of(context) == TextDirection.rtl
                      ? TextAlign.right
                      : TextAlign.left,
                  textDirection: locale.languageCode == 'ar'
                      ? TextDirection.rtl
                      : TextDirection.ltr,
                ),
                trailing:
                    controller.locale.value.languageCode == locale.languageCode
                    ? const Icon(
                        Icons.check_circle_rounded,
                        color: AppColors.mint,
                      )
                    : null,
                onTap: () => Navigator.of(context).pop(locale),
              ),
          ],
        ),
      ),
    ),
  );
  if (selected != null) await controller.setLocale(selected);
}

class LocalePicker extends StatelessWidget {
  const LocalePicker({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = Get.find<LocaleController>();
    return Obx(
      () => TextButton.icon(
        onPressed: () => showLocalePicker(context),
        icon: const Icon(Icons.language_rounded, size: 17),
        label: Text(controller.languageName),
        style: TextButton.styleFrom(
          textStyle: AppText.label.copyWith(fontSize: 12),
        ),
      ),
    );
  }
}

class LocaleChip extends StatelessWidget {
  const LocaleChip({super.key});

  @override
  Widget build(BuildContext context) => const LocalePicker();
}

class LocaleRefresh extends StatelessWidget {
  const LocaleRefresh({super.key, required this.builder});

  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    final locale = Get.find<LocaleController>();
    return Obx(() {
      locale.locale.value;
      return builder(context);
    });
  }
}

class MissingScaffold extends StatelessWidget {
  const MissingScaffold({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'detail.missing'.tr,
            style: AppText.body,
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}

class MenuRow extends StatelessWidget {
  const MenuRow({
    super.key,
    required this.label,
    required this.onTap,
    this.trailing,
    this.icon,
  });

  final String label;
  final VoidCallback onTap;
  final String? trailing;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: AppColors.line)),
          ),
          child: Row(
            children: [
              if (icon != null) ...[
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: AppColors.mintSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, size: 20, color: AppColors.ink),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Text(label, style: AppText.label.copyWith(fontSize: 14)),
              ),
              if (trailing != null) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    trailing!,
                    style: AppText.body.copyWith(fontSize: 12),
                    textAlign: TextAlign.end,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Icon(
                Directionality.of(context) == TextDirection.rtl
                    ? Icons.chevron_left
                    : Icons.chevron_right,
                color: AppColors.mist,
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shared wordmark, kept as text so it stays crisp at every device scale.
class HourxWordmark extends StatelessWidget {
  const HourxWordmark({super.key, this.fontSize = 24, this.color});

  final double fontSize;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        style: TextStyle(
          fontFamily: 'Manrope',
          fontSize: fontSize,
          height: 1.15,
          color: color ?? AppColors.ink,
          letterSpacing: -1.2,
        ),
        children: const [
          TextSpan(
            text: 'Hour',
            style: TextStyle(fontWeight: FontWeight.w900),
          ),
          TextSpan(
            text: 'X',
            style: TextStyle(
              color: AppColors.mint,
              fontWeight: FontWeight.w900,
            ),
          ),
          TextSpan(
            text: ' Home',
            style: TextStyle(fontWeight: FontWeight.w500, letterSpacing: -0.8),
          ),
        ],
      ),
      semanticsLabel: 'HourX Home',
      textDirection: TextDirection.ltr,
      maxLines: 1,
    );
  }
}
