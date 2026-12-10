import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../../ai_gateway/data/secure_ai_gateway_client.dart';
import '../../ai_generator/domain/ai_flashcard_models.dart';
import '../../extraction/data/extraction_quality_evaluator.dart';
import '../../nlp/domain/text_preprocessor.dart';
import '../../nlp/domain/tokenizer.dart';
import '../domain/quiz_models.dart';
import '../domain/quiz_question_fingerprint.dart';

class _FactUnit {
  const _FactUnit({
    required this.sourceItemId,
    required this.sourceKind,
    required this.sourceTitle,
    required this.topic,
    required this.concept,
    required this.answer,
    required this.statement,
    required this.isArabic,
    required this.orderWeight,
    this.sourceDocumentId,
    this.sourceChunkId,
    this.sourceLocatorJson,
  });

  final String sourceItemId;
  final String sourceKind; // 'doc' | 'card'
  final String sourceTitle;
  final String topic;
  final String concept;
  final String answer;
  final String statement;
  final bool isArabic;
  final int orderWeight;
  final String? sourceDocumentId;
  final String? sourceChunkId;
  final String? sourceLocatorJson;
}

class GeneratedQuizBundle {
  const GeneratedQuizBundle({
    required this.title,
    required this.questions,
    required this.sourceIds,
    required this.reusedCount,
    required this.usedAi,
    this.limitedMaterialNotice,
  });

  final String title;
  final List<QuizQuestionItem> questions;
  final List<String> sourceIds;
  final int reusedCount;
  final bool usedAi;
  final String? limitedMaterialNotice;
}

/// Varied, Deduplicating, Difficulty-Calibrated Interactive Quiz Generator.
///
/// Works 100% offline over SQLite `document_chunks` or `flashcards`, and
/// optionally generates additional grounded questions via `SecureAiGatewayClient`
/// in `FREE_ONLY_MODE` with explicit privacy consent.
/// NEVER writes generated questions to `flashcards` and NEVER alters `FSRS-5`.
class QuizGenerationService {
  QuizGenerationService(
    this._db, {
    SecureAiGatewayClient? gatewayClient,
    QuizQuestionFingerprint? fingerprinter,
    BilingualTokenizer? tokenizer,
    TextPreprocessor? preprocessor,
    math.Random? random,
    Uuid? uuid,
  })  : _gateway = gatewayClient,
        _fingerprinter = fingerprinter ?? const QuizQuestionFingerprint(),
        _tokenizer = tokenizer ?? const BilingualTokenizer(),
        _preprocessor = preprocessor ?? const TextPreprocessor(),
        _random = random ?? math.Random(),
        _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final SecureAiGatewayClient? _gateway;
  final QuizQuestionFingerprint _fingerprinter;
  final BilingualTokenizer _tokenizer;
  final TextPreprocessor _preprocessor;
  final math.Random _random;
  final Uuid _uuid;

  Future<GeneratedQuizBundle> generateBundle(
    QuizSetupConfig config, {
    bool isArabicUi = false,
  }) async {
    final targetCount = config.questionCount.clamp(1, 30);
    final requestedTypes = config.effectiveTypes;
    if (requestedTypes.isEmpty) {
      throw ArgumentError('At least one question type must be selected.');
    }

    final pool = await _loadFactPool(config);
    if (pool.isEmpty) {
      throw StateError(
        isArabicUi
            ? 'لا توجد مادة علمية مستخرجة في المصادر المحددة.'
            : 'Selected sources contain no extracted study content.',
      );
    }

    final sourceTitle = pool.map((e) => e.sourceTitle).toSet().length == 1
        ? pool.first.sourceTitle
        : (config.sourceKind == QuizSourceKind.flashcards
            ? (isArabicUi ? 'بطاقات المراجعة' : 'Flashcards')
            : (isArabicUi ? 'مصادر متعددة' : 'Multi-Source Quiz'));

    final sourceIds = config.sourceKind == QuizSourceKind.flashcards
        ? (config.deckId != null ? <String>[config.deckId!] : const <String>['all_flashcards'])
        : pool
            .map((e) => e.sourceDocumentId)
            .whereType<String>()
            .toSet()
            .toList();

    // Load historical exposure map for deduplication & unseen-first prioritization.
    final exposureRows = await _db.select(_db.quizQuestionExposures).get();
    final exposureByFp = <String, QuizQuestionExposure>{
      for (final row in exposureRows) row.contentFingerprint: row,
    };

    // Build all valid candidate questions strictly restricted to `requestedTypes`.
    final candidatesByType = <QuizQuestionType, List<QuizQuestionItem>>{
      for (final t in requestedTypes) t: <QuizQuestionItem>[],
    };
    final insufficientTypeNotes = <String>[];

    // Optional Grounded AI generation when enabled, consented, and documents exist.
    var usedAi = false;
    if (config.useAiGeneration &&
        _gateway != null &&
        config.sourceKind == QuizSourceKind.documents) {
      final aiCandidates = await _tryGenerateAiCandidates(
        config: config,
        pool: pool,
        requestedTypes: requestedTypes,
        targetCount: targetCount,
      );
      if (aiCandidates.isNotEmpty) {
        usedAi = true;
        for (final item in aiCandidates) {
          if (candidatesByType.containsKey(item.questionType)) {
            candidatesByType[item.questionType]!.add(item);
          }
        }
      }
    }

    // Build deterministic offline candidates across multiple phrasing & pair variants.
    final diffCycle = _difficultySequence(config.difficultyMode, targetCount);
    for (final qType in requestedTypes) {
      final built = _buildOfflineCandidatesForType(
        qType: qType,
        pool: pool,
        difficultyMode: config.difficultyMode,
        diffCycle: diffCycle,
        exposureByFp: exposureByFp,
      );
      candidatesByType[qType]!.addAll(built);
    }

    // Balanced round-robin selection prioritizing:
    // 1. Unseen content fingerprints (exposureByFp[fp] == null)
    // 2. If limited, least-recently-seen / lowest seenCount (when excludeRecentlyUsed allows fallback)
    // 3. Zero duplicate questions (unique contentFingerprint & canonicalKey) within a single quiz!
    final selected = <QuizQuestionItem>[];
    final usedFingerprintsInQuiz = <String>{};
    final usedCanonicalStemsInQuiz = <String>{};
    var reusedCount = 0;

    // Pre-sort each type bucket: unseen first (shuffled for variety), then oldest seenAt ASC.
    for (final qType in requestedTypes) {
      final list = candidatesByType[qType]!;
      list.sort((a, b) {
        final expA = exposureByFp[a.contentFingerprint];
        final expB = exposureByFp[b.contentFingerprint];
        final seenA = expA != null;
        final seenB = expB != null;
        if (seenA != seenB) return seenA ? 1 : -1;
        if (expA != null && expB != null) {
          final byTime = expA.lastSeenAt.compareTo(expB.lastSeenAt);
          if (byTime != 0) return byTime;
          final byCount = expA.seenCount.compareTo(expB.seenCount);
          if (byCount != 0) return byCount;
        }
        return _random.nextInt(3) - 1;
      });
    }

    // Also randomize exact starting type rotation across consecutive quizzes
    final rotatedTypes = List<QuizQuestionType>.from(requestedTypes);
    if (rotatedTypes.length > 1) {
      final shift = _random.nextInt(rotatedTypes.length);
      for (var s = 0; s < shift; s++) {
        rotatedTypes.add(rotatedTypes.removeAt(0));
      }
    }

    final typeQuotaCount = <QuizQuestionType, int>{
      for (final t in rotatedTypes) t: 0,
    };

    bool tryPickForType(QuizQuestionType t, {required bool allowSeen}) {
      final list = candidatesByType[t] ?? const <QuizQuestionItem>[];
      for (final cand in list) {
        if (usedFingerprintsInQuiz.contains(cand.contentFingerprint)) continue;
        final baseStem = _baseStemKey(cand.canonicalKey);
        // Prevent picking multiple variants of the exact same source item unless
        // single-type small pool genuinely needs distinct questions or exhaustion occurs.
        if (usedCanonicalStemsInQuiz.contains(baseStem) &&
            rotatedTypes.length > 1) {
          continue;
        }
        final isSeen = exposureByFp.containsKey(cand.contentFingerprint);
        if (isSeen && !allowSeen) continue;

        final withFreshOrder = _withVariedPresentation(cand, selected.length);
        selected.add(withFreshOrder);
        usedFingerprintsInQuiz.add(cand.contentFingerprint);
        usedCanonicalStemsInQuiz.add(baseStem);
        typeQuotaCount[t] = (typeQuotaCount[t] ?? 0) + 1;
        if (isSeen) reusedCount += 1;
        return true;
      }
      return false;
    }

    // Pass 1: Unseen balanced round-robin across requested types.
    var safety = 0;
    while (selected.length < targetCount && safety < targetCount * 4) {
      safety++;
      var added = false;
      for (final t in rotatedTypes) {
        if (selected.length >= targetCount) break;
        if (tryPickForType(t, allowSeen: false)) {
          added = true;
        }
      }
      if (!added) break;
    }

    // Pass 2 (only if unseen pool was exhausted): allow distinct canonical stem unseen or least-recent reuse.
    if (selected.length < targetCount) {
      var pass2Added = true;
      while (selected.length < targetCount && pass2Added) {
        pass2Added = false;
        for (final t in rotatedTypes) {
          if (selected.length >= targetCount) break;
          // First try any remaining unseen question ignoring baseStem constraint
          final list = candidatesByType[t] ?? const <QuizQuestionItem>[];
          QuizQuestionItem? pick;
          for (final cand in list) {
            if (usedFingerprintsInQuiz.contains(cand.contentFingerprint)) continue;
            if (!exposureByFp.containsKey(cand.contentFingerprint)) {
              pick = cand;
              break;
            }
          }
          // Otherwise reuse least-recently-seen question if needed
          if (pick == null) {
            for (final cand in list) {
              if (usedFingerprintsInQuiz.contains(cand.contentFingerprint)) continue;
              pick = cand;
              break;
            }
          }
          if (pick != null) {
            final isSeen = exposureByFp.containsKey(pick.contentFingerprint);
            selected.add(_withVariedPresentation(pick, selected.length));
            usedFingerprintsInQuiz.add(pick.contentFingerprint);
            typeQuotaCount[t] = (typeQuotaCount[t] ?? 0) + 1;
            if (isSeen) reusedCount += 1;
            pass2Added = true;
          }
        }
      }
    }

    // Re-shuffle final question sequence & assign contiguous orderIndex.
    final orderedQuestions = List<QuizQuestionItem>.from(selected)..shuffle(_random);
    final finalizedQuestions = <QuizQuestionItem>[
      for (var i = 0; i < orderedQuestions.length; i++)
        orderedQuestions[i].copyWith(orderIndex: i),
    ];

    // Check shortages per requested type without ever substituting unselected types!
    for (final t in requestedTypes) {
      if ((candidatesByType[t]?.isEmpty ?? true)) {
        insufficientTypeNotes.add(t.localizedLabel(isArabicUi));
      }
    }

    String? limitedNotice;
    if (insufficientTypeNotes.isNotEmpty ||
        finalizedQuestions.length < targetCount ||
        reusedCount > 0) {
      final parts = <String>[];
      if (insufficientTypeNotes.isNotEmpty) {
        parts.add(
          isArabicUi
              ? 'الأنواع التالية تحتاج محتوى أكبر في المصدر: ${insufficientTypeNotes.join("، ")} (لم يتم استبدالها بأنواع غير مختارة).'
              : 'Insufficient source items for requested type(s): ${insufficientTypeNotes.join(", ")} (no unselected types substituted).',
        );
      }
      if (finalizedQuestions.length < targetCount) {
        parts.add(
          isArabicUi
              ? 'تم توليد ${finalizedQuestions.length} من أصل $targetCount أسئلة متاحة في المصدر دون تكرار داخل الاختبار.'
              : 'Generated ${finalizedQuestions.length} of $targetCount unique questions available from the limited source material.',
        );
      }
      if (reusedCount > 0) {
        parts.add(
          isArabicUi
              ? 'تمت إعادة استخدام $reusedCount سؤالًا بصياغة/ترتيب خيارات محدث بسبب محدودية المادة.'
              : 'Reused $reusedCount question(s) with refreshed phrasing/option order because unique source items were exhausted.',
        );
      }
      limitedNotice = parts.join(' ');
    }

    if (finalizedQuestions.isEmpty) {
      throw StateError(
        limitedNotice ??
            (isArabicUi
                ? 'تعذر توليد أسئلة بالأنواع المختارة من هذا المصدر المحدود.'
                : 'Unable to generate questions of the selected type(s) from this limited source.'),
      );
    }

    return GeneratedQuizBundle(
      title: '$sourceTitle — ${config.selectionMode.localizedLabel(isArabicUi)}',
      questions: finalizedQuestions,
      sourceIds: sourceIds,
      reusedCount: reusedCount,
      usedAi: usedAi,
      limitedMaterialNotice: limitedNotice,
    );
  }

  Future<List<_FactUnit>> _loadFactPool(QuizSetupConfig config) async {
    final pool = <_FactUnit>[];
    if (config.sourceKind == QuizSourceKind.flashcards) {
      final decks = await (_db.select(_db.decks)
            ..where((d) => d.deletedAt.isNull()))
          .get();
      final deckNameById = <String, String>{for (final d in decks) d.id: d.name};

      final cardsQuery = _db.select(_db.flashcards)
        ..where((c) {
          final active = c.deletedAt.isNull();
          if (config.deckId != null && config.deckId!.isNotEmpty) {
            return active & c.deckId.equals(config.deckId!);
          }
          return active;
        })
        ..orderBy([(c) => OrderingTerm.asc(c.createdAt)]);

      final cards = await cardsQuery.get();
      for (var i = 0; i < cards.length; i++) {
        final c = cards[i];
        final q = c.question.trim();
        final a = c.answer.trim();
        if (q.isEmpty || a.isEmpty) continue;
        final isAr = RegExp(r'[\u0600-\u06FF]').hasMatch('$q $a');
        final topic = (c.deckId != null ? deckNameById[c.deckId!] : null) ??
            (isAr ? 'البطاقات التعليمية' : 'Flashcards');
        pool.add(
          _FactUnit(
            sourceItemId: c.id,
            sourceKind: 'card',
            sourceTitle: topic,
            topic: topic,
            concept: q,
            answer: a,
            statement: '$q: $a',
            isArabic: isAr,
            orderWeight: i,
          ),
        );
      }
      return pool;
    }

    // Documents source kind
    final docs = await (_db.select(_db.documents)
          ..where((d) {
            final active = d.deletedAt.isNull();
            if (config.documentIds.isNotEmpty) {
              return active & d.id.isIn(config.documentIds);
            }
            return active;
          })
          ..orderBy([(d) => OrderingTerm.desc(d.updatedAt)]))
        .get();

    for (final doc in docs) {
      final sections = await (_db.select(_db.documentSections)
            ..where((s) => s.documentId.equals(doc.id)))
          .get();
      final sectionHeadingById = <String, String>{
        for (final s in sections) s.id: s.heading,
      };
      final chunks = await (_db.select(_db.documentChunks)
            ..where((c) => c.documentId.equals(doc.id))
            ..orderBy([(c) => OrderingTerm.asc(c.chunkIndex)]))
          .get();

      for (final ch in chunks) {
        if (ch.extractionConfidence < 0.45) continue;
        final text = ch.rawText.trim();
        if (text.length < 15) continue;
        // Extract meaningful clean sentences from chunk; NEVER fall back to
        // raw garbled chunk text when every sentence fails quality validation.
        final sentences = text
            .split(RegExp(r'(?<=[\.\!\؟\n])\s+'))
            .map((s) => s.trim())
            .where((s) => s.length >= 20 && !_isMostlyGarbled(s))
            .toList();
        if (sentences.isEmpty) continue;
        final effectiveSentences = sentences;

        final topic = (ch.sectionId != null
                ? sectionHeadingById[ch.sectionId!]
                : null) ??
            doc.title;

        for (var si = 0; si < effectiveSentences.length; si++) {
          final sent = effectiveSentences[si];
          final keyTerm = _extractKeyTerm(sent);
          final isAr = RegExp(r'[\u0600-\u06FF]').hasMatch(sent);
          pool.add(
            _FactUnit(
              sourceItemId: '${ch.id}_$si',
              sourceKind: 'doc',
              sourceTitle: doc.title,
              topic: topic,
              concept: keyTerm,
              answer: sent,
              statement: sent,
              isArabic: isAr,
              orderWeight: (ch.chunkIndex * 100) + si,
              sourceDocumentId: doc.id,
              sourceChunkId: ch.id,
              sourceLocatorJson: ch.sourceLocatorJson,
            ),
          );
        }
      }
    }
    return pool;
  }

  List<String> _difficultySequence(QuizDifficultyMode mode, int count) {
    if (mode != QuizDifficultyMode.mixed) {
      return List<String>.filled(count, mode.wireName);
    }
    const cycle = <String>['easy', 'medium', 'hard'];
    return <String>[
      for (var i = 0; i < count; i++) cycle[i % cycle.length],
    ];
  }

  List<QuizQuestionItem> _buildOfflineCandidatesForType({
    required QuizQuestionType qType,
    required List<_FactUnit> pool,
    required QuizDifficultyMode difficultyMode,
    required List<String> diffCycle,
    required Map<String, QuizQuestionExposure> exposureByFp,
  }) {
    final out = <QuizQuestionItem>[];
    final maxForType = math.max(pool.length, 6);

    switch (qType) {
      case QuizQuestionType.mcq:
        if (pool.length < 2) return const <QuizQuestionItem>[];
        for (var i = 0; i < pool.length; i++) {
          final item = pool[i];
          final diff = difficultyMode == QuizDifficultyMode.mixed
              ? diffCycle[i % diffCycle.length]
              : difficultyMode.wireName;

          final distractorTarget = diff == 'easy' ? 2 : 3;
          final candidates = pool.where((other) {
            return _preprocessor.normalizeForSearch(other.answer) !=
                _preprocessor.normalizeForSearch(item.answer);
          }).toList();

          if (candidates.isEmpty) continue;
          // Hard difficulty picks distractors with higher token overlap (closer concepts),
          // whereas Easy picks distinct distractors.
          candidates.sort((a, b) {
            final simA = _tokenSimilarity(item.answer, a.answer);
            final simB = _tokenSimilarity(item.answer, b.answer);
            return diff == 'hard' ? simB.compareTo(simA) : simA.compareTo(simB);
          });

          final distractors = candidates
              .take(distractorTarget)
              .map((c) => c.answer)
              .toList();
          final options = <String>[item.answer, ...distractors]..shuffle(_random);

          final prompt = item.sourceKind == 'card'
              ? (diff == 'hard'
                  ? (item.isArabic
                      ? 'أي مما يلي يصف بدقة: "${item.concept}"؟'
                      : 'Which choice most accurately characterizes "${item.concept}"?')
                  : item.concept)
              : (diff == 'hard'
                  ? (item.isArabic
                      ? 'استنادًا إلى "${item.topic}"، أي العبارات التالية تفسر "${item.concept}" بدقة؟'
                      : 'Based on "${item.topic}", which statement accurately explains "${item.concept}"?')
                  : (item.isArabic
                      ? 'ما المعلومة الصحيحة حول "${item.concept}" في "${item.sourceTitle}"؟'
                      : 'Which fact accurately describes "${item.concept}" in "${item.sourceTitle}"?'));

          final cKey = QuizQuestionFingerprint.buildCanonicalKey(
            sourceKind: item.sourceKind,
            sourceItemId: item.sourceItemId,
            type: QuizQuestionType.mcq,
          );
          final fp = _fingerprinter.computeFingerprint(
            questionType: QuizQuestionType.mcq,
            coreConceptText: item.concept,
            canonicalAnswer: item.answer,
            sourceItemId: item.sourceItemId,
          );

          out.add(
            QuizQuestionItem(
              id: _uuid.v4(),
              quizId: '',
              orderIndex: 0,
              questionType: QuizQuestionType.mcq,
              prompt: prompt,
              payload: <String, Object?>{'options': options},
              correctAnswer: item.answer,
              explanation: item.isArabic
                  ? 'مستمد مباشرة من "${item.sourceTitle}": ${item.statement}'
                  : 'Directly grounded in "${item.sourceTitle}": ${item.statement}',
              difficulty: diff,
              canonicalKey: cKey,
              contentFingerprint: fp,
              topic: item.topic,
              sourceDocumentId: item.sourceDocumentId,
              sourceChunkId: item.sourceChunkId,
              sourceLocatorJson: item.sourceLocatorJson,
            ),
          );
        }
        break;

      case QuizQuestionType.trueFalse:
        for (var i = 0; i < pool.length; i++) {
          final item = pool[i];
          final diff = difficultyMode == QuizDifficultyMode.mixed
              ? diffCycle[i % diffCycle.length]
              : difficultyMode.wireName;

          // Build BOTH a True variant and (when pool >= 2 for Medium/Hard) a genuine False
          // swapped-fact variant so repeated attempts vary truth value & wording!
          final otherList = pool.where((o) {
            return _preprocessor.normalizeForSearch(o.answer) !=
                _preprocessor.normalizeForSearch(item.answer);
          }).toList();

          final shouldMakeFalse =
              otherList.isNotEmpty && ((diff == 'hard') || (diff == 'medium' && i.isOdd));

          if (shouldMakeFalse) {
            final swapped = otherList[(i + _random.nextInt(otherList.length)) % otherList.length];
            final claimText = item.sourceKind == 'card'
                ? (item.isArabic
                    ? 'في "${item.topic}": إجابة "${item.concept}" هي "${swapped.answer}".'
                    : 'In "${item.topic}": "${item.concept}" means "${swapped.answer}".')
                : (item.isArabic
                    ? 'بحسب "${item.sourceTitle}": يتعلق المفهوم "${item.concept}" بـ: ${swapped.answer}'
                    : 'According to "${item.sourceTitle}", "${item.concept}" refers to: ${swapped.answer}');
            final expected = item.isArabic ? 'خطأ' : 'False';
            final options = item.isArabic
                ? const <String>['صح', 'خطأ']
                : const <String>['True', 'False'];

            final cKey = QuizQuestionFingerprint.buildCanonicalKey(
              sourceKind: item.sourceKind,
              sourceItemId: item.sourceItemId,
              type: QuizQuestionType.trueFalse,
              variantIndex: 1,
            );
            final fp = _fingerprinter.computeFingerprint(
              questionType: QuizQuestionType.trueFalse,
              coreConceptText: '${item.concept}|false|${swapped.concept}',
              canonicalAnswer: expected,
              sourceItemId: item.sourceItemId,
            );
            out.add(
              QuizQuestionItem(
                id: _uuid.v4(),
                quizId: '',
                orderIndex: 0,
                questionType: QuizQuestionType.trueFalse,
                prompt: item.isArabic
                    ? 'تحقق من العبارة (صح أم خطأ): $claimText'
                    : 'Verify this statement (True or False): $claimText',
                payload: <String, Object?>{'options': options},
                correctAnswer: expected,
                explanation: item.isArabic
                    ? 'العبارة خاطئة: تم الخلط مع معلومة أخرى؛ الصحيح عن "${item.concept}" في "${item.sourceTitle}" هو: ${item.answer}'
                    : 'False: This mixed up two items; in "${item.sourceTitle}", "${item.concept}" actually corresponds to: ${item.answer}',
                difficulty: diff,
                canonicalKey: cKey,
                contentFingerprint: fp,
                topic: item.topic,
                sourceDocumentId: item.sourceDocumentId,
                sourceChunkId: item.sourceChunkId,
                sourceLocatorJson: item.sourceLocatorJson,
              ),
            );
          }

          // Always also offer the True statement variant (variantIndex 0)
          final trueClaim = item.sourceKind == 'card'
              ? (item.isArabic
                  ? 'إجابة "${item.concept}" هي "${item.answer}".'
                  : 'The answer to "${item.concept}" is "${item.answer}".')
              : item.statement;
          final trueExpected = item.isArabic ? 'صح' : 'True';
          final trueOptions = item.isArabic
              ? const <String>['صح', 'خطأ']
              : const <String>['True', 'False'];
          final wrappers = item.isArabic
              ? const <String>['صح أم خطأ:', 'هل العبارة التالية صحيحة؟']
              : const <String>['True or False:', 'Evaluate:'];
          final wrapper = wrappers[_random.nextInt(wrappers.length)];

          final cKey0 = QuizQuestionFingerprint.buildCanonicalKey(
            sourceKind: item.sourceKind,
            sourceItemId: item.sourceItemId,
            type: QuizQuestionType.trueFalse,
            variantIndex: 0,
          );
          final fp0 = _fingerprinter.computeFingerprint(
            questionType: QuizQuestionType.trueFalse,
            coreConceptText: trueClaim,
            canonicalAnswer: trueExpected,
            sourceItemId: item.sourceItemId,
          );

          out.add(
            QuizQuestionItem(
              id: _uuid.v4(),
              quizId: '',
              orderIndex: 0,
              questionType: QuizQuestionType.trueFalse,
              prompt: '$wrapper $trueClaim',
              payload: <String, Object?>{'options': trueOptions},
              correctAnswer: trueExpected,
              explanation: item.isArabic
                  ? 'العبارة صحيحة وموثقة في "${item.sourceTitle}": ${item.statement}'
                  : 'True — directly verified in "${item.sourceTitle}": ${item.statement}',
              difficulty: diff,
              canonicalKey: cKey0,
              contentFingerprint: fp0,
              topic: item.topic,
              sourceDocumentId: item.sourceDocumentId,
              sourceChunkId: item.sourceChunkId,
              sourceLocatorJson: item.sourceLocatorJson,
            ),
          );
        }
        break;

      case QuizQuestionType.fillBlank:
        for (var i = 0; i < pool.length; i++) {
          final item = pool[i];
          final diff = difficultyMode == QuizDifficultyMode.mixed
              ? diffCycle[i % diffCycle.length]
              : difficultyMode.wireName;

          final baseSentence = item.sourceKind == 'card'
              ? '${item.concept}: ${item.answer}'
              : item.statement;
          final targetTerm = _selectBlankTarget(
            baseSentence,
            preferComplex: diff == 'hard',
          );
          if (targetTerm.isEmpty) continue;

          final blanked = baseSentence.replaceFirst(targetTerm, '___');
          if (!blanked.contains('___')) continue;

          final prompt = diff == 'easy' && targetTerm.length >= 2
              ? (item.isArabic
                  ? 'أكمل الفراغ (تلميح: يبدأ بـ "${targetTerm[0]}"):\n$blanked'
                  : 'Fill in the blank (Hint: starts with "${targetTerm[0]}"):\n$blanked')
              : blanked;

          final cKey = QuizQuestionFingerprint.buildCanonicalKey(
            sourceKind: item.sourceKind,
            sourceItemId: item.sourceItemId,
            type: QuizQuestionType.fillBlank,
            variantIndex: diff == 'hard' ? 1 : 0,
          );
          final fp = _fingerprinter.computeFingerprint(
            questionType: QuizQuestionType.fillBlank,
            coreConceptText: blanked,
            canonicalAnswer: targetTerm,
            sourceItemId: item.sourceItemId,
          );

          out.add(
            QuizQuestionItem(
              id: _uuid.v4(),
              quizId: '',
              orderIndex: 0,
              questionType: QuizQuestionType.fillBlank,
              prompt: prompt,
              payload: const <String, Object?>{},
              correctAnswer: targetTerm,
              explanation: item.isArabic
                  ? 'المصطلح الصحيح هو "$targetTerm" من "${item.sourceTitle}".'
                  : 'Missing term "$targetTerm" from "${item.sourceTitle}".',
              difficulty: diff,
              canonicalKey: cKey,
              contentFingerprint: fp,
              topic: item.topic,
              sourceDocumentId: item.sourceDocumentId,
              sourceChunkId: item.sourceChunkId,
              sourceLocatorJson: item.sourceLocatorJson,
            ),
          );
        }
        break;

      case QuizQuestionType.matching:
        if (pool.length < 2) return const <QuizQuestionItem>[];
        for (var i = 0; i < math.min(pool.length, maxForType); i++) {
          final diff = difficultyMode == QuizDifficultyMode.mixed
              ? diffCycle[i % diffCycle.length]
              : difficultyMode.wireName;
          final pairCount = (diff == 'easy' ? 2 : (diff == 'hard' ? 4 : 3))
              .clamp(2, pool.length);

          // Rotate offset to avoid creating identical groups across attempts
          final rotated = <_FactUnit>[
            for (var k = 0; k < pool.length; k++) pool[(k + i) % pool.length],
          ];
          final chosen = <_FactUnit>[];
          final seenKeys = <String>{};
          final seenVals = <String>{};
          for (final u in rotated) {
            final left = _shortLabel(u.concept, maxLen: 48);
            final right = _shortLabel(u.answer, maxLen: 70);
            final normL = _preprocessor.normalizeForSearch(left);
            final normR = _preprocessor.normalizeForSearch(right);
            if (normL.isEmpty || normR.isEmpty) continue;
            if (seenKeys.contains(normL) || seenVals.contains(normR)) continue;
            seenKeys.add(normL);
            seenVals.add(normR);
            chosen.add(u);
            if (chosen.length >= pairCount) break;
          }
          if (chosen.length < 2) continue;

          final leftList = <String>[
            for (final u in chosen) _shortLabel(u.concept, maxLen: 48),
          ];
          final expectedMap = <String, String>{
            for (final u in chosen)
              _shortLabel(u.concept, maxLen: 48):
                  _shortLabel(u.answer, maxLen: 70),
          };
          final rightList = expectedMap.values.toList()..shuffle(_random);

          final anchor = chosen.first;
          final cKey = QuizQuestionFingerprint.buildCanonicalKey(
            sourceKind: anchor.sourceKind,
            sourceItemId: chosen.map((c) => c.sourceItemId).join('+'),
            type: QuizQuestionType.matching,
          );
          final fp = _fingerprinter.computeFingerprint(
            questionType: QuizQuestionType.matching,
            coreConceptText: leftList.join('|'),
            canonicalAnswer: expectedMap,
          );

          out.add(
            QuizQuestionItem(
              id: _uuid.v4(),
              quizId: '',
              orderIndex: 0,
              questionType: QuizQuestionType.matching,
              prompt: anchor.isArabic
                  ? 'طابق كل مفهوم في "${anchor.topic}" بما يناسبه:'
                  : 'Match each concept in "${anchor.topic}" with its definition:',
              payload: <String, Object?>{
                'left': leftList,
                'right': rightList,
              },
              correctAnswer: expectedMap,
              explanation: expectedMap.entries
                  .map((e) => '${e.key} → ${e.value}')
                  .join(' | '),
              difficulty: diff,
              canonicalKey: cKey,
              contentFingerprint: fp,
              topic: anchor.topic,
              sourceDocumentId: anchor.sourceDocumentId,
              sourceChunkId: anchor.sourceChunkId,
              sourceLocatorJson: anchor.sourceLocatorJson,
            ),
          );
        }
        break;

      case QuizQuestionType.ordering:
        if (pool.length < 3) return const <QuizQuestionItem>[];
        final sortedBySourceOrder = List<_FactUnit>.from(pool)
          ..sort((a, b) => a.orderWeight.compareTo(b.orderWeight));
        for (var i = 0; i <= sortedBySourceOrder.length - 3; i++) {
          final diff = difficultyMode == QuizDifficultyMode.mixed
              ? diffCycle[i % diffCycle.length]
              : difficultyMode.wireName;
          final stepCount = (diff == 'easy' ? 3 : 4)
              .clamp(3, sortedBySourceOrder.length - i);
          final slice = sortedBySourceOrder.sublist(i, i + stepCount);
          final canonicalOrder = <String>[
            for (final u in slice) _shortLabel(u.statement, maxLen: 85),
          ];
          if (canonicalOrder.toSet().length < 3) continue;

          final shuffledItems = List<String>.from(canonicalOrder)..shuffle(_random);
          // Ensure initial order differs from canonical answer cleanly.
          var retries = 0;
          while (_listsEqual(shuffledItems, canonicalOrder) && retries < 4) {
            shuffledItems.shuffle(_random);
            retries++;
          }

          final anchor = slice.first;
          final cKey = QuizQuestionFingerprint.buildCanonicalKey(
            sourceKind: anchor.sourceKind,
            sourceItemId: slice.map((c) => c.sourceItemId).join('>'),
            type: QuizQuestionType.ordering,
          );
          final fp = _fingerprinter.computeFingerprint(
            questionType: QuizQuestionType.ordering,
            coreConceptText: anchor.topic,
            canonicalAnswer: canonicalOrder,
          );

          out.add(
            QuizQuestionItem(
              id: _uuid.v4(),
              quizId: '',
              orderIndex: 0,
              questionType: QuizQuestionType.ordering,
              prompt: anchor.isArabic
                  ? 'رتّب النقاط التالية وفق تسلسلها في "${anchor.sourceTitle}":'
                  : 'Order the following points as they appear in "${anchor.sourceTitle}":',
              payload: <String, Object?>{'items': shuffledItems},
              correctAnswer: canonicalOrder,
              explanation: anchor.isArabic
                  ? 'الترتيب الصحيح في "${anchor.sourceTitle}": ${canonicalOrder.join(" ثم ")}'
                  : 'Canonical sequence in "${anchor.sourceTitle}": ${canonicalOrder.join(" -> ")}',
              difficulty: diff,
              canonicalKey: cKey,
              contentFingerprint: fp,
              topic: anchor.topic,
              sourceDocumentId: anchor.sourceDocumentId,
              sourceChunkId: anchor.sourceChunkId,
              sourceLocatorJson: anchor.sourceLocatorJson,
            ),
          );
        }
        break;

      case QuizQuestionType.shortAnswer:
        for (var i = 0; i < pool.length; i++) {
          final item = pool[i];
          final diff = difficultyMode == QuizDifficultyMode.mixed
              ? diffCycle[i % diffCycle.length]
              : difficultyMode.wireName;

          final prompt = item.sourceKind == 'card'
              ? (diff == 'hard'
                  ? (item.isArabic
                      ? 'حلّل واشرح باختصار المقصود بـ "${item.concept}":'
                      : 'Analyze and concisely explain "${item.concept}":')
                  : item.concept)
              : (diff == 'hard'
                  ? (item.isArabic
                      ? 'استنتج واشرح أهمية "${item.concept}" استنادًا إلى "${item.sourceTitle}":'
                      : 'Synthesize and explain the role of "${item.concept}" based on "${item.sourceTitle}":')
                  : (item.isArabic
                      ? 'اشرح بإيجاز ما ورد حول "${item.concept}" في "${item.sourceTitle}":'
                      : 'Summarize the main point about "${item.concept}" from "${item.sourceTitle}":'));

          final cKey = QuizQuestionFingerprint.buildCanonicalKey(
            sourceKind: item.sourceKind,
            sourceItemId: item.sourceItemId,
            type: QuizQuestionType.shortAnswer,
            variantIndex: diff == 'hard' ? 1 : 0,
          );
          final fp = _fingerprinter.computeFingerprint(
            questionType: QuizQuestionType.shortAnswer,
            coreConceptText: item.concept,
            canonicalAnswer: item.answer,
            sourceItemId: item.sourceItemId,
          );

          out.add(
            QuizQuestionItem(
              id: _uuid.v4(),
              quizId: '',
              orderIndex: 0,
              questionType: QuizQuestionType.shortAnswer,
              prompt: prompt,
              payload: const <String, Object?>{},
              correctAnswer: item.answer,
              explanation: item.isArabic
                  ? 'الإجابة النموذجية من "${item.sourceTitle}": ${item.statement}'
                  : 'Grounded in "${item.sourceTitle}": ${item.statement}',
              difficulty: diff,
              canonicalKey: cKey,
              contentFingerprint: fp,
              topic: item.topic,
              sourceDocumentId: item.sourceDocumentId,
              sourceChunkId: item.sourceChunkId,
              sourceLocatorJson: item.sourceLocatorJson,
            ),
          );
        }
        break;
    }

    // Prioritize unseen variants within this type pool.
    out.sort((a, b) {
      final sa = exposureByFp.containsKey(a.contentFingerprint) ? 1 : 0;
      final sb = exposureByFp.containsKey(b.contentFingerprint) ? 1 : 0;
      return sa.compareTo(sb);
    });
    return out;
  }

  /// Rotates MCQ options / Matching right column / Ordering items while NEVER
  /// altering `correctAnswer`.
  QuizQuestionItem _withVariedPresentation(QuizQuestionItem item, int orderIndex) {
    final payload = Map<String, Object?>.from(item.payload);
    if (item.questionType == QuizQuestionType.mcq &&
        payload['options'] is List) {
      final opts = (payload['options'] as List).map((e) => e.toString()).toList()
        ..shuffle(_random);
      payload['options'] = opts;
    } else if (item.questionType == QuizQuestionType.matching &&
        payload['right'] is List) {
      final rights = (payload['right'] as List).map((e) => e.toString()).toList()
        ..shuffle(_random);
      payload['right'] = rights;
    } else if (item.questionType == QuizQuestionType.ordering &&
        payload['items'] is List &&
        item.correctAnswer is List) {
      final items = (payload['items'] as List).map((e) => e.toString()).toList()
        ..shuffle(_random);
      final expected =
          (item.correctAnswer as List).map((e) => e.toString()).toList();
      if (items.length >= 2 && _listsEqual(items, expected)) {
        final first = items.removeAt(0);
        items.add(first);
      }
      payload['items'] = items;
    }
    return item.copyWith(orderIndex: orderIndex, payload: payload);
  }

  Future<List<QuizQuestionItem>> _tryGenerateAiCandidates({
    required QuizSetupConfig config,
    required List<_FactUnit> pool,
    required List<QuizQuestionType> requestedTypes,
    required int targetCount,
  }) async {
    final gateway = _gateway;
    if (gateway == null) return const <QuizQuestionItem>[];
    final model = ApprovedFreeModelCatalog.defaultModel;
    try {
      await gateway.assertConsentForTransmission(
        providerId: model.providerId,
        includesDocumentContent: true,
      );
    } catch (_) {
      return const <QuizQuestionItem>[];
    }

    final sampleFacts = pool.take(8).toList();
    final contextBuf = StringBuffer();
    for (final f in sampleFacts) {
      contextBuf
        ..writeln('[CHUNK_ID=${f.sourceChunkId ?? f.sourceItemId} | DOC=${f.sourceTitle} | TOPIC=${f.topic}]')
        ..writeln(f.statement)
        ..writeln();
    }

    final allowedTypeStr = requestedTypes.map((t) => t.wireName).join(', ');
    final prompt = '''
Generate up to $targetCount STRICTLY GROUNDED interactive quiz questions in JSON array format using ONLY the SOURCE_CHUNKS below.
Rules:
1. Allowed question_type values ONLY: [$allowedTypeStr]. NEVER use any other type.
2. Difficulty mode: ${config.difficultyMode.wireName}. Make easy questions direct recall, medium questions contextual, and hard questions analytical with subtle distractors.
3. Every question MUST be supported verbatim by SOURCE_CHUNKS and include chunk_id, explanation, and source_quote.
4. Return ONLY valid JSON array of objects:
   [{"chunk_id":"...","question_type":"mcq|true_false|fill_blank|matching|ordering|short_answer","difficulty":"easy|medium|hard","prompt":"...","options":["..."],"left":["..."],"right":["..."],"items":["..."],"correct_answer": "... or [] or {}","explanation":"...","source_quote":"..."}]

SOURCE_CHUNKS:
$contextBuf
''';

    try {
      final res = await gateway.complete(
        providerId: model.providerId,
        modelId: model.modelId,
        messages: <Map<String, String>>[
          const <String, String>{
            'role': 'system',
            'content':
                'You are a strict bilingual (Arabic/English) exam author. Output ONLY valid JSON array with zero fabricated facts.',
          },
          <String, String>{'role': 'user', 'content': prompt},
        ],
        includesDocumentContent: true,
        temperature: 0.35,
        maxTokens: 1600,
      );

      var cleaned = res.content.trim();
      if (cleaned.startsWith('```')) {
        final nl = cleaned.indexOf('\n');
        final end = cleaned.lastIndexOf('```');
        if (nl != -1 && end > nl) {
          cleaned = cleaned.substring(nl + 1, end).trim();
        }
      }
      final decoded = jsonDecode(cleaned);
      if (decoded is! List) return const <QuizQuestionItem>[];

      final allowedSet = requestedTypes.toSet();
      final byChunkId = <String, _FactUnit>{
        for (final f in sampleFacts) (f.sourceChunkId ?? f.sourceItemId): f,
      };

      final verified = <QuizQuestionItem>[];
      for (final item in decoded) {
        if (item is! Map<String, dynamic>) continue;
        final type = QuizQuestionType.parse((item['question_type'] as String?) ?? '');
        if (!allowedSet.contains(type)) continue;
        final cid = (item['chunk_id'] as String?)?.trim() ?? '';
        final fact = byChunkId[cid];
        if (fact == null) continue;
        final promptText = (item['prompt'] as String?)?.trim() ?? '';
        final correctAns = item['correct_answer'];
        final explanation = (item['explanation'] as String?)?.trim() ?? '';
        final quote = (item['source_quote'] as String?)?.trim() ?? '';
        if (promptText.isEmpty || correctAns == null || quote.isEmpty) continue;

        final payload = <String, Object?>{};
        if (type == QuizQuestionType.mcq || type == QuizQuestionType.trueFalse) {
          final opts = (item['options'] as List?)
                  ?.map((e) => e.toString())
                  .where((e) => e.isNotEmpty)
                  .toList() ??
              <String>[];
          if (opts.length < 2) continue;
          if (type == QuizQuestionType.mcq &&
              !opts.any((o) =>
                  _preprocessor.normalizeForSearch(o) ==
                  _preprocessor.normalizeForSearch(correctAns.toString()))) {
            continue;
          }
          payload['options'] = opts..shuffle(_random);
        } else if (type == QuizQuestionType.matching) {
          if (correctAns is! Map || correctAns.length < 2) continue;
          final left = correctAns.keys.map((e) => e.toString()).toList();
          final right = correctAns.values.map((e) => e.toString()).toList()
            ..shuffle(_random);
          payload['left'] = left;
          payload['right'] = right;
        } else if (type == QuizQuestionType.ordering) {
          if (correctAns is! List || correctAns.length < 3) continue;
          final items = correctAns.map((e) => e.toString()).toList()..shuffle(_random);
          payload['items'] = items;
        }

        final fp = _fingerprinter.computeFingerprint(
          questionType: type,
          coreConceptText: promptText,
          canonicalAnswer: correctAns,
          sourceItemId: fact.sourceItemId,
        );
        verified.add(
          QuizQuestionItem(
            id: _uuid.v4(),
            quizId: '',
            orderIndex: 0,
            questionType: type,
            prompt: promptText,
            payload: payload,
            correctAnswer: correctAns,
            explanation: explanation.isEmpty ? fact.statement : explanation,
            difficulty: (item['difficulty'] as String?) ??
                (config.difficultyMode == QuizDifficultyMode.mixed
                    ? 'medium'
                    : config.difficultyMode.wireName),
            canonicalKey: 'ai:$cid:${type.wireName}',
            contentFingerprint: fp,
            topic: fact.topic,
            sourceDocumentId: fact.sourceDocumentId,
            sourceChunkId: fact.sourceChunkId,
            sourceLocatorJson: fact.sourceLocatorJson,
          ),
        );
      }
      return verified;
    } catch (_) {
      return const <QuizQuestionItem>[];
    }
  }

  String _extractKeyTerm(String sentence) {
    final tokens = _tokenizer.tokenize(sentence, removeStopwords: true);
    if (tokens.isEmpty) {
      final words = sentence.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
      return words.isNotEmpty ? words.first : 'Concept';
    }
    tokens.sort((a, b) => b.length.compareTo(a.length));
    return tokens.first;
  }

  String _selectBlankTarget(String sentence, {required bool preferComplex}) {
    final rawWords = sentence
        .split(RegExp(r'\s+'))
        .map((w) => w.replaceAll(RegExp(r'^[^\w\u0600-\u06FF]+|[^\w\u0600-\u06FF]+$'), ''))
        .where((w) => w.length >= 3 && !_tokenizer.isStopword(_preprocessor.normalizeForSearch(w)))
        .toList();
    if (rawWords.isEmpty) return '';
    rawWords.sort((a, b) => b.length.compareTo(a.length));
    return preferComplex ? rawWords.first : rawWords[math.min(rawWords.length - 1, 1)];
  }

  double _tokenSimilarity(String a, String b) {
    final ta = _tokenizer.tokenize(a, removeStopwords: true).toSet();
    final tb = _tokenizer.tokenize(b, removeStopwords: true).toSet();
    if (ta.isEmpty || tb.isEmpty) return 0.0;
    return ta.intersection(tb).length / ta.union(tb).length;
  }

  String _shortLabel(String input, {required int maxLen}) {
    final clean = input.replaceAll(RegExp(r'\s+'), ' ').trim();
    return clean.length <= maxLen ? clean : '${clean.substring(0, maxLen - 1)}…';
  }

  static const ExtractionQualityEvaluator _qualityEvaluator =
      ExtractionQualityEvaluator();

  bool _isMostlyGarbled(String s) {
    return _qualityEvaluator.evaluate(s).isQuarantined;
  }

  bool _listsEqual(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  String _baseStemKey(String canonicalKey) {
    final idx = canonicalKey.indexOf(':v');
    return idx == -1 ? canonicalKey : canonicalKey.substring(0, idx);
  }
}
