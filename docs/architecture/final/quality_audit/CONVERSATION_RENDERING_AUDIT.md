# WP-A: Technical Audit — Conversation & Rich Markdown Rendering

**Project:** Flashcard Quiz App (`E:\Flashcard Quiz App`)  
**Mode:** AUDIT ONLY (Zero code changes made)  
**Scope:** End-to-end audit of AI Chat & AI Study Assistant message generation, JSON/RAG post-processing, Markdown parsing, Arabic/English BiDi typography, tables, code blocks, equations, citations, long messages, streaming state, and restart persistence.

---

## 1. Inspected Components

| Component | Path | Purpose |
|---|---|---|
| Markdown Renderer | `mobile/lib/features/ai_chat/presentation/widgets/rich_markdown_message.dart` | Custom zero-dependency block + inline Markdown widget (`RichMarkdownMessage`, `_RichInlineText`, `_CodeBlockCard`, `_MarkdownTableView`). |
| AI Chat UI | `mobile/lib/features/ai_chat/presentation/ai_chat_conversation_screen.dart` | Conversation thread (`_ModernMessageBubble`), typing indicator, offline fallback, attachment & source UI. |
| AI Study Assistant UI | `mobile/lib/features/study_assistant/presentation/ai_study_assistant_tab.dart` | Study session transcript cards using `RichMarkdownMessage` + `ProfessorVerifiedCitationsBlock`. |
| Professor Controls | `mobile/lib/features/professor/presentation/professor_mode_controls.dart` | `ProfessorVerifiedCitationsBlock` & quick actions. |
| RAG Response Builder | `mobile/lib/features/rag/data/hybrid_rag_engine.dart` | `_verifyAndBuildResponse()`, `answerGrounded()`, `answerConversational()`, `buildResponseLanguageDirective()`. |

---

## 2. Diagnostic Breakdown by Layer (Where the Problems Actually Originate)

### Category 1: Raw Model Output & Post-Processing (`HybridRagEngine`)
- **Finding A-RAW-1 (Confirmed Bug — Truncated JSON Leaking Into UI Markdown):**
  In `HybridRagEngine.answerConversational()` (`hybrid_rag_engine.dart:860-893`), Scenario C instructs the cloud model: `Return ONLY valid JSON: {"abstained": false, "answer": "string", "citations": [...]}` with `maxTokens = 1000`. When a detailed Arabic or bilingual response hits the `max_tokens` limit (or emits unescaped quotes inside `"answer"`), `jsonDecode(cleaned)` inside `_verifyAndBuildResponse()` (`hybrid_rag_engine.dart:962-989`) throws a `FormatException`. Because `allowUnformattedFallback` is `true`, lines `966-988` pass the **raw broken JSON string (`{"abstained": false, "answer": "### ...`) directly to `RichMarkdownMessage`**, corrupting headings, newlines (`\n` literals), and tables on screen.
- **Finding A-RAW-2 (Confirmed — No Live SSE Streaming Used in Flutter Client):**
  Inspecting `AiChatConversationScreen._send()` (`ai_chat_conversation_screen.dart:161-245`) confirms AI Chat uses a blocking `await chatRepo.sendMessage(...)` call rather than incremental SSE token streaming (`_stopGeneration()` only increments `_generationToken` to ignore late UI updates). Therefore partial streaming flicker is **not** occurring during normal runs; rendering corruption after reopening a conversation occurs identically from the saved `chat_messages.content` string in SQLite.

### Category 2: Markdown Parsing (`RichMarkdownMessage._parseBlocks` & `_RichInlineText`)
- **Finding A-MD-1 (Confirmed — Inline Bold Containing Code/Symbols Fails Regex):**
  `_RichInlineText` (`rich_markdown_message.dart:322-324`) uses a single non-recursive regex:
  ```dart
  RegExp(r'(`[^`\n]+`|\*\*[^*\n]+\*\*|__[^_\n]+__|\*[^*\n]+\*)')
  ```
  Consequences:
  - Nested inline code inside bold headings/steps such as `**1. تعريف `TLS`:**` matches `**` boundaries inconsistently or fails to highlight `TLS` as bold, and italic `_term_` syntax is completely unsupported.
  - Unmatched `*` inside mathematical multiplication (`a * b * c`) can falsely trigger italic spans across mixed formulas.
- **Finding A-MD-2 (Confirmed — Nested Lists Flattened & Long Numbers Clipped):**
  List parsing (`rich_markdown_message.dart:100-130, 225-249`) captures leading whitespace (`m.group(1)`), **but immediately discards indentation depth**, flattening multi-level academic outlines (`1.` -> `  - subpoint`) to column 0. Numeric markers wider than 2 digits (`100.`) overflow or wrap inside fixed `SizedBox(width: 22)`.
- **Finding A-MD-3 (Confirmed — Paragraph Lookahead Fails on Immediately Adjacent Tables & Horizontal Rules):**
  `_parseBlocks` paragraph termination lookahead (`rich_markdown_message.dart:255-262`) checks for blank lines, ```` ``` ````, `>`, `#`, and list markers — **it does NOT break on GFM table headers or horizontal rules (`---`)**, swallowing tables that immediately follow a heading/paragraph without a blank line into raw pipe text!
- **Finding A-MD-4 (Confirmed — Unsupported Equations, Links & Rules):**
  No handling exists for block/inline math (`$$...$$`, `$...$`, `\( ... \)`, `\[ ... \]`), Markdown links (`[text](url)`), or horizontal rules (`---`), causing raw `$`, `\frac`, and bracket syntax clutter in scientific explanations.

### Category 3: Unicode / BiDi Handling & Flutter `TextDirection` (`_RichInlineText`, Tables, Citations)
- **Finding A-BIDI-1 (Confirmed HIGH — Static Block `TextDirection` + Missing Per-Paragraph Script Direction):**
  `RichMarkdownMessage.build` renders inside `Column(crossAxisAlignment: CrossAxisAlignment.start)` and `SelectableText.rich(TextSpan(children: spans))` without computing paragraph-level dominant directionality. When an English-locale UI (`Directionality.ltr`) renders an Arabic explanation (or an Arabic-locale UI renders an English technical paragraph/note), punctuation (`.`, `:`, `،`, parentheses `(AES)`) and numbering visually jump to the wrong side under Unicode UBA.
- **Finding A-BIDI-2 (Confirmed HIGH — `WidgetSpan` Inline Code Breaks Line Alignment, Selection & BiDi Ordering):**
  `_RichInlineText` (`rich_markdown_message.dart:335-358`) renders every inline code token (`` `SQL` ``, `` `O(n log n)` ``) as a `WidgetSpan(alignment: PlaceholderAlignment.baseline, child: Directionality(textDirection: TextDirection.ltr, child: Container(... child: Text(...))))`:
  1. Mixing `WidgetSpan` inside Arabic lines frequently causes slight vertical baseline misalignment on Android fonts (`Roboto` / `Noto Sans Arabic`).
  2. Flutter's `SelectableText.rich` treats `WidgetSpan` as an opaque inline object, interrupting continuous copy-paste text selection across lines containing technical terms.
  3. Parenthetical expressions like `خوارزمية (\`Raft\`) تضمن:` without Unicode BiDi Isolate characters (`\u2068` FSI / `\u2066` LRI / `\u2069` PDI) reorder closing parentheses and colons around the embedded `WidgetSpan`.

### Category 4: Widget Layout (`_MarkdownTableView` & Citations)
- **Finding A-UI-1 (Confirmed — Tables Ignore Inline Markdown & Hard-Cap Row Height at `68px`):**
  `_MarkdownTableView` (`rich_markdown_message.dart:515, 535-540`) uses plain `Text(...)` inside `DataCell` instead of `_RichInlineText`, rendering raw `**bold**` and `` `code` `` symbols verbatim in tables, while `dataRowMaxHeight: 68` clips longer 3+ line academic comparison cells.
- **Finding A-UI-2 (Confirmed — Citation Strings Mix RTL Metadata & LTR Filenames Without Isolation):**
  `ProfessorSourceFormatter.formatCitationLine()` (`professor_models.dart:369-372`) produces `'${citation.documentTitle}$locPart: "${citation.sourceQuote}"'` inside a single `Text(...)` in `ProfessorVerifiedCitationsBlock` (`professor_mode_controls.dart:282-284`). Mixing English filenames (`lecture_04.pdf`), Arabic locators (`ص 3`), and quoted text scrambles bracket/colon order on RTL screens.
- **Finding A-UI-3 (Confirmed — Long Multi-Block Messages Multiply Independent `SelectableText.rich` Editors):**
  Rendering each paragraph and list item as a separate `SelectableText.rich` prevents users from drag-selecting seamlessly across multiple paragraphs, headings, and list items in long academic lectures (`> 10` blocks). Wrapping the entire message in `SelectionArea` with plain `Text.rich` (where appropriate) solves cross-block selection.

---

## 3. Concrete Failure Examples Found in Tests & Code Paths

1. **Test Evidence in `rich_markdown_message.dart` & `modern_chat_and_markdown_test.dart`:**
   - Current test (`modern_chat_and_markdown_test.dart:16-28`) checks only simple `DataTable`, one `dart` code block, and single-level bullets (`- نقطة أولى مع **نص عريض**`) with empty lines before every block and plain cell strings (`| العزل | مفعل |`). None of the existing widget tests exercise:
     - bold+inline-code nesting (`**شرح `TLS`:**`),
     - Markdown tables with inline formatting or multi-line cells (`> 68px`),
     - mixed Arabic-in-LTR / English-in-RTL paragraph BiDi isolation,
     - indented nested lists (`  - sub-item`), or
     - truncated JSON strings arriving from `_verifyAndBuildResponse` `allowUnformattedFallback`.
2. **Code-Path Example (`hybrid_rag_engine.dart:962-989`):**
   - Any Gateway response exceeding 1000 output tokens while formatting JSON produces `cleaned = '{"abstained": false, "answer": "### تحليل...\n| العمود |...'` (missing final closing `"` and `}`), triggering `catch (_) -> allowUnformattedFallback -> answer: cleaned` directly inside `RichMarkdownMessage`.
