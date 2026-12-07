# Phase 3 Privacy & Consent Enforcement Report

- **Date:** `2026-12-06`
- **Local Storage:** Drift `privacy_consents` table (`AppDatabase v4`, zero schema churn)
- **Implementation:** `mobile/lib/features/privacy/data/privacy_consent_service.dart` + `SecureAiGatewayClient` + Gateway `x-user-ai-consent` check

---

## 1. Mandatory Explicit Consent Scopes

| Scope (`wireName`) | Purpose | Required When |
| --- | --- | --- |
| `ai_processing` | Explicit permission to process selected study content with cloud AI. | Every cloud AI request. |
| `external_provider_sharing` | Explicit permission to transmit document excerpts via Secure AI Gateway to external providers. | Any request with `includesDocumentContent == true`. |
| `google_ai_studio_free_tier_disclosure` | Explicit acknowledgment that Google AI Studio Free Tier prompts/responses may be reviewed by humans and used to improve Google products. | Any request routed to `google_ai_studio`. |

---

## 2. Defense-in-Depth Enforcement & Revocation Behavior

1. **Client-Side Pre-Transmission Gate (`SecureAiGatewayClient.complete`):**
   - Calls `PrivacyConsentService.assertConsentForTransmission(...)` **before** attestation or any HTTP call.
   - Verified in `phase3_privacy_and_gateway_client_test.dart`: calling `complete(includesDocumentContent: true)` without consent throws `ConsentRequiredException` with **`0` HTTP calls executed**.
   - Verified live on physical Android `SM-S928B`: `consent_blocked_before_grant = true`, `consent_allowed_after_grant = true`, `consent_blocked_after_revoke = true`.
2. **Server-Side Gateway Gate (`gateway/src/index.ts`):**
   - `POST /v1/ai/complete` rejects any request missing `x-user-ai-consent: granted` with `403 USER_CONSENT_REQUIRED` (`gateway_operational.test.ts` Test 4).
3. **No Automatic Document Uploads:**
   - Importing documents into `DocumentKnowledgeRepository` remains 100% local/offline; zero network calls occur during document import, extraction, NLP analysis, or lexical indexing.
4. **Revocation & Effect Explanation (`ConsentRevocationEffect`):**
   - `revokeConsent(scope)` timestamps `revoked_at` in `privacy_consents` (preserving audit history) and returns a structured `ConsentRevocationEffect`:
     - `blocksFutureTransmissions = true`: immediately blocks all future cloud AI requests requiring that scope.
     - `preservesOfflineData = true`: all local flashcards, decks, imported documents, and `FSRS-5` schedules remain 100% intact offline.
     - `deletesPreviouslySentExternalData = false`: explicitly clarifies that local revocation cannot retroactively erase prompts already transmitted to external providers.
