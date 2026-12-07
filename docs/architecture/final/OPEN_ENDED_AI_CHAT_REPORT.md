# Open-Ended AI Chat Routing Report (Scenarios A–E)

**Date:** 2026-12-07  
**Core Implementation:** [hybrid_rag_engine.dart](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/rag/data/hybrid_rag_engine.dart) (`answerConversational`), [ai_chat_repository.dart](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/ai_chat/data/ai_chat_repository.dart), [ai_chat_conversation_screen.dart](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/ai_chat/presentation/ai_chat_conversation_screen.dart), [ai_study_assistant_service.dart](file:///E:/Flashcard%20Quiz%20App/mobile/lib/features/study_assistant/data/ai_study_assistant_service.dart).

---

## 1. Root Cause Fixed

Previously, `HybridRagEngine.answerGrounded(...)` always ran document retrieval first and returned `abstained: true` whenever `retrieved.isEmpty`. That caused general questions (Scenario A), pasted-text questions (Scenario B), and out-of-document conversational questions (Scenario D) to never reach `SecureAiGatewayClient`.

---

## 2. Five-Scenario Routing Matrix

| Scenario | Trigger Condition | Runtime Path Implemented | Citations Policy | Verified In |
|---|---|---|---|---|
| **A: General Question (No Doc)** | `documentIds` empty | Sent directly to `SecureAiGatewayClient.complete` using approved free model + Arabic/English directive | `[]` (no fabricated doc citations) | `final_open_ended_arabic_ai_routing_test.dart` |
| **B: Pasted Text (No Upload)** | User pastes text in chat/assistant without uploading a file | Pasted text treated as conversational context; sent directly to approved free model | `[]` (no upload required) | `final_open_ended_arabic_ai_routing_test.dart` |
| **C: Uploaded Docs + Relevant Chunks** | `retrieve(...)` returns chunks above threshold | Sends chunks + conversation history + language directive to approved free model; allows natural explanation/discussion | Strictly validated against retrieved `chunk_id`s | `final_open_ended_arabic_ai_routing_test.dart` + `SM-S928B` |
| **D: Uploaded Docs, No Relevant Passage** | `documentIds` non-empty, `retrieve(...)` returns `0` hits | Explicitly discloses document lacks evidence, then answers from general knowledge via approved free model | `[]` (zero invented citations; clear separation) | `final_open_ended_arabic_ai_routing_test.dart` |
| **E: Follow-Up & Continuous Discussion** | Subsequent turns in same conversation | Passes up to 10 prior turns (`conversationHistory`) to gateway; suggestion chips are optional shortcuts only | Preserved per turn in SQLite `chat_messages` | `final_open_ended_arabic_ai_routing_test.dart` + `SM-S928B` |
