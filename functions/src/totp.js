'use strict';

/**
 * RFC 6238 time-based one-time passwords (HMAC-SHA1, 30 s step, 8 digits).
 *
 * Used for the OFFLINE parking pass: when a booking is confirmed, the server
 * generates a per-booking secret readable only by the renter and the host.
 * Both phones can then produce / check rotating codes without connectivity.
 * The Dart implementation in lib/services/totp.dart must stay byte-for-byte
 * compatible; both are tested against the RFC 6238 reference vectors.
 */

const crypto = require('node:crypto');

const TOTP_PERIOD_SECONDS = 30;
const TOTP_DIGITS = 8;
const TOTP_SECRET_BYTES = 20; // 160-bit secret, as recommended by RFC 4226.

const BASE32_ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

function base32Encode(buffer) {
  let bits = 0;
  let value = 0;
  let output = '';
  for (const byte of buffer) {
    value = (value << 8) | byte;
    bits += 8;
    while (bits >= 5) {
      output += BASE32_ALPHABET[(value >>> (bits - 5)) & 31];
      bits -= 5;
    }
  }
  if (bits > 0) {
    output += BASE32_ALPHABET[(value << (5 - bits)) & 31];
  }
  return output;
}

function base32Decode(input) {
  const cleaned = String(input).toUpperCase().replace(/=+$/u, '').replace(/\s+/gu, '');
  let bits = 0;
  let value = 0;
  const bytes = [];
  for (const char of cleaned) {
    const index = BASE32_ALPHABET.indexOf(char);
    if (index === -1) {
      throw new Error(`Invalid base32 character: ${char}`);
    }
    value = (value << 5) | index;
    bits += 5;
    if (bits >= 8) {
      bytes.push((value >>> (bits - 8)) & 0xff);
      bits -= 8;
    }
  }
  return Buffer.from(bytes);
}

function generateTotpSecret() {
  return base32Encode(crypto.randomBytes(TOTP_SECRET_BYTES));
}

function totpStep(epochMs, periodSeconds = TOTP_PERIOD_SECONDS) {
  return Math.floor(epochMs / 1000 / periodSeconds);
}

function hotp(secretBytes, counter, digits = TOTP_DIGITS) {
  const message = Buffer.alloc(8);
  message.writeBigUInt64BE(BigInt(counter));
  const digest = crypto.createHmac('sha1', secretBytes).update(message).digest();
  const offset = digest[digest.length - 1] & 0x0f;
  const binary =
    ((digest[offset] & 0x7f) << 24) |
    (digest[offset + 1] << 16) |
    (digest[offset + 2] << 8) |
    digest[offset + 3];
  return String(binary % 10 ** digits).padStart(digits, '0');
}

function totpCode(secretBase32, step, digits = TOTP_DIGITS) {
  return hotp(base32Decode(secretBase32), step, digits);
}

function constantTimeEqual(a, b) {
  const left = Buffer.from(String(a));
  const right = Buffer.from(String(b));
  if (left.length !== right.length) {
    return false;
  }
  return crypto.timingSafeEqual(left, right);
}

/**
 * Checks [code] against steps centerStep-window .. centerStep+window.
 * Returns the matching step (used as the replay nonce) or null.
 */
function verifyTotp(secretBase32, code, centerStep, window = 1, digits = TOTP_DIGITS) {
  if (typeof code !== 'string' || !/^\d+$/u.test(code) || code.length !== digits) {
    return null;
  }
  const secretBytes = base32Decode(secretBase32);
  let matched = null;
  // Evaluate every candidate (no early exit) to keep timing uniform.
  for (let step = centerStep - window; step <= centerStep + window; step += 1) {
    if (constantTimeEqual(hotp(secretBytes, step, digits), code) && matched === null) {
      matched = step;
    }
  }
  return matched;
}

module.exports = {
  TOTP_PERIOD_SECONDS,
  TOTP_DIGITS,
  base32Encode,
  base32Decode,
  generateTotpSecret,
  totpStep,
  hotp,
  totpCode,
  verifyTotp,
  constantTimeEqual,
};
