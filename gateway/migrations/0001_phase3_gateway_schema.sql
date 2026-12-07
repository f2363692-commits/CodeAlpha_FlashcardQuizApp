-- Phase 3 Cloudflare D1 Schema: Secure AI Gateway
-- KV is strictly read-only cache; D1 owns all persistent quotas, rate limits, installs, and audit logs.

CREATE TABLE IF NOT EXISTS installs (
  install_id TEXT PRIMARY KEY,
  public_key_spki_b64 TEXT NOT NULL,
  public_key_sha256 TEXT NOT NULL,
  key_security_level TEXT NOT NULL CHECK (key_security_level IN ('strongbox', 'tee', 'software', 'unknown')),
  app_recognition_verdict TEXT NOT NULL,
  device_integrity_json TEXT NOT NULL,
  registered_at INTEGER NOT NULL,
  last_seen_at INTEGER NOT NULL,
  revoked_at INTEGER
);

CREATE TABLE IF NOT EXISTS attestation_challenges (
  nonce TEXT PRIMARY KEY,
  install_id TEXT NOT NULL,
  public_key_sha256 TEXT NOT NULL,
  expires_at INTEGER NOT NULL,
  consumed_at INTEGER,
  created_at INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_attestation_challenges_install
  ON attestation_challenges (install_id, expires_at);

CREATE TABLE IF NOT EXISTS install_quotas (
  install_id TEXT NOT NULL,
  day_bucket TEXT NOT NULL,
  requests_used INTEGER NOT NULL DEFAULT 0,
  requests_limit INTEGER NOT NULL,
  tokens_used INTEGER NOT NULL DEFAULT 0,
  tokens_limit INTEGER NOT NULL,
  minute_bucket INTEGER NOT NULL DEFAULT 0,
  minute_requests INTEGER NOT NULL DEFAULT 0,
  minute_limit INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (install_id, day_bucket)
);

CREATE TABLE IF NOT EXISTS gateway_request_logs (
  correlation_id TEXT PRIMARY KEY,
  install_id TEXT NOT NULL,
  endpoint TEXT NOT NULL,
  provider_id TEXT,
  model_id TEXT,
  policy_mode TEXT NOT NULL,
  selection_reason TEXT,
  failover_type TEXT,
  status_code INTEGER NOT NULL,
  input_tokens INTEGER NOT NULL DEFAULT 0,
  output_tokens INTEGER NOT NULL DEFAULT 0,
  d1_writes_count INTEGER NOT NULL DEFAULT 0,
  latency_ms INTEGER NOT NULL DEFAULT 0,
  error_code TEXT,
  created_at INTEGER NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_gateway_request_logs_install_created
  ON gateway_request_logs (install_id, created_at);
