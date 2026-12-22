'use strict';

/**
 * ParkShare Cloud Functions.
 *
 * Security model (see docs/parking_pass_security.md):
 *  - All booking state transitions happen here, inside Firestore transactions.
 *    Firestore rules make bookings read-only for clients.
 *  - Online passes are short-lived HMAC-signed tokens; the key never leaves
 *    Secret Manager.
 *  - Offline passes are RFC 6238 TOTP codes from a per-booking secret that only
 *    the renter and the host can read.
 *  - Every successful scan consumes a nonce, so a QR frame works exactly once.
 *  - Time windows are always evaluated with server time (Date.now() here).
 */

const { initializeApp } = require('firebase-admin/app');
const { getFirestore, FieldValue, Timestamp } = require('firebase-admin/firestore');
const { onCall, HttpsError } = require('firebase-functions/v2/https');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { setGlobalOptions } = require('firebase-functions/v2');
const { defineSecret } = require('firebase-functions/params');
const logger = require('firebase-functions/logger');

const {
  ID_PATTERN,
  PASS_REFRESH_SECONDS,
  signPassToken,
  verifyPassToken,
  parseQrPayload,
} = require('./src/tokens');
const {
  TOTP_DIGITS,
  TOTP_PERIOD_SECONDS,
  generateTotpSecret,
  totpStep,
  totpCode,
  verifyTotp,
  constantTimeEqual,
} = require('./src/totp');
const { STATUS, MODE, ScanError, normalizeStatus, isValidMode, evaluateScan } = require('./src/scanRules');
const { SCANNER_LIMIT, BOOKING_LIMIT, isLocked, registerFailure, lockMessage } = require('./src/rateLimit');
const { parseLocation, assessLocation } = require('./src/geo');

const REGION = 'asia-southeast1';
const MAX_BOOKING_HOURS = 24;
const MAX_ADVANCE_BOOKING_MS = 7 * 24 * 60 * 60 * 1000;
const START_TIME_TOLERANCE_MS = 5 * 60 * 1000;
const OFFLINE_SYNC_MAX_AGE_MS = 48 * 60 * 60 * 1000;
const MAX_OFFLINE_SCANS_PER_SYNC = 20;
const PLATE_PATTERN = /^[A-Z0-9][A-Z0-9 -]{1,14}$/u;

setGlobalOptions({ region: REGION, maxInstances: 10 });
initializeApp();

const db = getFirestore();
const QR_SIGNING_KEY = defineSecret('QR_SIGNING_KEY');

const bookingsCol = () => db.collection('bookings');
const spacesCol = () => db.collection('parking_spaces');
const guardsCol = () => db.collection('scan_guards');

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

function requireAuth(request) {
  const uid = request.auth?.uid;
  if (!uid) {
    throw new HttpsError('unauthenticated', 'Please sign in first.');
  }
  return uid;
}

function requireId(value, field) {
  if (typeof value !== 'string' || !ID_PATTERN.test(value)) {
    throw new HttpsError('invalid-argument', `A valid ${field} is required.`);
  }
  return value;
}

function toMillis(value) {
  if (value instanceof Timestamp) {
    return value.toMillis();
  }
  if (value && typeof value.toMillis === 'function') {
    return value.toMillis();
  }
  return typeof value === 'number' ? value : null;
}

function plainBooking(snapshot) {
  if (!snapshot.exists) {
    return null;
  }
  const data = snapshot.data();
  return {
    id: snapshot.id,
    ...data,
    status: normalizeStatus(data.status),
    startMs: toMillis(data.startTime) ?? 0,
    endMs: toMillis(data.endTime) ?? 0,
    checkedInAtMs: toMillis(data.checkedInAt),
    usedNonces: Array.isArray(data.usedNonces) ? data.usedNonces : [],
  };
}

function signingKey() {
  const key = QR_SIGNING_KEY.value();
  if (typeof key !== 'string' || key.length < 32) {
    logger.error('QR_SIGNING_KEY secret is missing or shorter than 32 characters.');
    throw new HttpsError('internal', 'Parking passes are not configured on the server.');
  }
  return key;
}

function displayName(token) {
  if (typeof token.name === 'string' && token.name.trim()) {
    return token.name.trim().slice(0, 80);
  }
  if (typeof token.email === 'string' && token.email.includes('@')) {
    return token.email.split('@')[0].slice(0, 80);
  }
  return 'Driver';
}

function addEvent(tx, bookingRef, event) {
  tx.set(bookingRef.collection('events').doc(), { ...event, at: FieldValue.serverTimestamp() });
}

function releaseSpace(tx, spaceSnap, bookingId) {
  if (spaceSnap?.exists && spaceSnap.get('activeBookingId') === bookingId) {
    tx.update(spaceSnap.ref, { activeBookingId: null, updatedAt: FieldValue.serverTimestamp() });
  }
}

async function recordScannerFailure(uid, nowMs, reason) {
  const guardRef = guardsCol().doc(uid);
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(guardRef);
    tx.set(guardRef, { ...registerFailure(snap.data(), nowMs, SCANNER_LIMIT), lastReason: reason });
  });
  logger.warn('Rejected parking pass scan', { uid, reason });
}

async function assertScannerNotLocked(uid, nowMs) {
  const guard = (await guardsCol().doc(uid).get()).data();
  if (isLocked(guard, nowMs)) {
    throw new HttpsError('resource-exhausted', lockMessage(guard, nowMs), { reason: 'scanner_locked' });
  }
}

// ---------------------------------------------------------------------------
// Core: atomic scan transaction shared by online and offline verification
// ---------------------------------------------------------------------------

/**
 * @param {object} p
 * @param {string} p.uid Scanner (host) uid from the verified ID token.
 * @param {string} p.bookingId
 * @param {string} p.mode 'check_in' | 'check_out'
 * @param {number} p.nowMs Server time.
 * @param {object|null} p.scanLocation
 * @param {object} p.credential
 *   { type: 'signed', nonce, expectedRenterId }
 *   { type: 'totp_window', code }          online TOTP, checked against server time
 *   { type: 'totp_step', code, step }      offline TOTP synced later
 */
async function runScanTransaction({ uid, bookingId, mode, nowMs, scanLocation, credential, offlineScanId = null }) {
  const guardRef = guardsCol().doc(uid);
  const bookingRef = bookingsCol().doc(bookingId);
  const secretRef = bookingRef.collection('private').doc('qr');

  const outcome = await db.runTransaction(async (tx) => {
    // ---- Reads (all reads must precede writes in a transaction) ----
    const [guardSnap, bookingSnap] = await Promise.all([tx.get(guardRef), tx.get(bookingRef)]);
    const guard = guardSnap.data();
    const booking = plainBooking(bookingSnap);
    const isHost = booking !== null && booking.ownerId === uid;
    const needsSecret = credential.type !== 'signed' && isHost;
    const [secretSnap, spaceSnap] = await Promise.all([
      needsSecret ? tx.get(secretRef) : Promise.resolve(null),
      isHost && booking.spaceId ? tx.get(spacesCol().doc(booking.spaceId)) : Promise.resolve(null),
    ]);

    // ---- Failure helper: persists lockout counters, then reports the error ----
    const fail = (code, reason, message, { countScanner = true, countBooking = false } = {}) => {
      if (countScanner) {
        tx.set(guardRef, { ...registerFailure(guard, nowMs, SCANNER_LIMIT), lastReason: reason });
      }
      if (countBooking && isHost) {
        tx.update(bookingRef, { scanGuard: registerFailure(booking.scanGuard, nowMs, BOOKING_LIMIT) });
      }
      return { error: { code, reason, message } };
    };

    if (isLocked(guard, nowMs)) {
      return { error: { code: 'resource-exhausted', reason: 'scanner_locked', message: lockMessage(guard, nowMs) } };
    }
    if (isHost && isLocked(booking.scanGuard, nowMs)) {
      return {
        error: { code: 'resource-exhausted', reason: 'booking_locked', message: lockMessage(booking.scanGuard, nowMs) },
      };
    }

    // Ownership is checked BEFORE any TOTP comparison so that non-hosts
    // cannot use this endpoint to brute-force someone else's codes.
    if (!booking) {
      return fail('not-found', 'booking_not_found', 'This pass does not match any booking.');
    }
    if (!isHost) {
      return fail('permission-denied', 'not_booking_host', 'Only the host of this parking space can scan this pass.');
    }

    // ---- Credential verification -> single-use nonce + scan time ----
    let nonce;
    let scanTimeMs = nowMs;
    let verification;
    let expectedRenterId = null;

    if (credential.type === 'signed') {
      nonce = `s:${credential.nonce}`;
      expectedRenterId = credential.expectedRenterId;
      verification = 'signed_token';
    } else {
      const secret = secretSnap?.get('totpSecret');
      if (typeof secret !== 'string') {
        return fail('failed-precondition', 'no_offline_secret', 'This booking has no offline pass secret.', {
          countScanner: false,
        });
      }
      if (credential.type === 'totp_window') {
        const step = verifyTotp(secret, credential.code, totpStep(nowMs), 1);
        if (step === null) {
          return fail('permission-denied', 'bad_totp', 'Invalid or expired offline code.', { countBooking: true });
        }
        nonce = `t:${step}`;
        verification = 'online_totp';
      } else {
        if (!constantTimeEqual(totpCode(secret, credential.step), credential.code)) {
          return fail('permission-denied', 'bad_totp', 'Offline code does not match its scan time.', {
            countBooking: true,
          });
        }
        nonce = `t:${credential.step}`;
        scanTimeMs = credential.step * TOTP_PERIOD_SECONDS * 1000;
        verification = 'offline_totp';
      }
    }

    // ---- State machine, time window, replay protection ----
    let decision;
    try {
      decision = evaluateScan({ booking, scannerUid: uid, mode, scanTimeMs, nonce, expectedRenterId });
    } catch (error) {
      if (error instanceof ScanError) {
        return fail(error.code, error.reason, error.message, {
          countScanner: error.countsAsFailure,
          countBooking: error.countsAsFailure,
        });
      }
      throw error;
    }

    // ---- Writes ----
    const space = spaceSnap?.exists ? spaceSnap.data() : null;
    const geo = assessLocation(space, scanLocation);
    const scanTimestamp =
      verification === 'offline_totp' ? Timestamp.fromMillis(scanTimeMs) : FieldValue.serverTimestamp();
    const scanRecord = {
      mode,
      verification,
      scannedBy: uid,
      scannedAt: scanTimestamp,
      location: scanLocation,
      distanceMeters: geo.distanceMeters,
      locationFlagged: geo.flagged,
    };

    const update = {
      status: decision.nextStatus,
      usedNonces: FieldValue.arrayUnion(nonce),
      lastScan: scanRecord,
      updatedAt: FieldValue.serverTimestamp(),
    };
    if (decision.action === MODE.CHECK_IN) {
      update.checkedInAt = scanTimestamp;
      update.checkInVerification = verification;
    } else {
      update.checkedOutAt = scanTimestamp;
      update.checkoutMethod = 'qr_scan';
      update.overstay = decision.overstay;
    }
    if (geo.flagged) {
      update.locationFlagged = true;
    }
    if (verification === 'offline_totp') {
      update.lastOfflineSyncAt = FieldValue.serverTimestamp();
    }
    tx.update(bookingRef, update);

    if (decision.action === MODE.CHECK_OUT) {
      releaseSpace(tx, spaceSnap, bookingId);
    }
    addEvent(tx, bookingRef, {
      type: decision.action,
      by: uid,
      verification,
      scanTimeMs,
      offlineScanId,
      location: scanLocation,
      distanceMeters: geo.distanceMeters,
      locationFlagged: geo.flagged,
      overstay: decision.overstay,
    });

    return {
      result: {
        action: decision.action,
        status: decision.nextStatus,
        bookingId,
        renterName: booking.renterName ?? 'Driver',
        vehiclePlate: booking.vehiclePlate ?? '',
        spaceTitle: booking.spaceTitle ?? '',
        verification,
        locationFlagged: geo.flagged,
        distanceMeters: geo.distanceMeters,
        overstay: decision.overstay,
        scanTimeMs,
        serverTimeMs: nowMs,
      },
    };
  });

  if (outcome.error) {
    logger.warn('Parking pass scan rejected', { uid, bookingId, mode, reason: outcome.error.reason });
    throw new HttpsError(outcome.error.code, outcome.error.message, { reason: outcome.error.reason });
  }
  logger.info('Parking pass scan accepted', { uid, bookingId, mode, verification: outcome.result.verification });
  return outcome.result;
}

// ---------------------------------------------------------------------------
// Callable: createBooking
// ---------------------------------------------------------------------------

exports.createBooking = onCall(async (request) => {
  const uid = requireAuth(request);
  const data = request.data ?? {};
  const spaceId = requireId(data.spaceId, 'spaceId');
  const hours = data.hours;
  if (!Number.isInteger(hours) || hours < 1 || hours > MAX_BOOKING_HOURS) {
    throw new HttpsError('invalid-argument', `Rental duration must be 1-${MAX_BOOKING_HOURS} hours.`);
  }
  const vehiclePlate = typeof data.vehiclePlate === 'string' ? data.vehiclePlate.trim().toUpperCase() : '';
  if (!PLATE_PATTERN.test(vehiclePlate)) {
    throw new HttpsError('invalid-argument', 'Enter a valid vehicle license plate.');
  }

  const nowMs = Date.now();
  let startMs = nowMs;
  if (data.startAtMs !== undefined && data.startAtMs !== null) {
    if (typeof data.startAtMs !== 'number' || !Number.isFinite(data.startAtMs)) {
      throw new HttpsError('invalid-argument', 'Invalid start time.');
    }
    if (data.startAtMs < nowMs - START_TIME_TOLERANCE_MS) {
      throw new HttpsError('invalid-argument', 'The start time is in the past.');
    }
    if (data.startAtMs > nowMs + MAX_ADVANCE_BOOKING_MS) {
      throw new HttpsError('invalid-argument', 'Bookings can be made up to 7 days ahead.');
    }
    startMs = Math.max(nowMs, Math.floor(data.startAtMs));
  }
  const endMs = startMs + hours * 60 * 60 * 1000;

  const spaceRef = spacesCol().doc(spaceId);
  const bookingRef = bookingsCol().doc();
  const result = await db.runTransaction(async (tx) => {
    const spaceSnap = await tx.get(spaceRef);
    if (!spaceSnap.exists) {
      throw new HttpsError('not-found', 'This parking space is no longer listed.');
    }
    const space = spaceSnap.data();
    if (space.ownerId === uid) {
      throw new HttpsError('failed-precondition', 'You cannot rent your own parking space.');
    }
    if (space.isListed === false) {
      throw new HttpsError('failed-precondition', 'The host has paused this parking space.');
    }
    if (space.activeBookingId) {
      throw new HttpsError('failed-precondition', 'Someone else just rented this parking space.');
    }
    const hourlyRate = Number(space.hourlyRate);
    if (!(hourlyRate > 0)) {
      throw new HttpsError('failed-precondition', 'This parking space has no valid price.');
    }
    // Price is computed server-side; the client never supplies it.
    const totalPrice = Math.round(hourlyRate * hours * 100) / 100;

    tx.set(bookingRef, {
      spaceId,
      spaceTitle: space.title ?? '',
      spaceAddress: space.address ?? '',
      ownerId: space.ownerId,
      ownerName: space.ownerName ?? 'Host',
      renterId: uid,
      renterName: displayName(request.auth.token),
      renterEmail: request.auth.token.email ?? '',
      vehiclePlate,
      hours,
      hourlyRate,
      totalPrice,
      startTime: Timestamp.fromMillis(startMs),
      endTime: Timestamp.fromMillis(endMs),
      status: STATUS.CONFIRMED,
      usedNonces: [],
      checkedInAt: null,
      checkedOutAt: null,
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    // Per-booking TOTP secret for offline passes (renter + host readable only).
    tx.set(bookingRef.collection('private').doc('qr'), {
      totpSecret: generateTotpSecret(),
      algorithm: 'SHA1',
      digits: TOTP_DIGITS,
      period: TOTP_PERIOD_SECONDS,
      renterId: uid,
      ownerId: space.ownerId,
      createdAt: FieldValue.serverTimestamp(),
    });
    tx.update(spaceRef, { activeBookingId: bookingRef.id, updatedAt: FieldValue.serverTimestamp() });
    addEvent(tx, bookingRef, { type: 'booked', by: uid, startTimeMs: startMs, endTimeMs: endMs });
    return { totalPrice };
  });

  return {
    bookingId: bookingRef.id,
    status: STATUS.CONFIRMED,
    startTimeMs: startMs,
    endTimeMs: endMs,
    totalPrice: result.totalPrice,
  };
});

// ---------------------------------------------------------------------------
// Callable: issueParkingPass (renter) - short-lived signed QR token
// ---------------------------------------------------------------------------

exports.issueParkingPass = onCall({ secrets: [QR_SIGNING_KEY] }, async (request) => {
  const uid = requireAuth(request);
  const bookingId = requireId(request.data?.bookingId, 'bookingId');
  const booking = plainBooking(await bookingsCol().doc(bookingId).get());
  if (!booking) {
    throw new HttpsError('not-found', 'Booking not found.');
  }
  if (booking.renterId !== uid) {
    throw new HttpsError('permission-denied', 'Only the driver who booked can open this pass.');
  }
  if (booking.status !== STATUS.CONFIRMED && booking.status !== STATUS.CHECKED_IN) {
    throw new HttpsError('failed-precondition', `This booking is ${booking.status}.`, { reason: 'booking_not_active' });
  }
  const nowMs = Date.now();
  if (booking.status === STATUS.CONFIRMED && nowMs > booking.endMs) {
    throw new HttpsError('failed-precondition', 'This booking has already ended.', { reason: 'booking_window_closed' });
  }

  const { token, claims } = signPassToken(
    { bookingId, renterId: uid, spaceId: booking.spaceId, nowMs },
    signingKey(),
  );
  return {
    token,
    mode: booking.status === STATUS.CHECKED_IN ? MODE.CHECK_OUT : MODE.CHECK_IN,
    issuedAtMs: claims.iat * 1000,
    expiresAtMs: claims.exp * 1000,
    serverTimeMs: nowMs,
    refreshAfterSeconds: PASS_REFRESH_SECONDS,
  };
});

// ---------------------------------------------------------------------------
// Callable: verifyParkingCheckIn (host) - online scan of signed token or TOTP
// ---------------------------------------------------------------------------

exports.verifyParkingCheckIn = onCall({ secrets: [QR_SIGNING_KEY] }, async (request) => {
  const uid = requireAuth(request);
  const data = request.data ?? {};
  const mode = data.mode ?? MODE.CHECK_IN;
  if (!isValidMode(mode)) {
    throw new HttpsError('invalid-argument', 'Scan mode must be check_in or check_out.');
  }
  const nowMs = Date.now();
  await assertScannerNotLocked(uid, nowMs);

  const scanLocation = parseLocation(data.location);
  const parsed = parseQrPayload(data.qr);

  if (parsed.kind === 'signed') {
    const verified = verifyPassToken(parsed.token, signingKey(), nowMs);
    if (!verified.ok) {
      if (verified.reason === 'expired' || verified.reason === 'not_yet_valid') {
        // Honest slow scans are not counted toward the lockout.
        throw new HttpsError('deadline-exceeded', 'This QR code has expired. Ask the driver to show the refreshed code.', {
          reason: verified.reason,
        });
      }
      await recordScannerFailure(uid, nowMs, verified.reason);
      throw new HttpsError('permission-denied', 'Invalid or tampered parking pass.', { reason: verified.reason });
    }
    return runScanTransaction({
      uid,
      bookingId: verified.claims.bid,
      mode,
      nowMs,
      scanLocation,
      credential: { type: 'signed', nonce: verified.claims.n, expectedRenterId: verified.claims.uid },
    });
  }

  if (parsed.kind === 'totp') {
    return runScanTransaction({
      uid,
      bookingId: parsed.bookingId,
      mode,
      nowMs,
      scanLocation,
      credential: { type: 'totp_window', code: parsed.code },
    });
  }

  await recordScannerFailure(uid, nowMs, 'unknown_format');
  throw new HttpsError('invalid-argument', 'This is not a ParkShare parking pass.', { reason: 'unknown_format' });
});

// ---------------------------------------------------------------------------
// Callable: syncOfflineScans (host) - replays scans verified offline via TOTP
// ---------------------------------------------------------------------------

exports.syncOfflineScans = onCall(async (request) => {
  const uid = requireAuth(request);
  const scans = request.data?.scans;
  if (!Array.isArray(scans) || scans.length === 0 || scans.length > MAX_OFFLINE_SCANS_PER_SYNC) {
    throw new HttpsError('invalid-argument', `Provide 1-${MAX_OFFLINE_SCANS_PER_SYNC} offline scans.`);
  }

  // Oldest first, so an offline check-in is applied before its check-out.
  const ordered = [...scans].sort((a, b) => (a?.step ?? 0) - (b?.step ?? 0));
  const results = [];
  for (const scan of ordered) {
    const id = typeof scan?.id === 'string' ? scan.id.slice(0, 64) : null;
    try {
      const nowMs = Date.now();
      const bookingId = requireId(scan?.bookingId, 'bookingId');
      if (!isValidMode(scan.mode)) {
        throw new HttpsError('invalid-argument', 'Invalid scan mode.');
      }
      if (!Number.isInteger(scan.step) || typeof scan.code !== 'string' || !/^\d{8}$/u.test(scan.code)) {
        throw new HttpsError('invalid-argument', 'Invalid offline scan payload.');
      }
      // The step is bounded by SERVER time: it can't be in the future and
      // can't be older than the sync window.
      if (scan.step > totpStep(nowMs) + 1) {
        throw new HttpsError('invalid-argument', 'Offline scan time is in the future.', { reason: 'future_step' });
      }
      if (nowMs - scan.step * TOTP_PERIOD_SECONDS * 1000 > OFFLINE_SYNC_MAX_AGE_MS) {
        throw new HttpsError('failed-precondition', 'Offline scan is too old to sync.', { reason: 'sync_too_old' });
      }
      await assertScannerNotLocked(uid, nowMs);
      const result = await runScanTransaction({
        uid,
        bookingId,
        mode: scan.mode,
        nowMs,
        scanLocation: parseLocation(scan.location),
        credential: { type: 'totp_step', code: scan.code, step: scan.step },
        offlineScanId: id,
      });
      results.push({ id, ok: true, ...result });
    } catch (error) {
      const isHttps = error instanceof HttpsError;
      results.push({
        id,
        ok: false,
        code: isHttps ? error.code : 'internal',
        reason: isHttps ? (error.details?.reason ?? error.code) : 'internal',
        message: isHttps ? error.message : 'Unexpected error while syncing.',
      });
      if (!isHttps) {
        logger.error('Offline scan sync failed', error);
      }
    }
  }
  return { results };
});

// ---------------------------------------------------------------------------
// Callables: cancelBooking / endParkingSession (manual fallbacks)
// ---------------------------------------------------------------------------

exports.cancelBooking = onCall(async (request) => {
  const uid = requireAuth(request);
  const bookingId = requireId(request.data?.bookingId, 'bookingId');
  const bookingRef = bookingsCol().doc(bookingId);
  await db.runTransaction(async (tx) => {
    const booking = plainBooking(await tx.get(bookingRef));
    if (!booking) {
      throw new HttpsError('not-found', 'Booking not found.');
    }
    if (uid !== booking.renterId && uid !== booking.ownerId) {
      throw new HttpsError('permission-denied', 'You are not part of this booking.');
    }
    if (booking.status !== STATUS.CONFIRMED) {
      throw new HttpsError('failed-precondition', 'Only bookings that have not checked in can be cancelled.');
    }
    const spaceSnap = await tx.get(spacesCol().doc(booking.spaceId));
    const cancelledBy = uid === booking.renterId ? 'renter' : 'host';
    tx.update(bookingRef, {
      status: STATUS.CANCELLED,
      cancelledBy,
      cancelledAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    releaseSpace(tx, spaceSnap, bookingId);
    addEvent(tx, bookingRef, { type: 'cancelled', by: uid, cancelledBy });
  });
  return { bookingId, status: STATUS.CANCELLED };
});

exports.endParkingSession = onCall(async (request) => {
  const uid = requireAuth(request);
  const bookingId = requireId(request.data?.bookingId, 'bookingId');
  const bookingRef = bookingsCol().doc(bookingId);
  await db.runTransaction(async (tx) => {
    const booking = plainBooking(await tx.get(bookingRef));
    if (!booking) {
      throw new HttpsError('not-found', 'Booking not found.');
    }
    if (uid !== booking.renterId && uid !== booking.ownerId) {
      throw new HttpsError('permission-denied', 'You are not part of this booking.');
    }
    if (booking.status !== STATUS.CHECKED_IN) {
      throw new HttpsError('failed-precondition', 'Only an active parking session can be ended.');
    }
    const spaceSnap = await tx.get(spacesCol().doc(booking.spaceId));
    const method = uid === booking.ownerId ? 'manual_host' : 'manual_renter';
    tx.update(bookingRef, {
      status: STATUS.COMPLETED,
      checkedOutAt: FieldValue.serverTimestamp(),
      checkoutMethod: method,
      overstay: Date.now() > booking.endMs,
      updatedAt: FieldValue.serverTimestamp(),
    });
    releaseSpace(tx, spaceSnap, bookingId);
    addEvent(tx, bookingRef, { type: 'check_out', by: uid, verification: method });
  });
  return { bookingId, status: STATUS.COMPLETED };
});

// ---------------------------------------------------------------------------
// Scheduled: release spaces held by no-show bookings
// ---------------------------------------------------------------------------

exports.expireNoShowBookings = onSchedule({ schedule: 'every 15 minutes', timeZone: 'Asia/Singapore' }, async () => {
  const now = Timestamp.now();
  const stale = await bookingsCol()
    .where('status', '==', STATUS.CONFIRMED)
    .where('endTime', '<', now)
    .limit(100)
    .get();

  let expired = 0;
  for (const doc of stale.docs) {
    await db.runTransaction(async (tx) => {
      const booking = plainBooking(await tx.get(doc.ref));
      if (!booking || booking.status !== STATUS.CONFIRMED || booking.endMs >= Date.now()) {
        return;
      }
      const spaceSnap = await tx.get(spacesCol().doc(booking.spaceId));
      tx.update(doc.ref, {
        status: STATUS.EXPIRED,
        expiredAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      releaseSpace(tx, spaceSnap, doc.id);
      addEvent(tx, doc.ref, { type: 'expired', by: 'system' });
      expired += 1;
    });
  }
  logger.info('No-show bookings expired', { expired });
});
