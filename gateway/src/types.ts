export type GatewayOperatingMode = 'FREE_ONLY_MODE';

export type KeySecurityLevel = 'strongbox' | 'tee' | 'software' | 'unknown';

export type ProviderId =
  | 'google_ai_studio'
  | 'groq'
  | 'openrouter'
  | 'unorouter';

export interface Env {
  DB: D1Database;
  CACHE: KVNamespace;
  ENVIRONMENT: string;
  GATEWAY_MODE: string;
  ATTESTATION_MODE?: string; // 'PLAY_INTEGRITY' (default) | 'DIRECT_APK'
  ANDROID_PACKAGE_NAME: string;
  JWT_TTL_SECONDS?: string;
  DAILY_REQUEST_LIMIT?: string;
  DAILY_TOKEN_LIMIT?: string;
  MINUTE_REQUEST_LIMIT?: string;
  ALLOW_SOFTWARE_KEYSTORE_IN_STAGING?: string;
  // Server-side secrets ONLY (never embedded in client or source code):
  JWT_SIGNING_SECRET?: string;
  GOOGLE_AI_STUDIO_API_KEY?: string;
  GROQ_API_KEY?: string;
  OPENROUTER_API_KEY?: string;
  UNOROUTER_API_KEY?: string;
  PLAY_INTEGRITY_SERVICE_ACCOUNT_JSON?: string;
  // Optional upstream URL overrides for isolated staging / mock tests:
  GOOGLE_AI_STUDIO_BASE_URL?: string;
  GROQ_BASE_URL?: string;
  OPENROUTER_BASE_URL?: string;
  UNOROUTER_BASE_URL?: string;
}

export interface JwtClaims {
  sub: string; // install_id
  iss: string;
  aud: string;
  iat: number;
  exp: number;
  jti: string;
  ksl: KeySecurityLevel; // verified key security level
  pk: string; // public_key_sha256
}

export interface PlayIntegrityDecodedPayload {
  requestDetails: {
    requestPackageName: string;
    timestampMillis: string | number;
    nonce: string;
  };
  appIntegrity: {
    appRecognitionVerdict: string;
    packageName?: string;
    certificateSha256Digest?: string[];
    versionCode?: string | number;
  };
  deviceIntegrity: {
    deviceRecognitionVerdict?: string[];
  };
  accountDetails?: {
    appLicensingVerdict?: string;
  };
}

export interface StructuredGatewayLog {
  ts: string;
  level: 'info' | 'warn' | 'error';
  correlation_id: string;
  event: string;
  install_id?: string;
  provider_id?: string;
  model_id?: string;
  status_code?: number;
  latency_ms?: number;
  d1_writes?: number;
  error_code?: string;
  detail?: Record<string, unknown>;
}
