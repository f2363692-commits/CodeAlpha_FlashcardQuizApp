import 'package:drift/drift.dart';

import '../../../core/database/app_database.dart';
import '../../ai_generator/domain/ai_flashcard_models.dart';
import '../../nlp/domain/similarity_and_rules.dart';
import '../../rag/data/hybrid_rag_engine.dart';
import '../domain/professor_models.dart';

class ProfessorResponseResult {
  const ProfessorResponseResult({
    required this.response,
    required this.profile,
    required this.updatedMemory,
    required this.usedOfflineFallback,
    required this.followUpPrompts,
  });

  final GroundedRagResponse response;
  final ProfessorDocumentProfile profile;
  final ProfessorLearningMemory updatedMemory;
  final bool usedOfflineFallback;
  final List<String> followUpPrompts;
}

/// Unified Academic Teaching Layer built directly on top of the existing
/// [HybridRagEngine], [DocumentKnowledgeRepository] extracted chunks/sections,
/// and [ChatConversations] isolation model (`FREE_ONLY_MODE`, zero duplicate DB).
class ProfessorModeService {
  ProfessorModeService(
    this._db,
    this._ragEngine, {
    ClassicalNlpProcessor? nlp,
  }) : _nlp = nlp ?? const ClassicalNlpProcessor();

  final AppDatabase _db;
  final HybridRagEngine _ragEngine;
  final ClassicalNlpProcessor _nlp;

  static const int _maxProfileChunksSample = 36;
  static const int _maxHistoryMessages = 8;
  static const int _maxHistoryTurnChars = 340;

  /// Builds a bounded academic profile strictly from [documentIds].
  /// Returns [ProfessorDocumentProfile.empty] immediately if empty (strict isolation).
  Future<ProfessorDocumentProfile> buildScopedProfile(
    Set<String> documentIds,
  ) async {
    if (documentIds.isEmpty) {
      return const ProfessorDocumentProfile.empty();
    }

    final ids = documentIds.toList();
    final docs = await (_db.select(_db.documents)
          ..where((d) => d.id.isIn(ids) & d.deletedAt.isNull()))
        .get();
    if (docs.isEmpty) {
      return const ProfessorDocumentProfile.empty();
    }

    final sections = await (_db.select(_db.documentSections)
          ..where((s) => s.documentId.isIn(ids))
          ..orderBy([(s) => OrderingTerm.asc(s.orderIndex)])
          ..limit(20))
        .get();

    final chunks = await (_db.select(_db.documentChunks)
          ..where((c) => c.documentId.isIn(ids))
          ..orderBy([(c) => OrderingTerm.asc(c.chunkIndex)])
          ..limit(_maxProfileChunksSample))
        .get();

    final unitReports = await (_db.select(_db.documentUnitReports)
          ..where((u) => u.documentId.isIn(ids)))
        .get();

    final totalCountRow = await _db.customSelect(
      'SELECT COUNT(*) AS cnt FROM document_chunks WHERE document_id IN (${List.filled(ids.length, '?').join(',')})',
      variables: ids.map(Variable.withString).toList(),
    ).getSingle();
    final totalChunks = totalCountRow.read<int>('cnt');

    final docTitles = docs.map((d) => d.title).toList();
    final modalities = docs
        .map((d) => d.fileExt.replaceFirst('.', '').toUpperCase())
        .where((e) => e.isNotEmpty)
        .toSet()
        .toList();

    final outline = <String>[];
    for (final s in sections.take(16)) {
      final range = s.startUnit == null
          ? ''
          : (s.endUnit != null && s.endUnit != s.startUnit
              ? ' (#${s.startUnit}–${s.endUnit})'
              : ' (#${s.startUnit})');
      outline.add('${s.heading}$range');
    }

    final healthyChunks =
        chunks.where((c) => c.extractionConfidence >= 0.45).toList();
    final quarantinedChunks =
        chunks.where((c) => c.extractionConfidence < 0.45).toList();

    final combinedSample = <String>[
      ...sections.take(10).map((s) => s.heading),
      ...healthyChunks.take(16).map((c) => c.rawText),
    ].join('\n');

    final keyphrases = _nlp.rake
        .extractKeyphrases(combinedSample, limit: 12)
        .map((k) => k.phrase.trim())
        .where((t) => t.length >= 3 && t.length <= 54)
        .toSet()
        .toList();

    final detectedDomain = outline.isNotEmpty
        ? outline.take(3).join(' • ')
        : (keyphrases.isNotEmpty
            ? keyphrases.take(3).join(', ')
            : docTitles.join(', '));

    // Identify definitions, formulas/equations, and table content hints from healthy chunks only
    final technicalHints = <String>[];
    for (final c in healthyChunks) {
      if (technicalHints.length >= 8) break;
      final lines = c.rawText.split('\n');
      for (final rawLine in lines) {
        final line = rawLine.trim();
        if (line.length < 10 || line.length > 140) continue;
        final isFormulaOrAlgo = line.contains('=') ||
            line.contains('∑') ||
            line.contains('∫') ||
            line.contains('O(') ||
            c.contentType == 'table' ||
            line.contains('defined as') ||
            line.contains('يعرف بـ') ||
            line.contains('تعريف');
        if (isFormulaOrAlgo) {
          technicalHints.add(line);
          if (technicalHints.length >= 8) break;
        }
      }
    }

    // Track unextracted or quarantined units so Professor NEVER pretends to read them
    final warnings = <String>[];
    for (final q in quarantinedChunks) {
      final docTitle = docs
          .firstWhere(
            (d) => d.id == q.documentId,
            orElse: () => docs.first,
          )
          .title;
      final label =
          '$docTitle (chunk #${q.chunkIndex + 1}: WARN_QUARANTINED_UNIT)';
      if (!warnings.contains(label) && warnings.length < 6) {
        warnings.add(label);
      }
    }
    for (final u in unitReports) {
      if (u.status == 'needs_ocr' ||
          u.status == 'needs_stt' ||
          u.status == 'failed' ||
          u.status == 'skipped') {
        final docTitle = docs
            .firstWhere(
              (d) => d.id == u.documentId,
              orElse: () => docs.first,
            )
            .title;
        final label = '$docTitle (${u.unitType} #${u.unitIndex}: ${u.warningCode ?? u.status})';
        if (!warnings.contains(label) && warnings.length < 6) {
          warnings.add(label);
        }
      }
    }

    return ProfessorDocumentProfile(
      documentIds: docs.map((d) => d.id).toList(),
      documentTitles: docTitles,
      modalities: modalities,
      detectedDomain: detectedDomain,
      sectionOutline: outline,
      keyConcepts: keyphrases,
      technicalHints: technicalHints,
      unextractedWarnings: warnings,
      totalChunks: totalChunks,
    );
  }

  /// Bounds prior conversation turns and embeds rolling summary cleanly without
  /// overflowing model context windows.
  List<Map<String, String>> buildBoundedHistory(
    List<Map<String, String>> rawHistory,
    ProfessorLearningMemory memory,
  ) {
    final trimmed = rawHistory.length > _maxHistoryMessages
        ? rawHistory.sublist(rawHistory.length - _maxHistoryMessages)
        : rawHistory;

    final out = <Map<String, String>>[];
    if (rawHistory.length > _maxHistoryMessages &&
        memory.rollingSummary.trim().isNotEmpty) {
      out.add(<String, String>{
        'role': 'system',
        'content': 'SESSION_LEARNING_SUMMARY: ${memory.rollingSummary}',
      });
    }
    for (final m in trimmed) {
      final content = (m['content'] ?? '').trim();
      if (content.isEmpty) continue;
      final capped = content.length > _maxHistoryTurnChars
          ? '${content.substring(0, _maxHistoryTurnChars - 3)}...'
          : content;
      out.add(<String, String>{
        'role': m['role'] ?? 'user',
        'content': capped,
      });
    }
    return out;
  }

  /// Builds a concise, context-budgeted Academic Professor system rubric.
  String buildSystemInstruction({
    required ProfessorSessionConfig config,
    required ProfessorDocumentProfile profile,
    required ProfessorLearningMemory memory,
    required String query,
    required bool isArabicUi,
  }) {
    final buf = StringBuffer()
      ..writeln(
        'You are an Academic Professor & Domain Specialist in the topics covered by ATTACHED_SOURCES ONLY.',
      )
      ..writeln(config.teachingLevel.rubricInstruction())
      ..writeln(config.explanationStyle.styleInstruction());

    final isShortFactual = _isShortFactualQuery(query, config.explanationStyle);
    if (isShortFactual) {
      buf.writeln(
        'RESPONSE_LENGTH: Concise & precise (2-5 sentences) with direct citations; avoid turning a narrow factual question into a long lecture.',
      );
    } else {
      buf.writeln(
        'PEDAGOGICAL_STRUCTURE (adapt proportionally to the question): '
        '(1) Precise scientific definition, (2) Clear core intuition, (3) How it works/mechanism, '
        '(4) Why it matters, (5) Applied example from material, (6) Connections to other concepts in the file, '
        '(7) Common misconceptions, (8) Brief learning takeaway.',
      );
    }

    buf
      ..writeln('GROUNDED_ACADEMIC_REASONING_RULES:')
      ..writeln(
        '- Prioritize evidence from SOURCE_CHUNKS strictly scoped to this conversation.',
      )
      ..writeln(
        '- Cite ONLY real file names, pages, sections, slides, sheets, or timestamps present in SOURCE_CHUNKS LOCATOR. NEVER fabricate pages, chapters, equations, or facts.',
      )
      ..writeln(
        '- If UNEXTRACTED_UNITS are listed below, NEVER claim to understand unreadable diagrams/images/audio from those units.',
      )
      ..writeln(
        '- Clearly separate evidence with headings/tags: [From File / من الملف] vs [Explanatory General Note (Not in File) / إضافة تفسيرية من المعرفة العامة (غير واردة في الملف)].',
      )
      ..writeln(
        '- Never present an inference or external general note as stated verbatim in the file.',
      )
      ..writeln(
        '- If sources lack sufficient info, state that honestly first and invite the user to attach an appropriate source.',
      );

    if (profile.documentTitles.isNotEmpty) {
      buf.writeln(
        'SESSION_DOMAIN: Files=[${profile.documentTitles.join(", ")}] | Modalities=${profile.modalities.join(",")}',
      );
      if (profile.sectionOutline.isNotEmpty) {
        buf.writeln(
          'OUTLINE_TOPICS: ${profile.sectionOutline.take(8).join(" | ")}',
        );
      }
      if (profile.keyConcepts.isNotEmpty) {
        buf.writeln(
          'KEY_CONCEPTS: ${profile.keyConcepts.take(8).join(", ")}',
        );
      }
      if (profile.technicalHints.isNotEmpty) {
        buf.writeln(
          'TECHNICAL_HINTS: ${profile.technicalHints.take(4).join(" ; ")}',
        );
      }
      if (profile.unextractedWarnings.isNotEmpty) {
        buf.writeln(
          'UNEXTRACTED_UNITS (DO NOT CLAIM CONTENT): ${profile.unextractedWarnings.join("; ")}',
        );
      }
    }

    if (!memory.isEmpty) {
      buf.writeln(
        'SESSION_MEMORY: CurrentTopic="${memory.currentTopic}"; '
        'Explained=[${memory.explainedConcepts.take(6).join(", ")}]; '
        'ClarificationsRequested=[${memory.clarificationPoints.take(3).join(" | ")}]'
        '${memory.suspectedKnowledgeGaps.isNotEmpty ? "; PotentialGaps(explore gently)=[${memory.suspectedKnowledgeGaps.take(3).join(", ")}]" : ""}',
      );
    }

    return buf.toString().trim();
  }

  /// Executes Professor Mode using [HybridRagEngine] (strictly scoped to
  /// [documentIds]), with graceful Offline Professor synthesis if unreachable
  /// or if [offlineOnly] is requested.
  Future<ProfessorResponseResult> askProfessor({
    required String query,
    required Set<String> documentIds,
    required ProfessorSessionConfig config,
    required ProfessorLearningMemory memory,
    ApprovedFreeModel? model,
    List<double>? queryVector,
    List<Map<String, String>> conversationHistory = const <Map<String, String>>[],
    bool isArabicUi = false,
    bool offlineOnly = false,
  }) async {
    final chosenModel = model ?? ApprovedFreeModelCatalog.defaultModel;
    if (!ApprovedFreeModelCatalog.isApproved(
      chosenModel.providerId,
      chosenModel.modelId,
    )) {
      throw StateError(
        'Model (${chosenModel.providerId}, ${chosenModel.modelId}) is not approved in FREE_ONLY_MODE.',
      );
    }
    final profile = await buildScopedProfile(documentIds);
    final instruction = buildSystemInstruction(
      config: config,
      profile: profile,
      memory: memory,
      query: query,
      isArabicUi: isArabicUi,
    );
    final boundedHistory = buildBoundedHistory(conversationHistory, memory);
    final topK = (config.explanationStyle ==
                ProfessorExplanationStyle.chapterReview ||
            config.explanationStyle ==
                ProfessorExplanationStyle.compareConcepts)
        ? 8
        : 6;

    GroundedRagResponse? response;
    var usedOffline = false;

    if (!offlineOnly) {
      try {
        if (!config.allowGeneralExplanatoryNotes && documentIds.isNotEmpty) {
          response = await _ragEngine.answerGrounded(
            query: query,
            model: chosenModel,
            documentIds: documentIds,
            queryVector: queryVector,
            conversationHistory: boundedHistory,
            taskInstruction: instruction,
            topK: topK,
          );
        } else {
          response = await _ragEngine.answerConversational(
            query: query,
            model: chosenModel,
            documentIds: documentIds,
            queryVector: queryVector,
            conversationHistory: boundedHistory,
            taskInstruction: instruction,
            topK: topK,
          );
        }
      } catch (_) {
        usedOffline = true;
      }
    } else {
      usedOffline = true;
    }

    if (response == null) {
      usedOffline = true;
      response = await _buildOfflineProfessorResponse(
        query: query,
        documentIds: documentIds,
        config: config,
        profile: profile,
        memory: memory,
        queryVector: queryVector,
        isArabicUi: isArabicUi,
        topK: topK,
      );
    }

    // Strict defense-in-depth source isolation filter on returned citations
    final filteredCitations = response.citations
        .where((c) => documentIds.contains(c.documentId))
        .toList();
    final safeResponse = GroundedRagResponse(
      answer: response.answer,
      citations: filteredCitations,
      abstained: response.abstained,
      retrievedChunks: response.retrievedChunks
          .where((c) => documentIds.contains(c.documentId))
          .toList(),
      abstentionReason: response.abstentionReason,
      providerId: response.providerId,
      modelId: response.modelId,
    );

    final updatedMemory = memory.updateFromTurn(
      userQuestion: query,
      assistantAnswer: safeResponse.answer,
      citedChunks: safeResponse.retrievedChunks,
      totalTurnsInConversation: conversationHistory.length + 2,
    );

    final followUps = _buildFollowUpPrompts(
      profile: profile,
      memory: updatedMemory,
      isArabicUi: isArabicUi || RegExp(r'[\u0600-\u06FF]').hasMatch(query),
    );

    return ProfessorResponseResult(
      response: safeResponse,
      profile: profile,
      updatedMemory: updatedMemory,
      usedOfflineFallback: usedOffline,
      followUpPrompts: followUps,
    );
  }

  Future<GroundedRagResponse> _buildOfflineProfessorResponse({
    required String query,
    required Set<String> documentIds,
    required ProfessorSessionConfig config,
    required ProfessorDocumentProfile profile,
    required ProfessorLearningMemory memory,
    required List<double>? queryVector,
    required bool isArabicUi,
    required int topK,
  }) async {
    final isAr = isArabicUi || RegExp(r'[\u0600-\u06FF]').hasMatch(query);

    if (documentIds.isEmpty) {
      return GroundedRagResponse(
        answer: isAr
            ? 'لا توجد مصادر مرتبطة بهذه الجلسة حاليًا. أرفق مستندًا أو الصق نصًا علميًا ليبدأ الأستاذ الأكاديمي الشرح الموثّق منه.'
            : 'No study sources are attached to this session yet. Attach a file or paste notes so Professor Mode can teach strictly from your material.',
        citations: const <RagCitation>[],
        abstained: true,
        retrievedChunks: const <RagRetrievedChunk>[],
        abstentionReason: 'NO_SCOPED_SOURCES',
      );
    }

    final chunks = await _ragEngine.retrieve(
      query: query,
      documentIds: documentIds,
      queryVector: queryVector,
      topK: topK,
    );

    if (chunks.isEmpty ||
        chunks.first.relevanceScore < _ragEngine.minAbstentionScore) {
      final warnExtra = profile.unextractedWarnings.isNotEmpty
          ? (isAr
              ? '\n\n⚠️ ملاحظة: توجد وحدات غير مستخرجة (${profile.unextractedWarnings.join("، ")}) لم تتم قراءة محتواها البصري/الصوتي.'
              : '\n\n⚠️ Note: Unextracted units exist (${profile.unextractedWarnings.join(", ")}) and their visual/audio content cannot be inferred.')
          : '';
      return GroundedRagResponse(
        answer: isAr
            ? 'لم أجد في المصادر المرتبطة بهذه الجلسة معلومات كافية تجيب بدقة عن سؤالك دون اختلاق.$warnExtra\n\nيرجى إضافة مصدر مناسب أو توضيح الجزء المراد من المادة.'
            : 'The attached sources in this session do not contain sufficient evidence to answer this question without fabrication.$warnExtra\n\nPlease attach a relevant source or narrow your question.',
        citations: const <RagCitation>[],
        abstained: true,
        retrievedChunks: const <RagRetrievedChunk>[],
        abstentionReason: 'INSUFFICIENT_SOURCE_EVIDENCE',
      );
    }

    final citations = chunks
        .map(
          (c) => RagCitation(
            documentId: c.documentId,
            chunkId: c.chunkId,
            documentTitle: c.documentTitle,
            sourceLocatorJson: c.sourceLocatorJson,
            sourceQuote: c.rawText.trim().length > 160
                ? '${c.rawText.trim().substring(0, 157)}...'
                : c.rawText.trim(),
            relevanceScore: c.relevanceScore,
          ),
        )
        .toList();

    final sentences = chunks
        .expand((c) => c.rawText.split(RegExp(r'(?<=[.!؟\n])\s+')))
        .map((s) => s.trim())
        .where((s) => s.length >= 12)
        .toList();

    final buf = StringBuffer()
      ..writeln(
        isAr
            ? '### 🎓 وضع الأستاذ الأكاديمي — ${config.teachingLevel.labelAr} • ${config.explanationStyle.labelAr}'
            : '### 🎓 Professor Mode — ${config.teachingLevel.labelEn} • ${config.explanationStyle.labelEn}',
      )
      ..writeln();

    buf.writeln(isAr ? '**[من مصادر الملف]**' : '**[From Your Sources]**');

    if (_isShortFactualQuery(query, config.explanationStyle)) {
      for (final s in sentences.take(3)) {
        buf.writeln('• $s');
      }
    } else if (config.explanationStyle ==
        ProfessorExplanationStyle.stepByStep) {
      final takeCount = config.teachingLevel == ProfessorTeachingLevel.beginner ? 4 : 6;
      for (var i = 0; i < sentences.take(takeCount).length; i++) {
        buf.writeln('${i + 1}. ${sentences[i]}');
      }
    } else if (config.explanationStyle ==
        ProfessorExplanationStyle.chapterReview) {
      if (profile.sectionOutline.isNotEmpty) {
        buf.writeln(isAr ? '#### هيكل الفصول والأقسام:' : '#### Section Outline:');
        for (final sec in profile.sectionOutline.take(6)) {
          buf.writeln('- $sec');
        }
        buf.writeln();
      }
      buf.writeln(isAr ? '#### أبرز النقاط الموثقة:' : '#### Grounded Key Points:');
      for (final s in sentences.take(6)) {
        buf.writeln('- $s');
      }
    } else if (config.explanationStyle ==
        ProfessorExplanationStyle.compareConcepts) {
      buf.writeln(
        isAr
            ? '#### نقاط المقارنة المستخلصة من المادة:'
            : '#### Source-Grounded Comparison Points:',
      );
      for (final s in sentences.take(5)) {
        buf.writeln('- $s');
      }
    } else {
      final firstDef = sentences.isNotEmpty ? sentences.first : chunks.first.rawText.trim();
      buf.writeln(
        isAr
            ? '**1. التعريف والفكرة الأساسية:** $firstDef'
            : '**1. Definition & Core Idea:** $firstDef',
      );
      if (sentences.length > 1) {
        buf.writeln(
          isAr ? '\n**2. التفاصيل والآلية من المصدر:**' : '\n**2. Mechanism & Source Details:**',
        );
        for (final s in sentences.skip(1).take(4)) {
          buf.writeln('- $s');
        }
      }
      if (profile.keyConcepts.isNotEmpty) {
        buf.writeln(
          isAr
              ? '\n**3. ارتباطها بمفاهيم المادة:** ${profile.keyConcepts.take(5).join(" • ")}'
              : '\n**3. Connections Across Material:** ${profile.keyConcepts.take(5).join(" • ")}',
        );
      }
      buf.writeln(
        isAr
            ? '\n**4. خلاصة تعليمية:** ركّز على المعطيات الموثقة أعلاه، ويمكنك طلب تبسيط أو مثال إضافي إذا احتجت توضيحًا أوسع.'
            : '\n**4. Takeaway:** Focus on the cited core statements above; use Simplify or More Example for targeted follow-ups.',
      );
    }

    if (config.allowGeneralExplanatoryNotes) {
      buf.writeln();
      buf.writeln(
        isAr
            ? '**[إضافة تفسيرية من المعرفة العامة — غير واردة كاقتباس من الملف]**\nتعمل البنية التحليلية الحالية محليًا دون بوابة السحابة، لذا اقتصرت هذه الإجابة بدقة على مقتطفات الملف الموثقة دون أي افتراضات خارجية.'
            : '**[General Explanatory Note — Not Quoted From File]**\nRunning in local offline grounded synthesis mode; response stays strictly bounded to verified source excerpts without external extrapolation.',
      );
    }

    if (profile.unextractedWarnings.isNotEmpty) {
      buf.writeln();
      buf.writeln(
        isAr
            ? '> ملاحظة الدقة: الوحدات التالية لم يُستخرج نصها ولا أدّعي قراءتها: ${profile.unextractedWarnings.join("، ")}'
            : '> Accuracy notice: The following unextracted units cannot be read or inferred: ${profile.unextractedWarnings.join(", ")}',
      );
    }

    return GroundedRagResponse(
      answer: buf.toString().trim(),
      citations: citations,
      abstained: false,
      retrievedChunks: chunks,
      providerId: 'offline_professor_nlp',
      modelId: 'classical_hybrid_rag',
    );
  }

  List<String> _buildFollowUpPrompts({
    required ProfessorDocumentProfile profile,
    required ProfessorLearningMemory memory,
    required bool isArabicUi,
  }) {
    final topic = memory.currentTopic.isNotEmpty
        ? memory.currentTopic
        : (profile.keyConcepts.isNotEmpty ? profile.keyConcepts.first : '');
    return <String>[
      ProfessorQuickAction.explainMore.buildFollowUpPrompt(topic, isArabicUi),
      ProfessorQuickAction.simplify.buildFollowUpPrompt(topic, isArabicUi),
      ProfessorQuickAction.moreExample.buildFollowUpPrompt(topic, isArabicUi),
      if (profile.keyConcepts.length >= 2)
        isArabicUi
            ? 'قارن بين "${profile.keyConcepts[0]}" و"${profile.keyConcepts[1]}"'
            : 'Compare "${profile.keyConcepts[0]}" and "${profile.keyConcepts[1]}"',
    ];
  }

  static bool _isShortFactualQuery(
    String query,
    ProfessorExplanationStyle style,
  ) {
    if (style == ProfessorExplanationStyle.detailed ||
        style == ProfessorExplanationStyle.academic ||
        style == ProfessorExplanationStyle.chapterReview ||
        style == ProfessorExplanationStyle.stepByStep) {
      return false;
    }
    final words = query.trim().split(RegExp(r'\s+'));
    return words.length <= 7;
  }
}
