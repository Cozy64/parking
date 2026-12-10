import 'package:cloud_firestore/cloud_firestore.dart';

enum ParkingSpaceStatus {
  available,
  rented,
  paused,
}

/// Represents a parking space listed by a host for others to rent.
class ParkingSpace {
  const ParkingSpace({
    required this.id,
    required this.ownerId,
    required this.ownerName,
    required this.title,
    required this.address,
    required this.description,
    required this.hourlyRate,
    required this.amenities,
    required this.isListed,
    required this.activeBookingId,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String ownerId;
  final String ownerName;
  final String title;
  final String address;
  final String description;
  final double hourlyRate;
  final List<String> amenities;
  final bool isListed;
  final String? activeBookingId;
  final DateTime createdAt;
  final DateTime updatedAt;

  bool get isRented => activeBookingId != null && activeBookingId!.isNotEmpty;

  ParkingSpaceStatus get status {
    if (isRented) {
      return ParkingSpaceStatus.rented;
    }
    if (!isListed) {
      return ParkingSpaceStatus.paused;
    }
    return ParkingSpaceStatus.available;
  }

  bool get canBeRented => status == ParkingSpaceStatus.available;

  ParkingSpace copyWith({
    String? id,
    String? ownerId,
    String? ownerName,
    String? title,
    String? address,
    String? description,
    double? hourlyRate,
    List<String>? amenities,
    bool? isListed,
    String? activeBookingId,
    bool clearActiveBookingId = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return ParkingSpace(
      id: id ?? this.id,
      ownerId: ownerId ?? this.ownerId,
      ownerName: ownerName ?? this.ownerName,
      title: title ?? this.title,
      address: address ?? this.address,
      description: description ?? this.description,
      hourlyRate: hourlyRate ?? this.hourlyRate,
      amenities: amenities ?? this.amenities,
      isListed: isListed ?? this.isListed,
      activeBookingId:
          clearActiveBookingId ? null : (activeBookingId ?? this.activeBookingId),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory ParkingSpace.fromMap(Map<String, dynamic> map, {required String id}) {
    return ParkingSpace(
      id: id,
      ownerId: (map['ownerId'] as String?) ?? '',
      ownerName: (map['ownerName'] as String?) ?? 'Host',
      title: (map['title'] as String?) ?? '',
      address: (map['address'] as String?) ?? '',
      description: (map['description'] as String?) ?? '',
      hourlyRate: (map['hourlyRate'] as num?)?.toDouble() ?? 0.0,
      amenities: (map['amenities'] as List<dynamic>?)
              ?.whereType<String>()
              .toList() ??
          const [],
      isListed: (map['isListed'] as bool?) ?? true,
      activeBookingId: map['activeBookingId'] as String?,
      createdAt: _parseDate(map['createdAt']),
      updatedAt: _parseDate(map['updatedAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'ownerId': ownerId,
      'ownerName': ownerName,
      'title': title,
      'address': address,
      'description': description,
      'hourlyRate': hourlyRate,
      'amenities': amenities,
      'isListed': isListed,
      'activeBookingId': activeBookingId,
      'createdAt': Timestamp.fromDate(createdAt),
      'updatedAt': Timestamp.fromDate(updatedAt),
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
