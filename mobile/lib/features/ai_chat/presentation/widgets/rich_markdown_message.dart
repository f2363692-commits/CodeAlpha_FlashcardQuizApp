import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Zero-dependency, offline-first Markdown + BiDi + Math renderer for AI Chat,
/// Study Assistant, and Professor Mode messages.
///
/// Key guarantees:
/// - Per-block automatic RTL/LTR direction detection (`detectTextDirection`),
///   even inside mixed Arabic/English messages regardless of app UI locale.
/// - Continuous cross-block selection/copy via outer [SelectionArea] and styled
///   monospace `TextSpan`s wrapped in Unicode BiDi Isolates (`U+2066..U+2069`)
///   instead of selection-breaking `WidgetSpan`s.
/// - Nested inline formatting (`**bold `code`**`, `*italic*`, `_italic_`,
///   `~~strike~~`, `[link](url)`, `$inline math$`).
/// - Nested multi-level bullet & numbered lists, horizontal rules (`---`),
///   blockquotes, unclosed streaming code fences, responsive multi-line tables,
///   and offline Unicode/super-subscript display equations (`$$...$$`, `\[...\]`).
class RichMarkdownMessage extends StatelessWidget {
  const RichMarkdownMessage({
    super.key,
    required this.markdown,
    this.textColor,
  });

  final String markdown;
  final Color? textColor;

  /// Unicode Left-to-Right Isolate / Pop Directional Isolate controls used so
  /// inline code, Latin identifiers, and equations never reverse inside RTL text.
  static const String _lri = '\u2066';
  static const String _pdi = '\u2069';

  /// Determines natural paragraph direction from first strong directional run /
  /// Arabic vs Latin script balance, falling back to [fallback] for pure numbers
  /// or neutral punctuation.
  static TextDirection detectTextDirection(
    String text, {
    TextDirection fallback = TextDirection.ltr,
  }) {
    var ar = 0;
    var lat = 0;
    TextDirection? firstStrong;
    for (final rune in text.runes) {
      final isAr = (rune >= 0x0600 && rune <= 0x06FF) ||
          (rune >= 0x0750 && rune <= 0x077F) ||
          (rune >= 0x08A0 && rune <= 0x08FF) ||
          (rune >= 0xFB50 && rune <= 0xFDFF) ||
          (rune >= 0xFE70 && rune <= 0xFEFF);
      final isLat = (rune >= 0x0041 && rune <= 0x005A) ||
          (rune >= 0x0061 && rune <= 0x007A);
      if (isAr) {
        ar++;
        firstStrong ??= TextDirection.rtl;
      } else if (isLat) {
        lat++;
        firstStrong ??= TextDirection.ltr;
      }
    }
    if (ar == 0 && lat == 0) return fallback;
    if (ar == 0) return TextDirection.ltr;
    if (lat == 0) return TextDirection.rtl;
    if (firstStrong == TextDirection.rtl && ar >= (lat * 0.25)) {
      return TextDirection.rtl;
    }
    return ar > lat ? TextDirection.rtl : firstStrong!;
  }

  /// Converts common LaTeX math expressions into crisp, readable Unicode
  /// notation completely offline (no WebView / external fonts required).
  static String latexToReadableUnicode(String latex) {
    var out = latex.trim();
    if (out.isEmpty) return '';

    // Fractions: \frac{a}{b} -> (a)/(b) or simple a/b
    final fracRegex = RegExp(r'\\(?:d|t)?frac\{([^{}]+)\}\{([^{}]+)\}');
    for (var pass = 0; pass < 3; pass++) {
      out = out.replaceAllMapped(fracRegex, (m) {
        final numPart = m.group(1)!.trim();
        final denPart = m.group(2)!.trim();
        final n = numPart.contains(' ') ? '($numPart)' : numPart;
        final d = denPart.contains(' ') ? '($denPart)' : denPart;
        return '$n/$d';
      });
    }

    // Roots: \sqrt{x} -> √(x)
    out = out.replaceAllMapped(
      RegExp(r'\\sqrt\{([^{}]+)\}'),
      (m) => '√(${m.group(1)!.trim()})',
    );
    out = out.replaceAll('\\sqrt', '√');

    // Named symbols & operators (longer names before prefixes)
    const replacements = <String, String>{
      r'\Longleftrightarrow': '⟺',
      r'\Leftrightarrow': '⇔',
      r'\longrightarrow': '⟶',
      r'\Longrightarrow': '⟹',
      r'\rightarrow': '→',
      r'\leftarrow': '←',
      r'\Rightarrow': '⇒',
      r'\Leftarrow': '⇐',
      r'\leftrightarrow': '↔',
      r'\approx': '≈',
      r'\equiv': '≡',
      r'\subseteq': '⊆',
      r'\supseteq': '⊇',
      r'\subset': '⊂',
      r'\supset': '⊃',
      r'\notin': '∉',
      r'\forall': '∀',
      r'\exists': '∃',
      r'\partial': '∂',
      r'\nabla': '∇',
      r'\infty': '∞',
      r'\times': '×',
      r'\cdot': '·',
      r'\div': '÷',
      r'\leq': '≤',
      r'\geq': '≥',
      r'\neq': '≠',
      r'\pm': '±',
      r'\mp': '∓',
      r'\sum': '∑',
      r'\prod': '∏',
      r'\int': '∫',
      r'\oint': '∮',
      r'\cup': '∪',
      r'\cap': '∩',
      r'\in': '∈',
      r'\to': '→',
      r'\le': '≤',
      r'\ge': '≥',
      r'\ne': '≠',
      r'\alpha': 'α',
      r'\beta': 'β',
      r'\gamma': 'γ',
      r'\delta': 'δ',
      r'\epsilon': 'ε',
      r'\varepsilon': 'ε',
      r'\zeta': 'ζ',
      r'\eta': 'η',
      r'\theta': 'θ',
      r'\lambda': 'λ',
      r'\mu': 'μ',
      r'\nu': 'ν',
      r'\xi': 'ξ',
      r'\pi': 'π',
      r'\rho': 'ρ',
      r'\sigma': 'σ',
      r'\tau': 'τ',
      r'\phi': 'φ',
      r'\varphi': 'φ',
      r'\chi': 'χ',
      r'\psi': 'ψ',
      r'\omega': 'ω',
      r'\Gamma': 'Γ',
      r'\Delta': 'Δ',
      r'\Theta': 'Θ',
      r'\Lambda': 'Λ',
      r'\Sigma': 'Σ',
      r'\Phi': 'Φ',
      r'\Psi': 'Ψ',
      r'\Omega': 'Ω',
      r'\left': '',
      r'\right': '',
      r'\quad': '  ',
      r'\qquad': '    ',
      r'\,': ' ',
      r'\;': ' ',
      r'\:': ' ',
    };
    for (final entry in replacements.entries) {
      out = out.replaceAll(entry.key, entry.value);
    }

    // Text/mathrm wrappers
    out = out.replaceAllMapped(
      RegExp(r'\\(?:text|mathrm|mathbf|mathit|operatorname)\{([^{}]+)\}'),
      (m) => m.group(1)!,
    );

    // Superscripts & subscripts (Unicode where supported)
    const superMap = <String, String>{
      '0': '⁰', '1': '¹', '2': '²', '3': '³', '4': '⁴',
      '5': '⁵', '6': '⁶', '7': '⁷', '8': '⁸', '9': '⁹',
      '+': '⁺', '-': '⁻', '=': '⁼', '(': '⁽', ')': '⁾',
      'n': 'ⁿ', 'i': 'ⁱ', 'k': 'ᵏ', 'x': 'ˣ',
    };
    const subMap = <String, String>{
      '0': '₀', '1': '₁', '2': '₂', '3': '₃', '4': '₄',
      '5': '₅', '6': '₆', '7': '₇', '8': '₈', '9': '₉',
      '+': '₊', '-': '₋', '=': '₌', '(': '₍', ')': '₎',
      'i': 'ᵢ', 'j': 'ⱼ', 'k': 'ₖ', 'n': 'ₙ', 'm': 'ₘ', 'x': 'ₓ', 'a': 'ₐ', 'e': 'ₑ',
    };

    String? mapAllChars(String s, Map<String, String> table) {
      final sb = StringBuffer();
      for (var i = 0; i < s.length; i++) {
        final mapped = table[s[i]];
        if (mapped == null) return null;
        sb.write(mapped);
      }
      return sb.toString();
    }

    out = out.replaceAllMapped(RegExp(r'\^\{([^{}]+)\}'), (m) {
      final inner = m.group(1)!.trim();
      return mapAllChars(inner, superMap) ?? '^($inner)';
    });
    out = out.replaceAllMapped(RegExp(r'\^([0-9nikx+\-])'), (m) {
      return superMap[m.group(1)!] ?? '^${m.group(1)!}';
    });
    out = out.replaceAllMapped(RegExp(r'_\{([^{}]+)\}'), (m) {
      final inner = m.group(1)!.trim();
      return mapAllChars(inner, subMap) ?? '_($inner)';
    });
    out = out.replaceAllMapped(RegExp(r'_([0-9ijknaemx+\-])'), (m) {
      return subMap[m.group(1)!] ?? '_${m.group(1)!}';
    });

    return out.replaceAll(RegExp(r'[ \t]{2,}'), ' ').trim();
  }

  @override
  Widget build(BuildContext context) {
    final fallbackDir = Directionality.of(context);
    final blocks = _parseBlocks(markdown);

    if (blocks.isEmpty) {
      final dir = detectTextDirection(markdown, fallback: fallbackDir);
      return SelectionArea(
        child: Directionality(
          textDirection: dir,
          child: Text(
            markdown,
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: textColor),
          ),
        ),
      );
    }

    return SelectionArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < blocks.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            _buildBlock(context, blocks[i], fallbackDir),
          ],
        ],
      ),
    );
  }

  Widget _buildBlock(
    BuildContext context,
    _MdBlock block,
    TextDirection fallbackDir,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final baseStyle = theme.textTheme.bodyMedium?.copyWith(
          color: textColor ?? scheme.onSurface,
          height: 1.5,
        ) ??
        const TextStyle(fontSize: 14, height: 1.5);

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
        final dir = detectTextDirection(block.text, fallback: fallbackDir);
        return Directionality(
          textDirection: dir,
          child: _RichInlineText(
            text: block.text,
            baseStyle: headingStyle ??
                baseStyle.copyWith(fontWeight: FontWeight.w700),
          ),
        );

      case _MdBlockType.code:
        return _CodeBlockCard(
          language: block.language,
          code: block.text,
        );

      case _MdBlockType.math:
        return _MathBlockCard(rawLatex: block.text);

      case _MdBlockType.divider:
        return Divider(
          height: 16,
          thickness: 1,
          color: scheme.outlineVariant.withValues(alpha: 0.7),
        );

      case _MdBlockType.table:
        return _MarkdownTableView(
          headers: block.tableHeaders,
          rows: block.tableRows,
          baseStyle: baseStyle,
          fallbackDirection: fallbackDir,
        );

      case _MdBlockType.blockquote:
        final dir = detectTextDirection(block.text, fallback: fallbackDir);
        return Directionality(
          textDirection: dir,
          child: Container(
            padding: const EdgeInsetsDirectional.fromSTEB(12, 8, 10, 8),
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
          ),
        );

      case _MdBlockType.list:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final item in block.listItems)
              _buildListItem(context, item, baseStyle, scheme, fallbackDir),
          ],
        );

      case _MdBlockType.paragraph:
        final dir = detectTextDirection(block.text, fallback: fallbackDir);
        return Directionality(
          textDirection: dir,
          child: _RichInlineText(text: block.text, baseStyle: baseStyle),
        );
    }
  }

  Widget _buildListItem(
    BuildContext context,
    _MdListItem item,
    TextStyle baseStyle,
    ColorScheme scheme,
    TextDirection fallbackDir,
  ) {
    final dir = detectTextDirection(item.content, fallback: fallbackDir);
    return Directionality(
      textDirection: dir,
      child: Padding(
        padding: EdgeInsetsDirectional.only(
          start: item.indentLevel * 16.0,
          bottom: 5,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 24,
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
    );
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

      // 1. Fenced code block (``` or ~~~), including unclosed streaming blocks
      if (trimmed.startsWith('```') || trimmed.startsWith('~~~')) {
        final fence = trimmed.startsWith('~~~') ? '~~~' : '```';
        final lang = trimmed.substring(3).trim();
        final codeLines = <String>[];
        i++;
        while (i < lines.length && !lines[i].trim().startsWith(fence)) {
          codeLines.add(lines[i]);
          i++;
        }
        if (i < lines.length) i++;
        blocks.add(
          _MdBlock(
            type: _MdBlockType.code,
            text: codeLines.join('\n'),
            language: lang,
          ),
        );
        continue;
      }

      // 2. Display math block ($$...$$ or \[...\], single-line or multi-line)
      if (trimmed.startsWith(r'$$') || trimmed.startsWith(r'\[')) {
        final isBracket = trimmed.startsWith(r'\[');
        final closeToken = isBracket ? r'\]' : r'$$';
        final openLen = 2;
        if (trimmed.length > openLen && trimmed.endsWith(closeToken)) {
          final expr =
              trimmed.substring(openLen, trimmed.length - closeToken.length).trim();
          blocks.add(_MdBlock(type: _MdBlockType.math, text: expr));
          i++;
          continue;
        }
        final mathLines = <String>[];
        final firstRest = trimmed.substring(openLen).trim();
        if (firstRest.isNotEmpty) mathLines.add(firstRest);
        i++;
        while (i < lines.length && !lines[i].trim().contains(closeToken)) {
          mathLines.add(lines[i]);
          i++;
        }
        if (i < lines.length) {
          final lastLine = lines[i].trim();
          final endPos = lastLine.indexOf(closeToken);
          final beforeClose =
              endPos > 0 ? lastLine.substring(0, endPos).trim() : '';
          if (beforeClose.isNotEmpty) mathLines.add(beforeClose);
          i++;
        }
        blocks.add(
          _MdBlock(
            type: _MdBlockType.math,
            text: mathLines.join('\n').trim(),
          ),
        );
        continue;
      }

      // 3. Horizontal rule
      if (RegExp(r'^(?:[-*_]\s*){3,}$').hasMatch(trimmed)) {
        blocks.add(const _MdBlock(type: _MdBlockType.divider, text: ''));
        i++;
        continue;
      }

      // 4. Heading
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

      // 5. GFM Pipe Table
      if (trimmed.contains('|') &&
          i + 1 < lines.length &&
          RegExp(r'^\|?[\s:\-]+\|[\s:\-\|]*$').hasMatch(lines[i + 1].trim())) {
        final headers = _splitTableRow(trimmed);
        i += 2;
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

      // 6. Blockquote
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

      // 7. Bullet or numbered list (supports nested indentation via leading spaces/tabs)
      final listRegex = RegExp(r'^([ \t]*)([-*•]|\d+[.)])\s+(.+)$');
      final listMatch = listRegex.firstMatch(line);
      if (listMatch != null) {
        final items = <_MdListItem>[];
        while (i < lines.length) {
          final m = listRegex.firstMatch(lines[i]);
          if (m == null) break;
          final indentCols = m.group(1)!.replaceAll('\t', '  ').length;
          final indentLevel = (indentCols ~/ 2).clamp(0, 4);
          final rawMarker = m.group(2)!;
          final normalizedMarker = (rawMarker == '-' || rawMarker == '*')
              ? (indentLevel > 0 ? '◦' : '•')
              : rawMarker;
          items.add(
            _MdListItem(
              marker: normalizedMarker,
              content: m.group(3)!.trim(),
              indentLevel: indentLevel,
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

      // 8. Paragraph (collect until blank line or block boundary)
      final paraLines = <String>[line.trim()];
      i++;
      while (i < lines.length) {
        final next = lines[i].trim();
        if (next.isEmpty ||
            next.startsWith('```') ||
            next.startsWith('~~~') ||
            next.startsWith(r'$$') ||
            next.startsWith(r'\[') ||
            next.startsWith('>') ||
            RegExp(r'^(?:[-*_]\s*){3,}$').hasMatch(next) ||
            RegExp(r'^#{1,6}\s+').hasMatch(next) ||
            RegExp(r'^([-*•]|\d+[.)])\s+').hasMatch(next)) {
          break;
        }
        if (next.contains('|') &&
            i + 1 < lines.length &&
            RegExp(r'^\|?[\s:\-]+\|[\s:\-\|]*$').hasMatch(lines[i + 1].trim())) {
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

enum _MdBlockType {
  heading,
  code,
  math,
  divider,
  table,
  blockquote,
  list,
  paragraph,
}

class _MdListItem {
  const _MdListItem({
    required this.marker,
    required this.content,
    this.indentLevel = 0,
  });

  final String marker;
  final String content;
  final int indentLevel;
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

  static final RegExp _inlinePattern = RegExp(
    r'`([^`\n]+)`'
    r'|\$([^$\n]+)\$'
    r'|\[([^\]\n]+)\]\(([^)\s]+)\)'
    r'|\*\*([^*\n]+)\*\*'
    r'|__([^_\n]+)__'
    r'|~~([^~\n]+)~~'
    r'|(?<![A-Za-z0-9_])\*([^*\n]+)\*(?![A-Za-z0-9_])'
    r'|(?<![A-Za-z0-9_])_([^_\n]+)_(?![A-Za-z0-9_])',
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final spans = _parseInlineSpans(text, baseStyle, scheme, depth: 0);
    return Text.rich(TextSpan(children: spans));
  }

  List<InlineSpan> _parseInlineSpans(
    String input,
    TextStyle style,
    ColorScheme scheme, {
    required int depth,
  }) {
    if (input.isEmpty) return const <InlineSpan>[];
    if (depth > 3) return <InlineSpan>[TextSpan(text: input, style: style)];

    final spans = <InlineSpan>[];
    var lastEnd = 0;

    for (final match in _inlinePattern.allMatches(input)) {
      if (match.start > lastEnd) {
        spans.add(
          TextSpan(
            text: input.substring(lastEnd, match.start),
            style: style,
          ),
        );
      }

      if (match.group(1) != null) {
        // Inline code: BiDi-isolated monospace TextSpan inside SelectionArea (never WidgetSpan)
        final codeText = match.group(1)!;
        spans.add(
          TextSpan(
            text: '${RichMarkdownMessage._lri} $codeText ${RichMarkdownMessage._pdi}',
            style: style.copyWith(
              fontFamily: 'monospace',
              fontSize: (style.fontSize ?? 14) - 0.5,
              color: scheme.primary,
              backgroundColor: scheme.surfaceContainerHighest.withValues(alpha: 0.85),
            ),
          ),
        );
      } else if (match.group(2) != null) {
        // Inline math: $...$ -> offline Unicode conversion + BiDi isolate
        final mathText =
            RichMarkdownMessage.latexToReadableUnicode(match.group(2)!);
        spans.add(
          TextSpan(
            text: '${RichMarkdownMessage._lri}$mathText${RichMarkdownMessage._pdi}',
            style: style.copyWith(
              fontFamily: 'monospace',
              fontStyle: FontStyle.italic,
              color: scheme.secondary,
              backgroundColor: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
            ),
          ),
        );
      } else if (match.group(3) != null && match.group(4) != null) {
        // Markdown link: [label](url)
        final label = match.group(3)!;
        final url = match.group(4)!;
        spans.add(
          TextSpan(
            text: '$label (${RichMarkdownMessage._lri}$url${RichMarkdownMessage._pdi})',
            style: style.copyWith(
              color: scheme.primary,
              decoration: TextDecoration.underline,
            ),
          ),
        );
      } else if (match.group(5) != null || match.group(6) != null) {
        // Bold (**...** or __...__), supporting nested `code` / *italic* / $math$
        final inner = match.group(5) ?? match.group(6)!;
        spans.addAll(
          _parseInlineSpans(
            inner,
            style.copyWith(fontWeight: FontWeight.w700),
            scheme,
            depth: depth + 1,
          ),
        );
      } else if (match.group(7) != null) {
        // Strikethrough ~~...~~
        spans.addAll(
          _parseInlineSpans(
            match.group(7)!,
            style.copyWith(decoration: TextDecoration.lineThrough),
            scheme,
            depth: depth + 1,
          ),
        );
      } else if (match.group(8) != null || match.group(9) != null) {
        // Italic (*...* or boundary-safe _..._)
        final inner = match.group(8) ?? match.group(9)!;
        spans.addAll(
          _parseInlineSpans(
            inner,
            style.copyWith(fontStyle: FontStyle.italic),
            scheme,
            depth: depth + 1,
          ),
        );
      }

      lastEnd = match.end;
    }

    if (lastEnd < input.length) {
      spans.add(TextSpan(text: input.substring(lastEnd), style: style));
    }

    return spans;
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
                  Semantics(
                    button: true,
                    label: isAr ? 'نسخ الشيفرة' : 'Copy code',
                    child: InkWell(
                      onTap: _copy,
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _copied ? Icons.check : Icons.copy_outlined,
                              size: 14,
                              color: _copied
                                  ? scheme.primary
                                  : scheme.onSurfaceVariant,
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
                  ),
                ],
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.all(12),
              child: Text(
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

class _MathBlockCard extends StatelessWidget {
  const _MathBlockCard({required this.rawLatex});

  final String rawLatex;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final formatted = RichMarkdownMessage.latexToReadableUnicode(rawLatex);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Text(
            formatted.isEmpty ? rawLatex : formatted,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w500,
                  height: 1.5,
                  color: scheme.onSurface,
                ),
          ),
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
    required this.fallbackDirection,
  });

  final List<String> headers;
  final List<List<String>> rows;
  final TextStyle baseStyle;
  final TextDirection fallbackDirection;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colCount = headers.length;
    if (colCount == 0) return const SizedBox.shrink();

    // DataTable with dynamic row max height (double.infinity) + bounded cell
    // width so wrapped Arabic/English cells never truncate vertically.
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Container(
        decoration: BoxDecoration(
          border: Border.all(color: scheme.outlineVariant),
          borderRadius: BorderRadius.circular(10),
        ),
        child: DataTable(
          headingRowHeight: 40,
          dataRowMinHeight: 36,
          dataRowMaxHeight: double.infinity,
          columnSpacing: 16,
          horizontalMargin: 12,
          headingRowColor: WidgetStatePropertyAll(
            scheme.surfaceContainerHighest.withValues(alpha: 0.7),
          ),
          columns: [
            for (final h in headers)
              DataColumn(
                label: _buildCell(h, isHeader: true),
              ),
          ],
          rows: [
            for (final row in rows)
              DataRow(
                cells: [
                  for (var c = 0; c < colCount; c++)
                    DataCell(
                      _buildCell(
                        c < row.length ? row[c] : '',
                        isHeader: false,
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCell(String content, {required bool isHeader}) {
    final cellDir = RichMarkdownMessage.detectTextDirection(
      content,
      fallback: fallbackDirection,
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 56, maxWidth: 240),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Directionality(
          textDirection: cellDir,
          child: _RichInlineText(
            text: content,
            baseStyle: isHeader
                ? baseStyle.copyWith(fontWeight: FontWeight.w700)
                : baseStyle,
          ),
        ),
      ),
    );
  }
}
