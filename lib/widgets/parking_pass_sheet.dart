import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models/booking.dart';
import '../utils/formatters.dart';

/// Bottom sheet displaying the renter's secure QR parking pass.
class ParkingPassSheet extends StatefulWidget {
  const ParkingPassSheet({
    super.key,
    required this.booking,
  });

  final Booking booking;

  @override
  State<ParkingPassSheet> createState() => _ParkingPassSheetState();
}

class _ParkingPassSheetState extends State<ParkingPassSheet> {
  bool _isLoading = true;
  String? _qrToken;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _fetchPassToken();
  }

  Future<void> _fetchPassToken() async {
    try {
      final callable =
          FirebaseFunctions.instance.httpsCallable('issueParkingPass');
      final result = await callable.call({'bookingId': widget.booking.id});
      final data = result.data as Map<dynamic, dynamic>?;
      final token = data?['token'] as String?;

      if (mounted) {
        setState(() {
          _qrToken = token ?? 'PK1.${widget.booking.id}.${widget.booking.renterId}';
          _isLoading = false;
        });
      }
    } catch (e) {
      // Fallback offline/demo token if cloud function is not deployed yet in local emulator
      if (mounted) {
        setState(() {
          _qrToken = 'PK1.booking.${widget.booking.id}.${widget.booking.renterId}';
          _isLoading = false;
          _errorText = 'Offline mode (using local pass token)';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Parking Pass QR',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            widget.booking.spaceTitle,
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
          Text(
            widget.booking.spaceAddress,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 20),
          Center(
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withAlpha(20),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: _isLoading
                  ? const SizedBox(
                      width: 220,
                      height: 220,
                      child: Center(child: CircularProgressIndicator()),
                    )
                  : QrImageView(
                      data: _qrToken ?? 'PK1.placeholder',
                      version: QrVersions.auto,
                      size: 220.0,
                      gapless: false,
                    ),
            ),
          ),
          const SizedBox(height: 16),
          if (_errorText != null)
            Center(
              child: Text(
                _errorText!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                Text(
                  'Show this QR code to the host for check-in / check-out',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 4),
                Text(
                  'Vehicle Plate: ${widget.booking.vehiclePlate}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  'Valid: ${formatShortDateTime(widget.booking.startTime)} → ${formatShortDateTime(widget.booking.endTime)}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
