import 'dart:convert';

import '../../nlp/domain/similarity_and_rules.dart';
import '../../rag/data/hybrid_rag_engine.dart';

/// Four pedagogical depth levels configurable live during any Professor Mode session.
enum ProfessorTeachingLevel {
  beginner('beginner', 'مبتدئ (تأسيسي)', 'Beginner'),
  intermediate('intermediate', 'متوسط (تفصيلي)', 'Intermediate'),
  advanced('advanced', 'متقدم (تقني عميق)', 'Advanced'),
  academic('academic', 'أكاديمي (تحليل ونقد)', 'Academic');

  const ProfessorTeachingLevel(this.wireName, this.labelAr, this.labelEn);
  final String wireName;
  final String labelAr;
  final String labelEn;

  String localizedLabel(bool isAr) => isAr ? labelAr : labelEn;

  String rubricInstruction() {
    switch (this) {
      case ProfessorTeachingLevel.beginner:
        return 'LEVEL=Beginner: Build intuition from first principles, avoid unnecessary jargon, define every basic term clearly, and use concrete everyday analogies.';
      case ProfessorTeachingLevel.intermediate:
        return 'LEVEL=Intermediate: Balance intuitive clarity with accurate technical details, core mechanisms, practical workflows, and clear connections between subtopics.';
      case ProfessorTeachingLevel.advanced:
        return 'LEVEL=Advanced: Provide deep technical/scientific rigor, edge cases, complexity/trade-offs, formal mechanisms, equations or algorithms where present in sources.';
      case ProfessorTeachingLevel.academic:
        return 'LEVEL=Academic: Teach at university/research seminar caliber—formal definitions, critical analysis, theoretical comparisons, methodological caveats, and justified conclusions grounded in citations.';
    }
  }

  static ProfessorTeachingLevel parse(String? raw) {
    return ProfessorTeachingLevel.values.firstWhere(
      (e) => e.wireName == raw,
      orElse: () => ProfessorTeachingLevel.intermediate,
    );
  }
}

/// Nine academic explanation modalities available inside Professor Mode.
enum ProfessorExplanationStyle {
  simplified('simplified', 'شرح مبسط', 'Simplified'),
  detailed('detailed', 'شرح تفصيلي', 'Detailed'),
  academic('academic', 'شرح أكاديمي', 'Academic'),
  stepByStep('step_by_step', 'خطوة بخطوة', 'Step-by-Step'),
  practicalExamples('practical_examples', 'أمثلة تطبيقية', 'Applied Examples'),
  compareConcepts('compare_concepts', 'مقارنة مفاهيم', 'Compare Concepts'),
  formulaAlgorithmAnalysis(
    'formula_algorithm_analysis',
    'تحليل معادلة/خوارزمية',
    'Formula / Algorithm',
  ),
  chapterReview('chapter_review', 'مراجعة فصل كامل', 'Chapter Review'),
  scientificTerms('scientific_terms', 'شرح المصطلحات العلمية', 'Scientific Terms');

  const ProfessorExplanationStyle(this.wireName, this.labelAr, this.labelEn);
  final String wireName;
  final String labelAr;
  final String labelEn;

  String localizedLabel(bool isAr) => isAr ? labelAr : labelEn;

  String styleInstruction() {
    switch (this) {
      case ProfessorExplanationStyle.simplified:
        return 'STYLE=Simplified: Distill the core idea into clear, memorable plain steps while keeping scientific accuracy.';
      case ProfessorExplanationStyle.detailed:
        return 'STYLE=Detailed: Teach thoroughly; for conceptual questions cover scientific definition, intuition, mechanism, importance, applied example, links to related concepts, common misconceptions, and takeaway. Keep concise for narrow factual questions.';
      case ProfessorExplanationStyle.academic:
        return 'STYLE=Academic: Use formal scholarly structure, precise terminology, critical synthesis, and explicit evidence attribution.';
      case ProfessorExplanationStyle.stepByStep:
        return 'STYLE=Step-by-Step: Walk sequentially from foundational prerequisites to each reasoning step so the learner builds a progression path.';
      case ProfessorExplanationStyle.practicalExamples:
        return 'STYLE=Applied Examples: Anchor the theory with concrete real-world / domain-relevant examples grounded in the uploaded material.';
      case ProfessorExplanationStyle.compareConcepts:
        return 'STYLE=Compare Concepts: Structure similarities, key differences (table or bullets when helpful), and when each concept applies.';
      case ProfessorExplanationStyle.formulaAlgorithmAnalysis:
        return 'STYLE=Formula/Algorithm Analysis: Break down variables, preconditions, step-by-step execution or derivation, complexity/constraints strictly using formulas/steps from the sources.';
      case ProfessorExplanationStyle.chapterReview:
        return 'STYLE=Chapter Review: Synthesize chapter structure, major sections, core theorems/concepts, key terms, and review synthesis based strictly on retrieved outline and chunks.';
      case ProfessorExplanationStyle.scientificTerms:
        return 'STYLE=Scientific Terms: Present exact source-grounded definitions, operational meaning, domain role, and subtle distinctions between terms.';
    }
  }

  static ProfessorExplanationStyle parse(String? raw) {
    return ProfessorExplanationStyle.values.firstWhere(
      (e) => e.wireName == raw,
      orElse: () => ProfessorExplanationStyle.detailed,
    );
  }
}

/// Interactive follow-up pedagogy actions rendered below assistant messages.
enum ProfessorQuickAction {
  explainMore('explain_more', 'تفصيل أكبر', 'Explain More'),
  simplify('simplify', 'تبسيط الشرح', 'Simplify'),
  moreExample('more_example', 'مثال إضافي', 'More Example'),
  compare('compare', 'مقارنة', 'Compare'),
  stepByStep('step_by_step', 'خطوة بخطوة', 'Step-by-Step');

  const ProfessorQuickAction(this.wireName, this.labelAr, this.labelEn);
  final String wireName;
  final String labelAr;
  final String labelEn;

  String localizedLabel(bool isAr) => isAr ? labelAr : labelEn;

  String buildFollowUpPrompt(String topicHint, bool isAr) {
    final cleanTopic = topicHint.trim().isEmpty
        ? (isAr ? 'هذا المفهوم' : 'this concept')
        : topicHint.trim();
    switch (this) {
      case ProfessorQuickAction.explainMore:
        return isAr
            ? 'اشرح "$cleanTopic" بتفصيل علمي أكبر مع توضيح الآلية والأخطاء الشائعة من المصادر.'
            : 'Explain "$cleanTopic" in deeper detail, including mechanisms and common misconceptions from the sources.';
      case ProfessorQuickAction.simplify:
        return isAr
            ? 'بسّط لي "$cleanTopic" بلغة واضحة ومباشرة دون تعقيد.'
            : 'Simplify "$cleanTopic" in clearer, easy-to-grasp language.';
      case ProfessorQuickAction.moreExample:
        return isAr
            ? 'أعطني مثالًا تطبيقيًا إضافيًا يوضح "$cleanTopic" بناءً على المادة.'
            : 'Give me another applied example illustrating "$cleanTopic" based on the material.';
      case ProfessorQuickAction.compare:
        return isAr
            ? 'قارن "$cleanTopic" بالمفاهيم المرتبطة به في المادة من حيث الفروق والاستخدام.'
            : 'Compare "$cleanTopic" with closely related concepts in the material (differences & when each applies).';
      case ProfessorQuickAction.stepByStep:
        return isAr
            ? 'تابع شرح "$cleanTopic" خطوة بخطوة من الأساس إلى المتقدم.'
            : 'Walk through "$cleanTopic" step by step from fundamentals to advanced aspects.';
    }
  }
}

/// Per-conversation / per-session persisted Professor Mode configuration.
class ProfessorSessionConfig {
  const ProfessorSessionConfig({
    this.enabled = false,
    this.teachingLevel = ProfessorTeachingLevel.intermediate,
    this.explanationStyle = ProfessorExplanationStyle.detailed,
    this.allowGeneralExplanatoryNotes = true,
  });

  final bool enabled;
  final ProfessorTeachingLevel teachingLevel;
  final ProfessorExplanationStyle explanationStyle;
  final bool allowGeneralExplanatoryNotes;

  ProfessorSessionConfig copyWith({
    bool? enabled,
    ProfessorTeachingLevel? teachingLevel,
    ProfessorExplanationStyle? explanationStyle,
    bool? allowGeneralExplanatoryNotes,
  }) {
    return ProfessorSessionConfig(
      enabled: enabled ?? this.enabled,
      teachingLevel: teachingLevel ?? this.teachingLevel,
      explanationStyle: explanationStyle ?? this.explanationStyle,
      allowGeneralExplanatoryNotes:
          allowGeneralExplanatoryNotes ?? this.allowGeneralExplanatoryNotes,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'enabled': enabled,
        'teaching_level': teachingLevel.wireName,
        'explanation_style': explanationStyle.wireName,
        'allow_general_explanatory_notes': allowGeneralExplanatoryNotes,
      };

  String toJsonString() => jsonEncode(toJson());

  static ProfessorSessionConfig fromJsonString(String? raw) {
    if (raw == null || raw.trim().isEmpty || raw.trim() == '{}') {
      return const ProfessorSessionConfig();
    }
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return ProfessorSessionConfig(
        enabled: map['enabled'] == true,
        teachingLevel:
            ProfessorTeachingLevel.parse(map['teaching_level'] as String?),
        explanationStyle: ProfessorExplanationStyle.parse(
          map['explanation_style'] as String?,
        ),
        allowGeneralExplanatoryNotes:
            map['allow_general_explanatory_notes'] != false,
      );
    } catch (_) {
      return const ProfessorSessionConfig();
    }
  }
}

/// Strictly bounded, conversation-isolated pedagogical memory persisted cleanly
/// on `chat_conversations.learning_memory_json`.
class ProfessorLearningMemory {
  const ProfessorLearningMemory({
    this.currentTopic = '',
    this.explainedConcepts = const <String>[],
    this.clarificationPoints = const <String>[],
    this.recentQuestions = const <String>[],
    this.suspectedKnowledgeGaps = const <String>[],
    this.rollingSummary = '',
    this.updatedAt = 0,
  });

  static const int maxExplainedConcepts = 12;
  static const int maxClarificationPoints = 8;
  static const int maxRecentQuestions = 6;
  static const int maxGaps = 5;
  static const int maxSummaryChars = 600;

  final String currentTopic;
  final List<String> explainedConcepts;
  final List<String> clarificationPoints;
  final List<String> recentQuestions;
  final List<String> suspectedKnowledgeGaps;
  final String rollingSummary;
  final int updatedAt;

  bool get isEmpty =>
      currentTopic.isEmpty &&
      explainedConcepts.isEmpty &&
      clarificationPoints.isEmpty &&
      recentQuestions.isEmpty &&
      rollingSummary.isEmpty;

  ProfessorLearningMemory updateFromTurn({
    required String userQuestion,
    required String assistantAnswer,
    required List<RagRetrievedChunk> citedChunks,
    required int totalTurnsInConversation,
    int? nowMs,
  }) {
    const nlp = ClassicalNlpProcessor();
    final cleanQ = userQuestion.replaceAll(RegExp(r'\s+'), ' ').trim();
    final lowerQ = cleanQ.toLowerCase();

    // Update bounded recent questions FIFO
    final nextQuestions = <String>[
      ...recentQuestions,
      if (cleanQ.isNotEmpty)
        (cleanQ.length > 120 ? '${cleanQ.substring(0, 117)}...' : cleanQ),
    ];
    while (nextQuestions.length > maxRecentQuestions) {
      nextQuestions.removeAt(0);
    }

    // Extract concepts cleanly from question & cited material
    final conceptText = '$cleanQ\n${citedChunks.take(2).map((c) => c.rawText).join('\n')}';
    final extracted = nlp.rake
        .extractKeyphrases(conceptText, limit: 4)
        .map((k) => k.phrase.trim())
        .where((p) => p.length >= 3 && p.length <= 48)
        .toList();

    final nextConcepts = List<String>.from(explainedConcepts);
    for (final c in extracted) {
      if (!nextConcepts.any((e) => e.toLowerCase() == c.toLowerCase())) {
        nextConcepts.add(c);
      }
    }
    while (nextConcepts.length > maxExplainedConcepts) {
      nextConcepts.removeAt(0);
    }

    final nextTopic = extracted.isNotEmpty
        ? extracted.first
        : (cleanQ.length > 64 ? cleanQ.substring(0, 64) : cleanQ);

    // Track explicit clarification requests or confusion signals carefully
    final asksClarification = lowerQ.contains('clarify') ||
        lowerQ.contains('simplify') ||
        lowerQ.contains('confused') ||
        lowerQ.contains('did not understand') ||
        lowerQ.contains('example') ||
        lowerQ.contains('why') ||
        cleanQ.contains('بسط') ||
        cleanQ.contains('وضح') ||
        cleanQ.contains('لم أفهم') ||
        cleanQ.contains('ما فهمت') ||
        cleanQ.contains('مثال') ||
        cleanQ.contains('ليش') ||
        cleanQ.contains('لماذا');

    final nextClarifications = List<String>.from(clarificationPoints);
    if (asksClarification && cleanQ.isNotEmpty) {
      final point =
          cleanQ.length > 90 ? '${cleanQ.substring(0, 87)}...' : cleanQ;
      if (!nextClarifications.contains(point)) {
        nextClarifications.add(point);
      }
      while (nextClarifications.length > maxClarificationPoints) {
        nextClarifications.removeAt(0);
      }
    }

    // Heuristic exploratory gap notes (never claiming deterministic knowledge testing)
    final nextGaps = List<String>.from(suspectedKnowledgeGaps);
    if (asksClarification && nextTopic.isNotEmpty) {
      final gapLabel = nextTopic;
      if (!nextGaps.contains(gapLabel)) {
        nextGaps.add(gapLabel);
      }
      while (nextGaps.length > maxGaps) {
        nextGaps.removeAt(0);
      }
    }

    // Compact rolling summary when conversation history exceeds context window (>8 messages)
    var nextSummary = rollingSummary;
    if (totalTurnsInConversation > 8 || assistantAnswer.isNotEmpty) {
      final snippet = assistantAnswer
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      final shortAns = snippet.length > 140
          ? '${snippet.substring(0, 137)}...'
          : snippet;
      final candidate = [
        if (nextConcepts.isNotEmpty) 'Topics: ${nextConcepts.take(5).join(", ")}',
        if (shortAns.isNotEmpty) 'Latest focus: $shortAns',
      ].join(' | ');
      nextSummary = candidate.length > maxSummaryChars
          ? candidate.substring(0, maxSummaryChars)
          : candidate;
    }

    return ProfessorLearningMemory(
      currentTopic: nextTopic.length > 120 ? nextTopic.substring(0, 120) : nextTopic,
      explainedConcepts: nextConcepts,
      clarificationPoints: nextClarifications,
      recentQuestions: nextQuestions,
      suspectedKnowledgeGaps: nextGaps,
      rollingSummary: nextSummary,
      updatedAt: nowMs ?? DateTime.now().toUtc().millisecondsSinceEpoch,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'current_topic': currentTopic,
        'explained_concepts': explainedConcepts,
        'clarification_points': clarificationPoints,
        'recent_questions': recentQuestions,
        'suspected_knowledge_gaps': suspectedKnowledgeGaps,
        'rolling_summary': rollingSummary,
        'updated_at': updatedAt,
      };

  String toJsonString() => jsonEncode(toJson());

  static ProfessorLearningMemory fromJsonString(String? raw) {
    if (raw == null || raw.trim().isEmpty || raw.trim() == '{}') {
      return const ProfessorLearningMemory();
    }
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      List<String> strList(String key) {
        final rawList = map[key];
        if (rawList is! List) return const <String>[];
        return rawList.map((e) => e.toString()).toList();
      }

      return ProfessorLearningMemory(
        currentTopic: (map['current_topic'] as String?) ?? '',
        explainedConcepts: strList('explained_concepts'),
        clarificationPoints: strList('clarification_points'),
        recentQuestions: strList('recent_questions'),
        suspectedKnowledgeGaps: strList('suspected_knowledge_gaps'),
        rollingSummary: (map['rolling_summary'] as String?) ?? '',
        updatedAt: (map['updated_at'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return const ProfessorLearningMemory();
    }
  }
}

/// Scoped academic subject profile synthesized strictly from the active
/// conversation's/session's attached documents ONLY.
class ProfessorDocumentProfile {
  const ProfessorDocumentProfile({
    required this.documentIds,
    required this.documentTitles,
    required this.modalities,
    required this.detectedDomain,
    required this.sectionOutline,
    required this.keyConcepts,
    required this.technicalHints,
    required this.unextractedWarnings,
    required this.totalChunks,
  });

  const ProfessorDocumentProfile.empty()
      : documentIds = const <String>[],
        documentTitles = const <String>[],
        modalities = const <String>[],
        detectedDomain = '',
        sectionOutline = const <String>[],
        keyConcepts = const <String>[],
        technicalHints = const <String>[],
        unextractedWarnings = const <String>[],
        totalChunks = 0;

  final List<String> documentIds;
  final List<String> documentTitles;
  final List<String> modalities;
  final String detectedDomain;
  final List<String> sectionOutline;
  final List<String> keyConcepts;
  final List<String> technicalHints;
  final List<String> unextractedWarnings;
  final int totalChunks;
}

/// Formats verified source locators strictly from existing metadata in
/// `document_chunks.source_locator_json` without inventing page/section labels.
class ProfessorSourceFormatter {
  const ProfessorSourceFormatter._();

  static String formatCitationLine(RagCitation citation, bool isAr) {
    final loc = formatLocatorJson(citation.sourceLocatorJson, isAr);
    // Use Unicode BiDi First-Strong Isolate (\u2068..\u2069) on mixed filenames & quotes
    final safeTitle = '\u2068${citation.documentTitle.trim()}\u2069';
    final locPart = loc.isEmpty ? '' : ' [\u2068$loc\u2069]';
    final cleanQuote = citation.sourceQuote.replaceAll(RegExp(r'\s+'), ' ').trim();
    return '$safeTitle$locPart: "\u2068$cleanQuote\u2069"';
  }

  static String formatLocatorJson(String rawJson, bool isAr) {
    if (rawJson.trim().isEmpty || rawJson.trim() == '{}') return '';
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map) return '';
      return formatLocatorMap(decoded.cast<String, Object?>(), isAr);
    } catch (_) {
      return '';
    }
  }

  static String formatLocatorMap(Map<String, Object?> loc, bool isAr) {
    if (loc.isEmpty) return '';
    final parts = <String>[];
    final heading = (loc['heading'] ?? loc['section'] ?? loc['chapter'])
        ?.toString()
        .trim();
    if (heading != null && heading.isNotEmpty) {
      parts.add(isAr ? 'القسم: $heading' : 'Section: $heading');
    }
    if (loc['page'] != null) {
      parts.add(isAr ? 'ص ${loc['page']}' : 'p. ${loc['page']}');
    }
    if (loc['slide'] != null) {
      parts.add(isAr ? 'شريحة ${loc['slide']}' : 'Slide ${loc['slide']}');
    }
    if (loc['sheet'] != null) {
      parts.add(isAr ? 'ورقة ${loc['sheet']}' : 'Sheet ${loc['sheet']}');
    }
    if (loc['row'] != null) {
      parts.add(isAr ? 'صف ${loc['row']}' : 'Row ${loc['row']}');
    }
    if (loc['image_index'] != null) {
      parts.add(
        isAr ? 'صورة #${loc['image_index']}' : 'Image #${loc['image_index']}',
      );
    }
    final startMs = (loc['startMs'] ?? loc['start_ms']) as num?;
    final endMs = (loc['endMs'] ?? loc['end_ms']) as num?;
    if (startMs != null && endMs != null) {
      parts.add('${_fmtMs(startMs.toInt())}–${_fmtMs(endMs.toInt())}');
    }
    return parts.join(' • ');
  }

  static String _fmtMs(int ms) {
    final totalSec = (ms / 1000).floor();
    final m = (totalSec ~/ 60).toString().padLeft(2, '0');
    final s = (totalSec % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}
