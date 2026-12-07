import type { JwtClaims } from '../types';

const encoder = new TextEncoder();
const decoder = new TextDecoder();

export function toBase64Url(bytes: Uint8Array): string {
  let binary = '';
  for (let i = 0; i < bytes.length; i++) {
    binary += String.fromCharCode(bytes[i]!);
  }
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '');
}

export function fromBase64Url(input: string): Uint8Array {
  const padded = input.replace(/-/g, '+').replace(/_/g, '/');
  const padLen = (4 - (padded.length % 4)) % 4;
  const base64 = padded + '='.repeat(padLen);
  const binary = atob(base64);
  const out = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    out[i] = binary.charCodeAt(i);
  }
  return out;
}

export function fromBase64(input: string): Uint8Array {
  const normalized = input.replace(/\s+/g, '');
  const binary = atob(normalized);
  const out = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    out[i] = binary.charCodeAt(i);
  }
  return out;
}

export async function sha256Hex(data: string | Uint8Array): Promise<string> {
  const bytes = typeof data === 'string' ? encoder.encode(data) : data;
  const digest = await crypto.subtle.digest('SHA-256', bytes);
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

export function randomNonceBase64Url(byteLength = 32): string {
  const bytes = new Uint8Array(byteLength);
  crypto.getRandomValues(bytes);
  return toBase64Url(bytes);
}

async function importHmacKey(secret: string): Promise<CryptoKey> {
  return crypto.subtle.importKey(
    'raw',
    encoder.encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign', 'verify'],
  );
}

export async function signJwtHs256(
  claims: JwtClaims,
  secret: string,
): Promise<string> {
  const header = { alg: 'HS256', typ: 'JWT' };
  const headerB64 = toBase64Url(encoder.encode(JSON.stringify(header)));
  const payloadB64 = toBase64Url(encoder.encode(JSON.stringify(claims)));
  const signingInput = `${headerB64}.${payloadB64}`;
  const key = await importHmacKey(secret);
  const sig = await crypto.subtle.sign('HMAC', key, encoder.encode(signingInput));
  return `${signingInput}.${toBase64Url(new Uint8Array(sig))}`;
}

export async function verifyJwtHs256(
  token: string,
  secret: string,
  nowSec: number = Math.floor(Date.now() / 1000),
): Promise<{ valid: true; claims: JwtClaims } | { valid: false; reason: string }> {
  const parts = token.split('.');
  if (parts.length !== 3) {
    return { valid: false, reason: 'JWT_MALFORMED' };
  }
  const [headerB64, payloadB64, sigB64] = parts;
  if (!headerB64 || !payloadB64 || !sigB64) {
    return { valid: false, reason: 'JWT_MALFORMED' };
  }

  let header: { alg?: string; typ?: string };
  let claims: JwtClaims;
  try {
    header = JSON.parse(decoder.decode(fromBase64Url(headerB64)));
    claims = JSON.parse(decoder.decode(fromBase64Url(payloadB64)));
  } catch {
    return { valid: false, reason: 'JWT_DECODE_FAILED' };
  }

  if (header.alg !== 'HS256') {
    return { valid: false, reason: 'JWT_UNSUPPORTED_ALG' };
  }

  const key = await importHmacKey(secret);
  const sigBytes = fromBase64Url(sigB64);
  const verified = await crypto.subtle.verify(
    'HMAC',
    key,
    sigBytes,
    encoder.encode(`${headerB64}.${payloadB64}`),
  );
  if (!verified) {
    return { valid: false, reason: 'JWT_INVALID_SIGNATURE' };
  }

  if (typeof claims.exp !== 'number' || nowSec >= claims.exp) {
    return { valid: false, reason: 'JWT_EXPIRED' };
  }
  if (typeof claims.iat !== 'number' || claims.iat > nowSec + 30) {
    return { valid: false, reason: 'JWT_NOT_YET_VALID' };
  }
  if (!claims.sub || !claims.pk) {
    return { valid: false, reason: 'JWT_MISSING_CLAIMS' };
  }

  return { valid: true, claims };
}

/**
 * Converts an ASN.1 DER-encoded ECDSA signature (as produced by Android
 * `Signature.getInstance("SHA256withECDSA")`) to IEEE P1363 raw `r || s`
 * format (64 bytes for P-256) required by Web Crypto `crypto.subtle.verify`.
 * If the input is already 64 bytes (raw P1363), returns it as-is.
 */
export function normalizeEcdsaSignatureToP1363(signature: Uint8Array): Uint8Array | null {
  if (signature.length === 64) {
    return signature;
  }
  if (signature.length < 8 || signature[0] !== 0x30) {
    return null;
  }

  let offset = 1;
  let seqLen = signature[offset++]!;
  if ((seqLen & 0x80) !== 0) {
    const lenBytes = seqLen & 0x7f;
    if (lenBytes === 0 || lenBytes > 2 || offset + lenBytes > signature.length) {
      return null;
    }
    seqLen = 0;
    for (let i = 0; i < lenBytes; i++) {
      seqLen = (seqLen << 8) | signature[offset++]!;
    }
  }

  const readInt = (): Uint8Array | null => {
    if (offset >= signature.length || signature[offset++] !== 0x02) return null;
    if (offset >= signature.length) return null;
    const len = signature[offset++]!;
    if (offset + len > signature.length) return null;
    let slice = signature.subarray(offset, offset + len);
    offset += len;
    // Strip leading zero padding byte if present
    while (slice.length > 32 && slice[0] === 0x00) {
      slice = slice.subarray(1);
    }
    if (slice.length > 32) return null;
    const out = new Uint8Array(32);
    out.set(slice, 32 - slice.length);
    return out;
  };

  const r = readInt();
  const s = readInt();
  if (!r || !s) return null;

  const raw = new Uint8Array(64);
  raw.set(r, 0);
  raw.set(s, 32);
  return raw;
}

export async function verifyEcdsaP256Signature(
  publicKeySpkiBase64: string,
  payload: string | Uint8Array,
  signatureBase64: string,
): Promise<boolean> {
  try {
    const spkiBytes = fromBase64(publicKeySpkiBase64);
    const sigBytes = fromBase64(signatureBase64);
    const rawSig = normalizeEcdsaSignatureToP1363(sigBytes);
    if (!rawSig) return false;

    const publicKey = await crypto.subtle.importKey(
      'spki',
      spkiBytes,
      { name: 'ECDSA', namedCurve: 'P-256' },
      false,
      ['verify'],
    );
    const data = typeof payload === 'string' ? encoder.encode(payload) : payload;
    return await crypto.subtle.verify(
      { name: 'ECDSA', hash: 'SHA-256' },
      publicKey,
      rawSig,
      data,
    );
  } catch {
    return false;
  }
}

export function buildCanonicalRequestSigningPayload(params: {
  method: string;
  path: string;
  timestampSec: string;
  nonce: string;
  bodySha256Hex: string;
}): string {
  return [
    params.method.toUpperCase(),
    params.path,
    params.timestampSec,
    params.nonce,
    params.bodySha256Hex,
  ].join('\n');
}
