'use strict';

/**
 * Sliding-window lockout used to stop brute-forcing of pass tokens / TOTP codes.
 *  - Per scanner account: repeated invalid scans lock that account's scanner.
 *  - Per booking: repeated wrong TOTP codes lock verification for that booking
 *    (an 8-digit code has 10^8 possibilities, so 5 tries per 15 min is ample).
 */

const SCANNER_LIMIT = Object.freeze({ maxFailures: 10, windowMs: 10 * 60 * 1000, lockMs: 15 * 60 * 1000 });
const BOOKING_LIMIT = Object.freeze({ maxFailures: 5, windowMs: 15 * 60 * 1000, lockMs: 15 * 60 * 1000 });

function isLocked(state, nowMs) {
  return Boolean(state) && typeof state.lockedUntilMs === 'number' && state.lockedUntilMs > nowMs;
}

function registerFailure(state, nowMs, limit) {
  const previous = state ?? {};
  let windowStartMs = typeof previous.windowStartMs === 'number' ? previous.windowStartMs : nowMs;
  let failures = typeof previous.failures === 'number' ? previous.failures : 0;
  if (nowMs - windowStartMs > limit.windowMs) {
    windowStartMs = nowMs;
    failures = 0;
  }
  failures += 1;
  const lockedUntilMs =
    failures >= limit.maxFailures
      ? nowMs + limit.lockMs
      : typeof previous.lockedUntilMs === 'number'
        ? previous.lockedUntilMs
        : 0;
  return { windowStartMs, failures, lockedUntilMs, lastFailureAtMs: nowMs };
}

function lockMessage(state, nowMs) {
  const minutes = Math.max(1, Math.ceil((state.lockedUntilMs - nowMs) / 60000));
  return `Too many invalid scans. Try again in ${minutes} minute${minutes === 1 ? '' : 's'}.`;
}

module.exports = { SCANNER_LIMIT, BOOKING_LIMIT, isLocked, registerFailure, lockMessage };
