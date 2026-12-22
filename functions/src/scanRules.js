'use strict';

/**
 * Pure booking state-machine rules for QR check-in / check-out.
 * Evaluated inside a Firestore transaction by index.js; kept free of
 * Firebase dependencies so the rules can be unit tested directly.
 *
 *   confirmed --(host scans, check_in)--> checked_in --(host scans, check_out)--> completed
 *   confirmed --(cancel)--> cancelled          confirmed --(no-show past end)--> expired
 */

const STATUS = Object.freeze({
  CONFIRMED: 'confirmed',
  CHECKED_IN: 'checked_in',
  COMPLETED: 'completed',
  CANCELLED: 'cancelled',
  EXPIRED: 'expired',
});

const MODE = Object.freeze({
  CHECK_IN: 'check_in',
  CHECK_OUT: 'check_out',
});

/** Hosts may check a driver in up to 15 minutes before the slot starts. */
const CHECK_IN_EARLY_WINDOW_MS = 15 * 60 * 1000;

class ScanError extends Error {
  constructor(code, reason, message, { countsAsFailure = false } = {}) {
    super(message);
    this.name = 'ScanError';
    this.code = code; // HttpsError code
    this.reason = reason; // machine-readable reason for the client
    this.countsAsFailure = countsAsFailure; // feeds the brute-force lockout
  }
}

/** Bookings created before the QR feature used 'active'. */
function normalizeStatus(status) {
  if (status === 'active') {
    return STATUS.CONFIRMED;
  }
  return Object.values(STATUS).includes(status) ? status : STATUS.CANCELLED;
}

function isValidMode(mode) {
  return mode === MODE.CHECK_IN || mode === MODE.CHECK_OUT;
}

/**
 * @param {object} params
 * @param {object|null} params.booking Plain booking: { ownerId, renterId, status, startMs, endMs, checkedInAtMs, usedNonces }
 * @param {string} params.scannerUid Authenticated caller (from the ID token, never from the payload).
 * @param {string} params.mode 'check_in' | 'check_out'
 * @param {number} params.scanTimeMs Server time (online) or TOTP step time (offline sync).
 * @param {string} params.nonce Single-use value for this QR frame.
 * @param {string|null} [params.expectedRenterId] Renter id claimed by a signed token.
 * @returns {{ action: string, nextStatus: string, overstay: boolean }}
 */
function evaluateScan({ booking, scannerUid, mode, scanTimeMs, nonce, expectedRenterId = null }) {
  if (!isValidMode(mode)) {
    throw new ScanError('invalid-argument', 'invalid_mode', 'Scan mode must be check_in or check_out.');
  }
  if (!booking) {
    throw new ScanError('not-found', 'booking_not_found', 'This pass does not match any booking.', {
      countsAsFailure: true,
    });
  }
  if (booking.ownerId !== scannerUid) {
    throw new ScanError(
      'permission-denied',
      'not_booking_host',
      'Only the host of this parking space can scan this pass.',
      { countsAsFailure: true },
    );
  }
  if (expectedRenterId !== null && booking.renterId !== expectedRenterId) {
    throw new ScanError('permission-denied', 'renter_mismatch', 'This pass was not issued for this booking.', {
      countsAsFailure: true,
    });
  }
  if (typeof nonce !== 'string' || nonce.length === 0) {
    throw new ScanError('invalid-argument', 'missing_nonce', 'Pass is missing its one-time value.');
  }
  if ((booking.usedNonces ?? []).includes(nonce)) {
    throw new ScanError(
      'already-exists',
      'replayed',
      'This QR code has already been used. Ask the driver to show the refreshed code.',
      { countsAsFailure: true },
    );
  }

  const status = normalizeStatus(booking.status);

  if (mode === MODE.CHECK_IN) {
    if (status === STATUS.CHECKED_IN) {
      throw new ScanError('failed-precondition', 'already_checked_in', 'This driver is already checked in.');
    }
    if (status !== STATUS.CONFIRMED) {
      throw new ScanError('failed-precondition', 'booking_not_active', `This booking is ${status}.`);
    }
    if (scanTimeMs < booking.startMs - CHECK_IN_EARLY_WINDOW_MS) {
      throw new ScanError(
        'failed-precondition',
        'too_early',
        'Too early: check-in opens 15 minutes before the booking starts.',
      );
    }
    if (scanTimeMs > booking.endMs) {
      throw new ScanError('failed-precondition', 'booking_window_closed', 'This booking has already ended.');
    }
    return { action: MODE.CHECK_IN, nextStatus: STATUS.CHECKED_IN, overstay: false };
  }

  if (status === STATUS.CONFIRMED) {
    throw new ScanError('failed-precondition', 'not_checked_in', 'This driver has not checked in yet.');
  }
  if (status !== STATUS.CHECKED_IN) {
    throw new ScanError('failed-precondition', 'booking_not_active', `This booking is ${status}.`);
  }
  if (typeof booking.checkedInAtMs === 'number' && scanTimeMs < booking.checkedInAtMs) {
    throw new ScanError('failed-precondition', 'scan_before_check_in', 'Check-out cannot be earlier than check-in.');
  }
  return { action: MODE.CHECK_OUT, nextStatus: STATUS.COMPLETED, overstay: scanTimeMs > booking.endMs };
}

module.exports = {
  STATUS,
  MODE,
  CHECK_IN_EARLY_WINDOW_MS,
  ScanError,
  normalizeStatus,
  isValidMode,
  evaluateScan,
};
