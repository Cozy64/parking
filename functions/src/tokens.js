'use strict';

/**
 * Compact, HMAC-SHA256 signed, short-lived parking pass tokens.
 *
 *   PK1.<base64url(JSON payload)>.<base64url(HMAC-SHA256(key, "PK1." + payload))>
 *
 * Payload: { v, bid (bookingId), uid (renterId), sid (spaceId), iat, exp, n (nonce) }
 *
 * A JWT would also work, but this format drops the redundant JOSE header so
 * the QR code stays small and scans quickly. The signing key only ever lives
 * in Cloud Functions (Secret Manager); the Flutter app just displays tokens.
 */

const crypto = require('node:crypto');

const PASS_PREFIX = 'PK1';
const TOTP_PREFIX = 'PKT1';
const PASS_TOKEN_TTL_SECONDS = 45;
const PASS_REFRESH_SECONDS = 30;
const MAX_CLOCK_SKEW_SECONDS = 5;
const MIN_SIGNING_KEY_LENGTH = 32;
const MAX_QR_LENGTH = 1024;

const ID_PATTERN = /^[A-Za-z0-9_-]{1,128}$/u;
const NONCE_PATTERN = /^[A-Za-z0-9_-]{8,64}$/u;
const TOTP_QR_PATTERN = /^PKT1\.([A-Za-z0-9_-]{1,128})\.(\d{6,10})$/u;

function assertSigningKey(key) {
  if (typeof key !== 'string' || key.length < MIN_SIGNING_KEY_LENGTH) {
    throw new Error(
      `QR signing key must be at least ${MIN_SIGNING_KEY_LENGTH} characters. ` +
        'Set it with: firebase functions:secrets:set QR_SIGNING_KEY',
    );
  }
}

function sign(key, data) {
  return crypto.createHmac('sha256', key).update(data).digest('base64url');
}

function newNonce() {
  return crypto.randomBytes(12).toString('base64url');
}

function signPassToken({ bookingId, renterId, spaceId, nowMs, ttlSeconds = PASS_TOKEN_TTL_SECONDS, nonce }, key) {
  assertSigningKey(key);
  const iat = Math.floor(nowMs / 1000);
  const claims = {
    v: 1,
    bid: bookingId,
    uid: renterId,
    sid: spaceId,
    iat,
    exp: iat + ttlSeconds,
    n: nonce ?? newNonce(),
  };
  const body = Buffer.from(JSON.stringify(claims)).toString('base64url');
  const signature = sign(key, `${PASS_PREFIX}.${body}`);
  return { token: `${PASS_PREFIX}.${body}.${signature}`, claims };
}

function isValidClaims(claims) {
  return (
    claims !== null &&
    typeof claims === 'object' &&
    claims.v === 1 &&
    typeof claims.bid === 'string' &&
    ID_PATTERN.test(claims.bid) &&
    typeof claims.uid === 'string' &&
    claims.uid.length > 0 &&
    claims.uid.length <= 128 &&
    typeof claims.sid === 'string' &&
    ID_PATTERN.test(claims.sid) &&
    Number.isInteger(claims.iat) &&
    Number.isInteger(claims.exp) &&
    claims.exp > claims.iat &&
    typeof claims.n === 'string' &&
    NONCE_PATTERN.test(claims.n)
  );
}

/**
 * Verifies signature first (so a tampered payload is never parsed as trusted),
 * then structure, then the expiry window against SERVER time.
 */
function verifyPassToken(token, key, nowMs) {
  assertSigningKey(key);
  if (typeof token !== 'string' || token.length > MAX_QR_LENGTH) {
    return { ok: false, reason: 'malformed' };
  }
  const parts = token.split('.');
  if (parts.length !== 3 || parts[0] !== PASS_PREFIX || !parts[1] || !parts[2]) {
    return { ok: false, reason: 'malformed' };
  }

  const expected = Buffer.from(sign(key, `${PASS_PREFIX}.${parts[1]}`));
  const provided = Buffer.from(parts[2]);
  if (expected.length !== provided.length || !crypto.timingSafeEqual(expected, provided)) {
    return { ok: false, reason: 'bad_signature' };
  }

  let claims;
  try {
    claims = JSON.parse(Buffer.from(parts[1], 'base64url').toString('utf8'));
  } catch {
    return { ok: false, reason: 'malformed' };
  }
  if (!isValidClaims(claims)) {
    return { ok: false, reason: 'malformed' };
  }

  const nowSeconds = Math.floor(nowMs / 1000);
  if (claims.iat > nowSeconds + MAX_CLOCK_SKEW_SECONDS) {
    return { ok: false, reason: 'not_yet_valid', claims };
  }
  if (nowSeconds > claims.exp) {
    return { ok: false, reason: 'expired', claims };
  }
  return { ok: true, claims };
}

/** Classifies a scanned QR string without trusting any of its contents. */
function parseQrPayload(raw) {
  if (typeof raw !== 'string') {
    return { kind: 'unknown' };
  }
  const value = raw.trim();
  if (value.length === 0 || value.length > MAX_QR_LENGTH) {
    return { kind: 'unknown' };
  }
  if (value.startsWith(`${PASS_PREFIX}.`)) {
    return { kind: 'signed', token: value };
  }
  const totp = TOTP_QR_PATTERN.exec(value);
  if (totp) {
    return { kind: 'totp', bookingId: totp[1], code: totp[2] };
  }
  return { kind: 'unknown' };
}

module.exports = {
  PASS_PREFIX,
  TOTP_PREFIX,
  PASS_TOKEN_TTL_SECONDS,
  PASS_REFRESH_SECONDS,
  MIN_SIGNING_KEY_LENGTH,
  ID_PATTERN,
  signPassToken,
  verifyPassToken,
  parseQrPayload,
  assertSigningKey,
};
