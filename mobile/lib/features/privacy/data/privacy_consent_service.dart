import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';

/// Mandatory explicit privacy consent scopes enforced before any external AI transmission.
enum ConsentScope {
  aiProcessing(
    'ai_processing',
    'AI Processing Consent',
    'Allow selected study excerpts to be processed by cloud AI models when you explicitly invoke an AI action.',
  ),
  externalProviderSharing(
    'external_provider_sharing',
    'External Provider Data-Sharing Consent',
    'Allow selected content to be routed through the Secure AI Gateway to external AI providers. Documents are never uploaded automatically.',
  ),
  googleAiStudioFreeTierDisclosure(
    'google_ai_studio_free_tier_disclosure',
    'Google AI Studio Free Tier Data-Use Disclosure',
    'Acknowledge that prompts and responses sent to Google AI Studio Free Tier may be reviewed by humans and used to improve Google products.',
  ),
  cloudOcrProcessing(
    'cloud_ocr_processing',
    'Cloud OCR Image/PDF Escalation Consent',
    'Allow unreadable or low-confidence images and scanned PDF pages to be sent via Secure AI Gateway for cloud OCR extraction.',
  ),
  cloudSttProcessing(
    'cloud_stt_processing',
    'Cloud Speech-to-Text Audio Consent',
    'Allow selected audio lecture chunks to be sent via Secure AI Gateway for cloud speech transcription.',
  );

  const ConsentScope(this.wireName, this.title, this.disclosureSummary);
  final String wireName;
  final String title;
  final String disclosureSummary;
}

class ConsentRequiredException implements Exception {
  const ConsentRequiredException({
    required this.missingScopes,
    required this.providerId,
    required this.message,
  });

  final List<ConsentScope> missingScopes;
  final String providerId;
  final String message;

  @override
  String toString() =>
      'ConsentRequiredException(providerId: $providerId, missing: ${missingScopes.map((e) => e.wireName).join(", ")}): $message';
}

class ConsentRevocationEffect {
  const ConsentRevocationEffect({
    required this.scope,
    required this.blocksFutureTransmissions,
    required this.preservesOfflineData,
    required this.deletesPreviouslySentExternalData,
    required this.explanation,
  });

  final ConsentScope scope;
  final bool blocksFutureTransmissions;
  final bool preservesOfflineData;
  final bool deletesPreviouslySentExternalData;
  final String explanation;
}

class ConsentStatusSnapshot {
  const ConsentStatusSnapshot({
    required this.activeScopes,
    required this.revokedScopes,
    required this.policyVersion,
  });

  final Set<ConsentScope> activeScopes;
  final Set<ConsentScope> revokedScopes;
  final String policyVersion;

  bool isGranted(ConsentScope scope) => activeScopes.contains(scope);
}

/// Manages local recording, verification, and revocation of explicit user AI consents.
/// Backed by Drift `privacy_consents` table. Never auto-grants consent and never
/// permits automatic document uploads.
class PrivacyConsentService {
  PrivacyConsentService(
    this._db, {
    Uuid? uuid,
    DateTime Function()? nowProvider,
  })  : _uuid = uuid ?? const Uuid(),
        _now = nowProvider ?? DateTime.now;

  static const String currentPolicyVersion = 'phase3-privacy-v1.0';

  final AppDatabase _db;
  final Uuid _uuid;
  final DateTime Function() _now;

  Future<void> grantConsent(
    ConsentScope scope, {
    String policyVersion = currentPolicyVersion,
    String providerScope = 'all_verified_free_providers',
  }) async {
    final nowMs = _now().millisecondsSinceEpoch;
    await _db.transaction(() async {
      // Mark any previous active record for this scope as superseded/revoked cleanly
      await (_db.update(_db.privacyConsents)
            ..where(
              (t) => t.scope.equals(scope.wireName) & t.revokedAt.isNull(),
            ))
          .write(PrivacyConsentsCompanion(revokedAt: Value(nowMs)));

      await _db.into(_db.privacyConsents).insert(
            PrivacyConsentsCompanion.insert(
              id: _uuid.v4(),
              scope: scope.wireName,
              policyVersion: policyVersion,
              providerScope: providerScope,
              grantedAt: nowMs,
            ),
          );
    });
  }

  Future<ConsentRevocationEffect> revokeConsent(ConsentScope scope) async {
    final nowMs = _now().millisecondsSinceEpoch;
    await (_db.update(_db.privacyConsents)
          ..where((t) => t.scope.equals(scope.wireName) & t.revokedAt.isNull()))
        .write(PrivacyConsentsCompanion(revokedAt: Value(nowMs)));
    return describeRevocationEffect(scope);
  }

  ConsentRevocationEffect describeRevocationEffect(ConsentScope scope) {
    return ConsentRevocationEffect(
      scope: scope,
      blocksFutureTransmissions: true,
      preservesOfflineData: true,
      deletesPreviouslySentExternalData: false,
      explanation:
          'Revoking "${scope.title}" immediately blocks all future cloud AI '
          'transmissions requiring this scope. All local flashcards, documents, '
          'and FSRS-5 review schedules remain 100% intact offline. Revocation '
          'cannot retroactively delete prompts previously transmitted to '
          'external AI providers.',
    );
  }

  Future<bool> isScopeActive(ConsentScope scope) async {
    final row = await (_db.select(_db.privacyConsents)
          ..where((t) => t.scope.equals(scope.wireName) & t.revokedAt.isNull())
          ..orderBy([(t) => OrderingTerm.desc(t.grantedAt)])
          ..limit(1))
        .getSingleOrNull();
    return row != null;
  }

  Future<ConsentStatusSnapshot> getConsentSnapshot() async {
    final rows = await _db.select(_db.privacyConsents).get();
    final active = <ConsentScope>{};
    final revoked = <ConsentScope>{};

    for (final scope in ConsentScope.values) {
      final scopeRows = rows.where((r) => r.scope == scope.wireName).toList();
      if (scopeRows.any((r) => r.revokedAt == null)) {
        active.add(scope);
      } else if (scopeRows.isNotEmpty) {
        revoked.add(scope);
      }
    }

    return ConsentStatusSnapshot(
      activeScopes: active,
      revokedScopes: revoked,
      policyVersion: currentPolicyVersion,
    );
  }

  /// Mandatory enforcement gate invoked BEFORE any outbound AI transmission.
  /// Throws [ConsentRequiredException] if any required consent is missing or revoked.
  Future<void> assertConsentForTransmission({
    required String providerId,
    required bool includesDocumentContent,
  }) async {
    final requiredScopes = <ConsentScope>[
      ConsentScope.aiProcessing,
      if (includesDocumentContent) ConsentScope.externalProviderSharing,
      if (providerId == 'google_ai_studio')
        ConsentScope.googleAiStudioFreeTierDisclosure,
    ];

    final missing = <ConsentScope>[];
    for (final scope in requiredScopes) {
      if (!await isScopeActive(scope)) {
        missing.add(scope);
      }
    }

    if (missing.isNotEmpty) {
      throw ConsentRequiredException(
        missingScopes: missing,
        providerId: providerId,
        message:
            'Transmission blocked: explicit user consent is required for '
            '${missing.map((s) => s.wireName).join(", ")} before sending content '
            'to provider "$providerId".',
      );
    }
  }

  /// Mandatory enforcement gate BEFORE sending images, scanned PDFs, or audio
  /// to an external multimodal OCR/STT provider.
  Future<void> assertConsentForMultimodal({
    required String providerId,
    required String modality, // 'image' | 'audio'
  }) async {
    final requiredScopes = <ConsentScope>[
      ConsentScope.aiProcessing,
      ConsentScope.externalProviderSharing,
      if (modality == 'image') ConsentScope.cloudOcrProcessing,
      if (modality == 'audio') ConsentScope.cloudSttProcessing,
      if (providerId == 'google_ai_studio')
        ConsentScope.googleAiStudioFreeTierDisclosure,
    ];

    final missing = <ConsentScope>[];
    for (final scope in requiredScopes) {
      if (!await isScopeActive(scope)) {
        missing.add(scope);
      }
    }

    if (missing.isNotEmpty) {
      throw ConsentRequiredException(
        missingScopes: missing,
        providerId: providerId,
        message:
            'Multimodal ($modality) transmission blocked: explicit user consent '
            'is required for ${missing.map((s) => s.wireName).join(", ")}.',
      );
    }
  }
}
