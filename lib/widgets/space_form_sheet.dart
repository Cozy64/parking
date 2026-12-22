import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../models/app_user.dart';
import '../models/parking_space.dart';
import '../services/parking_repository.dart';
import 'map_picker_dialog.dart';

const List<String> kParkingAmenities = [
  'Covered',
  'EV Charger',
  'Gated',
  '24/7 Access',
  'Well Lit',
  'Security Camera',
];

/// Modal sheet for creating or editing a host's parking space listing.
class SpaceFormSheet extends StatefulWidget {
  const SpaceFormSheet({
    super.key,
    required this.repository,
    required this.currentUser,
    this.existingSpace,
  });

  final ParkingRepository repository;
  final AppUser currentUser;
  final ParkingSpace? existingSpace;

  @override
  State<SpaceFormSheet> createState() => _SpaceFormSheetState();
}

class _SpaceFormSheetState extends State<SpaceFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _addressController;
  late final TextEditingController _rateController;
  late final TextEditingController _descriptionController;
  late final Set<String> _selectedAmenities;
  late bool _isListed;
  late TimeOfDay _startTime;
  late TimeOfDay _endTime;
  late DateTime _availableStartDate;
  
  double? _selectedLatitude;
  double? _selectedLongitude;
  List<Map<String, dynamic>> _addressSuggestions = [];
  bool _isLoadingSuggestions = false;

  bool _isSaving = false;
  String? _errorText;

  bool get _isEditing => widget.existingSpace != null;

  @override
  void initState() {
    super.initState();
    final space = widget.existingSpace;
    _titleController = TextEditingController(text: space?.title ?? '');
    _addressController = TextEditingController(text: space?.address ?? '');
    _rateController = TextEditingController(
      text: space != null ? space.hourlyRate.toStringAsFixed(2) : '',
    );
    _descriptionController =
        TextEditingController(text: space?.description ?? '');
    _selectedAmenities = {...?space?.amenities};
    _isListed = space?.isListed ?? true;
    _startTime = _parseTimeOfDay(space?.availableStartTime ?? '08:00');
    _endTime = _parseTimeOfDay(space?.availableEndTime ?? '20:00');
    _availableStartDate = space?.availableStartDate ?? DateTime.now();
    _selectedLatitude = space?.latitude;
    _selectedLongitude = space?.longitude;
  }

  TimeOfDay _parseTimeOfDay(String timeStr) {
    final parts = timeStr.split(':');
    if (parts.length == 2) {
      final hour = int.tryParse(parts[0]) ?? 8;
      final minute = int.tryParse(parts[1]) ?? 0;
      return TimeOfDay(hour: hour, minute: minute);
    }
    return const TimeOfDay(hour: 8, minute: 0);
  }

  String _formatTimeOfDay(TimeOfDay time) {
    final h = time.hour.toString().padLeft(2, '0');
    final m = time.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  Future<void> _searchAddress(String query) async {
    if (query.trim().length < 3) {
      setState(() => _addressSuggestions = []);
      return;
    }
    setState(() => _isLoadingSuggestions = true);
    try {
      final uri = Uri.parse(
        'https://nominatim.openstreetmap.org/search?format=json&q=${Uri.encodeComponent(query)}&countrycodes=my&limit=5',
      );
      final response = await http.get(uri, headers: {'User-Agent': 'ParkShareApp'});
      if (response.statusCode == 200) {
        final List data = jsonDecode(response.body);
        setState(() {
          _addressSuggestions = data.map((item) => {
            'display_name': item['display_name'] as String,
            'lat': double.tryParse(item['lat']?.toString() ?? '0') ?? 0.0,
            'lon': double.tryParse(item['lon']?.toString() ?? '0') ?? 0.0,
          }).toList();
          _isLoadingSuggestions = false;
        });
      } else {
        setState(() => _isLoadingSuggestions = false);
      }
    } catch (_) {
      setState(() => _isLoadingSuggestions = false);
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _addressController.dispose();
    _rateController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _isSaving) {
      return;
    }

    final rate = double.parse(_rateController.text.trim());
    final startTimeStr = _formatTimeOfDay(_startTime);
    final endTimeStr = _formatTimeOfDay(_endTime);

    setState(() {
      _isSaving = true;
      _errorText = null;
    });

    try {
      if (_isEditing) {
        await widget.repository.updateSpace(
          space: widget.existingSpace!,
          title: _titleController.text,
          address: _addressController.text,
          description: _descriptionController.text,
          hourlyRate: rate,
          amenities: _selectedAmenities.toList(),
          isListed: _isListed,
          availableStartTime: startTimeStr,
          availableEndTime: endTimeStr,
          availableStartDate: _availableStartDate,
          latitude: _selectedLatitude,
          longitude: _selectedLongitude,
        );
      } else {
        await widget.repository.createSpace(
          owner: widget.currentUser,
          title: _titleController.text,
          address: _addressController.text,
          description: _descriptionController.text,
          hourlyRate: rate,
          amenities: _selectedAmenities.toList(),
          availableStartTime: startTimeStr,
          availableEndTime: endTimeStr,
          availableStartDate: _availableStartDate,
          latitude: _selectedLatitude,
          longitude: _selectedLongitude,
        );
      }

      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _errorText = error.toString();
          _isSaving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final theme = Theme.of(context);

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _isEditing ? 'Edit Parking Space' : 'List a Parking Space',
                      style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                    ),
                  ),
                  IconButton(
                    onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_errorText != null) ...[
                MaterialBanner(
                  backgroundColor: theme.colorScheme.errorContainer,
                  content: Text(
                    _errorText!,
                    style: TextStyle(
                      color: theme.colorScheme.onErrorContainer,
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => setState(() => _errorText = null),
                      child: const Text('Dismiss'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
              ],
              TextFormField(
                controller: _titleController,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Space title',
                  hintText: 'e.g. Covered Driveway near Main St',
                  border: OutlineInputBorder(),
                ),
                validator: (value) {
                  if (value == null || value.trim().length < 3) {
                    return 'Enter a title (at least 3 characters).';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Address in Malaysia',
                      style: theme.textTheme.labelLarge,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () async {
                      final result = await showDialog<Map<String, dynamic>>(
                        context: context,
                        builder: (context) => MapPickerDialog(
                          initialLatitude: _selectedLatitude,
                          initialLongitude: _selectedLongitude,
                        ),
                      );
                      if (result != null && mounted) {
                        setState(() {
                          _addressController.text = result['address'] as String;
                          _selectedLatitude = result['lat'] as double;
                          _selectedLongitude = result['lon'] as double;
                        });
                      }
                    },
                    icon: const Icon(Icons.map_outlined, size: 16),
                    label: const Text('Pick on Map'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              TextFormField(
                controller: _addressController,
                textInputAction: TextInputAction.next,
                onChanged: _searchAddress,
                decoration: InputDecoration(
                  labelText: 'Search Malaysian address',
                  hintText: 'e.g. KLCC, Bangsar, Penang...',
                  border: const OutlineInputBorder(),
                  suffixIcon: _isLoadingSuggestions
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: Padding(
                            padding: EdgeInsets.all(12),
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : const Icon(Icons.search),
                ),
                validator: (value) {
                  if (value == null || value.trim().length < 4) {
                    return 'Enter the space address in Malaysia.';
                  }
                  return null;
                },
              ),
              if (_addressSuggestions.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(top: 4),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: theme.colorScheme.outlineVariant),
                  ),
                  child: ListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _addressSuggestions.length,
                    itemBuilder: (context, index) {
                      final suggestion = _addressSuggestions[index];
                      return ListTile(
                        leading: const Icon(Icons.location_on, size: 18),
                        title: Text(
                          suggestion['display_name'],
                          style: theme.textTheme.bodySmall,
                        ),
                        onTap: () {
                          setState(() {
                            _addressController.text = suggestion['display_name'];
                            _selectedLatitude = suggestion['lat'];
                            _selectedLongitude = suggestion['lon'];
                            _addressSuggestions = [];
                          });
                        },
                      );
                    },
                  ),
                ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _rateController,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Hourly rate (MYR)',
                  prefixText: 'RM ',
                  suffixText: '/ hr',
                  border: OutlineInputBorder(),
                ),
                validator: (value) {
                  final parsed = double.tryParse(value?.trim() ?? '');
                  if (parsed == null || parsed <= 0) {
                    return 'Enter a valid hourly rate greater than 0.';
                  }
                  if (parsed > 500) {
                    return 'Hourly rate looks too high (max RM 500/hr).';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _descriptionController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Access instructions & notes',
                  hintText: 'Gate code details, clearance height, vehicle size...',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Amenities',
                style: theme.textTheme.labelLarge,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: kParkingAmenities.map((amenity) {
                  final selected = _selectedAmenities.contains(amenity);
                  return FilterChip(
                    label: Text(amenity),
                    selected: selected,
                    onSelected: (value) {
                      setState(() {
                        if (value) {
                          _selectedAmenities.add(amenity);
                        } else {
                          _selectedAmenities.remove(amenity);
                        }
                      });
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              Text(
                'Availability Date & Time Range',
                style: theme.textTheme.labelLarge,
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _availableStartDate,
                    firstDate: DateTime.now().subtract(const Duration(days: 1)),
                    lastDate: DateTime.now().add(const Duration(days: 365 * 2)),
                  );
                  if (picked != null) {
                    setState(() => _availableStartDate = picked);
                  }
                },
                icon: const Icon(Icons.calendar_today, size: 18),
                label: Text(
                  'Available From Date: ${_availableStartDate.month}/${_availableStartDate.day}/${_availableStartDate.year}',
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final picked = await showTimePicker(
                          context: context,
                          initialTime: _startTime,
                        );
                        if (picked != null) {
                          setState(() => _startTime = picked);
                        }
                      },
                      icon: const Icon(Icons.schedule, size: 18),
                      label: Text('From: ${_startTime.format(context)}'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final picked = await showTimePicker(
                          context: context,
                          initialTime: _endTime,
                        );
                        if (picked != null) {
                          setState(() => _endTime = picked);
                        }
                      },
                      icon: const Icon(Icons.schedule_outlined, size: 18),
                      label: Text('To: ${_endTime.format(context)}'),
                    ),
                  ),
                ],
              ),
              if (_isEditing) ...[
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Visible to renters'),
                  subtitle: const Text('Pause listing if temporarily unavailable'),
                  value: _isListed,
                  onChanged: (value) => setState(() => _isListed = value),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _isSaving ? null : _submit,
                icon: _isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(_isEditing ? Icons.save_outlined : Icons.add_location_alt),
                label: Text(_isEditing ? 'Save Changes' : 'Publish Space'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
