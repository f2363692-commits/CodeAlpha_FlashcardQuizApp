import { GatewayError } from '../errors/unified_error_handler';
import type { Env, PlayIntegrityDecodedPayload } from '../types';
import { fromBase64, toBase64Url } from './crypto';

interface GoogleServiceAccount {
  client_email: string;
  private_key: string;
  token_uri?: string;
}

const encoder = new TextEncoder();

function pemPkcs8ToDer(pem: string): Uint8Array {
  const b64 = pem
    .replace(/-----BEGIN PRIVATE KEY-----/g, '')
    .replace(/-----END PRIVATE KEY-----/g, '')
    .replace(/\s+/g, '');
  return fromBase64(b64);
}

async function getGoogleOAuthAccessToken(
  sa: GoogleServiceAccount,
  cache: KVNamespace,
): Promise<string> {
  const cacheKey = `oauth:playintegrity:${sa.client_email}`;
  const cached = await cache.get(cacheKey);
  if (cached) {
    return cached;
  }

  const nowSec = Math.floor(Date.now() / 1000);
  const tokenUri = sa.token_uri || 'https://oauth2.googleapis.com/token';
  const headerB64 = toBase64Url(
    encoder.encode(JSON.stringify({ alg: 'RS256', typ: 'JWT' })),
  );
  const claimB64 = toBase64Url(
    encoder.encode(
      JSON.stringify({
        iss: sa.client_email,
        scope: 'https://www.googleapis.com/auth/playintegrity',
        aud: tokenUri,
        iat: nowSec,
        exp: nowSec + 3600,
      }),
    ),
  );
  const signingInput = `${headerB64}.${claimB64}`;

  const privateKey = await crypto.subtle.importKey(
    'pkcs8',
    pemPkcs8ToDer(sa.private_key),
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['sign'],
  );

  const sig = await crypto.subtle.sign(
    'RSASSA-PKCS1-v1_5',
    privateKey,
    encoder.encode(signingInput),
  );
  const assertion = `${signingInput}.${toBase64Url(new Uint8Array(sig))}`;

  const tokenRes = await fetch(tokenUri, {
    method: 'POST',
    headers: { 'content-type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion,
    }),
  });

  if (!tokenRes.ok) {
    throw new GatewayError(
      502,
      'PLAY_INTEGRITY_OAUTH_FAILED',
      `Failed to obtain Google OAuth2 access token (HTTP ${tokenRes.status}).`,
      true,
    );
  }

  const tokenJson = (await tokenRes.json()) as {
    access_token?: string;
    expires_in?: number;
  };
  if (!tokenJson.access_token) {
    throw new GatewayError(
      502,
      'PLAY_INTEGRITY_OAUTH_EMPTY',
      'Google OAuth2 response did not include an access_token.',
      true,
    );
  }

  // KV read-heavy cache for OAuth access token (expires before actual TTL)
  const ttl = Math.max(60, (tokenJson.expires_in ?? 3600) - 120);
  await cache.put(cacheKey, tokenJson.access_token, { expirationTtl: ttl });
  return tokenJson.access_token;
}

/**
 * Decodes an Android Play Integrity token using Google's official REST API:
 * `POST https://playintegrity.googleapis.com/v1/{packageName}:decodeIntegrityToken`
 */
export async function decodePlayIntegrityTokenWithGoogle(
  integrityToken: string,
  env: Env,
): Promise<PlayIntegrityDecodedPayload> {
  if (!env.PLAY_INTEGRITY_SERVICE_ACCOUNT_JSON) {
    throw new GatewayError(
      503,
      'PLAY_INTEGRITY_DECODER_NOT_CONFIGURED',
      'PLAY_INTEGRITY_SERVICE_ACCOUNT_JSON secret is not configured in Cloudflare Workers.',
      false,
    );
  }

  let sa: GoogleServiceAccount;
  try {
    sa = JSON.parse(env.PLAY_INTEGRITY_SERVICE_ACCOUNT_JSON) as GoogleServiceAccount;
  } catch {
    throw new GatewayError(
      500,
      'PLAY_INTEGRITY_SERVICE_ACCOUNT_INVALID',
      'PLAY_INTEGRITY_SERVICE_ACCOUNT_JSON is not valid JSON.',
      false,
    );
  }

  const accessToken = await getGoogleOAuthAccessToken(sa, env.CACHE);
  const endpoint = `https://playintegrity.googleapis.com/v1/${encodeURIComponent(env.ANDROID_PACKAGE_NAME)}:decodeIntegrityToken`;
  const res = await fetch(endpoint, {
    method: 'POST',
    headers: {
      'content-type': 'application/json',
      authorization: `Bearer ${accessToken}`,
    },
    body: JSON.stringify({ integrity_token: integrityToken }),
  });

  if (!res.ok) {
    throw new GatewayError(
      502,
      'PLAY_INTEGRITY_DECODE_API_ERROR',
      `Google Play Integrity decodeIntegrityToken returned HTTP ${res.status}.`,
      res.status >= 500,
    );
  }

  const body = (await res.json()) as {
    tokenPayloadExternal?: PlayIntegrityDecodedPayload;
  };
  if (!body.tokenPayloadExternal) {
    throw new GatewayError(
      502,
      'PLAY_INTEGRITY_PAYLOAD_MISSING',
      'Google Play Integrity API response missing tokenPayloadExternal.',
      false,
    );
  }
  return body.tokenPayloadExternal;
}
