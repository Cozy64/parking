import 'package:flutter/material.dart';

import '../models/app_user.dart';
import '../models/booking.dart';
import '../models/parking_space.dart';
import '../services/parking_repository.dart';
import '../utils/formatters.dart';
import '../widgets/space_form_sheet.dart';
import '../widgets/status_badge.dart';
import '../widgets/qr_scanner_dialog.dart';

enum _HostView { listings, bookings }

/// Tab 2: Allows the signed-in user to list spaces and manage incoming rentals.
class HostTab extends StatefulWidget {
  const HostTab({
    super.key,
    required this.repository,
    required this.currentUser,
  });

  final ParkingRepository repository;
  final AppUser currentUser;

  @override
  State<HostTab> createState() => _HostTabState();
}

class _HostTabState extends State<HostTab> {
  _HostView _view = _HostView.listings;

  Future<void> _openSpaceForm({ParkingSpace? existingSpace}) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => SpaceFormSheet(
        repository: widget.repository,
        currentUser: widget.currentUser,
        existingSpace: existingSpace,
      ),
    );

    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            existingSpace == null
                ? 'Parking space published!'
                : 'Parking space updated.',
          ),
        ),
      );
    }
  }

  Future<void> _toggleListed(ParkingSpace space, bool isListed) async {
    try {
      await widget.repository.setSpaceListed(
        spaceId: space.id,
        isListed: isListed,
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString())),
        );
      }
    }
  }

  Future<void> _deleteSpace(ParkingSpace space) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete parking space?'),
        content: Text('Remove "${space.title}" from your listings?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) {
      return;
    }

    try {
      await widget.repository.deleteSpace(space.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Listing deleted.')),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString())),
        );
      }
    }
  }

  Future<void> _completeBooking(Booking booking) async {
    try {
      await widget.repository.finishBooking(
        booking: booking,
        targetStatus: BookingStatus.completed,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('"${booking.spaceTitle}" is available again.'),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString())),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<ParkingSpace>>(
      stream: widget.repository.watchOwnedSpaces(widget.currentUser.uid),
      builder: (context, spacesSnapshot) {
        return StreamBuilder<List<Booking>>(
          stream: widget.repository.watchOwnerBookings(widget.currentUser.uid),
          builder: (context, bookingsSnapshot) {
            final spaces = spacesSnapshot.data ?? const <ParkingSpace>[];
            final bookings = bookingsSnapshot.data ?? const <Booking>[];
            final activeBookings = bookings.where((b) => b.isActive).toList();
            final earned = bookings
                .where((b) => b.status != BookingStatus.cancelled)
                .fold<double>(0, (sum, b) => sum + b.totalPrice);

            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Row(
                    children: [
                      _MetricCard(
                        label: 'Spaces',
                        value: '${spaces.length}',
                      ),
                      const SizedBox(width: 8),
                      _MetricCard(
                        label: 'Active',
                        value: '${activeBookings.length}',
                      ),
                      const SizedBox(width: 8),
                      _MetricCard(
                        label: 'Earned',
                        value: formatCurrency(earned),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: SegmentedButton<_HostView>(
                          segments: [
                            const ButtonSegment<_HostView>(
                              value: _HostView.listings,
                              icon: Icon(Icons.garage_outlined),
                              label: Text('My Listings'),
                            ),
                            ButtonSegment<_HostView>(
                              value: _HostView.bookings,
                              icon: const Icon(Icons.people_outline),
                              label: Text(
                                activeBookings.isNotEmpty
                                    ? 'Rentals (${activeBookings.length})'
                                    : 'Rentals',
                              ),
                            ),
                          ],
                          selected: {_view},
                          onSelectionChanged: (selection) {
                            setState(() => _view = selection.first);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: () => _openSpaceForm(),
                        icon: const Icon(Icons.add),
                        label: const Text('Add Spot'),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: _view == _HostView.listings
                      ? _buildListingsView(spacesSnapshot, bookings)
                      : _buildBookingsView(bookingsSnapshot),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildListingsView(
    AsyncSnapshot<List<ParkingSpace>> spacesSnapshot,
    List<Booking> ownerBookings,
  ) {
    if (spacesSnapshot.hasError) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Unable to load listings:\n${spacesSnapshot.error}'),
        ),
      );
    }
    if (!spacesSnapshot.hasData) {
      return const Center(child: CircularProgressIndicator());
    }

    final spaces = spacesSnapshot.data!;
    if (spaces.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.add_location_alt_outlined,
                size: 56,
                color: Theme.of(context).colorScheme.outline,
              ),
              const SizedBox(height: 12),
              Text(
                'Earn from your unused parking spot',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Text(
                'List a driveway, garage, or reserved spot so drivers can rent it.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => _openSpaceForm(),
                icon: const Icon(Icons.add),
                label: const Text('List Your First Space'),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      itemCount: spaces.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final space = spaces[index];
        final activeBooking = ownerBookings
            .where((b) => b.id == space.activeBookingId && b.isActive)
            .firstOrNull;
        return _HostSpaceCard(
          space: space,
          activeBooking: activeBooking,
          onToggleListed: (value) => _toggleListed(space, value),
          onEdit: () => _openSpaceForm(existingSpace: space),
          onDelete: () => _deleteSpace(space),
          onCompleteActiveBooking: activeBooking == null
              ? null
              : () => _completeBooking(activeBooking),
        );
      },
    );
  }

  Widget _buildBookingsView(AsyncSnapshot<List<Booking>> bookingsSnapshot) {
    if (bookingsSnapshot.hasError) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Unable to load rentals:\n${bookingsSnapshot.error}'),
        ),
      );
    }
    if (!bookingsSnapshot.hasData) {
      return const Center(child: CircularProgressIndicator());
    }

    final bookings = bookingsSnapshot.data!;
    if (bookings.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.event_available_outlined,
                size: 54,
                color: Theme.of(context).colorScheme.outline,
              ),
              const SizedBox(height: 12),
              Text(
                'No incoming bookings yet',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
              ),
              const SizedBox(height: 6),
              Text(
                'When drivers rent one of your spaces, their booking appears here.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      itemCount: bookings.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final booking = bookings[index];
        return _HostBookingCard(
          booking: booking,
          onComplete:
              booking.isActive ? () => _completeBooking(booking) : null,
        );
      },
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Card(
        color: theme.colorScheme.surfaceContainerLow,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HostSpaceCard extends StatelessWidget {
  const _HostSpaceCard({
    required this.space,
    required this.activeBooking,
    required this.onToggleListed,
    required this.onEdit,
    required this.onDelete,
    this.onCompleteActiveBooking,
  });

  final ParkingSpace space;
  final Booking? activeBooking;
  final ValueChanged<bool> onToggleListed;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback? onCompleteActiveBooking;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final (label, bg, fg) = switch (space.status) {
      ParkingSpaceStatus.available => (
          'Available',
          Colors.green.shade100,
          Colors.green.shade900,
        ),
      ParkingSpaceStatus.rented => (
          'Rented',
          colors.tertiaryContainer,
          colors.onTertiaryContainer,
        ),
      ParkingSpaceStatus.paused => (
          'Paused',
          colors.surfaceContainerHighest,
          colors.onSurfaceVariant,
        ),
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Uploaded: ${formatShortDate(space.createdAt)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontSize: 10,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        space.title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        space.address,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Available from: ${formatShortDate(space.availableStartDate)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${formatCurrency(space.hourlyRate)}/hr',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colors.primary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    StatusBadge(
                      label: label,
                      backgroundColor: bg,
                      foregroundColor: fg,
                    ),
                  ],
                ),
              ],
            ),
            if (activeBooking != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colors.tertiaryContainer.withAlpha(110),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Rented by ${activeBooking!.renterName} (${activeBooking!.vehiclePlate})',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) => QrScannerDialog(
                              bookingId: activeBooking!.id,
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.qr_code_scanner, size: 16),
                      label: const Text('Scan Pass'),
                    ),
                    const SizedBox(width: 8),
                    if (onCompleteActiveBooking != null)
                      TextButton(
                        onPressed: onCompleteActiveBooking,
                        child: const Text('Free Spot'),
                      ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 8),
            Row(
              children: [
                Switch(
                  value: space.isListed,
                  onChanged: space.isRented ? null : onToggleListed,
                ),
                const SizedBox(width: 4),
                Text(
                  space.isRented
                      ? 'Currently occupied'
                      : (space.isListed ? 'Listed' : 'Paused'),
                  style: theme.textTheme.bodySmall,
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Edit space',
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined),
                ),
                IconButton(
                  tooltip: 'Delete space',
                  onPressed: space.isRented ? null : onDelete,
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _HostBookingCard extends StatelessWidget {
  const _HostBookingCard({
    required this.booking,
    this.onComplete,
  });

  final Booking booking;
  final VoidCallback? onComplete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    final (label, bg, fg) = switch (booking.status) {
      BookingStatus.active => (
          'Active',
          Colors.green.shade100,
          Colors.green.shade900,
        ),
      BookingStatus.completed => (
          'Completed',
          colors.secondaryContainer,
          colors.onSecondaryContainer,
        ),
      BookingStatus.cancelled => (
          'Cancelled',
          colors.errorContainer,
          colors.onErrorContainer,
        ),
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    booking.spaceTitle,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                StatusBadge(
                  label: label,
                  backgroundColor: bg,
                  foregroundColor: fg,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Renter: ${booking.renterName} (${booking.renterEmail})',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 2),
            Text(
              'Plate: ${booking.vehiclePlate} • ${booking.hours}h • ${formatCurrency(booking.totalPrice)}',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${formatShortDateTime(booking.startTime)} → ${formatShortDateTime(booking.endTime)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            if (onComplete != null) ...[
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonal(
                  onPressed: onComplete,
                  child: const Text('Complete & Free Spot'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
