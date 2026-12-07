import '../../nlp/domain/similarity_and_rules.dart';
import 'hybrid_rag_engine.dart';

class OfflineStudyReply {
  const OfflineStudyReply({
    required this.response,
    required this.keyTerms,
    required this.followUpPrompts,
  });

  final GroundedRagResponse response;
  final List<String> keyTerms;
  final List<String> followUpPrompts;
}

/// Builds a structured, conversational Arabic/English study answer strictly
/// grounded in locally retrieved [RagRetrievedChunk]s using Classical NLP
/// (100% offline, zero hallucination, interactive follow-up discussion prompts).
class OfflineStudyResponder {
  const OfflineStudyResponder._();

  static OfflineStudyReply buildReply({
    required String query,
    required List<RagRetrievedChunk> chunks,
    required bool isArabicUi,
    String mode = 'answer', // explain | simplify | answer | compare | chat
  }) {
    final isAr = isArabicUi || RegExp(r'[\u0600-\u06FF]').hasMatch(query);
    if (chunks.isEmpty) {
      return OfflineStudyReply(
        response: const GroundedRagResponse(
          answer: HybridRagEngine.defaultAbstentionMessage,
          citations: <RagCitation>[],
          abstained: true,
          retrievedChunks: <RagRetrievedChunk>[],
          abstentionReason: 'NO_SUPPORTING_CHUNKS_IN_SELECTED_DOCUMENTS',
        ),
        keyTerms: const <String>[],
        followUpPrompts: isAr
            ? const <String>['لخّص المستند', 'اشرح أهم المفاهيم']
            : const <String>['Summarize the document', 'Explain key concepts'],
      );
    }

    // Extract key terms using the existing Classical NLP RAKE extractor
    const nlp = ClassicalNlpProcessor();
    final combinedText = chunks.map((c) => c.rawText).join('\n');
    final extractedKeyphrases =
        nlp.rake.extractKeyphrases(combinedText, limit: 6);

    final keyTerms = extractedKeyphrases
        .map((k) => k.phrase.trim())
        .where((t) => t.length >= 3)
        .toSet()
        .take(5)
        .toList();

    final sentences = combinedText
        .split(RegExp(r'(?<=[.!؟\n])\s+'))
        .map((s) => s.trim())
        .where((s) => s.length >= 12)
        .toList();

    final buf = StringBuffer();
    if (mode == 'simplify') {
      buf.writeln(isAr ? '📌 تبسيط الفكرة من مستنداتك:' : '📌 Simplified Breakdown:');
      for (var i = 0; i < sentences.take(4).length; i++) {
        buf.writeln('${i + 1}. ${sentences[i]}');
      }
    } else if (mode == 'explain') {
      buf.writeln(isAr ? '📘 شرح منظم من مصادرك:' : '📘 Structured Explanation:');
      for (final s in sentences.take(5)) {
        buf.writeln('• $s');
      }
    } else {
      buf.writeln(isAr ? '💡 الإجابة الموثّقة من مستنداتك:' : '💡 Grounded Answer:');
      for (final s in sentences.take(5)) {
        buf.writeln('• $s');
      }
    }

    if (keyTerms.isNotEmpty) {
      buf.writeln();
      buf.writeln(
        isAr
            ? '🔑 أهم المصطلحات: ${keyTerms.join(" • ")}'
            : '🔑 Key Terms: ${keyTerms.join(" • ")}',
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
                ? '${c.rawText.trim().substring(0, 160)}...'
                : c.rawText.trim(),
            relevanceScore: c.relevanceScore,
          ),
        )
        .toList();

    final followUps = <String>[
      if (keyTerms.isNotEmpty)
        isAr ? 'اشرح لي "${keyTerms.first}" بالتفصيل' : 'Explain "${keyTerms.first}" in detail',
      if (keyTerms.length > 1)
        isAr
            ? 'ما الفرق بين "${keyTerms[0]}" و"${keyTerms[1]}"؟'
            : 'Compare "${keyTerms[0]}" and "${keyTerms[1]}"',
      isAr ? 'لخّص أهم النقاط الرئيسية' : 'Summarize the key points',
    ];

    return OfflineStudyReply(
      response: GroundedRagResponse(
        answer: buf.toString().trim(),
        citations: citations,
        abstained: false,
        retrievedChunks: chunks,
      ),
      keyTerms: keyTerms,
      followUpPrompts: followUps,
    );
  }
}
