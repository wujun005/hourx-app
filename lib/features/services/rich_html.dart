import 'package:flutter/material.dart';
import 'package:hourx_app/app/theme/app_theme.dart';

const richHtmlStyle = TextStyle(
  color: AppColors.mist,
  fontSize: 14,
  height: 1.55,
);

/// Renders the Quill HTML the catalog API stores for service copy.
class RichHtmlView extends StatelessWidget {
  const RichHtmlView(this.html, {super.key});

  final String html;

  @override
  Widget build(BuildContext context) {
    final source = html.trim();
    if (source.isEmpty) return const SizedBox.shrink();
    final cleaned = source.replaceAll(
      RegExp(
        r'<span\b[^>]*\bql-ui\b[^>]*>[\s\S]*?</span>',
        caseSensitive: false,
      ),
      '',
    );
    if (!RegExp(r'<\/?[a-z]', caseSensitive: false).hasMatch(cleaned)) {
      return Text(_decode(cleaned), style: richHtmlStyle);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: _blocks(cleaned),
    );
  }
}

List<Widget> _blocks(String html) {
  final pattern = RegExp(
    r'<(p|ol|ul|h[1-4]|blockquote)\b[^>]*>([\s\S]*?)</\1>',
    caseSensitive: false,
  );
  final widgets = <Widget>[];
  var cursor = 0;
  for (final match in pattern.allMatches(html)) {
    final before = html.substring(cursor, match.start);
    final loose = _decode(before.replaceAll(RegExp(r'<[^>]+>'), '')).trim();
    if (loose.isNotEmpty) widgets.add(Text(loose, style: richHtmlStyle));
    final tag = match.group(1)!.toLowerCase();
    final inner = match.group(2) ?? '';
    if (tag == 'ol' || tag == 'ul') {
      widgets.add(_list(inner, tag == 'ol'));
    } else {
      final style = tag.startsWith('h')
          ? richHtmlStyle.copyWith(
              color: AppColors.ink,
              fontSize: tag == 'h1'
                  ? 20
                  : tag == 'h2'
                  ? 18
                  : 16,
              fontWeight: FontWeight.w800,
              height: 1.35,
            )
          : richHtmlStyle;
      widgets.add(
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text.rich(TextSpan(children: _inlines(inner, style))),
        ),
      );
    }
    cursor = match.end;
  }
  final tail = _decode(
    html.substring(cursor).replaceAll(RegExp(r'<[^>]+>'), ''),
  ).trim();
  if (tail.isNotEmpty) widgets.add(Text(tail, style: richHtmlStyle));
  if (widgets.isEmpty) {
    widgets.add(
      Text(
        _decode(html.replaceAll(RegExp(r'<[^>]+>'), ' ')),
        style: richHtmlStyle,
      ),
    );
  }
  return widgets;
}

Widget _list(String inner, bool orderedParent) {
  final items = RegExp(
    r'<li\b([^>]*)>([\s\S]*?)</li>',
    caseSensitive: false,
  ).allMatches(inner);
  final rows = <Widget>[];
  var number = 1;
  for (final item in items) {
    final attrs = item.group(1) ?? '';
    final ordered =
        RegExp('data-list=["\']?ordered', caseSensitive: false).hasMatch(attrs)
        ? true
        : RegExp('data-list=["\']?bullet', caseSensitive: false).hasMatch(attrs)
        ? false
        : orderedParent;
    final indent =
        int.tryParse(
          RegExp(r'ql-indent-(\d+)').firstMatch(attrs)?.group(1) ?? '',
        ) ??
        0;
    final marker = ordered ? '${number++}.' : '•';
    rows.add(
      Padding(
        padding: EdgeInsetsDirectional.only(start: indent * 18, bottom: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 18),
              child: Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: Text(marker, style: richHtmlStyle),
              ),
            ),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: _inlines(item.group(2) ?? '', richHtmlStyle),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
  return Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Column(children: rows),
  );
}

List<InlineSpan> _inlines(String source, TextStyle style) {
  final pattern = RegExp(
    r'<(/?)([a-z0-9]+)\b([^>]*)>|([^<]+)',
    caseSensitive: false,
  );
  final spans = <InlineSpan>[];
  var italic = 0;
  var bold = 0;
  for (final match in pattern.allMatches(source)) {
    final text = match.group(4);
    final name = match.group(2)?.toLowerCase();
    if (text != null) {
      final decoded = _decode(text);
      if (decoded.isEmpty) continue;
      spans.add(
        TextSpan(
          text: decoded,
          style: style.copyWith(
            fontStyle: italic > 0 ? FontStyle.italic : FontStyle.normal,
            fontWeight: bold > 0 ? FontWeight.w700 : style.fontWeight,
          ),
        ),
      );
      continue;
    }
    if (name == 'br') {
      spans.add(const TextSpan(text: '\n'));
      continue;
    }
    final closing = match.group(1) == '/';
    if (name == 'em' || name == 'i') {
      italic += closing ? -1 : 1;
      if (italic < 0) italic = 0;
    } else if (name == 'strong' || name == 'b') {
      bold += closing ? -1 : 1;
      if (bold < 0) bold = 0;
    }
  }
  if (spans.isEmpty) {
    final plain = _decode(source.replaceAll(RegExp(r'<[^>]+>'), ''));
    if (plain.trim().isNotEmpty) spans.add(TextSpan(text: plain, style: style));
  }
  return spans;
}

String _decode(String value) {
  return value
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#039;', "'");
}
