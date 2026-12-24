import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/theme/app_theme.dart';

/// Cancellation policy as a dialog, not a full page.
Future<void> showBookingPolicyDialog() async {
  final context = Get.overlayContext ?? Get.context;
  if (context == null || !context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (context) => const BookingPolicyDialog(),
  );
}

class BookingPolicyDialog extends StatefulWidget {
  const BookingPolicyDialog({super.key});

  @override
  State<BookingPolicyDialog> createState() => _BookingPolicyDialogState();
}

class _BookingPolicyDialogState extends State<BookingPolicyDialog> {
  late final Future<List<Map<String, dynamic>>> _sectionsFuture = _sections();

  Future<List<Map<String, dynamic>>> _sections() async {
    final data = await rootBundle.load('assets/support-content.json');
    final json = jsonDecode(
      utf8.decode(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      ),
    ) as Map<String, dynamic>;
    final language = Get.locale?.languageCode == 'zh' ? 'zh' : 'en';
    final document =
        (json['documents'] as Map)[language]['terms'] as Map<String, dynamic>;
    final sections = (document['sections'] as List).cast<Map>();
    return [
      for (final section in sections)
        if ('${section['heading']}'.startsWith('8.'))
          section.cast<String, dynamic>(),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 520, maxHeight: height * 0.72),
        child: FutureBuilder<List<Map<String, dynamic>>>(
          future: _sectionsFuture,
          builder: (context, snapshot) {
            final sections = snapshot.data ?? const <Map<String, dynamic>>[];
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'flow.policy'.tr,
                          style: AppText.label.copyWith(fontSize: 18),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: MaterialLocalizations.of(context)
                            .closeButtonTooltip,
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: snapshot.connectionState != ConnectionState.done
                      ? const Padding(
                          padding: EdgeInsets.all(32),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      : ListView(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                          shrinkWrap: true,
                          children: [
                            for (final section in sections) ...[
                              Text(
                                '${section['heading']}',
                                style: AppText.label,
                              ),
                              const SizedBox(height: 8),
                              for (final paragraph
                                  in (section['paragraphs'] as List? ??
                                      const []))
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: Text(
                                    '$paragraph',
                                    style: AppText.body,
                                  ),
                                ),
                              for (final bullet
                                  in (section['bullets'] as List? ?? const []))
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text('•', style: AppText.body),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          '$bullet',
                                          style: AppText.body,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ],
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
