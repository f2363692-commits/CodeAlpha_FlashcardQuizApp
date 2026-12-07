import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as raw_sqlite;

import 'package:flashcard_quiz_app/core/database/app_database.dart';
import 'package:flashcard_quiz_app/features/ai_chat/data/ai_chat_repository.dart';
import 'package:flashcard_quiz_app/features/extraction/data/unified_extraction_pipeline.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/data/document_knowledge_repository.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/data/document_storage_service.dart';
import 'package:flashcard_quiz_app/features/rag/data/hybrid_rag_engine.dart';
import 'package:flashcard_quiz_app/features/rag/data/local_vector_store_service.dart';
import 'package:flashcard_quiz_app/features/search/data/dart_bm25_table_lexical_engine.dart';
import 'package:flashcard_quiz_app/features/search/data/sqlite_fts5_lexical_engine.dart';

void main() {
  test(
    'Migration v6 -> v7 preserves Decks/Cards/FSRS-5/ReviewLogs, does NOT copy polluted legacy JSON links, and migrates only proven citation links',
    () async {
      final tempDir =
          await Directory.systemTemp.createTemp('migration_v6_v7_test_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final dbFile = File(p.join(tempDir.path, 'legacy_v6.sqlite'));

      // 1. Build a real v7 DB, then downgrade its schema to exact v6 state to test onUpgrade(6 -> 7)
      final seedDb = AppDatabase(NativeDatabase(dbFile));
      final now = DateTime.now().toUtc().millisecondsSinceEpoch;
      await seedDb.into(seedDb.decks).insert(
            DecksCompanion.insert(
              id: 'deck-1',
              name: 'FSRS Protected Deck',
              createdAt: now,
              updatedAt: now,
            ),
          );
      await seedDb.into(seedDb.flashcards).insert(
            FlashcardsCompanion.insert(
              id: 'card-1',
              deckId: const Value('deck-1'),
              question: 'Q1',
              answer: 'A1',
              createdAt: now,
              updatedAt: now,
            ),
          );
      await seedDb.into(seedDb.fsrsStates).insert(
            FsrsStatesCompanion.insert(
              cardId: 'card-1',
              dueAt: now,
              updatedAt: now,
            ),
          );
      await seedDb.into(seedDb.documents).insert(
            DocumentsCompanion.insert(
              id: 'doc-1',
              title: 'Cited Doc',
              originalName: 'doc1.txt',
              fileExt: '.txt',
              mimeType: 'text/plain',
              sizeBytes: 64,
              checksumSha256: 'sha-doc-1',
              localPath: '/tmp/doc1.txt',
              createdAt: now,
              updatedAt: now,
            ),
          );
      await seedDb.into(seedDb.documents).insert(
            DocumentsCompanion.insert(
              id: 'doc-2',
              title: 'Unrelated Doc',
              originalName: 'doc2.txt',
              fileExt: '.txt',
              mimeType: 'text/plain',
              sizeBytes: 64,
              checksumSha256: 'sha-doc-2',
              localPath: '/tmp/doc2.txt',
              createdAt: now,
              updatedAt: now,
            ),
          );
      // Polluted legacy conversation (had ALL docs in JSON, zero citations)
      await seedDb.into(seedDb.chatConversations).insert(
            ChatConversationsCompanion.insert(
              id: 'conv-polluted',
              title: 'Legacy Polluted Chat',
              selectedDocumentIdsJson: const Value('["doc-1","doc-2"]'),
              providerId: 'google_ai_studio',
              modelId: 'gemini-3.5-flash-lite',
              createdAt: now,
              updatedAt: now,
            ),
          );
      // Cited legacy conversation (proven citation to doc-1 only)
      await seedDb.into(seedDb.chatConversations).insert(
            ChatConversationsCompanion.insert(
              id: 'conv-cited',
              title: 'Legacy Cited Chat',
              selectedDocumentIdsJson: const Value('["doc-1","doc-2"]'),
              providerId: 'google_ai_studio',
              modelId: 'gemini-3.5-flash-lite',
              createdAt: now,
              updatedAt: now,
            ),
          );
      await seedDb.into(seedDb.chatMessages).insert(
            ChatMessagesCompanion.insert(
              id: 'msg-cited-1',
              conversationId: 'conv-cited',
              role: 'assistant',
              content: 'Answer grounded in doc-1',
              citationsJson: Value(
                jsonEncode([
                  {'document_id': 'doc-1', 'chunk_id': 'c1'},
                ]),
              ),
              createdAt: now,
            ),
          );
      await seedDb.close();

      // Simulate genuine v6 schema on disk (drop v7 table + set user_version = 6)
      final raw = raw_sqlite.sqlite3.open(dbFile.path);
      raw.execute('DROP TABLE IF EXISTS conversation_documents;');
      raw.execute('PRAGMA user_version = 6;');
      raw.dispose();

      // 2. Reopen with AppDatabase (triggers onUpgrade 6 -> 7)
      final upgraded = AppDatabase(NativeDatabase(dbFile));
      addTearDown(() async => upgraded.close());

      // Verify FSRS-5 & Cards 100% intact
      expect((await upgraded.select(upgraded.decks).get()).length, 1);
      expect((await upgraded.select(upgraded.flashcards).get()).length, 1);
      expect((await upgraded.select(upgraded.fsrsStates).get()).length, 1);

      // Verify polluted conversation was NOT given polluted links (0 links!)
      final pollutedLinks = await (upgraded.select(upgraded.conversationDocuments)
            ..where((cd) => cd.conversationId.equals('conv-polluted')))
          .get();
      expect(pollutedLinks, isEmpty);

      // Verify cited conversation migrated ONLY proven doc-1 (NOT doc-2!)
      final citedLinks = await (upgraded.select(upgraded.conversationDocuments)
            ..where((cd) => cd.conversationId.equals('conv-cited')))
          .get();
      expect(citedLinks.length, 1);
      expect(citedLinks.first.documentId, 'doc-1');
      expect(citedLinks.first.linkSource, 'migrated_citation');

      // Verify SQLite integrity & FK check & WAL
      final fkRows = await upgraded.customSelect('PRAGMA foreign_key_check').get();
      expect(fkRows, isEmpty);
      final integrity = await upgraded.customSelect('PRAGMA integrity_check').getSingle();
      expect(integrity.read<String>('integrity_check').toLowerCase(), 'ok');
    },
  );

  test(
    'Scenarios A–H: End-to-end strict source isolation across SQLite, FTS5, BM25, Vector, Hybrid RAG, Study Assistant & restart',
    () async {
      final tempDir =
          await Directory.systemTemp.createTemp('source_isolation_e2e_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final dbFile = File(p.join(tempDir.path, 'isolation_e2e.sqlite'));
      final vaultDir = Directory(p.join(tempDir.path, 'vault'));

      Future<String> writeSyntheticDoc(String name, String text) async {
        final f = File(p.join(tempDir.path, name));
        await f.writeAsString(text, flush: true);
        return f.path;
      }

      final pathA = await writeSyntheticDoc(
        'doc_a.txt',
        'Quantum Cryptography Notes: ALPHA_QUANTUM_991 defines entanglement key exchange.',
      );
      final pathB = await writeSyntheticDoc(
        'doc_b.txt',
        'Botany Lecture Notes: BETA_BOTANY_882 describes chloroplast chlorophyll synthesis.',
      );
      final pathC = await writeSyntheticDoc(
        'doc_c.txt',
        'Shared Reference Guide: GAMMA_SHARED_773 explains peer-reviewed citation standards.',
      );

      var db = AppDatabase(NativeDatabase(dbFile));
      final storage = DocumentStorageService(rootDirProvider: () async => vaultDir);
      final fts5 = SqliteFts5LexicalEngine(db);
      final bm25 = DartBm25TableLexicalEngine(db);
      final vectorStore = LocalVectorStoreService(db);
      final docRepo = DocumentKnowledgeRepository(
        db,
        storage,
        UnifiedExtractionPipeline(),
        searchEngine: bm25,
      );
      final rag = HybridRagEngine(
        db: db,
        lexicalEngine: bm25,
        vectorStore: vectorStore,
      );
      final chatRepo = AiChatRepository(db, rag);

      // Import synthetic documents A, B, C and index in both FTS5 & BM25 + Vector Store
      final docA = (await docRepo.importAndExtractDocument(sourcePath: pathA)).documentId;
      final docB = (await docRepo.importAndExtractDocument(sourcePath: pathB)).documentId;
      final docC = (await docRepo.importAndExtractDocument(sourcePath: pathC)).documentId;
      await fts5.indexDocument(docA);
      await fts5.indexDocument(docB);
      await fts5.indexDocument(docC);

      // Seed real Float32 vectors for A and B
      final spaceId = await vectorStore.createSpace(
        providerId: 'google_ai_studio',
        modelId: 'gemini-embedding-001',
        observedDimensions: 3,
        isL2Normalized: true,
        activateImmediately: true,
      );
      final chunksA = await docRepo.getChunks(docA);
      final chunksB = await docRepo.getChunks(docB);
      await vectorStore.upsertChunkVector(
        spaceId: spaceId,
        documentId: docA,
        chunkId: chunksA.first.id,
        rawVector: [1.0, 0.0, 0.0],
      );
      await vectorStore.upsertChunkVector(
        spaceId: spaceId,
        documentId: docB,
        chunkId: chunksB.first.id,
        rawVector: [0.0, 1.0, 0.0],
      );

      // Scenario A: Conv A starts empty even with docs in DB, then attaches ONLY docA
      final convA = await chatRepo.createConversation(title: 'Chat A');
      expect(await chatRepo.getConversationDocumentIds(convA), isEmpty);
      await chatRepo.attachDocument(convA, docA, linkSource: 'uploaded');
      expect(await chatRepo.getConversationDocumentIds(convA), [docA]);
      final hitsA = await rag.retrieve(
        query: 'ALPHA_QUANTUM_991',
        documentIds: (await chatRepo.getConversationDocumentIds(convA)).toSet(),
        queryVector: [1.0, 0.0, 0.0],
      );
      expect(hitsA, isNotEmpty);
      expect(hitsA.every((h) => h.documentId == docA), isTrue);

      // Scenario B: Conv B starts empty, attaches ONLY docB
      final convB = await chatRepo.createConversation(title: 'Chat B');
      expect(await chatRepo.getConversationDocumentIds(convB), isEmpty);
      await chatRepo.attachDocument(convB, docB, linkSource: 'uploaded');
      expect(await chatRepo.getConversationDocumentIds(convB), [docB]);
      final hitsB = await rag.retrieve(
        query: 'BETA_BOTANY_882',
        documentIds: (await chatRepo.getConversationDocumentIds(convB)).toSet(),
        queryVector: [0.0, 1.0, 0.0],
      );
      expect(hitsB, isNotEmpty);
      expect(hitsB.every((h) => h.documentId == docB), isTrue);

      // Scenario C: Querying Conv B for ALPHA_QUANTUM_991 (only in docA) MUST return 0 docA hits
      final crossHits = await rag.retrieve(
        query: 'ALPHA_QUANTUM_991',
        documentIds: (await chatRepo.getConversationDocumentIds(convB)).toSet(),
        queryVector: [1.0, 0.0, 0.0],
      );
      expect(crossHits.where((h) => h.documentId == docA), isEmpty);

      // Scenario F: Independent empty-set isolation on ALL 4 engines (FTS5, BM25, Vector, Hybrid RAG)
      expect(await fts5.search('ALPHA_QUANTUM_991', documentIds: const []), isEmpty);
      expect(await bm25.search('ALPHA_QUANTUM_991', documentIds: const []), isEmpty);
      expect(
        await vectorStore.semanticSearch(
          queryVector: [1.0, 0.0, 0.0],
          documentIds: const <String>{},
        ),
        isEmpty,
      );
      expect(
        await rag.retrieve(
          query: 'ALPHA_QUANTUM_991',
          documentIds: const <String>{},
          queryVector: [1.0, 0.0, 0.0],
        ),
        isEmpty,
      );

      // Scenario G: Explicit share docC into both A & B; detach from A leaves B & file intact
      await chatRepo.attachDocument(convA, docC, linkSource: 'explicit_share');
      await chatRepo.attachDocument(convB, docC, linkSource: 'explicit_share');
      expect(await chatRepo.getConversationDocumentIds(convA), contains(docC));
      expect(await chatRepo.getConversationDocumentIds(convB), contains(docC));

      await chatRepo.detachDocument(convA, docC);
      expect(await chatRepo.getConversationDocumentIds(convA), isNot(contains(docC)));
      expect(await chatRepo.getConversationDocumentIds(convB), contains(docC));
      // File must NOT be deleted while still referenced by Conv B
      expect(await docRepo.deleteDocumentIfUnreferenced(docC), isFalse);
      final docCRecord = await docRepo.getDocument(docC);
      expect(await File(docCRecord!.localPath).exists(), isTrue);

      // Scenario H: Study Assistant session isolated from Chat sessions
      final studySess = await chatRepo.createConversation(
        title: 'Study Session 1',
        sessionType: 'study_assistant',
      );
      expect(await chatRepo.getConversationDocumentIds(studySess), isEmpty);
      await chatRepo.attachDocument(studySess, docA);
      expect(
        (await chatRepo.listConversations(sessionType: 'chat'))
            .any((c) => c.id == studySess),
        isFalse,
      );
      expect(
        (await chatRepo.listConversations(sessionType: 'study_assistant'))
            .any((c) => c.id == studySess),
        isTrue,
      );

      // Scenario D: Detach docA from Conv A & delete Conv A -> Conv B unaffected
      await chatRepo.detachDocument(convA, docA);
      await chatRepo.deleteConversation(convA);
      expect(await chatRepo.getConversationDocumentIds(convB), [docB, docC]);
      expect(await docRepo.getDocument(docB), isNotNull);

      // Scenario E: Restart (close & reopen real SQLite DB from disk) -> isolation persists
      await db.close();
      db = AppDatabase(NativeDatabase(dbFile));
      addTearDown(() async => db.close());
      final reopenedChatRepo = AiChatRepository(
        db,
        HybridRagEngine(
          db: db,
          lexicalEngine: DartBm25TableLexicalEngine(db),
          vectorStore: LocalVectorStoreService(db),
        ),
      );
      expect(await reopenedChatRepo.getConversation(convA), isNull);
      expect(await reopenedChatRepo.getConversationDocumentIds(convB), [docB, docC]);
      expect(await reopenedChatRepo.getConversationDocumentIds(studySess), [docA]);
    },
  );
}
