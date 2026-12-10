import 'dart:math' as math;
import 'dart:typed_data';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../../ai_gateway/data/secure_ai_gateway_client.dart';

class ApprovedEmbeddingModel {
  const ApprovedEmbeddingModel({
    required this.providerId,
    required this.modelId,
  });

  final String providerId;
  final String modelId;
}

class ApprovedEmbeddingFreeCatalog {
  const ApprovedEmbeddingFreeCatalog._();

  static const List<ApprovedEmbeddingModel> models = <ApprovedEmbeddingModel>[
    ApprovedEmbeddingModel(
      providerId: 'google_ai_studio',
      modelId: 'gemini-embedding-001',
    ),
  ];

  static bool isApproved(String providerId, String modelId) {
    return models.any(
      (m) => m.providerId == providerId && m.modelId == modelId,
    );
  }

  static ApprovedEmbeddingModel get defaultModel => models.first;
}

class EmbeddingPolicyException implements Exception {
  const EmbeddingPolicyException(this.message);
  final String message;

  @override
  String toString() => 'EmbeddingPolicyException: $message';
}

/// Compact IEEE 754 Float32 codec + empirical L2 norm & cosine similarity utilities.
/// Never assumes upstream embeddings are pre-normalized; always measures actual `‖v‖₂`.
class Float32VectorCodec {
  const Float32VectorCodec._();

  static double computeL2Norm(List<double> vector) {
    var sumSq = 0.0;
    for (var i = 0; i < vector.length; i++) {
      final v = vector[i];
      sumSq += v * v;
    }
    return math.sqrt(sumSq);
  }

  /// Normalizes only if `|‖v‖₂ - 1.0| > 1e-3`, returning both normalized vector
  /// and the original empirically observed `‖v‖₂`.
  static ({List<double> normalized, double observedNorm, bool wasAlreadyUnit})
      normalizeIfNeeded(List<double> vector) {
    final norm = computeL2Norm(vector);
    if (norm == 0.0) {
      return (
        normalized: List<double>.filled(vector.length, 0.0),
        observedNorm: 0.0,
        wasAlreadyUnit: false,
      );
    }
    final isUnit = (norm - 1.0).abs() <= 1e-3;
    if (isUnit) {
      return (
        normalized: List<double>.from(vector),
        observedNorm: norm,
        wasAlreadyUnit: true,
      );
    }
    return (
      normalized: vector.map((v) => v / norm).toList(),
      observedNorm: norm,
      wasAlreadyUnit: false,
    );
  }

  static Uint8List encode(List<double> vector) {
    final f32 = Float32List(vector.length);
    for (var i = 0; i < vector.length; i++) {
      f32[i] = vector[i];
    }
    return f32.buffer.asUint8List(f32.offsetInBytes, f32.lengthInBytes);
  }

  static Float32List decode(Uint8List bytes) {
    final copy = Uint8List.fromList(bytes);
    return copy.buffer.asFloat32List(0, copy.lengthInBytes ~/ 4);
  }

  static double cosineSimilarityFloat32(Float32List a, List<double> b) {
    if (a.length != b.length || a.isEmpty) return 0.0;
    var dot = 0.0;
    var normA = 0.0;
    var normB = 0.0;
    for (var i = 0; i < a.length; i++) {
      final av = a[i];
      final bv = b[i];
      dot += av * bv;
      normA += av * av;
      normB += bv * bv;
    }
    if (normA == 0.0 || normB == 0.0) return 0.0;
    return dot / (math.sqrt(normA) * math.sqrt(normB));
  }
}

class SemanticSearchHit {
  const SemanticSearchHit({
    required this.documentId,
    required this.chunkId,
    required this.cosineScore,
    required this.spaceId,
  });

  final String documentId;
  final String chunkId;
  final double cosineScore;
  final String spaceId;
}

/// Offline-First Local Vector Store backed by SQLite `embedding_spaces` &
/// `chunk_embeddings` (Float32 BLOBs), supporting Zero-Downtime Reindexing.
class LocalVectorStoreService {
  LocalVectorStoreService(
    this._db, {
    SecureAiGatewayClient? gatewayClient,
    Uuid? uuid,
  })  : _gateway = gatewayClient,
        _uuid = uuid ?? const Uuid();

  final AppDatabase _db;
  final SecureAiGatewayClient? _gateway;
  final Uuid _uuid;

  Future<EmbeddingSpace?> getActiveSpace() {
    return (_db.select(_db.embeddingSpaces)
          ..where((s) => s.status.equals('active'))
          ..orderBy([(s) => OrderingTerm.desc(s.updatedAt)])
          ..limit(1))
        .getSingleOrNull();
  }

  /// Creates a new embedding space in `'rebuilding'` status (or `'active'` if none
  /// exists yet) so an existing active space keeps serving queries with zero downtime.
  Future<String> createSpace({
    required String providerId,
    required String modelId,
    required int observedDimensions,
    required bool isL2Normalized,
    bool activateImmediately = false,
  }) async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final spaceId = _uuid.v4();
    final existingActive = await getActiveSpace();
    final initialStatus =
        (activateImmediately || existingActive == null) ? 'active' : 'rebuilding';

    await _db.transaction(() async {
      if (initialStatus == 'active' && existingActive != null) {
        await (_db.update(_db.embeddingSpaces)
              ..where((s) => s.status.equals('active')))
            .write(
          EmbeddingSpacesCompanion(
            status: const Value('retired'),
            updatedAt: Value(nowMs),
          ),
        );
      }
      await _db.into(_db.embeddingSpaces).insert(
            EmbeddingSpacesCompanion.insert(
              id: spaceId,
              providerId: providerId,
              modelId: modelId,
              dimensions: observedDimensions,
              isL2Normalized: Value(isL2Normalized),
              status: Value(initialStatus),
              createdAt: nowMs,
              updatedAt: nowMs,
            ),
          );
    });
    return spaceId;
  }

  /// Atomically switches active search traffic to [newSpaceId] and retires prior spaces.
  Future<void> activateSpace(String newSpaceId) async {
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    await _db.transaction(() async {
      await (_db.update(_db.embeddingSpaces)
            ..where((s) => s.status.equals('active')))
          .write(
        EmbeddingSpacesCompanion(
          status: const Value('retired'),
          updatedAt: Value(nowMs),
        ),
      );
      await (_db.update(_db.embeddingSpaces)
            ..where((s) => s.id.equals(newSpaceId)))
          .write(
        EmbeddingSpacesCompanion(
          status: const Value('active'),
          updatedAt: Value(nowMs),
        ),
      );
    });
  }

  Future<void> upsertChunkVector({
    required String spaceId,
    required String documentId,
    required String chunkId,
    required List<double> rawVector,
  }) async {
    final normRes = Float32VectorCodec.normalizeIfNeeded(rawVector);
    final blob = Float32VectorCodec.encode(normRes.normalized);
    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;

    await _db.into(_db.chunkEmbeddings).insert(
          ChunkEmbeddingsCompanion.insert(
            id: _uuid.v4(),
            spaceId: spaceId,
            documentId: documentId,
            chunkId: chunkId,
            vectorBlob: blob,
            dimensions: rawVector.length,
            l2Norm: normRes.observedNorm,
            createdAt: nowMs,
          ),
          mode: InsertMode.insertOrReplace,
        );
  }

  /// Indexes all chunks of [documentId] through the Secure AI Gateway (`FREE_ONLY_MODE`),
  /// measuring empirical dimensions and `‖v‖₂` directly from the API response.
  Future<String> indexDocumentWithGateway({
    required String documentId,
    ApprovedEmbeddingModel? model,
    int? outputDimensionality,
    bool zeroDowntimeRebuild = false,
  }) async {
    final target = model ?? ApprovedEmbeddingFreeCatalog.defaultModel;
    if (!ApprovedEmbeddingFreeCatalog.isApproved(target.providerId, target.modelId)) {
      throw EmbeddingPolicyException(
        'Embedding model (${target.providerId}, ${target.modelId}) is not approved in FREE_ONLY_MODE.',
      );
    }
    final gateway = _gateway;
    if (gateway == null) {
      throw const EmbeddingPolicyException(
        'SecureAiGatewayClient is required for cloud embedding generation.',
      );
    }

    final allChunks = await (_db.select(_db.documentChunks)
          ..where((c) => c.documentId.equals(documentId))
          ..orderBy([(c) => OrderingTerm.asc(c.chunkIndex)]))
        .get();
    final chunks =
        allChunks.where((c) => c.extractionConfidence >= 0.45).toList();
    if (chunks.isEmpty) {
      throw StateError(
        'Document "$documentId" has no healthy readable chunks to embed.',
      );
    }

    final res = await gateway.embedTexts(
      providerId: target.providerId,
      modelId: target.modelId,
      texts: chunks.map((c) => c.rawText).toList(),
      outputDimensionality: outputDimensionality,
    );

    final activeSpace = await getActiveSpace();
    final reuseActive = !zeroDowntimeRebuild &&
        activeSpace != null &&
        activeSpace.providerId == target.providerId &&
        activeSpace.modelId == target.modelId &&
        activeSpace.dimensions == res.observedDimensions;

    final spaceId = reuseActive
        ? activeSpace.id
        : await createSpace(
            providerId: target.providerId,
            modelId: target.modelId,
            observedDimensions: res.observedDimensions,
            isL2Normalized: true,
            activateImmediately: !zeroDowntimeRebuild,
          );

    for (var i = 0; i < chunks.length && i < res.embeddings.length; i++) {
      await upsertChunkVector(
        spaceId: spaceId,
        documentId: documentId,
        chunkId: chunks[i].id,
        rawVector: res.embeddings[i],
      );
    }

    if (zeroDowntimeRebuild) {
      await activateSpace(spaceId);
    }
    return spaceId;
  }

  /// 100% Offline semantic search over Float32 BLOBs in the active embedding space.
  Future<List<SemanticSearchHit>> semanticSearch({
    required List<double> queryVector,
    Set<String>? documentIds,
    int limit = 10,
    String? spaceIdOverride,
  }) async {
    // Strict source isolation: an explicit empty scope MUST return zero hits
    // and NEVER fall back to global vector search.
    if (documentIds != null && documentIds.isEmpty) {
      return const <SemanticSearchHit>[];
    }
    final spaceId = spaceIdOverride ?? (await getActiveSpace())?.id;
    if (spaceId == null || queryVector.isEmpty) {
      return const <SemanticSearchHit>[];
    }

    final normQuery = Float32VectorCodec.normalizeIfNeeded(queryVector).normalized;
    final query = _db.select(_db.chunkEmbeddings)
      ..where((e) => e.spaceId.equals(spaceId));
    if (documentIds != null && documentIds.isNotEmpty) {
      query.where((e) => e.documentId.isIn(documentIds.toList()));
    }

    final rows = await query.get();
    final hits = <SemanticSearchHit>[];
    for (final row in rows) {
      if (row.dimensions != normQuery.length) continue;
      final vec = Float32VectorCodec.decode(row.vectorBlob);
      final score = Float32VectorCodec.cosineSimilarityFloat32(vec, normQuery);
      hits.add(
        SemanticSearchHit(
          documentId: row.documentId,
          chunkId: row.chunkId,
          cosineScore: score,
          spaceId: spaceId,
        ),
      );
    }

    hits.sort((a, b) => b.cosineScore.compareTo(a.cosineScore));
    return hits.take(limit).toList();
  }
}
