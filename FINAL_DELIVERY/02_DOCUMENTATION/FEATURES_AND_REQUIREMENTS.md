# Features & Requirements Summary

1. **Flashcard Management (CodeAlpha Task 1):** Create, edit, search, filter, and delete flashcards; toggle answer reveal (`Show Answer`/`Hide Answer`); navigate cards linearly (`Previous`/`Next` with disabled bounds) or review due cards via FSRS-5 (`Again`/`Hard`/`Good`/`Easy`).
2. **Decks Organization:** Create, edit, and delete color-coded decks; deleting a deck reassigns its flashcards safely to Uncategorized (`onDelete: KeyAction.setNull`).
3. **FSRS-5 Spaced Repetition (`Fsrs5Engine`):** Version-pinned (`fsrs-5` / `default-w19-v5`) difficulty/stability/interval calculation, short-term same-day re-learning support, and append-only `ReviewLogs`.
4. **Statistics:** Summary KPIs (total cards, decks, new, due today, overdue aligned to local midnight, today/7-day review counts), 14-day review activity bar chart, and rating distribution.
5. **Local Media:** Image (`.jpg`, `.jpeg`, `.png`, `.webp` up to 5 MB) and audio (`.mp3`, `.m4a`, `.wav`, `.ogg` up to 15 MB) staged in app-private storage with magic-byte and SHA-256 verification.
6. **Backup & Restore:** Versioned JSON (`schema_version: 1.0.0`) and ZIP backups (with embedded media) plus optional Google Drive `appDataFolder` upload/list/restore.
7. **Localization, Themes & Motion:** Arabic RTL / English LTR, Light/Dark modes, spring physics, and reduce-motion/accessibility fallbacks (`SlideToConfirm`, `InteractiveThemeSwitch`, `MetaballShaderBanner`).
