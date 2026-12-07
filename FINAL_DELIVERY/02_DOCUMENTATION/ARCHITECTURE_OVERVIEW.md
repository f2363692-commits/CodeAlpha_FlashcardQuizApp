# Architecture Overview

- **Presentation & Navigation (`mobile/lib/app/`, `mobile/lib/features/*/presentation/`):** Riverpod providers (`app/providers.dart`), 4-tab navigation (`Study`, `Decks`, `Statistics`, `Settings`), dedicated study session modes (`linear`, `fsrsDue`), screen-specific loading skeletons, and bilingual AR/EN localization delegates.
- **Motion & Graphics (`mobile/lib/core/motion/`, `mobile/shaders/metaball_glass.frag`):** `AppSprings`, SDF 2D `CustomPainter`s, Impeller/Vulkan fragment shader (`metaball_glass.frag`) with gradient CPU fallback, and `ReduceMotion` accessibility handling.
- **Repositories & Domain (`mobile/lib/features/*/data/`, `domain/`):** `FlashcardRepository`, `DeckRepository`, `StudyRepository`, `StatisticsRepository`, `BackupService`, `GoogleDriveBackupService`, `MediaStorageService`, `SyncDiagnosticsRepository`, and pure-Dart `Fsrs5Engine`.
- **Database (`mobile/lib/core/database/`):** Drift SQLite (`flashcard_quiz_app.sqlite`) with `PRAGMA foreign_keys = ON`, schema version `2`, indexed tables, and atomic write transactions.
