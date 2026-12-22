'use strict';

/**
 * Optional geofence check: the host's scanner location is compared with the
 * parking space's pinned coordinates. Mismatches are FLAGGED for review (not
 * blocked), because GPS indoors / underground is often inaccurate.
 */

const GEOFENCE_RADIUS_METERS = 300;
const MAX_ACCURACY_ALLOWANCE_METERS = 500;
const EARTH_RADIUS_METERS = 6371000;

function toRadians(degrees) {
  return (degrees * Math.PI) / 180;
}

function haversineMeters(a, b) {
  const dLat = toRadians(b.latitude - a.latitude);
  const dLng = toRadians(b.longitude - a.longitude);
  const h =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRadians(a.latitude)) * Math.cos(toRadians(b.latitude)) * Math.sin(dLng / 2) ** 2;
  return 2 * EARTH_RADIUS_METERS * Math.asin(Math.min(1, Math.sqrt(h)));
}

function isCoordinate(value, limit) {
  return typeof value === 'number' && Number.isFinite(value) && Math.abs(value) <= limit;
}

/** Validates an untrusted { latitude, longitude, accuracy? } object from a client. */
function parseLocation(input) {
  if (!input || typeof input !== 'object') {
    return null;
  }
  const { latitude, longitude, accuracy } = input;
  if (!isCoordinate(latitude, 90) || !isCoordinate(longitude, 180)) {
    return null;
  }
  const location = { latitude, longitude };
  if (typeof accuracy === 'number' && Number.isFinite(accuracy) && accuracy >= 0) {
    location.accuracy = Math.min(accuracy, 10000);
  }
  return location;
}

function assessLocation(space, scanLocation) {
  if (!scanLocation || !space || !isCoordinate(space.latitude, 90) || !isCoordinate(space.longitude, 180)) {
    return { distanceMeters: null, flagged: false };
  }
  const distanceMeters = Math.round(haversineMeters(space, scanLocation));
  const allowance = Math.min(scanLocation.accuracy ?? 0, MAX_ACCURACY_ALLOWANCE_METERS);
  return { distanceMeters, flagged: distanceMeters > GEOFENCE_RADIUS_METERS + allowance };
}

module.exports = { GEOFENCE_RADIUS_METERS, haversineMeters, parseLocation, assessLocation };
