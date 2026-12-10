import 'package:cloud_firestore/cloud_firestore.dart';

enum BookingStatus {
  active,
  completed,
  cancelled,
}

/// Represents a parking rental booking between a renter and a space owner.
class Booking {
  const Booking({
    required this.id,
    required this.spaceId,
    required this.spaceTitle,
    required this.spaceAddress,
    required this.ownerId,
    required this.ownerName,
    required this.renterId,
    required this.renterName,
    required this.renterEmail,
    required this.vehiclePlate,
    required this.hours,
    required this.hourlyRate,
    required this.totalPrice,
    required this.startTime,
    required this.endTime,
    required this.status,
    required this.createdAt,
  });

  final String id;
  final String spaceId;
  final String spaceTitle;
  final String spaceAddress;
  final String ownerId;
  final String ownerName;
  final String renterId;
  final String renterName;
  final String renterEmail;
  final String vehiclePlate;
  final int hours;
  final double hourlyRate;
  final double totalPrice;
  final DateTime startTime;
  final DateTime endTime;
  final BookingStatus status;
  final DateTime createdAt;

  bool get isActive => status == BookingStatus.active;

  Booking copyWith({
    String? id,
    BookingStatus? status,
  }) {
    return Booking(
      id: id ?? this.id,
      spaceId: spaceId,
      spaceTitle: spaceTitle,
      spaceAddress: spaceAddress,
      ownerId: ownerId,
      ownerName: ownerName,
      renterId: renterId,
      renterName: renterName,
      renterEmail: renterEmail,
      vehiclePlate: vehiclePlate,
      hours: hours,
      hourlyRate: hourlyRate,
      totalPrice: totalPrice,
      startTime: startTime,
      endTime: endTime,
      status: status ?? this.status,
      createdAt: createdAt,
    );
  }

  factory Booking.fromMap(Map<String, dynamic> map, {required String id}) {
    return Booking(
      id: id,
      spaceId: (map['spaceId'] as String?) ?? '',
      spaceTitle: (map['spaceTitle'] as String?) ?? '',
      spaceAddress: (map['spaceAddress'] as String?) ?? '',
      ownerId: (map['ownerId'] as String?) ?? '',
      ownerName: (map['ownerName'] as String?) ?? 'Host',
      renterId: (map['renterId'] as String?) ?? '',
      renterName: (map['renterName'] as String?) ?? 'Driver',
      renterEmail: (map['renterEmail'] as String?) ?? '',
      vehiclePlate: (map['vehiclePlate'] as String?) ?? '',
      hours: (map['hours'] as num?)?.toInt() ?? 1,
      hourlyRate: (map['hourlyRate'] as num?)?.toDouble() ?? 0.0,
      totalPrice: (map['totalPrice'] as num?)?.toDouble() ?? 0.0,
      startTime: _parseDate(map['startTime']),
      endTime: _parseDate(map['endTime']),
      status: _parseStatus(map['status'] as String?),
      createdAt: _parseDate(map['createdAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'spaceId': spaceId,
      'spaceTitle': spaceTitle,
      'spaceAddress': spaceAddress,
      'ownerId': ownerId,
      'ownerName': ownerName,
      'renterId': renterId,
      'renterName': renterName,
      'renterEmail': renterEmail,
      'vehiclePlate': vehiclePlate,
      'hours': hours,
      'hourlyRate': hourlyRate,
      'totalPrice': totalPrice,
      'startTime': Timestamp.fromDate(startTime),
      'endTime': Timestamp.fromDate(endTime),
      'status': status.name,
      'createdAt': Timestamp.fromDate(createdAt),
    };
  }

  static BookingStatus _parseStatus(String? raw) {
    return switch (raw) {
      'completed' => BookingStatus.completed,
      'cancelled' => BookingStatus.cancelled,
      _ => BookingStatus.active,
    };
  }

  static DateTime _parseDate(dynamic value) {
    if (value is Timestamp) {
      return value.toDate();
    }
    if (value is DateTime) {
      return value;
    }
    if (value is String) {
      return DateTime.tryParse(value) ?? DateTime.now();
    }
    return DateTime.now();
  }
}
