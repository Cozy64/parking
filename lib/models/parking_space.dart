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
    this.availableStartTime = '08:00',
    this.availableEndTime = '20:00',
    DateTime? availableStartDate,
    this.latitude,
    this.longitude,
  }) : availableStartDate = availableStartDate ?? createdAt;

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
  final String availableStartTime;
  final String availableEndTime;
  final DateTime availableStartDate;
  final double? latitude;
  final double? longitude;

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
    String? availableStartTime,
    String? availableEndTime,
    DateTime? availableStartDate,
    double? latitude,
    double? longitude,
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
      availableStartTime: availableStartTime ?? this.availableStartTime,
      availableEndTime: availableEndTime ?? this.availableEndTime,
      availableStartDate: availableStartDate ?? this.availableStartDate,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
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
      availableStartTime: (map['availableStartTime'] as String?) ?? '08:00',
      availableEndTime: (map['availableEndTime'] as String?) ?? '20:00',
      availableStartDate: _parseDate(map['availableStartDate']),
      latitude: (map['latitude'] as num?)?.toDouble(),
      longitude: (map['longitude'] as num?)?.toDouble(),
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
      'availableStartTime': availableStartTime,
      'availableEndTime': availableEndTime,
      'availableStartDate': Timestamp.fromDate(availableStartDate),
      'latitude': latitude,
      'longitude': longitude,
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
