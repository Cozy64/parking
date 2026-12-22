import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:http/http.dart' as http;

/// Interactive map picker dialog for hosts using flutter_map + OpenStreetMap tuned for Malaysia.
class MapPickerDialog extends StatefulWidget {
  const MapPickerDialog({
    super.key,
    this.initialLatitude,
    this.initialLongitude,
  });

  final double? initialLatitude;
  final double? initialLongitude;

  @override
  State<MapPickerDialog> createState() => _MapPickerDialogState();
}

class _MapPickerDialogState extends State<MapPickerDialog> {
  late LatLng _selectedPosition;
  final MapController _mapController = MapController();
  bool _isReverseGeocoding = false;
  String _resolvedAddress = 'Select a location on the map in Malaysia';

  @override
  void initState() {
    super.initState();
    _selectedPosition = LatLng(
      widget.initialLatitude ?? 3.0738, // Default Klang Valley, Malaysia
      widget.initialLongitude ?? 101.6077,
    );
    _reverseGeocode(_selectedPosition.latitude, _selectedPosition.longitude);
  }

  Future<void> _reverseGeocode(double lat, double lon) async {
    setState(() => _isReverseGeocoding = true);
    try {
      final uri = Uri.parse(
        'https://nominatim.openstreetmap.org/reverse?lat=$lat&lon=$lon&format=jsonv2',
      );
      final response = await http.get(
        uri,
        headers: {'User-Agent': 'ParkShareMY/1.0 (capstone@parkshare.my)'},
      );
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final addressMap = data['address'] as Map<String, dynamic>?;
        
        String cleanAddress = '';
        if (addressMap != null) {
          final road = addressMap['road'] ?? addressMap['pedestrian'] ?? addressMap['suburb'] ?? '';
          final neighbourhood = addressMap['neighbourhood'] ?? addressMap['residential'] ?? addressMap['quarter'] ?? '';
          final city = addressMap['city'] ?? addressMap['town'] ?? addressMap['municipality'] ?? addressMap['county'] ?? '';
          final state = addressMap['state'] ?? '';
          final postcode = addressMap['postcode'] ?? '';

          final parts = [road, neighbourhood, city, state, postcode]
              .where((p) => p != null && p.toString().trim().isNotEmpty)
              .toList();
          cleanAddress = parts.isNotEmpty ? parts.join(', ') : (data['display_name'] as String? ?? '');
        } else {
          cleanAddress = data['display_name'] as String? ?? 'Malaysia Location';
        }

        if (mounted) {
          setState(() {
            _resolvedAddress = cleanAddress.isNotEmpty ? cleanAddress : 'Malaysia Location';
            _isReverseGeocoding = false;
          });
        }
      } else {
        if (mounted) {
          setState(() => _isReverseGeocoding = false);
        }
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isReverseGeocoding = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Pick Exact Address on Map'),
        actions: [
          TextButton.icon(
            onPressed: _isReverseGeocoding
                ? null
                : () {
                    Navigator.of(context).pop({
                      'address': _resolvedAddress,
                      'lat': _selectedPosition.latitude,
                      'lon': _selectedPosition.longitude,
                    });
                  },
            icon: const Icon(Icons.check),
            label: const Text('Confirm'),
          ),
        ],
      ),
      body: Stack(
        children: [
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: _selectedPosition,
              initialZoom: 15.0,
              onTap: (tapPosition, latLng) {
                setState(() => _selectedPosition = latLng);
                _reverseGeocode(latLng.latitude, latLng.longitude);
              },
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'my.parkshare.app',
              ),
              MarkerLayer(
                markers: [
                  Marker(
                    point: _selectedPosition,
                    width: 48,
                    height: 48,
                    child: const Icon(
                      Icons.location_pin,
                      color: Colors.red,
                      size: 44,
                    ),
                  ),
                ],
              ),
            ],
          ),
          Positioned(
            top: 16,
            left: 16,
            right: 16,
            child: Card(
              elevation: 6,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    const Icon(Icons.location_pin, color: Colors.red),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _isReverseGeocoding ? 'Retrieving actual address line...' : _resolvedAddress,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            bottom: 24,
            left: 24,
            right: 24,
            child: FilledButton.icon(
              onPressed: _isReverseGeocoding
                  ? null
                  : () {
                      Navigator.of(context).pop({
                        'address': _resolvedAddress,
                        'lat': _selectedPosition.latitude,
                        'lon': _selectedPosition.longitude,
                      });
                    },
              icon: const Icon(Icons.check_circle),
              label: const Text('Confirm This Address Line'),
            ),
          ),
        ],
      ),
    );
  }
}
