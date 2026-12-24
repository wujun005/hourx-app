import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:hourx_app/app/routes/app_routes.dart';
import 'package:hourx_app/app/theme/app_theme.dart';
import 'package:hourx_app/core/config/app_config.dart';
import 'package:hourx_app/core/ui/links.dart';
import 'package:hourx_app/features/auth/auth_service.dart';

enum SupportContent {
  terms('account.terms'),
  privacy('account.privacy'),
  deletion('home.deletion'),
  faq('account.faqs');

  const SupportContent(this.titleKey);
  final String titleKey;
}

class SupportContentPage extends StatefulWidget {
  const SupportContentPage(this.content, {super.key});

  final SupportContent content;

  @override
  State<SupportContentPage> createState() => _SupportContentPageState();
}

class _SupportContentPageState extends State<SupportContentPage> {
  late final bool _bookingPolicy =
      widget.content == SupportContent.terms &&
      Get.arguments == 'booking-policy';
  Future<Map<String, dynamic>>? _content;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _content ??= _load();
  }

  Future<Map<String, dynamic>> _load() async {
    final data = await DefaultAssetBundle.of(context)
        .load('assets/support-content.json');
    return jsonDecode(
      utf8.decode(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      ),
    ) as Map<String, dynamic>;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.canvas,
    appBar: AppBar(
      centerTitle: true,
      title: Text(
        (_bookingPolicy ? 'flow.policy' : widget.content.titleKey).tr,
      ),
    ),
    body: FutureBuilder(
      future: _content,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(
            child: OutlinedButton(
              onPressed: () => setState(() => _content = _load()),
              child: Text(
                MaterialLocalizations.of(context).refreshIndicatorSemanticLabel,
              ),
            ),
          );
        }
        final data = snapshot.data;
        if (data == null) {
          return const Center(child: CircularProgressIndicator());
        }

        final language = Localizations.localeOf(context).languageCode;
        final faq = widget.content == SupportContent.faq;
        final documentLanguage = language == 'zh' ? 'zh' : 'en';
        return Directionality(
          textDirection: faq && language == 'ar'
              ? TextDirection.rtl
              : TextDirection.ltr,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 700),
              child: faq
                  ? _FaqContent(
                      groups: data['faq'][language] ?? data['faq']['en'],
                    )
                  : _LegalContent(
                      document:
                          data['documents'][documentLanguage][widget
                              .content
                              .name],
                      deletion: widget.content == SupportContent.deletion,
                      bookingPolicy: _bookingPolicy,
                      mapNotices:
                          widget.content == SupportContent.terms &&
                          !_bookingPolicy &&
                          !kIsWeb &&
                          defaultTargetPlatform == TargetPlatform.iOS,
                    ),
            ),
          ),
        );
      },
    ),
  );
}

class _LegalContent extends StatelessWidget {
  const _LegalContent({
    required this.document,
    required this.deletion,
    required this.bookingPolicy,
    required this.mapNotices,
  });

  final Map<String, dynamic> document;
  final bool deletion;
  final bool bookingPolicy;
  final bool mapNotices;

  @override
  Widget build(BuildContext context) {
    final updated = document['lastUpdated'] as String;
    final sections = (document['sections'] as List).cast<Map>();
    final cancellationSections = bookingPolicy
        ? sections.where((section) {
            final heading = section['heading'] as String;
            return heading.startsWith('8.');
          }).toList()
        : const <Map>[];
    final hasPolicy = cancellationSections.isNotEmpty;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        if (!hasPolicy) Text(document['title'], style: AppText.screen),
        if (!hasPolicy && updated != '____')
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(updated, style: AppText.body),
          ),
        if (!hasPolicy)
          if (document['intro'] case final String intro)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(intro, style: AppText.body),
            ),
        if (deletion)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: FilledButton(
              onPressed: () async {
                if (await ensureLogin() && context.mounted) {
                  await Get.toNamed<void>(AppRoutes.accountDeletion);
                }
              },
              child: Text('deletion.title'.tr),
            ),
          ),
        for (final section in hasPolicy ? cancellationSections : sections)
          _SupportSection(
            heading: section['heading'],
            children: [
              for (final paragraph in section['paragraphs'] ?? const [])
                _Paragraph(paragraph),
              for (final bullet in section['bullets'] ?? const [])
                _Paragraph('•  $bullet'),
              for (final link in section['links'] ?? const [])
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: () => _openSupportLink(link['href']),
                    child: Text(link['label']),
                  ),
                ),
            ],
          ),
        if (hasPolicy)
          TextButton(
            onPressed: () =>
                Get.toNamed<void>(AppRoutes.terms, preventDuplicates: false),
            child: Text('account.terms'.tr),
          ),
        if (mapNotices) const _MapNotices(),
      ],
    );
  }
}

class _MapNotices extends StatefulWidget {
  const _MapNotices();

  @override
  State<_MapNotices> createState() => _MapNoticesState();
}

class _MapNoticesState extends State<_MapNotices> {
  final _notice = const MethodChannel('hourx/maps_configuration')
      .invokeMethod<String>('getMapLicenses');

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _notice,
    builder: (context, snapshot) {
      final text = snapshot.data;
      if (text == null || text.trim().isEmpty) return const SizedBox.shrink();
      final title = Localizations.localeOf(context).languageCode == 'zh'
          ? 'Google 地图许可声明'
          : 'Google Maps licenses';
      return _SupportSection(
        heading: title,
        children: [
          TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => AlertDialog(
                title: Text(title),
                content: SingleChildScrollView(child: SelectableText(text)),
              ),
            ),
            child: Text(MaterialLocalizations.of(context).moreButtonTooltip),
          ),
        ],
      );
    },
  );
}

class _FaqContent extends StatelessWidget {
  const _FaqContent({required this.groups});

  final List<dynamic> groups;

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
    children: [
      for (final group in groups)
        _SupportSection(
          heading: group['title'],
          children: [
            for (final item in group['items'])
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 12),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                title: Text(item['question'], style: AppText.label),
                children: [
                  Text.rich(
                    TextSpan(
                      children: [
                        for (final part in item['answer'])
                          if ((part['to'] ?? part['href'])
                              case final String link)
                            WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: TextButton(
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                  ),
                                ),
                                onPressed: () => _openSupportLink(link),
                                child: Text(part['text']),
                              ),
                            )
                          else
                            TextSpan(text: part['text']),
                      ],
                    ),
                    style: AppText.body,
                  ),
                ],
              ),
          ],
        ),
    ],
  );
}

class _SupportSection extends StatelessWidget {
  const _SupportSection({required this.heading, required this.children});

  final String heading;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(top: 16),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: AppColors.paper,
      border: Border.all(color: AppColors.line),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(heading, style: AppText.title),
        const SizedBox(height: 8),
        ...children,
      ],
    ),
  );
}

class _Paragraph extends StatelessWidget {
  const _Paragraph(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: SelectableText(text, style: AppText.body),
  );
}

Future<void> _openSupportLink(String link) => switch (link) {
  '/terms' => openTerms(),
  '/data-deletion' => openDataDeletion(),
  '/data-deletion#supplier' => openExternal(
    '${AppConfig.dataDeletionUrl}#supplier',
  ),
  _ => openExternal(link),
};
