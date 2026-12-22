import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Scanner screen / dialog for hosts to verify renter parking passes via camera.
class QrScannerDialog extends StatefulWidget {
  const QrScannerDialog({
    super.key,
    required this.bookingId,
  });

  final String bookingId;

  @override
  State<QrScannerDialog> createState() => _QrScannerDialogState();
}

class _QrScannerDialogState extends State<QrScannerDialog> {
  final MobileScannerController _controller = MobileScannerController();
  bool _isProcessing = false;
  String _scanMode = 'check_in'; // 'check_in' or 'check_out'

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _verifyScannedCode(String rawQr) async {
    if (_isProcessing) return;
    setState(() => _isProcessing = true);

    try {
      final callable =
          FirebaseFunctions.instance.httpsCallable('verifyParkingCheckIn');
      final result = await callable.call({
        'bookingId': widget.bookingId,
        'qr': rawQr,
        'mode': _scanMode,
      });

      final data = result.data as Map<dynamic, dynamic>?;
      if (mounted) {
        Navigator.of(context).pop(true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Successfully verified ${_scanMode == 'check_in' ? 'Check-In' : 'Check-Out'}!',
            ),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isProcessing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Scan verification failed: ${e.toString()}'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Scan Parking Pass'),
        actions: [
          IconButton(
            onPressed: () => _controller.toggleTorch(),
            icon: const Icon(Icons.flash_on),
          ),
          IconButton(
            onPressed: () => _controller.switchCamera(),
            icon: const Icon(Icons.camera_front),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment<String>(
                  value: 'check_in',
                  icon: Icon(Icons.login),
                  label: Text('Check-In'),
                ),
                ButtonSegment<String>(
                  value: 'check_out',
                  icon: Icon(Icons.logout),
                  label: Text('Check-Out'),
                ),
              ],
              selected: {_scanMode},
              onSelectionChanged: (selection) {
                setState(() => _scanMode = selection.first);
              },
            ),
          ),
          Expanded(
            child: Stack(
              children: [
                MobileScanner(
                  controller: _controller,
                  onDetect: (capture) {
                    final barcodes = capture.barcodes;
                    if (barcodes.isNotEmpty && !_isProcessing) {
                      final rawValue = barcodes.first.rawValue;
                      if (rawValue != null && rawValue.isNotEmpty) {
                        _verifyScannedCode(rawValue);
                      }
                    }
                  },
                ),
                if (_isProcessing)
                  Container(
                    color: Colors.black54,
                    child: const Center(
                      child: CircularProgressIndicator(color: Colors.white),
                    ),
                  ),
                Center(
                  child: Container(
                    width: 250,
                    height: 250,
                    decoration: BoxDecoration(
                      border: Border.all(color: theme.colorScheme.primary, width: 3),
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Text(
              'Align renter QR pass inside the frame to scan',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}
