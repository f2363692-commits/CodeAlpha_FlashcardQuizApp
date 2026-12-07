import 'dart:convert';

import 'package:flashcard_quiz_app/features/ai_generator/domain/ai_flashcard_models.dart';
import 'package:flashcard_quiz_app/features/ai_generator/domain/ai_flashcard_qa_pipeline.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const chunk1 = SourceChunkContext(
    chunkId: 'chunk-1',
    documentId: 'doc-1',
    documentTitle: 'Database Systems Notes',
    documentSha256: 'sha256-doc-1',
    rawText:
        'A Primary Key uniquely identifies every row in a relational table and cannot contain NULL values. '
        'A Foreign Key enforces referential integrity between two tables by referencing a Primary Key. '
        'Indexing speeds up SELECT queries because the B-Tree reduces disk seeks, whereas frequent INSERT operations become slightly slower. '
        'Normalization removes redundant data in three main steps: First Normal Form (1NF), Second Normal Form (2NF), and Third Normal Form (3NF). '
        'المفتاح الأساسي يحدد كل صف بشكل فريد ولا يقبل القيم الفارغة.',
    sourceLocatorJson: '{"page":1}',
  );

  final chunksById = <String, SourceChunkContext>{chunk1.chunkId: chunk1};
  final qa = AiFlashcardQaPipeline();

  group('Phase 4 ApprovedFreeModelCatalog (FREE_ONLY_MODE)', () {
    test('contains exactly the 7 live-verified free models and 0 Groq/paid models', () {
      expect(ApprovedFreeModelCatalog.models.length, equals(7));
      expect(
        ApprovedFreeModelCatalog.isApproved('google_ai_studio', 'gemini-3.5-flash-lite'),
        isTrue,
      );
      expect(
        ApprovedFreeModelCatalog.isApproved('openrouter', 'liquid/lfm-3-1.7b:free'),
        isTrue,
      );
      expect(
        ApprovedFreeModelCatalog.isApproved('unorouter', 'mimo-v2.6-flash:free'),
        isTrue,
      );
      expect(
        ApprovedFreeModelCatalog.isApproved('groq', 'qwen/qwen3.8-27b'),
        isFalse,
      );
      expect(
        ApprovedFreeModelCatalog.isApproved('google_ai_studio', 'gemini-2.5-pro-paid'),
        isFalse,
      );
    });
  });

  group('Phase 4 AI QA Pipeline — All 9 Card Types', () {
    test('accepts all 9 grounded card types cleanly (Arabic + English)', () {
      final rawJson = jsonEncode(<String, Object?>{
        'cards': <Map<String, Object?>>[
          {
            'card_type': 'qa',
            'question': 'What does a Primary Key do in a relational table?',
            'answer': 'It uniquely identifies every row and cannot contain NULL values.',
            'explanation': 'Primary keys guarantee entity integrity for each row.',
            'difficulty': 'easy',
            'language': 'en',
            'source_chunk_id': 'chunk-1',
            'source_quote': 'A Primary Key uniquely identifies every row in a relational table and cannot contain NULL values.',
          },
          {
            'card_type': 'mcq',
            'question': 'Which key enforces referential integrity between two tables?',
            'answer': 'Foreign Key',
            'options': ['Primary Key', 'Foreign Key', 'B-Tree Index'],
            'explanation': 'A Foreign Key references a Primary Key in another table.',
            'difficulty': 'easy',
            'language': 'en',
            'source_chunk_id': 'chunk-1',
            'source_quote': 'A Foreign Key enforces referential integrity between two tables by referencing a Primary Key.',
          },
          {
            'card_type': 'true_false',
            'question': 'A Primary Key cannot contain NULL values.',
            'answer': 'True',
            'explanation': 'By definition, primary key columns reject NULL values.',
            'difficulty': 'easy',
            'language': 'en',
            'source_chunk_id': 'chunk-1',
            'source_quote': 'A Primary Key uniquely identifies every row in a relational table and cannot contain NULL values.',
          },
          {
            'card_type': 'fill_blank',
            'question': 'Indexing speeds up SELECT queries because the ___ reduces disk seeks.',
            'answer': 'B-Tree',
            'explanation': 'B-Tree structures minimize disk seeks during lookups.',
            'difficulty': 'medium',
            'language': 'en',
            'source_chunk_id': 'chunk-1',
            'source_quote': 'Indexing speeds up SELECT queries because the B-Tree reduces disk seeks',
          },
          {
            'card_type': 'definition',
            'question': 'Define Normalization.',
            'answer': 'Normalization removes redundant data in three main steps: 1NF, 2NF, and 3NF.',
            'explanation': 'Normalization structures tables to avoid data anomalies.',
            'difficulty': 'medium',
            'language': 'en',
            'source_chunk_id': 'chunk-1',
            'source_quote': 'Normalization removes redundant data in three main steps: First Normal Form (1NF), Second Normal Form (2NF), and Third Normal Form (3NF).',
          },
          {
            'card_type': 'comparison',
            'question': 'Compare SELECT queries and INSERT operations when using an index.',
            'answer': 'SELECT queries speed up while frequent INSERT operations become slightly slower.',
            'explanation': 'Indexes accelerate reads at the cost of extra write maintenance.',
            'difficulty': 'medium',
            'language': 'en',
            'source_chunk_id': 'chunk-1',
            'source_quote': 'Indexing speeds up SELECT queries because the B-Tree reduces disk seeks, whereas frequent INSERT operations become slightly slower.',
          },
          {
            'card_type': 'cause_effect',
            'question': 'Why does B-Tree indexing accelerate SELECT queries?',
            'answer': 'Because the B-Tree reduces disk seeks.',
            'explanation': 'Fewer disk seeks lead directly to faster query execution.',
            'difficulty': 'medium',
            'language': 'en',
            'source_chunk_id': 'chunk-1',
            'source_quote': 'Indexing speeds up SELECT queries because the B-Tree reduces disk seeks',
          },
          {
            'card_type': 'application',
            'question': 'ما وظيفة المفتاح الأساسي عند تصميم جدول؟',
            'answer': 'يحدد كل صف بشكل فريد ولا يقبل القيم الفارغة.',
            'explanation': 'المفتاح الأساسي يمنع تكرار الصفوف ويمنع القيم الفارغة.',
            'difficulty': 'easy',
            'language': 'ar',
            'source_chunk_id': 'chunk-1',
            'source_quote': 'المفتاح الأساسي يحدد كل صف بشكل فريد ولا يقبل القيم الفارغة.',
          },
          {
            'card_type': 'formula_step',
            'question': 'List the three main steps of Normalization.',
            'answer': 'First Normal Form (1NF), Second Normal Form (2NF), and Third Normal Form (3NF).',
            'explanation': 'Each normal form builds on the previous one to reduce redundancy.',
            'difficulty': 'hard',
            'language': 'en',
            'source_chunk_id': 'chunk-1',
            'source_quote': 'First Normal Form (1NF), Second Normal Form (2NF), and Third Normal Form (3NF).',
          },
        ],
      });

      final result = qa.evaluateRawJson(
        rawModelOutput: rawJson,
        chunksById: chunksById,
      );

      expect(result.totalCandidates, equals(9));
      expect(result.rejections, isEmpty);
      expect(result.acceptedDrafts.length, equals(9));
      expect(
        result.acceptedDrafts.map((d) => d.cardType).toSet(),
        equals(AiCardType.values.toSet()),
      );
    });
  });

  group('Phase 4 AI QA Pipeline — 100% Rejection of Defect Cases', () {
    test('rejects malformed / truncated JSON cleanly', () {
      final res = qa.evaluateRawJson(
        rawModelOutput: '{"cards": [{"card_type": "qa", "question": "Broken',
        chunksById: chunksById,
      );
      expect(res.acceptedDrafts, isEmpty);
      expect(res.rejections.single.gate, equals(AiQaGate.schema));
      expect(res.rejections.single.reasonCode, equals('SCHEMA_MALFORMED_JSON'));
    });

    test('rejects 100% of schema violations, hallucinations, duplicates, and contradictions', () {
      final badBatch = jsonEncode(<String, Object?>{
        'cards': <Map<String, Object?>>[
          // 0: Invalid card_type
          {
            'card_type': 'essay_unknown',
            'question': 'Q?',
            'answer': 'A',
            'explanation': 'E',
            'source_chunk_id': 'chunk-1',
            'source_quote': 'A Primary Key uniquely identifies every row',
          },
          // 1: Invalid MCQ (answer not in options)
          {
            'card_type': 'mcq',
            'question': 'Which key enforces referential integrity?',
            'answer': 'Foreign Key',
            'options': ['Primary Key', 'Composite Key'],
            'explanation': 'E',
            'source_chunk_id': 'chunk-1',
            'source_quote': 'A Foreign Key enforces referential integrity',
          },
          // 2: Unknown chunk ID (hallucinated provenance)
          {
            'card_type': 'qa',
            'question': 'What is a Primary Key?',
            'answer': 'Uniquely identifies every row.',
            'explanation': 'E',
            'source_chunk_id': 'chunk-999',
            'source_quote': 'A Primary Key uniquely identifies every row',
          },
          // 3: Hallucinated quote & unsupported fact (quantum cryptography not in source!)
          {
            'card_type': 'qa',
            'question': 'What encryption does PostgreSQL use?',
            'answer': 'Quantum lattice homomorphic encryption with 4096 qubits.',
            'explanation': 'Fabricated fact.',
            'source_chunk_id': 'chunk-1',
            'source_quote': 'PostgreSQL uses quantum lattice homomorphic encryption.',
          },
          // 4: Contradiction with source (source says Primary Key CANNOT contain NULL; card says CAN -> True)
          {
            'card_type': 'true_false',
            'question': 'A Primary Key can contain NULL values.',
            'answer': 'True',
            'explanation': 'Contradicts source polarity.',
            'source_chunk_id': 'chunk-1',
            'source_quote': 'A Primary Key uniquely identifies every row in a relational table and cannot contain NULL values.',
          },
          // 5: Duplicate of existing deck card
          {
            'card_type': 'qa',
            'question': 'What does a Foreign Key enforce?',
            'answer': 'Referential integrity between two tables.',
            'explanation': 'Duplicate of existing card.',
            'source_chunk_id': 'chunk-1',
            'source_quote': 'A Foreign Key enforces referential integrity between two tables',
          },
          // 6: Cross-card contradiction against existing deck card (opposing boolean)
          {
            'card_type': 'true_false',
            'question': 'Does a Foreign Key enforce referential integrity?',
            'answer': 'False',
            'explanation': 'Contradicts existing deck card.',
            'source_chunk_id': 'chunk-1',
            'source_quote': 'A Foreign Key enforces referential integrity between two tables',
          },
        ],
      });

      final existingDeck = const <ExistingCardSignature>[
        ExistingCardSignature(
          question: 'What does a Foreign Key enforce?',
          answer: 'Referential integrity between two tables.',
        ),
        ExistingCardSignature(
          question: 'Does a Foreign Key enforce referential integrity?',
          answer: 'True',
        ),
      ];

      final res = qa.evaluateRawJson(
        rawModelOutput: badBatch,
        chunksById: chunksById,
        existingCards: existingDeck,
      );

      expect(res.totalCandidates, equals(7));
      expect(res.acceptedDrafts, isEmpty);
      expect(res.rejections.length, equals(7));
      expect(res.rejections[0].gate, equals(AiQaGate.schema));
      expect(res.rejections[1].gate, equals(AiQaGate.schema));
      expect(res.rejections[2].gate, equals(AiQaGate.grounding));
      expect(res.rejections[3].gate, equals(AiQaGate.grounding));
      expect(res.rejections[4].gate, equals(AiQaGate.contradiction));
      expect(res.rejections[5].gate, equals(AiQaGate.deduplication));
      expect(res.rejections[6].gate, equals(AiQaGate.contradiction));
    });
  });
}
