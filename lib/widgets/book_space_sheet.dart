import 'package:flutter/material.dart';

import '../models/app_user.dart';
import '../models/parking_space.dart';
import '../services/parking_repository.dart';

/// Modal sheet where a driver chooses duration & vehicle plate to rent a spot.
class BookSpaceSheet extends StatefulWidget {
  const BookSpaceSheet({
    super.key,
    required this.repository,
    required this.space,
    required this.currentUser,
  });

  final ParkingRepository repository;
  final ParkingSpace space;
  final AppUser currentUser;

  @override
  State<BookSpaceSheet> createState() => _BookSpaceSheetState();
}

class _BookSpaceSheetState extends State<BookSpaceSheet> {
  final _formKey = GlobalKey<FormState>();
  final _plateController = TextEditingController();
  int _hours = 2;
  bool _isBooking = false;
  String? _errorText;

  static const _quickDurations = [1, 2, 4, 8, 12, 24];

  @override
  void dispose() {
    _plateController.dispose();
    super.dispose();
  }

  double get _totalPrice => widget.space.hourlyRate * _hours;

  Future<void> _confirmRental() async {
    if (!_formKey.currentState!.validate() || _isBooking) {
      return;
    }

    setState(() {
      _isBooking = true;
      _errorText = null;
    });

    try {
      await widget.repository.rentSpace(
        space: widget.space,
        renter: widget.currentUser,
        hours: _hours,
        vehiclePlate: _plateController.text,
      );
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _errorText = error.toString();
          _isBooking = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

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
                      'Rent Parking Space',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed:
                        _isBooking ? null : () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Card(
                color: theme.colorScheme.surfaceContainerLow,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.space.title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          const Icon(Icons.location_on_outlined, size: 16),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              widget.space.address,
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Hosted by ${widget.space.ownerName} • \$${widget.space.hourlyRate.toStringAsFixed(2)}/hr',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      if (widget.space.description.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          widget.space.description,
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (_errorText != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _errorText!,
                    style: TextStyle(color: theme.colorScheme.onErrorContainer),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Text(
                'Rental duration',
                style: theme.textTheme.labelLarge,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _quickDurations.map((hours) {
                  return ChoiceChip(
                    label: Text('${hours}h'),
                    selected: _hours == hours,
                    onSelected: (_) => setState(() => _hours = hours),
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _plateController,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Vehicle license plate',
                  hintText: 'e.g. ABC-1234',
                  prefixIcon: Icon(Icons.directions_car_outlined),
                  border: OutlineInputBorder(),
                ),
                validator: (value) {
                  if (value == null || value.trim().length < 2) {
                    return 'Enter your vehicle license plate.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer.withAlpha(120),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Total for $_hours hour${_hours == 1 ? '' : 's'}'),
                        Text(
                          '\$${widget.space.hourlyRate.toStringAsFixed(2)} × $_hours',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                    Text(
                      '\$${_totalPrice.toStringAsFixed(2)}',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _isBooking ? null : _confirmRental,
                icon: _isBooking
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check_circle_outline),
                label: Text(
                  _isBooking
                      ? 'Confirming...'
                      : 'Confirm & Rent (\$${_totalPrice.toStringAsFixed(2)})',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
