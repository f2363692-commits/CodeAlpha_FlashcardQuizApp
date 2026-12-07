# Modern AI Chat & Study Assistant UX Audit

**Audit Date:** 2026-12-07  
**Files Audited:**
- `mobile/lib/features/ai_chat/presentation/ai_chat_tab.dart` (164 lines)
- `mobile/lib/features/ai_chat/presentation/ai_chat_conversation_screen.dart` (470 lines)
- `mobile/lib/features/study_assistant/presentation/ai_study_assistant_tab.dart` (460 lines)
- `mobile/pubspec.yaml` (no Markdown rendering package installed yet!)

---

## 1. Current AI Chat UX Gaps vs. Modern Chat Standards (ChatGPT / Claude Mobile)

| Capability | Current State | Gap / Action Needed |
|---|---|---|
| **Conversation History** | Basic `ListView` of cards with delete icon | Add search/grouping by date, empty state polish, model & source badge, rename & delete confirmation |
| **New Chat** | Auto-attaches all global docs + generic `"Study Chat #1"` title | Start cleanly with `0` attached sources; open immediately into clean composer |
| **Automatic Conversation Titles** | Static `"محادثة دراسية #N"` | Auto-generate concise title from first user message (trimmed first ~40 chars, AR/EN safe) |
| **Rename / Delete Conversation** | Delete only (no confirmation); `renameConversation()` exists in repo but has **no UI** | Add popup menu / sheet for Rename (dialog) and Delete (confirmation) |
| **Message Bubbles** | Plain `Text(content)` inside `maxWidth: 330` container | Responsive width (`MediaQuery` 84% max), distinct user bubble vs clean full-width assistant layout |
| **Markdown Rendering** | **MISSING** — raw `**bold**`, `# headings`, `- lists`, ```` ```code``` ```` shown as literal symbols! | Render rich Markdown (headings, bold/italic, bullet/numbered lists, blockquotes, tables, code blocks) — pure-Flutter lightweight parser OR `flutter_markdown_plus` (no network needed if pure Dart widget!) |
| **Code Blocks + Copy** | **MISSING** | Styled monospace code container with language label + one-tap Copy button & feedback |
| **Tables & Lists** | **MISSING** | Horizontal-scrollable Material table widget + clean RTL/LTR list indentation |
| **Copy / Regenerate / Stop** | **MISSING** | Per-assistant-message action bar (`Copy`, `Regenerate`), plus `Stop` button in composer while generating (cancellation token) |
| **Typing Indicator** | Only spinner inside send button | Animated 3-dot / shimmer "Thinking..." assistant bubble |
| **Persistent Bottom Composer** | Basic single-line `TextField` + send button | Multi-line auto-growing composer (1–5 lines), Attachment button (`+` for File / Paste Notes / Attach Existing Doc), Send / Stop toggle, safe keyboard insets |
| **Conversation-Specific Source Chips** | Only subtitle count (`1 مستندات مرتبطة`) — cannot see or remove which docs! | Horizontal scrollable chip strip showing ONLY this conversation's linked docs, tap to preview excerpt/metadata, `×` to unlink from this conversation only |
| **Smart Auto-Scroll** | Always forces scroll to bottom | Auto-scroll only when user is near bottom; show floating "Scroll to bottom" button when scrolled up |
| **RTL / LTR & Small Screens** | Fixed `maxWidth: 330` can overflow narrow phones; mixed AR/EN code blocks lack LTR isolation | Use `AlignmentDirectional`, `EdgeInsetsDirectional`, responsive constraints, force LTR on code blocks, verify zero RenderFlex overflow at 320dp–430dp |

---

## 2. Current Study Assistant UX Gaps

| Capability | Current State | Gap / Action Needed |
|---|---|---|
| **Session Source Isolation** | Loads ALL global documents (`listActiveDocuments()`) | Bind Study Assistant to an isolated session (`session_type = 'study_assistant'`) with explicit per-session source chips (add/upload/paste/share/remove) |
| **Conversation Continuity** | Single-shot (`_lastResponse` overwritten on each submit) | Maintain multi-turn history within the active study session + session switcher / New Study Session button |
| **5 Study Modes** | All 5 chips now present (`شرح موضوع`, `تبسيط`, `سؤال من المادة`, `مقارنة`, `تلخيص قسم`) | Preserve all 5 modes intact; improve visual hierarchy & active mode hint |
| **Citations & Source Excerpts** | Plain bullet text | Interactive citation cards showing document title, locator, and expandable quote |
| **Markdown Formatting** | Plain `Text(_lastResponse.answer)` | Share the exact same Markdown + Code + Table + Copy renderer built for AI Chat |

---

## 3. Dependency Note (Offline-First Friendly)
- `mobile/pubspec.yaml` currently has **no** Markdown package, and building offline without `pub get` is fast and reliable.
- **Recommendation:** Implement a clean, self-contained, zero-external-dependency Flutter `RichMarkdownMessageView` widget (supporting headings, bold/italic/inline-code, fenced code blocks with Copy button, bullet/numbered lists, GFM pipe tables with horizontal scroll, and RTL/LTR directionality) **OR** add `flutter_markdown_plus` if you prefer an external package. A self-contained widget adds **0 bytes of transitive bloat**, requires **0 network pub downloads**, and gives full control over RTL Arabic + LTR code blocks!
