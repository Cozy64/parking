import 'package:flutter/material.dart';

import '../models/app_user.dart';
import '../models/booking.dart';
import '../models/parking_space.dart';
import '../services/parking_repository.dart';
import '../utils/formatters.dart';
import '../widgets/book_space_sheet.dart';
import '../widgets/parking_pass_sheet.dart';
import '../widgets/status_badge.dart';

enum _RentView { browse, myRentals }

/// Tab 1: Allows the signed-in user to search, rent, and manage their rentals.
class RentTab extends StatefulWidget {
  const RentTab({
    super.key,
    required this.repository,
    required this.currentUser,
  });

  final ParkingRepository repository;
  final AppUser currentUser;

  @override
  State<RentTab> createState() => _RentTabState();
}

class _RentTabState extends State<RentTab> {
  final _searchController = TextEditingController();
  _RentView _view = _RentView.browse;
  bool _availableOnly = true;
  String _query = '';
  Set<String> _selectedAmenityFilters = {};
  double _maxPriceFilter = 50.0;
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

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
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
      setState(() => _view = _RentView.myRentals);
    }
  }

  Future<void> _finishBooking(
    Booking booking,
    BookingStatus targetStatus,
  ) async {
    final verb =
        targetStatus == BookingStatus.cancelled ? 'Cancel' : 'End';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$verb rental?'),
        content: Text(
          '$verb your rental at "${booking.spaceTitle}" and free the parking space?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('$verb Rental'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) {
      return;
    }

    try {
      await widget.repository.finishBooking(
        booking: booking,
        targetStatus: targetStatus,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              targetStatus == BookingStatus.cancelled
                  ? 'Rental cancelled.'
                  : 'Rental completed.',
            ),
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
    return StreamBuilder<List<Booking>>(
      stream: widget.repository.watchRenterBookings(widget.currentUser.uid),
      builder: (context, bookingsSnapshot) {
        final bookings = bookingsSnapshot.data ?? const <Booking>[];
        final activeCount = bookings.where((b) => b.isActive).length;

        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: SegmentedButton<_RentView>(
                segments: [
                  const ButtonSegment<_RentView>(
                    value: _RentView.browse,
                    icon: Icon(Icons.search),
                    label: Text('Browse Spots'),
                  ),
                  ButtonSegment<_RentView>(
                    value: _RentView.myRentals,
                    icon: const Icon(Icons.receipt_long_outlined),
                    label: Text(
                      activeCount > 0
                          ? 'My Rentals ($activeCount)'
                          : 'My Rentals',
                    ),
                  ),
                ],
                selected: {_view},
                onSelectionChanged: (selection) {
                  setState(() => _view = selection.first);
                },
              ),
            ),
            Expanded(
              child: _view == _RentView.browse
                  ? _buildBrowseView()
                  : _buildMyRentalsView(bookingsSnapshot),
            ),
          ],
        );
      },
    );
  }

  Widget _buildBrowseView() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Column(
            children: [
              TextField(
                controller: _searchController,
                onChanged: (value) =>
                    setState(() => _query = value.trim().toLowerCase()),
                decoration: InputDecoration(
                  hintText: 'Search address, title, or amenity...',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _query.isNotEmpty
                      ? IconButton(
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _query = '');
                          },
                          icon: const Icon(Icons.clear),
                        )
                      : null,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  FilterChip(
                    label: const Text('Available only'),
                    selected: _availableOnly,
                    onSelected: (value) =>
                        setState(() => _availableOnly = value),
                  ),
                  const SizedBox(width: 8),
                  ActionChip(
                    avatar: const Icon(Icons.filter_list, size: 16),
                    label: Text('Max: RM ${_maxPriceFilter.toStringAsFixed(0)}/h'),
                    onPressed: () async {
                      final val = await showDialog<double>(
                        context: context,
                        builder: (context) {
                          double tempPrice = _maxPriceFilter;
                          return AlertDialog(
                            title: const Text('Filter by Max Hourly Rate'),
                            content: StatefulBuilder(
                              builder: (context, setStateModal) {
                                return Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text('RM ${tempPrice.toStringAsFixed(0)} / hour',
                                        style: Theme.of(context).textTheme.titleLarge),
                                    Slider(
                                      value: tempPrice,
                                      min: 2.0,
                                      max: 100.0,
                                      divisions: 49,
                                      label: 'RM ${tempPrice.toStringAsFixed(0)}',
                                      onChanged: (v) => setStateModal(() => tempPrice = v),
                                    ),
                                  ],
                                );
                              },
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.of(context).pop(),
                                child: const Text('Cancel'),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.of(context).pop(tempPrice),
                                child: const Text('Apply'),
                              ),
                            ],
                          );
                        },
                      );
                      if (val != null) {
                        setState(() => _maxPriceFilter = val);
                      }
                    },
                  ),
                ],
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
              const SizedBox(height: 6),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: ['Covered', 'EV Charger', 'Gated', '24/7 Access', 'Security Camera'].map((amenity) {
                    final selected = _selectedAmenityFilters.contains(amenity);
                    return Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: FilterChip(
                        label: Text(amenity),
                        selected: selected,
                        onSelected: (val) {
                          setState(() {
                            if (val) {
                              _selectedAmenityFilters.add(amenity);
                            } else {
                              _selectedAmenityFilters.remove(amenity);
                            }
                          });
                        },
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: StreamBuilder<List<ParkingSpace>>(
            stream: widget.repository.watchAllSpaces(),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return _ErrorNotice(error: snapshot.error.toString());
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }

              final filtered = snapshot.data!.where((space) {
                if (_availableOnly && !space.canBeRented) {
                  return false;
                }
                if (space.hourlyRate > _maxPriceFilter) {
                  return false;
                }
                if (_selectedAmenityFilters.isNotEmpty) {
                  if (!_selectedAmenityFilters.every((a) => space.amenities.contains(a))) {
                    return false;
                  }
                }
                if (_selectedAreaFilter != null && _selectedAreaFilter != 'All Malaysia') {
                  final areaKeywords = _malaysianAreaKeywords[_selectedAreaFilter!] ?? [];
                  final spaceText = '${space.title} ${space.address} ${space.description}'.toLowerCase();
                  final matchesArea = areaKeywords.any((kw) => spaceText.contains(kw));
                  if (!matchesArea) return false;
                }
                if (_query.isEmpty) {
                  return true;
                }
                final q = _query.toLowerCase();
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

              if (filtered.isEmpty) {
                return _EmptyState(
                  icon: Icons.local_parking_outlined,
                  title: 'No matching parking spaces',
                  subtitle: _query.isNotEmpty
                      ? 'Try clearing your search or turning off the filter.'
                      : 'Spaces listed by hosts will show up here.',
                );
              }

              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                itemCount: filtered.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) {
                  final space = filtered[index];
                  return _BrowseSpaceCard(
                    space: space,
                    isOwnListing: space.ownerId == widget.currentUser.uid,
                    onRent: () => _openBookingSheet(space),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildMyRentalsView(AsyncSnapshot<List<Booking>> snapshot) {
    if (snapshot.hasError) {
      return _ErrorNotice(error: snapshot.error.toString());
    }
    if (!snapshot.hasData) {
      return const Center(child: CircularProgressIndicator());
    }

    final bookings = snapshot.data!;
    if (bookings.isEmpty) {
      return const _EmptyState(
        icon: Icons.directions_car_outlined,
        title: 'No rentals yet',
        subtitle: 'Rent an available parking spot from Browse Spots.',
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      itemCount: bookings.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final booking = bookings[index];
        return _RenterBookingCard(
          booking: booking,
          onEnd: () => _finishBooking(booking, BookingStatus.completed),
          onCancel: () => _finishBooking(booking, BookingStatus.cancelled),
        );
      },
    );
  }
}

class _BrowseSpaceCard extends StatelessWidget {
  const _BrowseSpaceCard({
    required this.space,
    required this.isOwnListing,
    required this.onRent,
  });

  final ParkingSpace space;
  final bool isOwnListing;
  final VoidCallback onRent;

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
          'Occupied',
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
                      Row(
                        children: [
                          Icon(
                            Icons.location_on_outlined,
                            size: 16,
                            color: colors.onSurfaceVariant,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              space.address,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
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
            if (space.description.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                space.description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 4),
            Text(
              'Available from: ${formatShortDate(space.availableStartDate)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                fontSize: 11,
              ),
            ),
            if (space.amenities.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: space.amenities
                    .map(
                      (amenity) => Chip(
                        label: Text(amenity),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    )
                    .toList(),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    isOwnListing
                        ? 'Your listing (manage in Host tab)'
                        : 'Host: ${space.ownerName}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
                if (isOwnListing)
                  const StatusBadge(
                    label: 'Your space',
                    backgroundColor: Color(0xFFE8EAF6),
                    foregroundColor: Color(0xFF1A237E),
                  )
                else
                  FilledButton(
                    onPressed: space.canBeRented ? onRent : null,
                    child: Text(space.canBeRented ? 'Rent' : label),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RenterBookingCard extends StatelessWidget {
  const _RenterBookingCard({
    required this.booking,
    required this.onEnd,
    required this.onCancel,
  });

  final Booking booking;
  final VoidCallback onEnd;
  final VoidCallback onCancel;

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
              booking.spaceAddress,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Plate: ${booking.vehiclePlate} • ${booking.hours}h • Total ${formatCurrency(booking.totalPrice)}',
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
            if (booking.isActive) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: () {
                      showModalBottomSheet(
                        context: context,
                        isScrollControlled: true,
                        useSafeArea: true,
                        builder: (context) => ParkingPassSheet(booking: booking),
                      );
                    },
                    icon: const Icon(Icons.qr_code, size: 18),
                    label: const Text('View QR Pass'),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: onCancel,
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonal(
                    onPressed: onEnd,
                    child: const Text('End'),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 54,
              color: theme.colorScheme.outline,
            ),
            const SizedBox(height: 12),
            Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorNotice extends StatelessWidget {
  const _ErrorNotice({required this.error});

  final String error;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          'Unable to load data:\n$error',
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}
