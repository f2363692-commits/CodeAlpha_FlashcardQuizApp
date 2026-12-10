import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'tables.dart';

part 'app_database.g.dart';

@DriftDatabase(
  tables: [
    Decks,
    Flashcards,
    CardMediaItems,
    FsrsStates,
    ReviewLogs,
    StudySessions,
    UserPreferences,
    SyncOutbox,
    SyncCursors,
    BackupRecords,
    Documents,
    DocumentSections,
    DocumentChunks,
    DocumentUnitReports,
    FlashcardMetadataItems,
    CardSourceLinks,
    PrivacyConsents,
    AiJobs,
    AiJobItems,
    LexicalTerms,
    LexicalPostings,
    LexicalDocLengths,
    EmbeddingSpaces,
    ChunkEmbeddings,
    ChatConversations,
    ConversationDocuments,
    ChatMessages,
    InteractiveQuizzes,
    QuizQuestions,
    QuizAttempts,
    QuizAttemptAnswers,
    QuizQuestionExposures,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
      : super(executor ?? _openDefaultConnection());

  /// Creates an in-memory database for unit and integration tests.
  factory AppDatabase.forTesting() {
    return AppDatabase(NativeDatabase.memory());
  }

  @override
  int get schemaVersion => 9;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await _createIndexes();
        },
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            final cols = await customSelect('PRAGMA table_info(decks)').get();
            final colNames = cols.map((r) => r.read<String>('name')).toSet();
            if (!colNames.contains('conflict_payload')) {
              await m.addColumn(decks, decks.conflictPayload);
            }
          }
          if (from < 3) {
            await m.createTable(documents);
            await m.createTable(documentSections);
            await m.createTable(documentChunks);
            await m.createTable(documentUnitReports);
            await m.createTable(flashcardMetadataItems);
            await m.createTable(cardSourceLinks);
            await m.createTable(privacyConsents);
          }
          if (from < 4) {
            await m.createTable(aiJobs);
            await m.createTable(aiJobItems);
            await m.createTable(lexicalTerms);
            await m.createTable(lexicalPostings);
            await m.createTable(lexicalDocLengths);
          }
          if (from < 5) {
            await m.createTable(embeddingSpaces);
            await m.createTable(chunkEmbeddings);
            await m.createTable(chatConversations);
            await m.createTable(chatMessages);
          }
          if (from < 6) {
            await m.createTable(interactiveQuizzes);
            await m.createTable(quizQuestions);
            await m.createTable(quizAttempts);
          }
          if (from < 7) {
            final convCols =
                await customSelect('PRAGMA table_info(chat_conversations)')
                    .get();
            final convColNames =
                convCols.map((r) => r.read<String>('name')).toSet();
            if (!convColNames.contains('session_type')) {
              await m.addColumn(
                chatConversations,
                chatConversations.sessionType,
              );
            }
            await m.createTable(conversationDocuments);

            // Evidence-only backfill: DO NOT copy polluted legacy selected_document_ids_json.
            // Only link documents that have proven verified citations inside that conversation's
            // messages and still exist in `documents WHERE deleted_at IS NULL`.
            final activeDocRows = await customSelect(
              'SELECT id FROM documents WHERE deleted_at IS NULL',
            ).get();
            final activeDocIds =
                activeDocRows.map((r) => r.read<String>('id')).toSet();
            if (activeDocIds.isNotEmpty) {
              final citedMsgs = await customSelect(
                'SELECT conversation_id, citations_json, created_at '
                'FROM chat_messages '
                'WHERE citations_json IS NOT NULL AND citations_json != \'\'',
              ).get();
              for (final row in citedMsgs) {
                final convId = row.read<String>('conversation_id');
                final rawJson = row.read<String>('citations_json');
                final ts = row.read<int>('created_at');
                try {
                  final decoded = jsonDecode(rawJson);
                  if (decoded is List) {
                    for (final item in decoded) {
                      if (item is Map<String, dynamic>) {
                        final docId = item['document_id']?.toString() ?? '';
                        if (activeDocIds.contains(docId)) {
                          await customStatement(
                            'INSERT OR IGNORE INTO conversation_documents '
                            '(conversation_id, document_id, link_source, added_at) '
                            'VALUES (?, ?, ?, ?)',
                            [convId, docId, 'migrated_citation', ts],
                          );
                        }
                      }
                    }
                  }
                } catch (_) {
                  // Ignore malformed citation JSON; leave unlinked rather than guessing.
                }
              }
            }
          }
          if (from < 8) {
            Future<Set<String>> colNamesFor(String table) async {
              final rows = await customSelect('PRAGMA table_info($table)').get();
              return rows.map((r) => r.read<String>('name')).toSet();
            }

            final quizCols = await colNamesFor('interactive_quizzes');
            if (!quizCols.contains('source_ids_json')) {
              await m.addColumn(interactiveQuizzes, interactiveQuizzes.sourceIdsJson);
            }
            if (!quizCols.contains('quiz_config_json')) {
              await m.addColumn(interactiveQuizzes, interactiveQuizzes.quizConfigJson);
            }
            if (!quizCols.contains('limited_source_warning')) {
              await m.addColumn(
                interactiveQuizzes,
                interactiveQuizzes.limitedSourceWarning,
              );
            }

            final qCols = await colNamesFor('quiz_questions');
            if (!qCols.contains('canonical_key')) {
              await m.addColumn(quizQuestions, quizQuestions.canonicalKey);
            }
            if (!qCols.contains('content_fingerprint')) {
              await m.addColumn(quizQuestions, quizQuestions.contentFingerprint);
            }
            if (!qCols.contains('topic')) {
              await m.addColumn(quizQuestions, quizQuestions.topic);
            }

            final attCols = await colNamesFor('quiz_attempts');
            if (!attCols.contains('status')) {
              await m.addColumn(quizAttempts, quizAttempts.status);
            }
            if (!attCols.contains('current_question_index')) {
              await m.addColumn(
                quizAttempts,
                quizAttempts.currentQuestionIndex,
              );
            }
            if (!attCols.contains('quiz_config_json')) {
              await m.addColumn(quizAttempts, quizAttempts.quizConfigJson);
            }
            if (!attCols.contains('is_locked')) {
              await m.addColumn(quizAttempts, quizAttempts.isLocked);
            }
            if (!attCols.contains('updated_at')) {
              await m.addColumn(quizAttempts, quizAttempts.updatedAt);
            }

            await m.createTable(quizAttemptAnswers);
            await m.createTable(quizQuestionExposures);

            // Preserve and normalize legacy completed quiz attempts + answers cleanly.
            await customStatement(
              'UPDATE quiz_attempts '
              'SET status = CASE WHEN completed_at IS NOT NULL THEN \'completed\' ELSE \'in_progress\' END, '
              'is_locked = CASE WHEN completed_at IS NOT NULL THEN 1 ELSE 0 END, '
              'updated_at = COALESCE(completed_at, started_at) '
              'WHERE updated_at = 0',
            );

            final existingQuestions = await customSelect(
              'SELECT id, quiz_id, question_type, correct_answer_json, explanation, topic, source_document_id, source_locator_json '
              'FROM quiz_questions',
            ).get();
            final qMetaById = <String, QueryRow>{
              for (final r in existingQuestions) r.read<String>('id'): r,
            };

            final docRows = await customSelect(
              'SELECT id, title FROM documents',
            ).get();
            final docTitles = <String, String>{
              for (final r in docRows) r.read<String>('id'): r.read<String>('title'),
            };

            final legacyAttempts = await customSelect(
              'SELECT id, quiz_id, started_at, completed_at, answers_json FROM quiz_attempts',
            ).get();
            for (final att in legacyAttempts) {
              final attId = att.read<String>('id');
              final ts = att.read<int?>('completed_at') ?? att.read<int>('started_at');
              final rawJson = att.read<String>('answers_json');
              try {
                final decoded = jsonDecode(rawJson);
                if (decoded is List) {
                  for (var idx = 0; idx < decoded.length; idx++) {
                    final item = decoded[idx];
                    if (item is! Map<String, dynamic>) continue;
                    final qId = (item['question_id'] as String?) ?? '';
                    if (qId.isEmpty || !qMetaById.containsKey(qId)) continue;
                    final qMeta = qMetaById[qId]!;
                    final isCorrect = item['is_correct'] == true;
                    final userAns = item['user_answer'];
                    final skipped = userAns == null ||
                        (userAns is String && userAns.trim().isEmpty);
                    final srcDocId = qMeta.read<String?>('source_document_id');
                    await customStatement(
                      'INSERT OR IGNORE INTO quiz_attempt_answers '
                      '(id, attempt_id, question_id, question_type, user_answer_json, correct_answer_json, '
                      'is_correct, earned_score, answered_at, time_spent_seconds, skipped, explanation, topic, source_title, source_locator_json) '
                      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
                      [
                        '${attId}_$qId',
                        attId,
                        qId,
                        (item['question_type'] as String?) ??
                            qMeta.read<String>('question_type'),
                        userAns == null ? null : jsonEncode(userAns),
                        jsonEncode(
                          item['correct_answer'] ??
                              jsonDecode(qMeta.read<String>('correct_answer_json')),
                        ),
                        isCorrect ? 1 : 0,
                        isCorrect ? 1.0 : 0.0,
                        ts,
                        0,
                        skipped ? 1 : 0,
                        (item['explanation'] as String?) ??
                            qMeta.read<String>('explanation'),
                        qMeta.read<String>('topic'),
                        srcDocId != null ? (docTitles[srcDocId] ?? '') : '',
                        qMeta.read<String?>('source_locator_json'),
                      ],
                    );
                  }
                }
              } catch (_) {}
            }
          }
          if (from < 9) {
            final convCols =
                await customSelect('PRAGMA table_info(chat_conversations)')
                    .get();
            final convColNames =
                convCols.map((r) => r.read<String>('name')).toSet();
            if (!convColNames.contains('professor_config_json')) {
              await m.addColumn(
                chatConversations,
                chatConversations.professorConfigJson,
              );
            }
            if (!convColNames.contains('learning_memory_json')) {
              await m.addColumn(
                chatConversations,
                chatConversations.learningMemoryJson,
              );
            }
          }
          await _createIndexes();
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
          await customStatement('PRAGMA journal_mode = WAL');
          await customStatement('PRAGMA synchronous = NORMAL');
        },
      );

  Future<void> _createIndexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_flashcards_deck_deleted '
      'ON flashcards (deck_id, deleted_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_flashcards_updated '
      'ON flashcards (updated_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_fsrs_due '
      'ON fsrs_states (due_at, state)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_review_logs_card_reviewed '
      'ON review_logs (card_id, reviewed_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_outbox_status_retry '
      'ON sync_outbox (status, next_retry_at, created_at)',
    );
    await customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_documents_sha256_active '
      'ON documents (checksum_sha256) WHERE deleted_at IS NULL',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_documents_deck_deleted '
      'ON documents (deck_id, deleted_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_doc_sections_doc_order '
      'ON document_sections (document_id, order_index)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_doc_chunks_doc_order '
      'ON document_chunks (document_id, chunk_index)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_doc_unit_reports_doc_unit '
      'ON document_unit_reports (document_id, unit_index)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_card_source_links_card '
      'ON card_source_links (card_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_card_source_links_doc '
      'ON card_source_links (document_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_privacy_consents_scope '
      'ON privacy_consents (scope, revoked_at)',
    );
    await customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_ai_jobs_idempotency '
      'ON ai_jobs (idempotency_key)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_ai_jobs_status_updated '
      'ON ai_jobs (status, updated_at)',
    );
    await customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_ai_job_items_idempotency '
      'ON ai_job_items (idempotency_key)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_ai_job_items_job_step '
      'ON ai_job_items (job_id, step_order)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_lexical_postings_doc '
      'ON lexical_postings (document_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_lexical_doc_lengths_doc '
      'ON lexical_doc_lengths (document_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_chunk_embeddings_space_doc '
      'ON chunk_embeddings (space_id, document_id)',
    );
    await customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_chunk_embeddings_space_chunk '
      'ON chunk_embeddings (space_id, chunk_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_chat_messages_conv_created '
      'ON chat_messages (conversation_id, created_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_conv_docs_document '
      'ON conversation_documents (document_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_chat_conversations_type_updated '
      'ON chat_conversations (session_type, updated_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_quiz_questions_quiz_order '
      'ON quiz_questions (quiz_id, order_index)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_quiz_attempts_quiz_started '
      'ON quiz_attempts (quiz_id, started_at)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_quiz_attempts_status_updated '
      'ON quiz_attempts (status, updated_at)',
    );
    await customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_quiz_attempt_answers_unique '
      'ON quiz_attempt_answers (attempt_id, question_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_quiz_attempt_answers_attempt '
      'ON quiz_attempt_answers (attempt_id, answered_at)',
    );
    await customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_quiz_exposures_fp '
      'ON quiz_question_exposures (content_fingerprint)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_quiz_exposures_seen '
      'ON quiz_question_exposures (last_seen_at, seen_count)',
    );
  }
}

LazyDatabase _openDefaultConnection() {
  return LazyDatabase(() async {
    final dir = await getApplicationDocumentsDirectory();
    final file = File(p.join(dir.path, 'flashcard_quiz_app.sqlite'));
    return NativeDatabase.createInBackground(file);
  });
}
