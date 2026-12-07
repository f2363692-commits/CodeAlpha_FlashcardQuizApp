import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Self-contained, zero-dependency Markdown renderer for modern AI Chat &
/// Study Assistant messages.
///
/// Supports:
/// - Headings (`#`..`######`)
/// - Fenced code blocks (```` ```lang ... ``` ````) with forced LTR, horizontal scroll, and Copy button
/// - GFM pipe tables (`| a | b |`) with horizontal scroll
/// - Unordered & ordered lists (RTL/LTR aware)
/// - Blockquotes (`> ...`)
/// - Inline `**bold**`, `*italic*`, and `` `inline code` ``
class RichMarkdownMessage extends StatelessWidget {
  const RichMarkdownMessage({
    super.key,
    required this.markdown,
    this.textColor,
  });

  final String markdown;
  final Color? textColor;

  @override
  Widget build(BuildContext context) {
    final blocks = _parseBlocks(markdown);
    if (blocks.isEmpty) {
      return SelectableText(
        markdown,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: textColor),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < blocks.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          _buildBlock(context, blocks[i]),
        ],
      ],
    );
  }

  Widget _buildBlock(BuildContext context, _MdBlock block) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final baseStyle = theme.textTheme.bodyMedium?.copyWith(
          color: textColor ?? scheme.onSurface,
          height: 1.48,
        ) ??
        const TextStyle(fontSize: 14, height: 1.48);

    switch (block.type) {
      case _MdBlockType.heading:
        final headingStyle = switch (block.level) {
          1 => theme.textTheme.titleLarge,
          2 => theme.textTheme.titleMedium,
          _ => theme.textTheme.titleSmall,
        }
            ?.copyWith(
          fontWeight: FontWeight.w700,
          color: textColor ?? scheme.onSurface,
        );
        return _RichInlineText(
          text: block.text,
          baseStyle: headingStyle ?? baseStyle.copyWith(fontWeight: FontWeight.w700),
        );

      case _MdBlockType.code:
        return _CodeBlockCard(
          language: block.language,
          code: block.text,
        );

      case _MdBlockType.table:
        return _MarkdownTableView(
          headers: block.tableHeaders,
          rows: block.tableRows,
          baseStyle: baseStyle,
        );

      case _MdBlockType.blockquote:
        return Container(
          padding: const EdgeInsetsDirectional.fromSTEB(12, 6, 8, 6),
          decoration: BoxDecoration(
            border: BorderDirectional(
              start: BorderSide(color: scheme.primary, width: 3),
            ),
            color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(6),
          ),
          child: _RichInlineText(
            text: block.text,
            baseStyle: baseStyle.copyWith(fontStyle: FontStyle.italic),
          ),
        );

      case _MdBlockType.list:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final item in block.listItems)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 22,
                      child: Text(
                        item.marker,
                        style: baseStyle.copyWith(
                          fontWeight: FontWeight.w700,
                          color: scheme.primary,
                        ),
                      ),
                    ),
                    Expanded(
                      child: _RichInlineText(
                        text: item.content,
                        baseStyle: baseStyle,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );

      case _MdBlockType.paragraph:
        return _RichInlineText(text: block.text, baseStyle: baseStyle);
    }
  }

  List<_MdBlock> _parseBlocks(String input) {
    final lines = input.replaceAll('\r\n', '\n').split('\n');
    final blocks = <_MdBlock>[];
    var i = 0;

    while (i < lines.length) {
      final line = lines[i];
      final trimmed = line.trim();
      if (trimmed.isEmpty) {
        i++;
        continue;
      }

      // 1. Fenced code block
      if (trimmed.startsWith('```')) {
        final lang = trimmed.substring(3).trim();
        final codeLines = <String>[];
        i++;
        while (i < lines.length && !lines[i].trim().startsWith('```')) {
          codeLines.add(lines[i]);
          i++;
        }
        if (i < lines.length) i++; // consume closing ```
        blocks.add(
          _MdBlock(
            type: _MdBlockType.code,
            text: codeLines.join('\n'),
            language: lang,
          ),
        );
        continue;
      }

      // 2. Heading
      final headingMatch = RegExp(r'^(#{1,6})\s+(.+)$').firstMatch(trimmed);
      if (headingMatch != null) {
        blocks.add(
          _MdBlock(
            type: _MdBlockType.heading,
            level: headingMatch.group(1)!.length,
            text: headingMatch.group(2)!.trim(),
          ),
        );
        i++;
        continue;
      }

      // 3. GFM Pipe Table
      if (trimmed.contains('|') &&
          i + 1 < lines.length &&
          RegExp(r'^\|?[\s:\-]+\|[\s:\-\|]+$').hasMatch(lines[i + 1].trim())) {
        final headers = _splitTableRow(trimmed);
        i += 2; // skip header + separator
        final rows = <List<String>>[];
        while (i < lines.length &&
            lines[i].trim().isNotEmpty &&
            lines[i].contains('|')) {
          rows.add(_splitTableRow(lines[i].trim()));
          i++;
        }
        blocks.add(
          _MdBlock(
            type: _MdBlockType.table,
            text: '',
            tableHeaders: headers,
            tableRows: rows,
          ),
        );
        continue;
      }

      // 4. Blockquote
      if (trimmed.startsWith('>')) {
        final quoteLines = <String>[];
        while (i < lines.length && lines[i].trim().startsWith('>')) {
          quoteLines.add(lines[i].trim().replaceFirst(RegExp(r'^>\s?'), ''));
          i++;
        }
        blocks.add(
          _MdBlock(
            type: _MdBlockType.blockquote,
            text: quoteLines.join('\n'),
          ),
        );
        continue;
      }

      // 5. Bullet or numbered list
      final listMatch =
          RegExp(r'^(\s*)([-*•]|\d+\.)\s+(.+)$').firstMatch(line);
      if (listMatch != null) {
        final items = <_MdListItem>[];
        while (i < lines.length) {
          final m = RegExp(r'^(\s*)([-*•]|\d+\.)\s+(.+)$').firstMatch(lines[i]);
          if (m == null) break;
          final rawMarker = m.group(2)!;
          items.add(
            _MdListItem(
              marker: rawMarker == '-' || rawMarker == '*' ? '•' : rawMarker,
              content: m.group(3)!.trim(),
            ),
          );
          i++;
        }
        blocks.add(
          _MdBlock(
            type: _MdBlockType.list,
            text: '',
            listItems: items,
          ),
        );
        continue;
      }

      // 6. Paragraph (collect until blank line or block boundary)
      final paraLines = <String>[line.trim()];
      i++;
      while (i < lines.length) {
        final next = lines[i].trim();
        if (next.isEmpty ||
            next.startsWith('```') ||
            next.startsWith('>') ||
            RegExp(r'^#{1,6}\s+').hasMatch(next) ||
            RegExp(r'^([-*•]|\d+\.)\s+').hasMatch(next)) {
          break;
        }
        paraLines.add(next);
        i++;
      }
      blocks.add(
        _MdBlock(
          type: _MdBlockType.paragraph,
          text: paraLines.join('\n'),
        ),
      );
    }
    return blocks;
  }

  List<String> _splitTableRow(String line) {
    var cleaned = line.trim();
    if (cleaned.startsWith('|')) cleaned = cleaned.substring(1);
    if (cleaned.endsWith('|')) cleaned = cleaned.substring(0, cleaned.length - 1);
    return cleaned.split('|').map((c) => c.trim()).toList();
  }
}

enum _MdBlockType { heading, code, table, blockquote, list, paragraph }

class _MdListItem {
  const _MdListItem({required this.marker, required this.content});
  final String marker;
  final String content;
}

class _MdBlock {
  const _MdBlock({
    required this.type,
    required this.text,
    this.level = 1,
    this.language = '',
    this.listItems = const <_MdListItem>[],
    this.tableHeaders = const <String>[],
    this.tableRows = const <List<String>>[],
  });

  final _MdBlockType type;
  final String text;
  final int level;
  final String language;
  final List<_MdListItem> listItems;
  final List<String> tableHeaders;
  final List<List<String>> tableRows;
}

class _RichInlineText extends StatelessWidget {
  const _RichInlineText({required this.text, required this.baseStyle});

  final String text;
  final TextStyle baseStyle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final spans = <InlineSpan>[];
    final pattern = RegExp(
      r'(`[^`\n]+`|\*\*[^*\n]+\*\*|__[^_\n]+__|\*[^*\n]+\*)',
    );
    var lastEnd = 0;

    for (final match in pattern.allMatches(text)) {
      if (match.start > lastEnd) {
        spans.add(
          TextSpan(text: text.substring(lastEnd, match.start), style: baseStyle),
        );
      }
      final token = match.group(0)!;
      if (token.startsWith('`') && token.endsWith('`')) {
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  token.substring(1, token.length - 1),
                  style: baseStyle.copyWith(
                    fontFamily: 'monospace',
                    fontSize: (baseStyle.fontSize ?? 14) - 1,
                    color: scheme.primary,
                  ),
                ),
              ),
            ),
          ),
        );
      } else if ((token.startsWith('**') && token.endsWith('**')) ||
          (token.startsWith('__') && token.endsWith('__'))) {
        spans.add(
          TextSpan(
            text: token.substring(2, token.length - 2),
            style: baseStyle.copyWith(fontWeight: FontWeight.w700),
          ),
        );
      } else if (token.startsWith('*') && token.endsWith('*')) {
        spans.add(
          TextSpan(
            text: token.substring(1, token.length - 1),
            style: baseStyle.copyWith(fontStyle: FontStyle.italic),
          ),
        );
      }
      lastEnd = match.end;
    }

    if (lastEnd < text.length) {
      spans.add(TextSpan(text: text.substring(lastEnd), style: baseStyle));
    }

    return SelectableText.rich(TextSpan(children: spans));
  }
}

class _CodeBlockCard extends StatefulWidget {
  const _CodeBlockCard({required this.language, required this.code});

  final String language;
  final String code;

  @override
  State<_CodeBlockCard> createState() => _CodeBlockCardState();
}

class _CodeBlockCardState extends State<_CodeBlockCard> {
  bool _copied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.code));
    if (!mounted) return;
    setState(() => _copied = true);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest.withValues(alpha: 0.7),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(11),
                ),
              ),
              child: Row(
                children: [
                  Text(
                    widget.language.isEmpty ? 'code' : widget.language,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  const Spacer(),
                  InkWell(
                    onTap: _copy,
                    borderRadius: BorderRadius.circular(6),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _copied ? Icons.check : Icons.copy_outlined,
                            size: 14,
                            color: _copied ? scheme.primary : scheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _copied
                                ? (isAr ? 'تم النسخ' : 'Copied')
                                : (isAr ? 'نسخ' : 'Copy'),
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.all(12),
              child: SelectableText(
                widget.code,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontFamily: 'monospace',
                      height: 1.45,
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MarkdownTableView extends StatelessWidget {
  const _MarkdownTableView({
    required this.headers,
    required this.rows,
    required this.baseStyle,
  });

  final List<String> headers;
  final List<List<String>> rows;
  final TextStyle baseStyle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colCount = headers.length;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Container(
        decoration: BoxDecoration(
          border: Border.all(color: scheme.outlineVariant),
          borderRadius: BorderRadius.circular(10),
        ),
        child: DataTable(
          headingRowHeight: 38,
          dataRowMinHeight: 34,
          dataRowMaxHeight: 68,
          columnSpacing: 16,
          horizontalMargin: 12,
          headingRowColor: WidgetStatePropertyAll(
            scheme.surfaceContainerHighest.withValues(alpha: 0.65),
          ),
          columns: [
            for (final h in headers)
              DataColumn(
                label: Text(
                  h,
                  style: baseStyle.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
          ],
          rows: [
            for (final row in rows)
              DataRow(
                cells: [
                  for (var c = 0; c < colCount; c++)
                    DataCell(
                      Text(
                        c < row.length ? row[c] : '',
                        style: baseStyle,
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
