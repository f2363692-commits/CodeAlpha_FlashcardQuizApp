# Phase 3 Operational Test Report — Cloudflare Workers, D1, KV & Streaming

- **Date:** `2026-12-06`
- **Runtime:** Cloudflare Workers (`workerd` via `@cloudflare/vitest-pool-workers@0.8.71` + `wrangler@4.35.0` + local D1 SQLite + local KV)
- **Fallback Assessment:** **Cloudflare Workers PASSED all mandatory operational tests**; Cloud Run fallback is **not** triggered.

---

## 1. Mandatory Operational Acceptance Test Matrix

| # | Mandatory Operational Test | Test Case (`gateway/test/gateway_operational.test.ts`) | Observed Result | Status |
| --- | --- | --- | --- | --- |
| 1 | **D1 Atomic Quota Updates** | Test 1: Conditional `UPDATE ... WHERE requests_used + 1 <= requests_limit AND tokens_used + ? <= tokens_limit` | Exact reservation (`5/5` requests, `500` tokens), blocks subsequent calls cleanly. | **PASS** |
| 2 | **Concurrent Request Race Conditions** | Test 1: `25` simultaneous `Promise.all` requests against `dailyRequestLimit = 5` | **Exactly `5` allowed, `20` rejected (`429 QUOTA_DAILY_EXCEEDED`), ZERO overshoot (`requests_used == 5`).** | **PASS** |
| 3 | **Rate-Limit Enforcement & Zero KV Writes** | Test 2: `minuteRequestLimit = 3` burst + `vi.spyOn(env.CACHE, 'put')` | 4th request rejected (`429 RATE_LIMIT_MINUTE_EXCEEDED`); **KV `put` called `0` times.** | **PASS** |
| 4 | **D1 Write-Budget Accounting** | Test 7: Steady-state SSE request with `x-d1-writes` header & `gateway_request_logs` | **`d1_writes = 2`** (1 atomic quota UPDATE + 1 audit INSERT), meeting `<= 2` target (`>= 50k` req/day within D1's `100k` free writes/day). | **PASS** |
| 5 | **SSE Streaming Passthrough** | Test 7: Bilingual Arabic + English SSE `ReadableStream` through Worker | `200 text/event-stream`, all Arabic & English chunks streamed cleanly with `x-correlation-id`. | **PASS** |
| 6 | **Large Request / Audio-Streaming Feasibility** | Test 8: `12 MB` (`96 x 128 KB` chunks) streamed through `/v1/staging/stream-passthrough-probe` | `streamed_bytes = 12,582,912`, **`buffered_in_memory = false`**, zero OOM / CPU timeout in `workerd`. *(Note: Live remote edge 25 MB multipart upload to a real STT endpoint remains to be re-verified in Phase 5 when STT is introduced; Cloud Run remains the documented fallback if remote edge limits are exceeded).* | **PASS (Local Staging `workerd`)** |
| 7 | **JWT Expiry & PoP Signature Rejection** | Test 4: Expired JWT + invalid PoP signature | `401 JWT_EXPIRED` and `401 POP_SIGNATURE_INVALID`. | **PASS** |
| 8 | **Invalid Play Integrity Verdict Rejection** | Test 3: `MEETS_BASIC_INTEGRITY` alone, `UNRECOGNIZED_VERSION`, software keystore | Rejected with `403 PLAY_INTEGRITY_BASIC_ONLY_REJECTED`, `403 PLAY_INTEGRITY_APP_UNRECOGNIZED`, `403 KEYSTORE_HARDWARE_BACKING_REQUIRED`. | **PASS** |
| 9 | **Provider Timeout & Retry** | Tests 7 & 10: Upstream `503 -> retry -> 200`, and `AbortError` timeout | Retried once and succeeded on 2nd attempt; timeout returned `504 UPSTREAM_TIMEOUT`. | **PASS** |
| 10 | **Strict Free Mode & Failover Policy** | Tests 5, 6 & 10: Paid, unknown, unverified, expired, disabled, spoofed client pricing, same-model vs different-model | All paid/unverified/spoofed models rejected (`403`); failover policy strictly distinguished. | **PASS** |
| 11 | **Secret Leakage Redaction** | Test 9: `UnifiedErrorHandler.redactSecrets` | All `AIza...`, `gsk_...`, and `Bearer ...` tokens redacted cleanly. | **PASS** |
