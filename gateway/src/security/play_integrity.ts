import type { KeySecurityLevel, PlayIntegrityDecodedPayload } from '../types';

export interface PlayIntegrityPolicyConfig {
  expectedPackageName: string;
  expectedNonce: string;
  maxTimestampSkewMs: number;
  nowMs: number;
  allowSoftwareKeystore: boolean;
}

export interface PlayIntegrityValidationResult {
  valid: boolean;
  reasonCode: string;
  appRecognitionVerdict?: string;
  deviceRecognitionVerdicts: string[];
  hardwareBackedKey: boolean;
}

/**
 * Enforces strict production Android Play Integrity & Keystore verification policy:
 * - Package name MUST match `com.flashcardquiz.flashcard_quiz_app`
 * - Nonce MUST match server-issued challenge bound to install_public_key_sha256
 * - Timestamp MUST be fresh (<= 120s)
 * - appRecognitionVerdict MUST be `PLAY_RECOGNIZED`
 * - deviceRecognitionVerdict MUST contain `MEETS_DEVICE_INTEGRITY` (or `MEETS_STRONG_INTEGRITY`)
 * - `MEETS_BASIC_INTEGRITY` alone is EXPLICITLY REJECTED
 * - Key security level MUST be verified (`strongbox` or `tee`; `software` rejected unless explicitly permitted)
 */
export function validatePlayIntegrityVerdict(
  payload: PlayIntegrityDecodedPayload,
  keySecurityLevel: KeySecurityLevel,
  config: PlayIntegrityPolicyConfig,
): PlayIntegrityValidationResult {
  const verdicts = payload.deviceIntegrity?.deviceRecognitionVerdict ?? [];
  const appVerdict = payload.appIntegrity?.appRecognitionVerdict ?? 'UNEVALUATED';

  if (payload.requestDetails?.requestPackageName !== config.expectedPackageName) {
    return {
      valid: false,
      reasonCode: 'PLAY_INTEGRITY_PACKAGE_MISMATCH',
      appRecognitionVerdict: appVerdict,
      deviceRecognitionVerdicts: verdicts,
      hardwareBackedKey: keySecurityLevel === 'strongbox' || keySecurityLevel === 'tee',
    };
  }

  if (payload.requestDetails?.nonce !== config.expectedNonce) {
    return {
      valid: false,
      reasonCode: 'PLAY_INTEGRITY_NONCE_MISMATCH',
      appRecognitionVerdict: appVerdict,
      deviceRecognitionVerdicts: verdicts,
      hardwareBackedKey: keySecurityLevel === 'strongbox' || keySecurityLevel === 'tee',
    };
  }

  const ts = Number(payload.requestDetails?.timestampMillis);
  if (!Number.isFinite(ts) || Math.abs(config.nowMs - ts) > config.maxTimestampSkewMs) {
    return {
      valid: false,
      reasonCode: 'PLAY_INTEGRITY_TIMESTAMP_EXPIRED',
      appRecognitionVerdict: appVerdict,
      deviceRecognitionVerdicts: verdicts,
      hardwareBackedKey: keySecurityLevel === 'strongbox' || keySecurityLevel === 'tee',
    };
  }

  if (appVerdict !== 'PLAY_RECOGNIZED') {
    return {
      valid: false,
      reasonCode: 'PLAY_INTEGRITY_APP_UNRECOGNIZED',
      appRecognitionVerdict: appVerdict,
      deviceRecognitionVerdicts: verdicts,
      hardwareBackedKey: keySecurityLevel === 'strongbox' || keySecurityLevel === 'tee',
    };
  }

  const meetsDevice =
    verdicts.includes('MEETS_DEVICE_INTEGRITY') ||
    verdicts.includes('MEETS_STRONG_INTEGRITY');

  if (!meetsDevice) {
    const basicOnly = verdicts.includes('MEETS_BASIC_INTEGRITY');
    return {
      valid: false,
      reasonCode: basicOnly
        ? 'PLAY_INTEGRITY_BASIC_ONLY_REJECTED'
        : 'PLAY_INTEGRITY_DEVICE_INTEGRITY_FAILED',
      appRecognitionVerdict: appVerdict,
      deviceRecognitionVerdicts: verdicts,
      hardwareBackedKey: keySecurityLevel === 'strongbox' || keySecurityLevel === 'tee',
    };
  }

  const hardwareBackedKey =
    keySecurityLevel === 'strongbox' || keySecurityLevel === 'tee';

  if (!hardwareBackedKey && !config.allowSoftwareKeystore) {
    return {
      valid: false,
      reasonCode: 'KEYSTORE_HARDWARE_BACKING_REQUIRED',
      appRecognitionVerdict: appVerdict,
      deviceRecognitionVerdicts: verdicts,
      hardwareBackedKey: false,
    };
  }

  return {
    valid: true,
    reasonCode: 'OK',
    appRecognitionVerdict: appVerdict,
    deviceRecognitionVerdicts: verdicts,
    hardwareBackedKey,
  };
}
