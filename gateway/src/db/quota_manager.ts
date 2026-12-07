export interface QuotaConfig {
  dailyRequestLimit: number;
  dailyTokenLimit: number;
  minuteRequestLimit: number;
}

export interface QuotaReservationResult {
  allowed: boolean;
  reasonCode: 'OK' | 'RATE_LIMIT_MINUTE_EXCEEDED' | 'QUOTA_DAILY_EXCEEDED';
  d1WritesCount: number;
  snapshot: QuotaSnapshot;
}

export interface QuotaSnapshot {
  installId: string;
  dayBucket: string;
  requestsUsed: number;
  requestsLimit: number;
  tokensUsed: number;
  tokensLimit: number;
  minuteRequests: number;
  minuteLimit: number;
}

export function getUtcDayBucket(nowMs: number = Date.now()): string {
  return new Date(nowMs).toISOString().slice(0, 10);
}

export function getUtcMinuteBucket(nowMs: number = Date.now()): number {
  return Math.floor(nowMs / 60000);
}

/**
 * D1 Atomic Quota & Rate-Limit Manager.
 *
 * Strictly uses Cloudflare D1 conditional SQL updates.
 * Cloudflare KV is NEVER written for quota or rate-limit counters.
 *
 * Write-budget target: <= 2 D1 writes per request (1 atomic reservation update
 * + 1 request audit log insert; token reconciliation uses 0 extra writes when
 * estimated == actual or 1 optional lightweight delta update).
 */
export class D1QuotaManager {
  constructor(
    private readonly db: D1Database,
    private readonly config: QuotaConfig,
  ) {}

  /**
   * Atomically reserves 1 request + estimated server-computed tokens.
   * Conditional WHERE clause guarantees zero overshoot under concurrent requests.
   */
  async reserveQuotaAtomic(
    installId: string,
    estimatedTokens: number,
    nowMs: number = Date.now(),
  ): Promise<QuotaReservationResult> {
    const dayBucket = getUtcDayBucket(nowMs);
    const minuteBucket = getUtcMinuteBucket(nowMs);
    const safeEstTokens = Math.max(1, Math.floor(estimatedTokens));

    // Ensure row exists without overwriting existing counters (0 changes if already present).
    const insertRes = await this.db
      .prepare(
        `INSERT OR IGNORE INTO install_quotas (
          install_id, day_bucket, requests_used, requests_limit,
          tokens_used, tokens_limit, minute_bucket, minute_requests, minute_limit, updated_at
        ) VALUES (?, ?, 0, ?, 0, ?, ?, 0, ?, ?)`,
      )
      .bind(
        installId,
        dayBucket,
        this.config.dailyRequestLimit,
        this.config.dailyTokenLimit,
        minuteBucket,
        this.config.minuteRequestLimit,
        nowMs,
      )
      .run();

    let d1Writes = insertRes.meta.changes ?? 0;

    // Atomic conditional UPDATE: only succeeds if BOTH daily quota AND per-minute rate limit have room.
    const updateRes = await this.db
      .prepare(
        `UPDATE install_quotas
         SET
           requests_used = requests_used + 1,
           tokens_used = tokens_used + ?,
           minute_requests = CASE
             WHEN minute_bucket = ? THEN minute_requests + 1
             ELSE 1
           END,
           minute_bucket = ?,
           updated_at = ?
         WHERE install_id = ?
           AND day_bucket = ?
           AND requests_used + 1 <= requests_limit
           AND tokens_used + ? <= tokens_limit
           AND (
             (minute_bucket = ? AND minute_requests + 1 <= minute_limit)
             OR minute_bucket != ?
           )`,
      )
      .bind(
        safeEstTokens,
        minuteBucket,
        minuteBucket,
        nowMs,
        installId,
        dayBucket,
        safeEstTokens,
        minuteBucket,
        minuteBucket,
      )
      .run();

    const updatedRows = updateRes.meta.changes ?? 0;
    d1Writes += updatedRows;

    const snapshot = await this.getQuotaSnapshot(installId, nowMs);

    if (updatedRows === 1) {
      return {
        allowed: true,
        reasonCode: 'OK',
        d1WritesCount: d1Writes,
        snapshot,
      };
    }

    const minuteExceeded =
      snapshot.minuteRequests >= snapshot.minuteLimit &&
      snapshot.requestsUsed < snapshot.requestsLimit &&
      snapshot.tokensUsed + safeEstTokens <= snapshot.tokensLimit;

    return {
      allowed: false,
      reasonCode: minuteExceeded
        ? 'RATE_LIMIT_MINUTE_EXCEEDED'
        : 'QUOTA_DAILY_EXCEEDED',
      d1WritesCount: d1Writes,
      snapshot,
    };
  }

  /**
   * Reconciles server-observed provider tokens against the initial reservation.
   * Never trusts client-supplied token counts.
   */
  async reconcileTokenDelta(
    installId: string,
    reservedTokens: number,
    actualTotalTokens: number,
    nowMs: number = Date.now(),
  ): Promise<number> {
    const delta = Math.floor(actualTotalTokens) - Math.floor(reservedTokens);
    if (delta === 0) return 0;

    const dayBucket = getUtcDayBucket(nowMs);
    const res = await this.db
      .prepare(
        `UPDATE install_quotas
         SET tokens_used = MAX(0, tokens_used + ?), updated_at = ?
         WHERE install_id = ? AND day_bucket = ?`,
      )
      .bind(delta, nowMs, installId, dayBucket)
      .run();

    return res.meta.changes ?? 0;
  }

  async getQuotaSnapshot(
    installId: string,
    nowMs: number = Date.now(),
  ): Promise<QuotaSnapshot> {
    const dayBucket = getUtcDayBucket(nowMs);
    const minuteBucket = getUtcMinuteBucket(nowMs);
    const row = await this.db
      .prepare(
        `SELECT install_id, day_bucket, requests_used, requests_limit,
                tokens_used, tokens_limit, minute_bucket, minute_requests, minute_limit
         FROM install_quotas
         WHERE install_id = ? AND day_bucket = ?`,
      )
      .bind(installId, dayBucket)
      .first<{
        install_id: string;
        day_bucket: string;
        requests_used: number;
        requests_limit: number;
        tokens_used: number;
        tokens_limit: number;
        minute_bucket: number;
        minute_requests: number;
        minute_limit: number;
      }>();

    if (!row) {
      return {
        installId,
        dayBucket,
        requestsUsed: 0,
        requestsLimit: this.config.dailyRequestLimit,
        tokensUsed: 0,
        tokensLimit: this.config.dailyTokenLimit,
        minuteRequests: 0,
        minuteLimit: this.config.minuteRequestLimit,
      };
    }

    return {
      installId: row.install_id,
      dayBucket: row.day_bucket,
      requestsUsed: row.requests_used,
      requestsLimit: row.requests_limit,
      tokensUsed: row.tokens_used,
      tokensLimit: row.tokens_limit,
      minuteRequests: row.minute_bucket === minuteBucket ? row.minute_requests : 0,
      minuteLimit: row.minute_limit,
    };
  }
}
