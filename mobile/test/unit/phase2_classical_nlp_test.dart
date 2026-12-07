import 'package:flashcard_quiz_app/features/knowledge_base/domain/document_models.dart';
import 'package:flashcard_quiz_app/features/nlp/domain/rake_and_textrank.dart';
import 'package:flashcard_quiz_app/features/nlp/domain/sentence_segmenter.dart';
import 'package:flashcard_quiz_app/features/nlp/domain/similarity_and_rules.dart';
import 'package:flashcard_quiz_app/features/nlp/domain/structure_aware_chunker.dart';
import 'package:flashcard_quiz_app/features/nlp/domain/text_preprocessor.dart';
import 'package:flashcard_quiz_app/features/nlp/domain/tfidf_and_ngrams.dart';
import 'package:flashcard_quiz_app/features/nlp/domain/tokenizer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Classical NLP — All 12 Algorithms (AR, EN, Mixed, Zero Pruning)', () {
    test('1. TextPreprocessor normalizes Arabic/English while preserving rawText and identifying languages',
        () {
      const pre = TextPreprocessor();
      const ar = 'قَوَاعِدُ البَيَانَاتِ العَلَاقِيَّةُ تَعْتَمِدُ عَلَى المِفْتَاحِ الأَسَاسِيِّ';
      final arRes = pre.process(ar);
      expect(arRes.rawText, ar); // Raw text untouched
      expect(arRes.language, DetectedLanguage.arabic);
      expect(arRes.normalizedForSearch, contains('قواعد البيانات العلاقيه'));
      expect(arRes.normalizedForSearch, contains('الاساسي'));

      expect(
        pre.identifyLanguage('Relational databases enforce ACID transactions.'),
        DetectedLanguage.english,
      );
      expect(
        pre.identifyLanguage('المفتاح الأساسي Primary Key يحدد الصف بشكل فريد'),
        DetectedLanguage.mixed,
      );
    });

    test('2. SentenceSegmenter preserves exact character offsets and handles AR/EN punctuation, decimals & abbreviations',
        () {
      const seg = SentenceSegmenter();
      const text =
          'Dr. Ali explained pi is 3.14 in class. هل فهمت الدرس؟ نعم؛ كان واضحًا!';
      final sentences = seg.segmentSentences(text);
      expect(sentences.length, 4);
      expect(sentences[0].text, 'Dr. Ali explained pi is 3.14 in class.');
      expect(sentences[1].text, 'هل فهمت الدرس؟');
      expect(sentences[2].text, 'نعم؛');
      expect(sentences[3].text, 'كان واضحًا!');
      for (final s in sentences) {
        expect(text.substring(s.charStart, s.charEnd), s.text);
      }
    });

    test('3. BilingualTokenizer keeps technical tokens and filters AR/EN stopwords only when requested',
        () {
      const tok = BilingualTokenizer();
      const mixed = 'خوارزمية FSRS-5 في نظام المراجعة و 1NF with SQL';
      final all = tok.tokenize(mixed, removeStopwords: false);
      final filtered = tok.tokenize(mixed, removeStopwords: true, minLength: 2);
      expect(all, containsAll(['fsrs-5', 'في', '1nf', 'with', 'sql']));
      expect(filtered, containsAll(['fsrs-5', '1nf', 'sql']));
      expect(filtered, isNot(contains('في')));
      expect(filtered, isNot(contains('with')));
    });

    test('4-6. StructureAwareChunker respects sections, keeps tables intact, splits oversized units with overlap & zero drops',
        () {
      const chunker = StructureAwareChunker(
        config: ChunkingConfig(maxTokensPerChunk: 15, overlapTokens: 5),
      );
      final sourceUnits = [
        const ExtractedChunkRecord(
          chunkIndex: 0,
          sectionLocalKey: 's1',
          contentType: 'heading',
          rawText: 'Database Keys',
          normalizedText: 'database keys',
          tokenCountEst: 2,
          sourceLocator: {'page': 1},
        ),
        const ExtractedChunkRecord(
          chunkIndex: 1,
          sectionLocalKey: 's1',
          contentType: 'text',
          rawText:
              'Primary keys uniquely identify every row in a table. Foreign keys connect related tables cleanly. Composite keys combine multiple columns together.',
          normalizedText: '...',
          tokenCountEst: 21,
          sourceLocator: {'page': 1},
        ),
        const ExtractedChunkRecord(
          chunkIndex: 2,
          sectionLocalKey: 's1',
          contentType: 'table',
          rawText: 'Key | Purpose\nPrimary | Unique ID\nForeign | Referential Integrity',
          normalizedText: '...',
          tokenCountEst: 9,
          sourceLocator: {'page': 1, 'row_count': 3},
        ),
      ];

      final chunks = chunker.chunkUnits(sourceUnits);
      expect(chunks.first.contentType, 'heading');
      expect(chunks.last.contentType, 'table');
      expect(chunks.last.rawText, contains('Referential Integrity'));

      // Oversized text unit split into >= 2 chunks with exact char offsets & zero lost sentences
      final textChunks = chunks.where((c) => c.contentType == 'text').toList();
      expect(textChunks.length, greaterThanOrEqualTo(2));
      expect(textChunks.first.sourceLocator['is_oversized_split'], isTrue);
      final joined = textChunks.map((c) => c.rawText).join(' ');
      expect(joined, contains('Primary keys uniquely identify'));
      expect(joined, contains('Foreign keys connect related tables'));
      expect(joined, contains('Composite keys combine multiple columns'));
    });

    test('7-8. TfIdfAnalyzer & NGramAnalyzer extract ranked terms and bilingual bigrams',
        () {
      const tfidf = TfIdfAnalyzer();
      const ngram = NGramAnalyzer();
      final docs = [
        'Primary key constraint guarantees unique relational database rows.',
        'Foreign key constraint enforces referential integrity across relational tables.',
        'المفتاح الأساسي والمفتاح الأجنبي في قواعد البيانات العلاقية و قواعد البيانات الموزعة.',
      ];
      final vectors = tfidf.computeCorpusVectors(docs);
      expect(vectors.length, 3);
      final topDoc1 = tfidf.topTerms(vectors[0], limit: 5).map((e) => e.term);
      expect(topDoc1, contains('primary'));

      final arBigrams = ngram.extractNGrams(docs[2], n: 2, minCount: 2);
      expect(arBigrams.map((g) => g.ngram), contains('قواعد البيانات'));
    });

    test('9-10. RakeKeyphraseExtractor & TextRankAnalyzer score AR/EN phrases and sentences without pruning',
        () {
      const rake = RakeKeyphraseExtractor();
      const textRank = TextRankAnalyzer();
      const sample =
          'Spaced repetition strengthens long term memory retention. '
          'FSRS-5 models memory stability and difficulty accurately. '
          'Reviewing flashcards before forgetting maximizes memory retention.';

      final phrases = rake.extractKeyphrases(sample, limit: 8);
      expect(phrases, isNotEmpty);
      expect(
        phrases.any((p) => p.phrase.contains('memory') || p.phrase.contains('spaced')),
        isTrue,
      );

      final ranked = textRank.rankSentences(sample);
      expect(ranked.length, 3); // All 3 sentences preserved, ranked analytically
      expect(ranked.first.score, greaterThan(0));
    });

    test('11-12. Cosine, Jaccard, RegexRuleExtractor & ClassicalNlpProcessor build cross-chunk relationships',
        () {
      const cosine = CosineSimilarityAnalyzer();
      const jaccard = JaccardSimilarityAnalyzer();
      const rules = RegexRuleExtractor();
      const processor = ClassicalNlpProcessor();

      expect(
        jaccard.similarity('Primary key in SQL', 'Primary key in SQL'),
        1.0,
      );
      expect(
        cosine.similarity({'sql': 1.0, 'key': 1.0}, {'sql': 1.0, 'key': 1.0}),
        closeTo(1.0, 0.0001),
      );

      const ruleText =
          'Atomicity is defined as all-or-nothing transaction execution.\n'
          'يُعرّف التكامل المرجعي بأنه تطابق المفتاح الأجنبي مع المفتاح الأساسي.\n'
          '- ACID guarantees reliability.\n'
          'FSRS-5 tracks stability.';
      final patterns = rules.extractPatterns(ruleText);
      expect(patterns.where((p) => p.patternType == 'definition').length, 2);
      expect(patterns.any((p) => p.patternType == 'enumeration'), isTrue);
      expect(
        patterns.any(
          (p) => p.patternType == 'acronym_concept' && p.subject == 'ACID',
        ),
        isTrue,
      );

      final analysis = processor.analyzeUnits(const [
        ExtractedChunkRecord(
          chunkIndex: 0,
          sectionLocalKey: 's1',
          contentType: 'text',
          rawText: 'Primary key uniquely identifies database table rows.',
          normalizedText: 'primary key uniquely identifies database table rows',
          tokenCountEst: 7,
          sourceLocator: {'page': 1},
        ),
        ExtractedChunkRecord(
          chunkIndex: 1,
          sectionLocalKey: 's2',
          contentType: 'text',
          rawText: 'Primary key uniquely identifies database table rows.',
          normalizedText: 'primary key uniquely identifies database table rows',
          tokenCountEst: 7,
          sourceLocator: {'page': 2},
        ),
      ]);
      expect(analysis.detectedLanguage, DetectedLanguage.english);
      expect(
        analysis.chunkRelationships.any((e) => e.relationType == 'duplicate'),
        isTrue,
      );
    });
  });
}
