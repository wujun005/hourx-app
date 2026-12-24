import 'package:flutter/material.dart';
import 'package:hourx_app/app/theme/app_theme.dart';

class EmailDomainSuggestions extends StatelessWidget {
  const EmailDomainSuggestions({
    super.key,
    required this.controller,
    required this.focusNode,
  });

  final TextEditingController controller;
  final FocusNode focusNode;

  static const _domains = ['163.com', 'gmail.com', 'qq.com', 'outlook.com'];
  static final _whitespace = RegExp(r'\s');

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([controller, focusNode]),
    builder: (context, _) {
      final value = controller.value;
      if (!focusNode.hasFocus ||
          (value.composing.isValid && !value.composing.isCollapsed)) {
        return const SizedBox.shrink();
      }
      final text = value.text.trim();
      final at = text.indexOf('@');
      if (at <= 0 ||
          at != text.lastIndexOf('@') ||
          _whitespace.hasMatch(text)) {
        return const SizedBox.shrink();
      }
      final localPart = text.substring(0, at);
      final prefix = text.substring(at + 1).toLowerCase();
      if (_domains.contains(prefix)) return const SizedBox.shrink();
      final matching = _domains.where((domain) => domain.startsWith(prefix));
      if (matching.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: TextFieldTapRegion(
          child: Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final domain in matching)
                ActionChip(
                  label: Text('@$domain', textDirection: TextDirection.ltr),
                  labelStyle: AppText.label.copyWith(fontSize: 12),
                  backgroundColor: AppColors.sandSoft,
                  onPressed: () {
                    final email = '$localPart@$domain';
                    controller.value = TextEditingValue(
                      text: email,
                      selection: TextSelection.collapsed(offset: email.length),
                    );
                    focusNode.requestFocus();
                  },
                ),
            ],
          ),
        ),
      );
    },
  );
}
