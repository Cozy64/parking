import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';

import '../models/app_user.dart';
import '../models/parking_space.dart';
import '../services/parking_repository.dart';
import '../utils/formatters.dart';
import '../widgets/book_space_sheet.dart';
import '../widgets/status_badge.dart';

/// Real-world OpenStreetMap tab via flutter_map tuned for Malaysia (Klang Valley center).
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
  final MapController _mapController = MapController();
  ParkingSpace? _selectedSpace;
  LatLng _currentPosition = const LatLng(3.0738, 101.6077); // Default Klang Valley, Malaysia
  bool _isLoadingLocation = true;
  String _searchQuery = '';
  String? _selectedAreaFilter;

  final Map<String, List<String>> _malaysianAreaKeywords = {
    'All Malaysia': [],
    'Selangor': ['selangor', 'petaling jaya', 'pj', 'subang jaya', 'subang', 'shah alam', 'klang', 'puchong', 'damansara', 'bandar sunway', 'usj', 'rawang', 'kajang', 'cyberjaya', 'putrajaya'],
    'Kuala Lumpur': ['kuala lumpur', 'kl', 'klcc', 'bukit bintang', 'bangsar', 'mont kiara', 'cheras', 'hartamas', 'kepong', 'setapak', 'wangsa maju', 'titiwangsa', 'brickfields', 'damansara heights'],
    'Penang': ['penang', 'pulau pinang', 'george town', 'gelugor', 'bayan lepas', 'butterworth', 'bukit mertajam', 'jelutong', 'tanjung bungah', 'gurney'],
    'Johor': ['johor', 'johor bahru', 'jb', 'iskandar puteri', 'tebrau', 'skudai', 'pasir gudang', 'muar', 'batu pahat'],
    'Perak': ['perak', 'ipoh', 'taiping', 'teluk intan', 'lumut', 'kampar'],
    'Melaka': ['melaka', 'malacca', 'ayer keroh', 'bandar hilir', 'klebang'],
    'Negeri Sembilan': ['negeri sembilan', 'seremban', 'port dickson', 'nilai', 'senawang'],
    'Pahang': ['pahang', 'kuantan', 'genting highlands', 'cameron highlands'],
    'Kedah': ['kedah', 'alor setar', 'sungai petani', 'langkawi'],
  };

  bool get _isTest {
    try {
      return WidgetsBinding.instance.runtimeType.toString().contains('Test');
    } catch (_) {
      return true;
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
        _mapController.move(_currentPosition, 14.0);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoadingLocation = false);
      }
    }
  }

  LatLng _coordinatesForSpace(ParkingSpace space, int index) {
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
          if (_selectedAreaFilter != null && _selectedAreaFilter != 'All Malaysia') {
            final areaKeywords = _malaysianAreaKeywords[_selectedAreaFilter!] ?? [];
            final spaceText = '${space.title} ${space.address} ${space.description}'.toLowerCase();
            final matchesArea = areaKeywords.any((kw) => spaceText.contains(kw));
            if (!matchesArea) return false;
          }
          if (_searchQuery.isEmpty) return true;
          final q = _searchQuery.toLowerCase();
          final haystack = [
            space.title,
            space.address,
            space.description,
            space.ownerName,
            ...space.amenities,
          ].join(' ').toLowerCase();

          bool matchesQuery = haystack.contains(q);
          if (!matchesQuery) {
            for (final entry in _malaysianAreaKeywords.entries) {
              if (q.contains(entry.key.toLowerCase()) || entry.value.any((alias) => q.contains(alias))) {
                if (entry.value.any((kw) => haystack.contains(kw))) {
                  matchesQuery = true;
                  break;
                }
              }
            }
          }
          return matchesQuery;
        }).toList();

        final List<Marker> markers = [];
        for (int i = 0; i < filteredSpaces.length; i++) {
          final space = filteredSpaces[i];
          final latLng = _coordinatesForSpace(space, i);
          final isSelected = _selectedSpace?.id == space.id;

          markers.add(
            Marker(
              point: latLng,
              width: 50,
              height: 50,
              child: GestureDetector(
                onTap: () => setState(() => _selectedSpace = space),
                child: Container(
                  decoration: BoxDecoration(
                    color: isSelected
                        ? theme.colorScheme.primary
                        : (space.canBeRented ? Colors.blue.shade700 : Colors.red.shade700),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withAlpha(50),
                        blurRadius: 4,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Center(
                    child: Text(
                      'RM ${space.hourlyRate.toStringAsFixed(0)}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        return Stack(
          children: [
            if (_isTest)
              Container(
                color: theme.colorScheme.surfaceContainerHighest,
                child: const Center(
                  child: Text('OpenStreetMap View (Test Mode)'),
                ),
              )
            else
              FlutterMap(
                mapController: _mapController,
                options: MapOptions(
                  initialCenter: _currentPosition,
                  initialZoom: 14.0,
                  onTap: (_, __) => setState(() => _selectedSpace = null),
                ),
                children: [
                  TileLayer(
                    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'my.parkshare.app',
                  ),
                  MarkerLayer(markers: markers),
                ],
              ),
            Positioned(
              top: 16,
              left: 16,
              right: 16,
              child: Column(
                children: [
                  Card(
                    elevation: 4,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: TextField(
                        onChanged: (value) => setState(() => _searchQuery = value.trim()),
                        decoration: InputDecoration(
                          hintText: 'Search Malaysia parking by address or title...',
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
                  const SizedBox(height: 6),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        FilterChip(
                          label: const Text('All Malaysia'),
                          selected: _selectedAreaFilter == null,
                          onSelected: (_) => setState(() => _selectedAreaFilter = null),
                        ),
                        const SizedBox(width: 6),
                        ..._malaysianAreaKeywords.keys.map((area) {
                          final selected = _selectedAreaFilter == area;
                          return Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: FilterChip(
                              label: Text(area),
                              selected: selected,
                              onSelected: (val) {
                                setState(() {
                                  _selectedAreaFilter = val ? area : null;
                                });
                              },
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              right: 16,
              bottom: _selectedSpace != null ? 220 : 24,
              child: FloatingActionButton(
                mini: true,
                tooltip: 'My GPS Location',
                onPressed: () {
                  _determinePosition();
                  _mapController.move(_currentPosition, 14.0);
                },
                child: const Icon(Icons.my_location),
              ),
            ),
            if (_isLoadingLocation)
              const Positioned(
                top: 120,
                left: 0,
                right: 0,
                child: Center(
                  child: Chip(
                    avatar: SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    label: Text('Locating via GPS in Malaysia...'),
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
