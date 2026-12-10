import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../../ai_generator/domain/ai_flashcard_models.dart';
import '../../professor/data/professor_mode_service.dart';
import '../../professor/domain/professor_models.dart';
import '../../rag/data/hybrid_rag_engine.dart';

class ChatConversationRecord {
  const ChatConversationRecord({
    required this.id,
    required this.title,
    required this.selectedDocumentIds,
    required this.providerId,
    required this.modelId,
    required this.createdAt,
    required this.updatedAt,
    this.sessionType = 'chat',
    this.professorConfig = const ProfessorSessionConfig(),
    this.learningMemory = const ProfessorLearningMemory(),
  });

  final String id;
  final String title;
  final List<String> selectedDocumentIds;
  final String providerId;
  final String modelId;
  final int createdAt;
  final int updatedAt;
  final String sessionType; // 'chat' | 'study_assistant'
  final ProfessorSessionConfig professorConfig;
  final ProfessorLearningMemory learningMemory;
}

class ChatMessageRecord {
  const ChatMessageRecord({
    required this.id,
    required this.conversationId,
    required this.role,
    required this.content,
    required this.citations,
    required this.abstained,
    required this.createdAt,
  });

  final String id;
  final String conversationId;
  final String role;
  final String content;
  final List<RagCitation> citations;
  final bool abstained;
  final int createdAt;
}

/// Independent Offline-First AI Chat & Study Assistant session repository
/// persisted locally in SQLite (`chat_conversations` + `conversation_documents`
/// + `chat_messages`) with strict per-conversation source isolation.
class AiChatRepository {
  AiChatRepository(
    this._db,
    this._ragEngine, {
    ProfessorModeService? professorService,
    Uuid? uuid,
  })  : _professorService =
            professorService ?? ProfessorModeService(_db, _ragEngine),
        _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final HybridRagEngine _ragEngine;
  final ProfessorModeService _professorService;
  final Uuid _uuid;

  /// Creates a new isolated conversation or study session.
  /// Defaults to `selectedDocumentIds = const []` (ZERO global auto-linking).
  Future<String> createConversation({
    required String title,
    List<String> selectedDocumentIds = const <String>[],
    ApprovedFreeModel? model,
    String sessionType = 'chat',
    ProfessorSessionConfig professorConfig = const ProfessorSessionConfig(),
  }) async {
    final chosen = model ?? ApprovedFreeModelCatalog.defaultModel;
    if (!ApprovedFreeModelCatalog.isApproved(chosen.providerId, chosen.modelId)) {
      throw StateError(
        'Model (${chosen.providerId}, ${chosen.modelId}) is not approved in FREE_ONLY_MODE.',
      );
    }

    final id = _uuid.v4();
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final uniqueDocIds = selectedDocumentIds.toSet().toList();

    await _db.transaction(() async {
      await _db.into(_db.chatConversations).insert(
            ChatConversationsCompanion.insert(
              id: id,
              title: title.trim().isEmpty ? 'New Chat' : title.trim(),
              sessionType: Value(sessionType),
              selectedDocumentIdsJson: Value(jsonEncode(uniqueDocIds)),
              professorConfigJson: Value(professorConfig.toJsonString()),
              providerId: chosen.providerId,
              modelId: chosen.modelId,
              createdAt: nowMs,
              updatedAt: nowMs,
            ),
          );
      for (final docId in uniqueDocIds) {
        await _insertLinkIfDocExists(
          conversationId: id,
          documentId: docId,
          linkSource: 'uploaded',
          nowMs: nowMs,
        );
      }
    });
    return id;
  }

  Future<void> _insertLinkIfDocExists({
    required String conversationId,
    required String documentId,
    required String linkSource,
    required int nowMs,
  }) async {
    final exists = await (_db.select(_db.documents)
          ..where((d) => d.id.equals(documentId) & d.deletedAt.isNull()))
        .getSingleOrNull();
    if (exists == null) return;
    await _db.into(_db.conversationDocuments).insert(
          ConversationDocumentsCompanion.insert(
            conversationId: conversationId,
            documentId: documentId,
            linkSource: Value(linkSource),
            addedAt: nowMs,
          ),
          mode: InsertMode.insertOrIgnore,
        );
  }

  /// Lists conversations/sessions filtered by [sessionType] (`'chat'` by default;
  /// pass `null` to list all session types).
  Future<List<ChatConversationRecord>> listConversations({
    String? sessionType = 'chat',
  }) async {
    final query = _db.select(_db.chatConversations)
      ..where((c) {
        final active = c.deletedAt.isNull();
        if (sessionType != null) {
          return active & c.sessionType.equals(sessionType);
        }
        return active;
      })
      ..orderBy([(c) => OrderingTerm.desc(c.updatedAt)]);
    final rows = await query.get();
    final results = <ChatConversationRecord>[];
    for (final row in rows) {
      final docIds = await getConversationDocumentIds(row.id);
      results.add(_mapConversation(row, docIds));
    }
    return results;
  }

  Future<ChatConversationRecord?> getConversation(String conversationId) async {
    final row = await (_db.select(_db.chatConversations)
          ..where((c) => c.id.equals(conversationId) & c.deletedAt.isNull()))
        .getSingleOrNull();
    if (row == null) return null;
    final docIds = await getConversationDocumentIds(conversationId);
    return _mapConversation(row, docIds);
  }

  /// Returns ONLY the active document IDs explicitly linked to [conversationId]
  /// via the relational `conversation_documents` table.
  Future<List<String>> getConversationDocumentIds(String conversationId) async {
    final links = await (_db.select(_db.conversationDocuments)
          ..where((cd) => cd.conversationId.equals(conversationId))
          ..orderBy([(cd) => OrderingTerm.asc(cd.addedAt)]))
        .get();
    if (links.isEmpty) return const <String>[];
    final ids = links.map((l) => l.documentId).toList();
    final activeDocs = await (_db.select(_db.documents)
          ..where((d) => d.id.isIn(ids) & d.deletedAt.isNull()))
        .get();
    final activeSet = activeDocs.map((d) => d.id).toSet();
    return ids.where(activeSet.contains).toList();
  }

  /// Returns full [Document] records linked ONLY to [conversationId].
  Future<List<Document>> listConversationDocuments(
    String conversationId,
  ) async {
    final docIds = await getConversationDocumentIds(conversationId);
    if (docIds.isEmpty) return const <Document>[];
    final docs = await (_db.select(_db.documents)
          ..where((d) => d.id.isIn(docIds) & d.deletedAt.isNull()))
        .get();
    final byId = <String, Document>{for (final d in docs) d.id: d};
    return [for (final id in docIds) if (byId.containsKey(id)) byId[id]!];
  }

  /// Attaches a single [documentId] to [conversationId] ONLY (never affects
  /// other conversations). Use `linkSource = 'explicit_share'` when sharing an
  /// existing library document by explicit user action.
  Future<void> attachDocument(
    String conversationId,
    String documentId, {
    String linkSource = 'uploaded',
  }) async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    await _db.transaction(() async {
      await _insertLinkIfDocExists(
        conversationId: conversationId,
        documentId: documentId,
        linkSource: linkSource,
        nowMs: nowMs,
      );
      final updatedIds = await getConversationDocumentIds(conversationId);
      await (_db.update(_db.chatConversations)
            ..where((c) => c.id.equals(conversationId)))
          .write(
        ChatConversationsCompanion(
          selectedDocumentIdsJson: Value(jsonEncode(updatedIds)),
          updatedAt: Value(nowMs),
        ),
      );
    });
  }

  /// Detaches [documentId] from [conversationId] ONLY. Does NOT delete the
  /// underlying document or affect any other conversation.
  Future<void> detachDocument(
    String conversationId,
    String documentId,
  ) async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    await _db.transaction(() async {
      await (_db.delete(_db.conversationDocuments)
            ..where(
              (cd) =>
                  cd.conversationId.equals(conversationId) &
                  cd.documentId.equals(documentId),
            ))
          .go();
      final updatedIds = await getConversationDocumentIds(conversationId);
      await (_db.update(_db.chatConversations)
            ..where((c) => c.id.equals(conversationId)))
          .write(
        ChatConversationsCompanion(
          selectedDocumentIdsJson: Value(jsonEncode(updatedIds)),
          updatedAt: Value(nowMs),
        ),
      );
    });
  }

  Future<void> renameConversation(String conversationId, String newTitle) async {
    final trimmed = newTitle.trim();
    if (trimmed.isEmpty) return;
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    await (_db.update(_db.chatConversations)
          ..where((c) => c.id.equals(conversationId)))
        .write(
      ChatConversationsCompanion(
        title: Value(trimmed),
        updatedAt: Value(nowMs),
      ),
    );
  }

  /// Persists Professor Mode settings (`enabled`, `teachingLevel`,
  /// `explanationStyle`) strictly on this conversation/session row.
  Future<void> updateProfessorConfig(
    String conversationId,
    ProfessorSessionConfig config,
  ) async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    await (_db.update(_db.chatConversations)
          ..where((c) => c.id.equals(conversationId)))
        .write(
      ChatConversationsCompanion(
        professorConfigJson: Value(config.toJsonString()),
        updatedAt: Value(nowMs),
      ),
    );
  }

  /// Persists bounded session learning memory strictly on [conversationId].
  Future<void> updateLearningMemory(
    String conversationId,
    ProfessorLearningMemory memory,
  ) async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    await (_db.update(_db.chatConversations)
          ..where((c) => c.id.equals(conversationId)))
        .write(
      ChatConversationsCompanion(
        learningMemoryJson: Value(memory.toJsonString()),
        updatedAt: Value(nowMs),
      ),
    );
  }

  /// Replaces the exact set of documents linked to [conversationId].
  Future<void> updateSelectedDocuments(
    String conversationId,
    List<String> documentIds,
  ) async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final uniqueIds = documentIds.toSet().toList();
    await _db.transaction(() async {
      await (_db.delete(_db.conversationDocuments)
            ..where((cd) => cd.conversationId.equals(conversationId)))
          .go();
      for (final docId in uniqueIds) {
        await _insertLinkIfDocExists(
          conversationId: conversationId,
          documentId: docId,
          linkSource: 'explicit_share',
          nowMs: nowMs,
        );
      }
      await (_db.update(_db.chatConversations)
            ..where((c) => c.id.equals(conversationId)))
          .write(
        ChatConversationsCompanion(
          selectedDocumentIdsJson: Value(jsonEncode(uniqueIds)),
          updatedAt: Value(nowMs),
        ),
      );
    });
  }

  /// Deletes ONLY the conversation, its messages, and its `conversation_documents`
  /// links (via `ON DELETE CASCADE`). Underlying `documents` rows and physical
  /// files remain untouched for any other conversations or flashcards.
  Future<void> deleteConversation(String conversationId) async {
    await (_db.delete(_db.chatConversations)
          ..where((c) => c.id.equals(conversationId)))
        .go();
  }

  /// Auto-generates a concise conversation title from the first user prompt
  /// when the conversation still has a default placeholder title.
  Future<String?> autoTitleIfDefault(
    String conversationId,
    String firstUserText,
  ) async {
    final conv = await getConversation(conversationId);
    if (conv == null) return null;
    final t = conv.title.trim();
    final isDefault = t == 'New Chat' ||
        t == 'محادثة جديدة' ||
        t.startsWith('Study Chat #') ||
        t.startsWith('محادثة دراسية #') ||
        t.startsWith('جلسة دراسة #') ||
        t.startsWith('Study Session #');
    if (!isDefault) return null;

    final cleaned = firstUserText.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.isEmpty) return null;
    final autoTitle =
        cleaned.length > 42 ? '${cleaned.substring(0, 42)}…' : cleaned;
    await renameConversation(conversationId, autoTitle);
    return autoTitle;
  }

  /// Persists a locally-computed offline grounded assistant reply (used when
  /// the cloud gateway is offline/unconfigured so discussion history survives restarts).
  Future<void> saveOfflineAssistantReply({
    required String conversationId,
    required GroundedRagResponse response,
    ProfessorLearningMemory? updatedMemory,
  }) async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch + 1;
    final citationsJson = response.citations.isEmpty
        ? null
        : jsonEncode(response.citations.map((c) => c.toJson()).toList());
    await _db.transaction(() async {
      await _db.into(_db.chatMessages).insert(
            ChatMessagesCompanion.insert(
              id: _uuid.v4(),
              conversationId: conversationId,
              role: 'assistant',
              content: response.answer,
              citationsJson: Value(citationsJson),
              abstained: Value(response.abstained),
              createdAt: nowMs,
            ),
          );
      await (_db.update(_db.chatConversations)
            ..where((c) => c.id.equals(conversationId)))
          .write(
        ChatConversationsCompanion(
          learningMemoryJson: updatedMemory != null
              ? Value(updatedMemory.toJsonString())
              : const Value.absent(),
          updatedAt: Value(nowMs),
        ),
      );
    });
  }

  /// Saves an arbitrary user+assistant turn pair (used by Study Assistant sessions).
  Future<void> saveStudyTurn({
    required String conversationId,
    required String userText,
    required GroundedRagResponse response,
    ProfessorLearningMemory? updatedMemory,
  }) async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final citationsJson = response.citations.isEmpty
        ? null
        : jsonEncode(response.citations.map((c) => c.toJson()).toList());
    await _db.transaction(() async {
      await _db.into(_db.chatMessages).insert(
            ChatMessagesCompanion.insert(
              id: _uuid.v4(),
              conversationId: conversationId,
              role: 'user',
              content: userText.trim(),
              createdAt: nowMs,
            ),
          );
      await _db.into(_db.chatMessages).insert(
            ChatMessagesCompanion.insert(
              id: _uuid.v4(),
              conversationId: conversationId,
              role: 'assistant',
              content: response.answer,
              citationsJson: Value(citationsJson),
              abstained: Value(response.abstained),
              createdAt: nowMs + 1,
            ),
          );
      await (_db.update(_db.chatConversations)
            ..where((c) => c.id.equals(conversationId)))
          .write(
        ChatConversationsCompanion(
          learningMemoryJson: updatedMemory != null
              ? Value(updatedMemory.toJsonString())
              : const Value.absent(),
          updatedAt: Value(nowMs + 1),
        ),
      );
    });
    await autoTitleIfDefault(conversationId, userText);
  }

  Future<List<ChatMessageRecord>> getMessages(String conversationId) async {
    final rows = await (_db.select(_db.chatMessages)
          ..where((m) => m.conversationId.equals(conversationId))
          ..orderBy([(m) => OrderingTerm.asc(m.createdAt)]))
        .get();
    return rows.map(_mapMessage).toList();
  }

  /// Deletes the last assistant message (used before Regenerate).
  Future<void> deleteLastAssistantMessage(String conversationId) async {
    final msgs = await getMessages(conversationId);
    if (msgs.isEmpty || msgs.last.role != 'assistant') return;
    await (_db.delete(_db.chatMessages)
          ..where((m) => m.id.equals(msgs.last.id)))
        .go();
  }

  /// Sends a user message strictly scoped to this conversation's
  /// `conversation_documents` rows, persists both messages locally, and returns
  /// the assistant response with verified source citations.
  Future<ChatMessageRecord> sendMessage({
    required String conversationId,
    required String userText,
    List<double>? queryVector,
    int maxHistoryTurns = 10,
    bool allowOpenEndedChat = false,
    bool skipPersistingUserMessage = false,
    bool isArabicUi = false,
    bool offlineProfessorFallback = false,
  }) async {
    final conv = await getConversation(conversationId);
    if (conv == null) {
      throw StateError('Conversation "$conversationId" not found.');
    }

    final model = ApprovedFreeModelCatalog.models.firstWhere(
      (m) => m.providerId == conv.providerId && m.modelId == conv.modelId,
      orElse: () => throw StateError(
        'Conversation model (${conv.providerId}, ${conv.modelId}) is not approved in FREE_ONLY_MODE.',
      ),
    );

    final priorMessages = await getMessages(conversationId);
    final recentHistory = priorMessages
        .where((m) => m.role == 'user' || m.role == 'assistant')
        .toList();
    final trimmedHistory = recentHistory.length > maxHistoryTurns
        ? recentHistory.sublist(recentHistory.length - maxHistoryTurns)
        : recentHistory;
    final historyPayload = trimmedHistory
        .map((m) => <String, String>{'role': m.role, 'content': m.content})
        .toList();

    if (!skipPersistingUserMessage) {
      final userMsgTime = DateTime.now().toUtc().millisecondsSinceEpoch;
      await _db.into(_db.chatMessages).insert(
            ChatMessagesCompanion.insert(
              id: _uuid.v4(),
              conversationId: conversationId,
              role: 'user',
              content: userText.trim(),
              createdAt: userMsgTime,
            ),
          );
      if (priorMessages.isEmpty) {
        await autoTitleIfDefault(conversationId, userText);
      }
    }

    // Strict relational scope from `conversation_documents` (empty set = NO docs).
    final allowedDocIds = conv.selectedDocumentIds.toSet();

    late final GroundedRagResponse ragRes;
    ProfessorLearningMemory? nextMemory;

    if (conv.professorConfig.enabled) {
      final profResult = await _professorService.askProfessor(
        query: userText.trim(),
        documentIds: allowedDocIds,
        config: conv.professorConfig,
        memory: conv.learningMemory,
        model: model,
        queryVector: queryVector,
        conversationHistory: recentHistory
            .map((m) => <String, String>{'role': m.role, 'content': m.content})
            .toList(),
        isArabicUi: isArabicUi,
        offlineOnly: offlineProfessorFallback,
      );
      ragRes = profResult.response;
      nextMemory = profResult.updatedMemory;
    } else {
      ragRes = allowOpenEndedChat
          ? await _ragEngine.answerConversational(
              query: userText.trim(),
              model: model,
              documentIds: allowedDocIds,
              queryVector: queryVector,
              conversationHistory: historyPayload,
            )
          : await _ragEngine.answerGrounded(
              query: userText.trim(),
              model: model,
              documentIds: allowedDocIds,
              queryVector: queryVector,
              conversationHistory: historyPayload,
            );
    }

    // Citation isolation guard: reject any citation outside allowedDocIds.
    final verifiedCitations = ragRes.citations
        .where((c) => allowedDocIds.contains(c.documentId))
        .toList();

    final assistantMsgId = _uuid.v4();
    final assistantTime = DateTime.now().toUtc().millisecondsSinceEpoch + 1;
    final citationsJson = verifiedCitations.isEmpty
        ? null
        : jsonEncode(verifiedCitations.map((c) => c.toJson()).toList());

    await _db.transaction(() async {
      await _db.into(_db.chatMessages).insert(
            ChatMessagesCompanion.insert(
              id: assistantMsgId,
              conversationId: conversationId,
              role: 'assistant',
              content: ragRes.answer,
              citationsJson: Value(citationsJson),
              abstained: Value(ragRes.abstained),
              createdAt: assistantTime,
            ),
          );
      await (_db.update(_db.chatConversations)
            ..where((c) => c.id.equals(conversationId)))
          .write(
        ChatConversationsCompanion(
          learningMemoryJson: nextMemory != null
              ? Value(nextMemory.toJsonString())
              : const Value.absent(),
          updatedAt: Value(assistantTime),
        ),
      );
    });

    return ChatMessageRecord(
      id: assistantMsgId,
      conversationId: conversationId,
      role: 'assistant',
      content: ragRes.answer,
      citations: verifiedCitations,
      abstained: ragRes.abstained,
      createdAt: assistantTime,
    );
  }

  ChatConversationRecord _mapConversation(
    ChatConversation row,
    List<String> linkedDocIds,
  ) {
    return ChatConversationRecord(
      id: row.id,
      title: row.title,
      selectedDocumentIds: linkedDocIds,
      providerId: row.providerId,
      modelId: row.modelId,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
      sessionType: row.sessionType,
      professorConfig:
          ProfessorSessionConfig.fromJsonString(row.professorConfigJson),
      learningMemory:
          ProfessorLearningMemory.fromJsonString(row.learningMemoryJson),
    );
  }

  ChatMessageRecord _mapMessage(ChatMessage row) {
    final citations = <RagCitation>[];
    if (row.citationsJson != null && row.citationsJson!.isNotEmpty) {
      try {
        final list = jsonDecode(row.citationsJson!) as List<dynamic>;
        for (final item in list) {
          if (item is Map<String, dynamic>) {
            citations.add(RagCitation.fromJson(item));
          }
        }
      } catch (_) {}
    }
    return ChatMessageRecord(
      id: row.id,
      conversationId: row.conversationId,
      role: row.role,
      content: row.content,
      citations: citations,
      abstained: row.abstained,
      createdAt: row.createdAt,
    );
  }
}
