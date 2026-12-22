import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../models/app_user.dart';
import '../models/parking_space.dart';
import '../services/parking_repository.dart';
import '../utils/formatters.dart';
import '../widgets/book_space_sheet.dart';
import '../widgets/status_badge.dart';

/// Real-world Google Maps tab showing available parking spots centered on user GPS location.
class MapTab extends StatefulWidget {
  const MapTab({
    super.key,
    required this.repository,
    required this.currentUser,
  });

  final ParkingRepository repository;
  final AppUser currentUser;

  @override
  State<MapTab> createState() => _MapTabState();
}

class _MapTabState extends State<MapTab> {
  GoogleMapController? _mapController;
  ParkingSpace? _selectedSpace;
  LatLng _currentPosition = const LatLng(37.7749, -122.4194); // Default (SF)
  bool _isLoadingLocation = true;
  String _searchQuery = '';

  bool get _isTest {
    if (kIsWeb) return false;
    try {
      return Platform.environment.containsKey('FLUTTER_TEST') ||
          Platform.environment.containsKey('DART_TEST');
    } catch (_) {
      return false;
    }
  }

  @override
  void initState() {
    super.initState();
    if (!_isTest) {
      _determinePosition();
    } else {
      _isLoadingLocation = false;
    }
  }

  Future<void> _determinePosition() async {
    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        setState(() => _isLoadingLocation = false);
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (permission == LocationPermission.denied) {
          setState(() => _isLoadingLocation = false);
          return;
        }
      }

      if (permission == LocationPermission.deniedForever) {
        setState(() => _isLoadingLocation = false);
        return;
      }

      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      );

      if (mounted) {
        setState(() {
          _currentPosition = LatLng(position.latitude, position.longitude);
          _isLoadingLocation = false;
        });
        _mapController?.animateCamera(
          CameraUpdate.newLatLngZoom(_currentPosition, 14.0),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoadingLocation = false);
      }
    }
  }

  LatLng _coordinatesForAddress(ParkingSpace space, int index) {
    if (space.latitude != null && space.longitude != null && space.latitude != 0.0) {
      return LatLng(space.latitude!, space.longitude!);
    }
    final hash = space.address.hashCode;
    final latOffset = ((hash % 100) - 50) / 1000.0;
    final lngOffset = (((hash ~/ 100) % 100) - 50) / 1000.0;
    return LatLng(
      _currentPosition.latitude + latOffset + (index * 0.002),
      _currentPosition.longitude + lngOffset + (index * 0.002),
    );
  }

  Future<void> _openBookingSheet(ParkingSpace space) async {
    final booked = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => BookSpaceSheet(
        repository: widget.repository,
        space: space,
        currentUser: widget.currentUser,
      ),
    );

    if (booked == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Booked "${space.title}"!')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return StreamBuilder<List<ParkingSpace>>(
      stream: widget.repository.watchAllSpaces(),
      builder: (context, snapshot) {
        final allSpaces = snapshot.data ?? const <ParkingSpace>[];
        final filteredSpaces = allSpaces.where((space) {
          if (_searchQuery.isEmpty) return true;
          final query = _searchQuery.toLowerCase();
          return space.title.toLowerCase().contains(query) ||
              space.address.toLowerCase().contains(query) ||
              space.amenities.any((a) => a.toLowerCase().contains(query));
        }).toList();

        final Set<Marker> markers = {};
        for (int i = 0; i < filteredSpaces.length; i++) {
          final space = filteredSpaces[i];
          final latLng = _coordinatesForAddress(space, i);
          markers.add(
            Marker(
              markerId: MarkerId(space.id),
              position: latLng,
              infoWindow: InfoWindow(
                title: space.title,
                snippet: '${formatCurrency(space.hourlyRate)}/hr • ${space.address}',
              ),
              icon: BitmapDescriptor.defaultMarkerWithHue(
                space.canBeRented
                    ? BitmapDescriptor.hueAzure
                    : BitmapDescriptor.hueRed,
              ),
              onTap: () => setState(() => _selectedSpace = space),
            ),
          );
        }

        return Stack(
          children: [
            if (_isTest)
              Container(
                color: theme.colorScheme.surfaceContainerHighest,
                child: const Center(
                  child: Text('Google Maps View (Test Mode)'),
                ),
              )
            else
              GoogleMap(
                initialCameraPosition: CameraPosition(
                  target: _currentPosition,
                  zoom: 14.0,
                ),
                myLocationEnabled: true,
                myLocationButtonEnabled: true,
                zoomControlsEnabled: true,
                markers: markers,
                onMapCreated: (controller) {
                  _mapController = controller;
                },
                onTap: (_) => setState(() => _selectedSpace = null),
              ),
            Positioned(
              top: 16,
              left: 16,
              right: 16,
              child: Card(
                elevation: 4,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: TextField(
                    onChanged: (value) => setState(() => _searchQuery = value.trim()),
                    decoration: InputDecoration(
                      hintText: 'Search parking by address or title...',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              onPressed: () => setState(() => _searchQuery = ''),
                              icon: const Icon(Icons.clear),
                            )
                          : null,
                      border: InputBorder.none,
                    ),
                  ),
                ),
              ),
            ),
            if (_isLoadingLocation)
              const Positioned(
                top: 80,
                left: 0,
                right: 0,
                child: Center(
                  child: Chip(
                    avatar: SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    label: Text('Locating via GPS...'),
                  ),
                ),
              ),
            if (_selectedSpace != null)
              Positioned(
                left: 20,
                right: 20,
                bottom: 24,
                child: _MapSpaceCardOverlay(
                  space: _selectedSpace!,
                  currentUser: widget.currentUser,
                  onClose: () => setState(() => _selectedSpace = null),
                  onRent: () => _openBookingSheet(_selectedSpace!),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _MapSpaceCardOverlay extends StatelessWidget {
  const _MapSpaceCardOverlay({
    required this.space,
    required this.currentUser,
    required this.onClose,
    required this.onRent,
  });

  final ParkingSpace space;
  final AppUser currentUser;
  final VoidCallback onClose;
  final VoidCallback onRent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (label, bg, fg) = switch (space.status) {
      ParkingSpaceStatus.available => (
          'Available',
          Colors.green.shade100,
          Colors.green.shade900,
        ),
      ParkingSpaceStatus.rented => (
          'Occupied',
          theme.colorScheme.tertiaryContainer,
          theme.colorScheme.onTertiaryContainer,
        ),
      ParkingSpaceStatus.paused => (
          'Paused',
          theme.colorScheme.surfaceContainerHighest,
          theme.colorScheme.onSurfaceVariant,
        ),
    };

    return Card(
      elevation: 8,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Uploaded: ${formatShortDate(space.createdAt)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontSize: 10,
              ),
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                Expanded(
                  child: Text(
                    space.title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                StatusBadge(
                  label: label,
                  backgroundColor: bg,
                  foregroundColor: fg,
                ),
                const SizedBox(width: 8),
                IconButton(
                  onPressed: onClose,
                  icon: const Icon(Icons.close, size: 18),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                const Icon(Icons.location_on_outlined,
                    size: 16, color: Colors.grey),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    space.address,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Available: ${space.availableStartTime} - ${space.availableEndTime} (From: ${formatShortDate(space.availableStartDate)}) • ${formatCurrency(space.hourlyRate)}/hr',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: space.canBeRented && space.ownerId != currentUser.uid
                    ? onRent
                    : null,
                icon: const Icon(Icons.directions_car),
                label: Text(
                  space.ownerId == currentUser.uid
                      ? 'Your Parking Space'
                      : space.canBeRented
                          ? 'Rent This Spot'
                          : 'Currently Rented / Paused',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
