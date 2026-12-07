import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:flashcard_quiz_app/core/database/app_database.dart';
import 'package:flashcard_quiz_app/features/ai_jobs/data/ai_job_manager.dart';
import 'package:flashcard_quiz_app/features/extraction/data/unified_extraction_pipeline.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/data/content_coverage_analyzer.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/data/document_knowledge_repository.dart';
import 'package:flashcard_quiz_app/features/knowledge_base/data/document_storage_service.dart';
import 'package:flashcard_quiz_app/features/media/data/media_storage_service.dart';
import 'package:flashcard_quiz_app/features/nlp/domain/structure_aware_chunker.dart';
import 'package:flashcard_quiz_app/features/search/data/adaptive_lexical_search_engine.dart';
import 'package:flashcard_quiz_app/features/sync/data/sync_diagnostics_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;
  late AppDatabase db;
  late DocumentStorageService docStorage;
  late AdaptiveLexicalSearchEngine searchEngine;
  late DocumentKnowledgeRepository docRepo;
  late ContentCoverageAnalyzer coverageAnalyzer;
  late AiJobManager jobManager;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('phase2_integration_');
    db = AppDatabase.forTesting();
    docStorage = DocumentStorageService(rootDirProvider: () async => tempDir);
    searchEngine = AdaptiveLexicalSearchEngine(db, dualIndexForParity: true);
    docRepo = DocumentKnowledgeRepository(
      db,
      docStorage,
      const UnifiedExtractionPipeline(),
      searchEngine: searchEngine,
      chunker: const StructureAwareChunker(),
    );
    coverageAnalyzer = ContentCoverageAnalyzer(db);
    jobManager = AiJobManager(db);
  });

  tearDown(() async {
    await db.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test(
      'LexicalSearchEngine: FTS5 and DartBm25TableLexicalEngine achieve 100% AR/EN/Mixed parity with valid source locators & clean delete',
      () async {
    final doc1 = File(p.join(tempDir.path, 'databases.md'))
      ..writeAsStringSync(
        '# قَوَاعِدُ البَيَانَاتِ\n\n'
        'المفتاح الأساسي (Primary Key) يحدد كل صف بشكل فريد في الجدول.\n\n'
        '# التكامل المرجعي\n\n'
        'المفتاح الأجنبي (Foreign Key) يربط الجداول ويضمن التكامل المرجعي.',
      );
    final doc2 = File(p.join(tempDir.path, 'fsrs.md'))
      ..writeAsStringSync(
        '# Spaced Repetition\n\n'
        'FSRS-5 calculates stability, difficulty, and retrievability.',
      );

    final res1 = await docRepo.importAndExtractDocument(sourcePath: doc1.path);
    final res2 = await docRepo.importAndExtractDocument(sourcePath: doc2.path);

    // Ensure both engines return identical Top-1 chunks across AR, EN, & Mixed queries
    final queries = [
      'المفتاح الاساسي', // normalized Hamza/Tashkeel match
      'Foreign Key المرجعي', // mixed AR+EN query
      'FSRS-5 retrievability', // English technical token
    ];

    for (final q in queries) {
      final ftsHits = await searchEngine.fts5Engine.search(q);
      final bm25Hits = await searchEngine.fallbackEngine.search(q);
      expect(ftsHits, isNotEmpty, reason: 'FTS5 missed query: $q');
      expect(bm25Hits, isNotEmpty, reason: 'DartBM25 missed query: $q');
      expect(ftsHits.first.chunkId, bm25Hits.first.chunkId);
      expect(ftsHits.first.documentId, bm25Hits.first.documentId);
      expect(ftsHits.first.sourceLocator, isNotEmpty);
      expect(bm25Hits.first.sourceLocator, isNotEmpty);
      expect(ftsHits.first.engineUsed, 'sqlite_fts5');
      expect(bm25Hits.first.engineUsed, 'dart_bm25_table');
    }

    // Verify deterministic forced fallback engine
    final forcedFallback =
        AdaptiveLexicalSearchEngine(db, forceFallback: true);
    final fbHits = await forcedFallback.search('المفتاح الاساسي');
    expect(fbHits.first.engineUsed, 'dart_bm25_table');
    expect(fbHits.first.documentId, res1.documentId);

    // Verify deleting doc2 removes it from both indexes while preserving doc1
    await docRepo.deleteDocument(res2.documentId);
    expect(await searchEngine.fts5Engine.search('retrievability'), isEmpty);
    expect(await searchEngine.fallbackEngine.search('retrievability'), isEmpty);
    expect(await searchEngine.fts5Engine.search('المفتاح الاساسي'), isNotEmpty);
  });

  test(
      'ContentCoverageAnalyzer tracks sections, tables, languages, non-extractable units, and detects anomalies',
      () async {
    final md = File(p.join(tempDir.path, 'mixed.md'))
      ..writeAsStringSync(
        '# مقدمة\n\nشرح عربي مفصل للمفاهيم.\n\n# English Section\n\nDetailed English explanation.',
      );
    final imp = await docRepo.importAndExtractDocument(sourcePath: md.path);

    final cleanReport = await coverageAnalyzer.analyzeDocument(imp.documentId);
    expect(cleanReport.isStructurallyConsistent, isTrue);
    expect(cleanReport.hasNonExtractableContent, isFalse);
    expect(cleanReport.totalSections, 2);
    expect(cleanReport.coveredSections, 2);
    expect(cleanReport.languageBreakdown['ar'], greaterThan(0));
    expect(cleanReport.languageBreakdown['en'], greaterThan(0));

    // Ingest an image -> must flag hasNonExtractableContent = true (never claim full preservation!)
    final img = File(p.join(tempDir.path, 'diagram.png'))
      ..writeAsBytesSync([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    final imgImp = await docRepo.importAndExtractDocument(sourcePath: img.path);
    final imgReport = await coverageAnalyzer.analyzeDocument(imgImp.documentId);
    expect(imgReport.hasNonExtractableContent, isTrue);
    expect(imgReport.nonExtractableUnits, 1);

    // Inject an invalid locator chunk + duplicate chunk and verify anomaly detection
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final origChunks = await docRepo.getChunks(imp.documentId);
    await db.into(db.documentChunks).insert(
          DocumentChunksCompanion.insert(
            id: 'dup-chunk',
            documentId: imp.documentId,
            chunkIndex: 99,
            contentType: 'text',
            rawText: origChunks.first.rawText,
            normalizedText: origChunks.first.normalizedText,
            tokenCountEst: Value(origChunks.first.tokenCountEst),
            sourceLocatorJson: origChunks.first.sourceLocatorJson,
            createdAt: nowMs,
          ),
        );
    await db.into(db.documentChunks).insert(
          DocumentChunksCompanion.insert(
            id: 'bad-loc-chunk',
            documentId: imp.documentId,
            chunkIndex: 100,
            contentType: 'text',
            rawText: '',
            normalizedText: '',
            tokenCountEst: const Value(0),
            sourceLocatorJson: 'NOT_JSON',
            createdAt: nowMs,
          ),
        );

    final anomalyReport = await coverageAnalyzer.analyzeDocument(imp.documentId);
    expect(anomalyReport.isStructurallyConsistent, isFalse);
    expect(anomalyReport.duplicateChunkIndices, contains(99));
    expect(anomalyReport.incompleteChunkIds, contains('bad-loc-chunk'));
    expect(anomalyReport.inconsistentLocatorChunkIds, contains('bad-loc-chunk'));
  });

  test(
      'AiJobManager: idempotent creation, crash recovery, retry failed without duplicating completed steps, cancel, and clearAllLocalData',
      () async {
    final md = File(p.join(tempDir.path, 'job_doc.md'))
      ..writeAsStringSync('# A\n\nChunk one.\n\n# B\n\nChunk two.');
    final imp = await docRepo.importAndExtractDocument(sourcePath: md.path);
    final chunks = await docRepo.getChunks(imp.documentId);
    final chunkIds = chunks.map((c) => c.id).toList();

    // 1. Idempotent creation
    final jobId1 = await jobManager.createJob(
      jobType: 'local_nlp_pipeline',
      idempotencyKey: 'job-key-1',
      documentId: imp.documentId,
      chunkIds: chunkIds,
    );
    final jobId2 = await jobManager.createJob(
      jobType: 'local_nlp_pipeline',
      idempotencyKey: 'job-key-1',
      documentId: imp.documentId,
      chunkIds: chunkIds,
    );
    expect(jobId2, jobId1);

    // 2. Fail on step 1 transiently; steps 0, 2, 3 succeed
    final executedSteps = <int>[];
    var shouldFailStep1 = true;
    final run1 = await jobManager.runJob(jobId1, (job, item) async {
      executedSteps.add(item.stepOrder);
      if (item.stepOrder == 1 && shouldFailStep1) {
        throw const AiJobStepException(
          'Simulated transient failure',
          category: AiJobErrorCategory.transient,
        );
      }
      return {'ok': true, 'step': item.stepOrder};
    });
    expect(run1.job.status, 'failed');
    expect(run1.failedCount, 1);

    // 3. Retry failed items -> ONLY step 1 executes! Completed steps are NEVER duplicated!
    executedSteps.clear();
    shouldFailStep1 = false;
    final retried = await jobManager.prepareRetryFailedItems(jobId1);
    expect(retried, 1);

    final run2 = await jobManager.runJob(jobId1, (job, item) async {
      executedSteps.add(item.stepOrder);
      return {'ok': true, 'step': item.stepOrder};
    });
    expect(run2.job.status, 'completed');
    expect(run2.progressFraction, 1.0);
    expect(executedSteps, [1]); // Zero duplicate execution of completed steps!

    // 4. Simulated crash recovery (job & step 1 stuck in 'running', step 0 'completed')
    final crashJobId = await jobManager.createJob(
      jobType: 'local_nlp_pipeline',
      idempotencyKey: 'job-crash-2',
      documentId: imp.documentId,
      chunkIds: chunkIds.take(2).toList(),
    );
    final crashSnap = await jobManager.getProgress(crashJobId);
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    await (db.update(db.aiJobs)..where((j) => j.id.equals(crashJobId))).write(
      AiJobsCompanion(status: const Value('running'), updatedAt: Value(nowMs)),
    );
    await (db.update(db.aiJobItems)
          ..where((i) => i.id.equals(crashSnap.items[0].id)))
        .write(
      AiJobItemsCompanion(
        status: const Value('completed'),
        resultJson: const Value('{"saved":true}'),
        updatedAt: Value(nowMs),
      ),
    );
    await (db.update(db.aiJobItems)
          ..where((i) => i.id.equals(crashSnap.items[1].id)))
        .write(
      AiJobItemsCompanion(
        status: const Value('running'),
        updatedAt: Value(nowMs),
      ),
    );

    final recoveredCount = await jobManager.recoverInterruptedJobs();
    expect(recoveredCount, 1);
    final resumedSteps = <int>[];
    final resumed = await jobManager.runJob(crashJobId, (job, item) async {
      resumedSteps.add(item.stepOrder);
      return {'resumed': true};
    });
    expect(resumed.job.status, 'completed');
    expect(resumedSteps, [1]); // Step 0 stayed completed, only step 1 resumed!

    // 5. Cancel job
    final cancelJobId = await jobManager.createJob(
      jobType: 'local_nlp_pipeline',
      idempotencyKey: 'job-cancel-3',
      documentId: imp.documentId,
      chunkIds: chunkIds,
    );
    await jobManager.requestCancel(cancelJobId);
    final cancelSnap = await jobManager.getProgress(cancelJobId);
    expect(cancelSnap.job.status, 'cancelled');
    expect(cancelSnap.items.every((i) => i.status == 'cancelled'), isTrue);

    // 6. clearAllLocalData wipes Phase 2 tables + FTS5 cleanly
    final syncDiag = SyncDiagnosticsRepository(
      db,
      MediaStorageService(rootDirProvider: () async => tempDir),
      backupRootDirProvider: () async => tempDir,
    );
    await syncDiag.clearAllLocalData();
    expect(await db.select(db.aiJobs).get(), isEmpty);
    expect(await db.select(db.aiJobItems).get(), isEmpty);
    expect(await db.select(db.lexicalPostings).get(), isEmpty);
    expect(await db.select(db.lexicalTerms).get(), isEmpty);
    expect(await db.select(db.lexicalDocLengths).get(), isEmpty);
    expect(await searchEngine.fts5Engine.search('المفتاح'), isEmpty);
  });
}
