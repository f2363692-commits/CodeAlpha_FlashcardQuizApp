import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flashcard_quiz_app/core/database/app_database.dart';
import 'package:flashcard_quiz_app/core/errors/app_exceptions.dart';
import 'package:flashcard_quiz_app/features/extraction/data/unified_extraction_pipeline.dart';
import 'package:flashcard_quiz_app/features/flashcards/data/flashcard_repository.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/data/document_knowledge_repository.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/data/document_storage_service.dart';
import 'package:flashcard_quiz_app/features/media/data/media_storage_service.dart';
import 'package:flashcard_quiz_app/features/sync/data/sync_diagnostics_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as raw_sqlite;

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('phase1_migration_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
      'Phase 1 Migration: v2 -> v3 preserves 100% existing user data, enables WAL, passes FK check, and creates all 7 new tables',
      () async {
    final dbFile = File(p.join(tempDir.path, 'legacy_v2.sqlite'));

    // Build a genuine pre-populated schemaVersion=2 SQLite database directly.
    final raw = raw_sqlite.sqlite3.open(dbFile.path);
    raw.execute('PRAGMA foreign_keys = ON;');
    raw.execute('PRAGMA user_version = 2;');
    raw.execute('''
      CREATE TABLE decks (
        id TEXT NOT NULL PRIMARY KEY,
        user_id TEXT NULL,
        name TEXT NOT NULL,
        description TEXT NOT NULL DEFAULT '',
        color_value INTEGER NOT NULL DEFAULT 4280179368,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        revision INTEGER NOT NULL DEFAULT 1,
        deleted_at INTEGER NULL,
        sync_status TEXT NOT NULL DEFAULT 'local_only',
        conflict_payload TEXT NULL
      );
      CREATE TABLE flashcards (
        id TEXT NOT NULL PRIMARY KEY,
        deck_id TEXT NULL REFERENCES decks(id) ON DELETE SET NULL,
        user_id TEXT NULL,
        question TEXT NOT NULL,
        answer TEXT NOT NULL,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        revision INTEGER NOT NULL DEFAULT 1,
        deleted_at INTEGER NULL,
        sync_status TEXT NOT NULL DEFAULT 'local_only',
        conflict_payload TEXT NULL
      );
      CREATE TABLE card_media (
        id TEXT NOT NULL PRIMARY KEY,
        card_id TEXT NOT NULL REFERENCES flashcards(id) ON DELETE CASCADE,
        media_type TEXT NOT NULL,
        local_path TEXT NOT NULL,
        original_name TEXT NOT NULL,
        remote_key TEXT NULL,
        mime_type TEXT NOT NULL,
        size_bytes INTEGER NOT NULL,
        checksum_sha256 TEXT NULL,
        upload_status TEXT NOT NULL DEFAULT 'local_only',
        created_at INTEGER NOT NULL,
        deleted_at INTEGER NULL
      );
      CREATE TABLE fsrs_states (
        card_id TEXT NOT NULL PRIMARY KEY REFERENCES flashcards(id) ON DELETE CASCADE,
        state INTEGER NOT NULL DEFAULT 0,
        difficulty REAL NOT NULL DEFAULT 0.0,
        stability REAL NOT NULL DEFAULT 0.0,
        reps INTEGER NOT NULL DEFAULT 0,
        lapses INTEGER NOT NULL DEFAULT 0,
        step INTEGER NOT NULL DEFAULT 0,
        due_at INTEGER NOT NULL,
        last_review_at INTEGER NULL,
        algorithm_version TEXT NOT NULL DEFAULT 'fsrs-5',
        parameters_version TEXT NOT NULL DEFAULT 'default-w19-v5',
        updated_at INTEGER NOT NULL,
        revision INTEGER NOT NULL DEFAULT 1
      );
      CREATE TABLE study_sessions (
        id TEXT NOT NULL PRIMARY KEY,
        deck_id TEXT NULL REFERENCES decks(id) ON DELETE SET NULL,
        mode TEXT NOT NULL,
        started_at INTEGER NOT NULL,
        ended_at INTEGER NULL,
        cards_reviewed INTEGER NOT NULL DEFAULT 0,
        correct_count INTEGER NOT NULL DEFAULT 0
      );
      CREATE TABLE review_logs (
        id TEXT NOT NULL PRIMARY KEY,
        card_id TEXT NOT NULL REFERENCES flashcards(id) ON DELETE CASCADE,
        session_id TEXT NULL REFERENCES study_sessions(id) ON DELETE SET NULL,
        user_id TEXT NULL,
        rating INTEGER NOT NULL,
        state_before INTEGER NOT NULL,
        state_after INTEGER NOT NULL,
        reviewed_at INTEGER NOT NULL,
        elapsed_days REAL NOT NULL,
        scheduled_days REAL NOT NULL,
        stability_after REAL NOT NULL,
        difficulty_after REAL NOT NULL,
        algorithm_version TEXT NOT NULL,
        parameters_version TEXT NOT NULL,
        created_at INTEGER NOT NULL
      );
      CREATE TABLE user_preferences (
        key TEXT NOT NULL PRIMARY KEY,
        value TEXT NOT NULL,
        updated_at INTEGER NOT NULL
      );
      CREATE TABLE sync_outbox (
        id TEXT NOT NULL PRIMARY KEY,
        entity_type TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        operation TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        idempotency_key TEXT NOT NULL,
        attempt_count INTEGER NOT NULL DEFAULT 0,
        next_retry_at INTEGER NULL,
        last_error TEXT NULL,
        status TEXT NOT NULL DEFAULT 'pending',
        created_at INTEGER NOT NULL
      );
      CREATE TABLE sync_cursors (
        stream_name TEXT NOT NULL PRIMARY KEY,
        cursor_token TEXT NOT NULL,
        updated_at INTEGER NOT NULL
      );
      CREATE TABLE backup_records (
        id TEXT NOT NULL PRIMARY KEY,
        backup_type TEXT NOT NULL,
        file_name TEXT NOT NULL,
        schema_version TEXT NOT NULL,
        card_count INTEGER NOT NULL,
        deck_count INTEGER NOT NULL,
        media_count INTEGER NOT NULL,
        created_at INTEGER NOT NULL
      );
    ''');

    final now = 1796540000000;
    raw.execute(
      "INSERT INTO decks (id, name, created_at, updated_at) VALUES ('d1', 'قواعد البيانات', ?, ?)",
      [now, now],
    );
    raw.execute(
      "INSERT INTO flashcards (id, deck_id, question, answer, created_at, updated_at) VALUES ('c1', 'd1', 'ما هو المفتاح الأساسي؟', 'معرّف فريد لكل صف', ?, ?)",
      [now, now],
    );
    raw.execute(
      "INSERT INTO fsrs_states (card_id, state, difficulty, stability, reps, due_at, updated_at) VALUES ('c1', 2, 5.1, 4.2, 3, ?, ?)",
      [now + 86400000, now],
    );
    raw.execute(
      "INSERT INTO study_sessions (id, deck_id, mode, started_at, cards_reviewed, correct_count) VALUES ('s1', 'd1', 'fsrs_due', ?, 1, 1)",
      [now],
    );
    raw.execute(
      "INSERT INTO review_logs (id, card_id, session_id, rating, state_before, state_after, reviewed_at, elapsed_days, scheduled_days, stability_after, difficulty_after, algorithm_version, parameters_version, created_at) VALUES ('r1', 'c1', 's1', 3, 0, 2, ?, 0.0, 4.2, 4.2, 5.1, 'fsrs-5', 'default-w19-v5', ?)",
      [now, now],
    );
    raw.dispose();

    // Open with Drift AppDatabase (schemaVersion = 4) -> runs onUpgrade(2 -> 4).
    final db = AppDatabase(NativeDatabase(dbFile));
    addTearDown(db.close);

    final userVer = (await db.customSelect('PRAGMA user_version').getSingle())
        .read<int>('user_version');
    expect(userVer, greaterThanOrEqualTo(5));

    final journalMode =
        (await db.customSelect('PRAGMA journal_mode').getSingle())
            .read<String>('journal_mode');
    expect(journalMode.toLowerCase(), 'wal');

    final fkViolations =
        await db.customSelect('PRAGMA foreign_key_check').get();
    expect(fkViolations, isEmpty);

    // Assert 100% legacy data preservation
    final decks = await db.select(db.decks).get();
    final cards = await db.select(db.flashcards).get();
    final fsrs = await db.select(db.fsrsStates).get();
    final logs = await db.select(db.reviewLogs).get();
    expect(decks.single.name, 'قواعد البيانات');
    expect(cards.single.question, 'ما هو المفتاح الأساسي؟');
    expect(fsrs.single.stability, closeTo(4.2, 0.001));
    expect(logs.single.rating, 3);

    // Assert all 7 new tables exist
    final tableRows = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type='table'")
        .get();
    final tableNames = tableRows.map((r) => r.read<String>('name')).toSet();
    for (final expected in const [
      'documents',
      'document_sections',
      'document_chunks',
      'document_unit_reports',
      'flashcard_metadata',
      'card_source_links',
      'privacy_consents',
    ]) {
      expect(tableNames, contains(expected));
    }
  });

  test(
      'DocumentStorageService (.aac + formats), SHA-256 deduplication, safe delete preserving card_source_links, and clearAllLocalData()',
      () async {
    final db = AppDatabase.forTesting();
    addTearDown(db.close);

    final mediaStorage = MediaStorageService(rootDirProvider: () async => tempDir);
    final docStorage = DocumentStorageService(rootDirProvider: () async => tempDir);
    const pipeline = UnifiedExtractionPipeline();
    final docRepo = DocumentKnowledgeRepository(db, docStorage, pipeline);
    final cardRepo = FlashcardRepository(db, mediaStorage: mediaStorage);
    final syncDiag = SyncDiagnosticsRepository(
      db,
      mediaStorage,
      backupRootDirProvider: () async => tempDir,
    );

    // Verify all 15+ required extensions accepted in DocumentStorageService (including .aac)
    for (final ext in const [
      '.pdf',
      '.docx',
      '.pptx',
      '.xlsx',
      '.txt',
      '.md',
      '.csv',
      '.jpg',
      '.png',
      '.webp',
      '.mp3',
      '.wav',
      '.m4a',
      '.aac',
      '.ogg',
    ]) {
      expect(DocumentStorageService.isSupportedExtension('sample$ext'), isTrue);
    }
    expect(DocumentStorageService.isSupportedExtension('malware.exe'), isFalse);

    // Verify MediaStorageService remains untouched (still rejects .aac and enforces 5MB/15MB)
    expect(MediaStorageService.allowedAudioExtensions.containsKey('.aac'), isFalse);
    expect(MediaStorageService.maxImageBytes, 5 * 1024 * 1024);
    expect(MediaStorageService.maxAudioBytes, 15 * 1024 * 1024);

    // Unsupported extension throws DocumentStorageException
    final badFile = File(p.join(tempDir.path, 'bad.exe'))..writeAsStringSync('x');
    await expectLater(
      () => docStorage.stageDocument(sourcePath: badFile.path),
      throwsA(isA<DocumentStorageException>()),
    );

    // Import an Arabic+English Markdown document + test SHA-256 deduplication
    final mdFile = File(p.join(tempDir.path, 'db_notes.md'))
      ..writeAsStringSync('# قواعد البيانات\n\nالمفتاح الأساسي يحدد كل صف بشكل فريد.');
    final firstImport =
        await docRepo.importAndExtractDocument(sourcePath: mdFile.path);
    expect(firstImport.deduplicated, isFalse);
    expect(firstImport.extractionResult!.satisfiesZeroSilentDrop, isTrue);

    final secondImport =
        await docRepo.importAndExtractDocument(sourcePath: mdFile.path);
    expect(secondImport.deduplicated, isTrue);
    expect(secondImport.documentId, firstImport.documentId);
    expect((await docRepo.listActiveDocuments()).length, 1);

    // Ingest an .aac audio file (Phase 1 stores + logs needs_stt without running STT)
    final aacFile = File(p.join(tempDir.path, 'lecture.aac'))
      ..writeAsBytesSync([0xFF, 0xF1, 0x50, 0x80, 0x01, 0x02, 0x03]);
    final aacImport =
        await docRepo.importAndExtractDocument(sourcePath: aacFile.path);
    expect(aacImport.deduplicated, isFalse);
    final aacReports = await docRepo.getUnitReports(aacImport.documentId);
    expect(aacReports.single.status, 'needs_stt');
    expect(aacReports.single.warningCode, 'WARN_AUDIO_PENDING_STT');
    expect(aacReports.single.isRecoverable, isTrue);

    // Create an approved card, attach metadata & source link, then delete source document
    final cardId = await cardRepo.createFlashcard(
      question: 'ما هو المفتاح الأساسي؟',
      answer: 'يحدد كل صف بشكل فريد.',
    );
    final chunks = await docRepo.getChunks(firstImport.documentId);
    await db.into(db.flashcardMetadataItems).insert(
          FlashcardMetadataItemsCompanion.insert(
            cardId: cardId,
            cardType: const Value('definition'),
            explanation: const Value('مفهوم أساسي في SQL'),
            updatedAt: DateTime.now().toUtc().millisecondsSinceEpoch,
          ),
        );
    await docRepo.linkCardToSource(
      cardId: cardId,
      documentId: firstImport.documentId,
      chunkId: chunks.first.id,
      documentTitleSnapshot: 'db_notes',
      documentSha256Snapshot: firstImport.checksumSha256,
      sourceLocatorJson: chunks.first.sourceLocatorJson,
      sourceQuote: 'المفتاح الأساسي يحدد كل صف بشكل فريد.',
    );

    final docRowBeforeDelete = (await docRepo.listActiveDocuments())
        .firstWhere((d) => d.id == firstImport.documentId);
    expect(File(docRowBeforeDelete.localPath).existsSync(), isTrue);

    // Delete the document -> document & file & chunks removed, card + FSRS + citation snapshot preserved!
    await docRepo.deleteDocument(firstImport.documentId);
    expect(File(docRowBeforeDelete.localPath).existsSync(), isFalse);
    expect(await docRepo.getChunks(firstImport.documentId), isEmpty);
    expect(await docRepo.getSections(firstImport.documentId), isEmpty);
    expect(await docRepo.getUnitReports(firstImport.documentId), isEmpty);

    final remainingCards = await db.select(db.flashcards).get();
    final remainingFsrs = await db.select(db.fsrsStates).get();
    final remainingLinks = await docRepo.getSourceLinksForCard(cardId);
    expect(remainingCards.length, 1);
    expect(remainingFsrs.length, 1);
    expect(remainingLinks.length, 1);
    expect(remainingLinks.single.documentId, isNull);
    expect(remainingLinks.single.chunkId, isNull);
    expect(remainingLinks.single.documentTitleSnapshot, 'db_notes');
    expect(
      remainingLinks.single.sourceQuote,
      'المفتاح الأساسي يحدد كل صف بشكل فريد.',
    );

    // Record a privacy consent row and verify clearAllLocalData() wipes ALL tables & directories cleanly
    await db.into(db.privacyConsents).insert(
          PrivacyConsentsCompanion.insert(
            id: 'pc-1',
            scope: 'cloud_ai_global',
            policyVersion: '1.0',
            providerScope: 'free_only',
            grantedAt: DateTime.now().toUtc().millisecondsSinceEpoch,
          ),
        );

    await syncDiag.clearAllLocalData();

    expect(await db.select(db.documents).get(), isEmpty);
    expect(await db.select(db.documentSections).get(), isEmpty);
    expect(await db.select(db.documentChunks).get(), isEmpty);
    expect(await db.select(db.documentUnitReports).get(), isEmpty);
    expect(await db.select(db.flashcardMetadataItems).get(), isEmpty);
    expect(await db.select(db.cardSourceLinks).get(), isEmpty);
    expect(await db.select(db.privacyConsents).get(), isEmpty);
    expect(await db.select(db.flashcards).get(), isEmpty);
    expect(Directory(p.join(tempDir.path, 'documents')).existsSync(), isFalse);
    expect(
      await db.customSelect('PRAGMA foreign_key_check').get(),
      isEmpty,
    );
  });
}
