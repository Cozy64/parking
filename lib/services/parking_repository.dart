import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/app_user.dart';
import '../models/booking.dart';
import '../models/parking_space.dart';

/// Exception thrown when a parking space or booking operation fails.
class ParkingActionException implements Exception {
  const ParkingActionException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Repository contract for parking spaces and rental bookings.
abstract interface class ParkingRepository {
  Stream<List<ParkingSpace>> watchAllSpaces();

  Stream<List<ParkingSpace>> watchOwnedSpaces(String ownerId);

  Stream<List<Booking>> watchRenterBookings(String renterId);

  Stream<List<Booking>> watchOwnerBookings(String ownerId);

  Future<ParkingSpace> createSpace({
    required AppUser owner,
    required String title,
    required String address,
    required String description,
    required double hourlyRate,
    required List<String> amenities,
    required String availableStartTime,
    required String availableEndTime,
    required DateTime availableStartDate,
    double? latitude,
    double? longitude,
  });

  Future<void> updateSpace({
    required ParkingSpace space,
    required String title,
    required String address,
    required String description,
    required double hourlyRate,
    required List<String> amenities,
    required bool isListed,
    required String availableStartTime,
    required String availableEndTime,
    required DateTime availableStartDate,
    double? latitude,
    double? longitude,
  });

  Future<void> setSpaceListed({
    required String spaceId,
    required bool isListed,
  });

  Future<void> deleteSpace(String spaceId);

  Future<Booking> rentSpace({
    required ParkingSpace space,
    required AppUser renter,
    required DateTime startTime,
    required DateTime endTime,
    required String vehiclePlate,
  });

  Future<void> finishBooking({
    required Booking booking,
    required BookingStatus targetStatus,
  });
}

/// Cloud Firestore implementation of [ParkingRepository].
class FirestoreParkingRepository implements ParkingRepository {
  FirestoreParkingRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  static const _spacesCollection = 'parking_spaces';
  static const _bookingsCollection = 'bookings';

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> get _spacesRef =>
      _firestore.collection(_spacesCollection);

  CollectionReference<Map<String, dynamic>> get _bookingsRef =>
      _firestore.collection(_bookingsCollection);

  @override
  Stream<List<ParkingSpace>> watchAllSpaces() {
    return _spacesRef.snapshots().map((snapshot) {
      final spaces = snapshot.docs
          .map((doc) => ParkingSpace.fromMap(doc.data(), id: doc.id))
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return spaces;
    });
  }

  @override
  Stream<List<ParkingSpace>> watchOwnedSpaces(String ownerId) {
    return _spacesRef
        .where('ownerId', isEqualTo: ownerId)
        .snapshots()
        .map((snapshot) {
      final spaces = snapshot.docs
          .map((doc) => ParkingSpace.fromMap(doc.data(), id: doc.id))
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return spaces;
    });
  }

  @override
  Stream<List<Booking>> watchRenterBookings(String renterId) {
    return _bookingsRef
        .where('renterId', isEqualTo: renterId)
        .snapshots()
        .map((snapshot) {
      final bookings = snapshot.docs
          .map((doc) => Booking.fromMap(doc.data(), id: doc.id))
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return bookings;
    });
  }

  @override
  Stream<List<Booking>> watchOwnerBookings(String ownerId) {
    return _bookingsRef
        .where('ownerId', isEqualTo: ownerId)
        .snapshots()
        .map((snapshot) {
      final bookings = snapshot.docs
          .map((doc) => Booking.fromMap(doc.data(), id: doc.id))
          .toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return bookings;
    });
  }

  @override
  Future<ParkingSpace> createSpace({
    required AppUser owner,
    required String title,
    required String address,
    required String description,
    required double hourlyRate,
    required List<String> amenities,
    required String availableStartTime,
    required String availableEndTime,
    required DateTime availableStartDate,
    double? latitude,
    double? longitude,
  }) async {
    final now = DateTime.now();
    final docRef = _spacesRef.doc();
    final space = ParkingSpace(
      id: docRef.id,
      ownerId: owner.uid,
      ownerName: owner.effectiveName,
      title: title.trim(),
      address: address.trim(),
      description: description.trim(),
      hourlyRate: hourlyRate,
      amenities: amenities,
      isListed: true,
      activeBookingId: null,
      createdAt: now,
      updatedAt: now,
      availableStartTime: availableStartTime,
      availableEndTime: availableEndTime,
      availableStartDate: availableStartDate,
      latitude: latitude,
      longitude: longitude,
    );

    await docRef.set(space.toMap());
    return space;
  }

  @override
  Future<void> updateSpace({
    required ParkingSpace space,
    required String title,
    required String address,
    required String description,
    required double hourlyRate,
    required List<String> amenities,
    required bool isListed,
    required String availableStartTime,
    required String availableEndTime,
    required DateTime availableStartDate,
    double? latitude,
    double? longitude,
  }) async {
    await _spacesRef.doc(space.id).update({
      'title': title.trim(),
      'address': address.trim(),
      'description': description.trim(),
      'hourlyRate': hourlyRate,
      'amenities': amenities,
      'isListed': isListed,
      'availableStartTime': availableStartTime,
      'availableEndTime': availableEndTime,
      'availableStartDate': Timestamp.fromDate(availableStartDate),
      'latitude': latitude ?? space.latitude,
      'longitude': longitude ?? space.longitude,
      'updatedAt': Timestamp.fromDate(DateTime.now()),
    });
  }

  @override
  Future<void> setSpaceListed({
    required String spaceId,
    required bool isListed,
  }) async {
    await _spacesRef.doc(spaceId).update({
      'isListed': isListed,
      'updatedAt': Timestamp.fromDate(DateTime.now()),
    });
  }

  @override
  Future<void> deleteSpace(String spaceId) async {
    await _firestore.runTransaction((transaction) async {
      final spaceRef = _spacesRef.doc(spaceId);
      final snapshot = await transaction.get(spaceRef);
      if (!snapshot.exists) {
        return;
      }
      final current = ParkingSpace.fromMap(snapshot.data()!, id: snapshot.id);
      if (current.isRented) {
        throw const ParkingActionException(
          'Complete or release the active rental before deleting this space.',
        );
      }
      transaction.delete(spaceRef);
    });
  }

  @override
  Future<Booking> rentSpace({
    required ParkingSpace space,
    required AppUser renter,
    required DateTime startTime,
    required DateTime endTime,
    required String vehiclePlate,
  }) async {
    if (space.ownerId == renter.uid) {
      throw const ParkingActionException(
        'You cannot rent your own parking space.',
      );
    }

    final bookingRef = _bookingsRef.doc();
    final spaceRef = _spacesRef.doc(space.id);

    return _firestore.runTransaction((transaction) async {
      final freshSnapshot = await transaction.get(spaceRef);
      if (!freshSnapshot.exists) {
        throw const ParkingActionException(
          'This parking space is no longer listed.',
        );
      }

      final freshSpace =
          ParkingSpace.fromMap(freshSnapshot.data()!, id: freshSnapshot.id);
      if (!freshSpace.isListed) {
        throw const ParkingActionException(
          'The host has paused this parking space.',
        );
      }
      if (freshSpace.isRented) {
        throw const ParkingActionException(
          'Someone else just rented this parking space.',
        );
      }

      final hours = endTime.difference(startTime).inHours.clamp(1, 8760);
      final now = DateTime.now();
      final totalPrice =
          double.parse((freshSpace.hourlyRate * hours).toStringAsFixed(2));
      final booking = Booking(
        id: bookingRef.id,
        spaceId: freshSpace.id,
        spaceTitle: freshSpace.title,
        spaceAddress: freshSpace.address,
        ownerId: freshSpace.ownerId,
        ownerName: freshSpace.ownerName,
        renterId: renter.uid,
        renterName: renter.effectiveName,
        renterEmail: renter.email,
        vehiclePlate: vehiclePlate.trim().toUpperCase(),
        hours: hours,
        hourlyRate: freshSpace.hourlyRate,
        totalPrice: totalPrice,
        startTime: startTime,
        endTime: endTime,
        status: BookingStatus.active,
        createdAt: now,
      );

      transaction.set(bookingRef, booking.toMap());
      transaction.update(spaceRef, {
        'activeBookingId': booking.id,
        'updatedAt': Timestamp.fromDate(now),
      });

      return booking;
    });
  }

  @override
  Future<void> finishBooking({
    required Booking booking,
    required BookingStatus targetStatus,
  }) async {
    if (targetStatus == BookingStatus.active) {
      return;
    }

    final bookingRef = _bookingsRef.doc(booking.id);
    final spaceRef = _spacesRef.doc(booking.spaceId);

    await _firestore.runTransaction((transaction) async {
      final bookingSnap = await transaction.get(bookingRef);
      if (!bookingSnap.exists) {
        throw const ParkingActionException('Booking record no longer exists.');
      }

      final currentBooking =
          Booking.fromMap(bookingSnap.data()!, id: bookingSnap.id);
      if (!currentBooking.isActive) {
        return;
      }

      final spaceSnap = await transaction.get(spaceRef);
      transaction.update(bookingRef, {'status': targetStatus.name});

      if (spaceSnap.exists) {
        final currentSpace =
            ParkingSpace.fromMap(spaceSnap.data()!, id: spaceSnap.id);
        if (currentSpace.activeBookingId == booking.id) {
          transaction.update(spaceRef, {
            'activeBookingId': null,
            'updatedAt': Timestamp.fromDate(DateTime.now()),
          });
        }
      }
    });
  }
}
