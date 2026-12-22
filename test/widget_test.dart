import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:parking/app.dart';
import 'package:parking/models/app_user.dart';
import 'package:parking/models/booking.dart';
import 'package:parking/models/parking_space.dart';
import 'package:parking/services/auth_service.dart';
import 'package:parking/services/parking_repository.dart';

class _FakeAuthService implements AuthService {
  _FakeAuthService({AppUser? initialUser}) : _currentUser = initialUser;

  final _controller = StreamController<AppUser?>.broadcast();
  AppUser? _currentUser;

  final Map<String, ({String password, AppUser user})> _accounts = {
    'alex@example.com': (
      password: 'password123',
      user: const AppUser(
        uid: 'user-alex',
        email: 'alex@example.com',
        displayName: 'Alex Driver',
      ),
    ),
    'sam@example.com': (
      password: 'password123',
      user: const AppUser(
        uid: 'host-sam',
        email: 'sam@example.com',
        displayName: 'Sam Host',
      ),
    ),
  };

  @override
  Stream<AppUser?> get authStateChanges => _controller.stream;

  @override
  AppUser? get currentUser => _currentUser;

  @override
  Future<AppUser> signIn({
    required String email,
    required String password,
  }) async {
    final record = _accounts[email.trim()];
    if (record == null || record.password != password) {
      throw const AuthFailure('Incorrect email or password.');
    }
    _currentUser = record.user;
    _controller.add(_currentUser);
    return record.user;
  }

  @override
  Future<AppUser> register({
    required String email,
    required String password,
    required String displayName,
  }) async {
    final normalized = email.trim();
    if (_accounts.containsKey(normalized)) {
      throw const AuthFailure(
        'An account already exists for that email address.',
      );
    }
    final user = AppUser(
      uid: 'user-${_accounts.length + 1}',
      email: normalized,
      displayName: displayName.trim(),
    );
    _accounts[normalized] = (password: password, user: user);
    _currentUser = user;
    _controller.add(user);
    return user;
  }

  @override
  Future<AppUser> signInWithGoogle() async {
    const user = AppUser(
      uid: 'google-user-1',
      email: 'google.driver@gmail.com',
      displayName: 'Google Driver',
    );
    _currentUser = user;
    _controller.add(user);
    return user;
  }

  @override
  Future<void> sendPasswordResetEmail(String email) async {}

  @override
  Future<void> signOut() async {
    _currentUser = null;
    _controller.add(null);
  }
}

class _FakeParkingRepository implements ParkingRepository {
  _FakeParkingRepository({List<ParkingSpace>? initialSpaces})
      : _spaces = [...?initialSpaces];

  final _spacesController = StreamController<List<ParkingSpace>>.broadcast();
  final _bookingsController = StreamController<List<Booking>>.broadcast();

  final List<ParkingSpace> _spaces;
  final List<Booking> _bookings = [];
  int _idCounter = 1;

  void _emitAll() {
    _spacesController.add(List.unmodifiable(_spaces));
    _bookingsController.add(List.unmodifiable(_bookings));
  }

  Stream<T> _seededStream<T>(Stream<T> broadcast, T Function() snapshot) {
    late StreamController<T> controller;
    StreamSubscription<T>? sub;
    controller = StreamController<T>(
      onListen: () {
        controller.add(snapshot());
        sub = broadcast.listen(controller.add, onError: controller.addError);
      },
      onCancel: () => sub?.cancel(),
    );
    return controller.stream;
  }

  @override
  Stream<List<ParkingSpace>> watchAllSpaces() =>
      _seededStream(_spacesController.stream, () => List.unmodifiable(_spaces));

  @override
  Stream<List<ParkingSpace>> watchOwnedSpaces(String ownerId) => _seededStream(
        _spacesController.stream.map(
          (list) => list.where((s) => s.ownerId == ownerId).toList(),
        ),
        () => _spaces.where((s) => s.ownerId == ownerId).toList(),
      );

  @override
  Stream<List<Booking>> watchRenterBookings(String renterId) => _seededStream(
        _bookingsController.stream.map(
          (list) => list.where((b) => b.renterId == renterId).toList(),
        ),
        () => _bookings.where((b) => b.renterId == renterId).toList(),
      );

  @override
  Stream<List<Booking>> watchOwnerBookings(String ownerId) => _seededStream(
        _bookingsController.stream.map(
          (list) => list.where((b) => b.ownerId == ownerId).toList(),
        ),
        () => _bookings.where((b) => b.ownerId == ownerId).toList(),
      );

  @override
  Future<ParkingSpace> createSpace({
    required AppUser owner,
    required String title,
    required String address,
    required String description,
    required double hourlyRate,
    required List<String> amenities,
    required String availableStartTime,
    required String availableEndTime,
    required DateTime availableStartDate,
    double? latitude,
    double? longitude,
  }) async {
    final now = DateTime.now();
    final space = ParkingSpace(
      id: 'space-${_idCounter++}',
      ownerId: owner.uid,
      ownerName: owner.effectiveName,
      title: title.trim(),
      address: address.trim(),
      description: description.trim(),
      hourlyRate: hourlyRate,
      amenities: amenities,
      isListed: true,
      activeBookingId: null,
      createdAt: now,
      updatedAt: now,
      availableStartTime: availableStartTime,
      availableEndTime: availableEndTime,
      availableStartDate: availableStartDate,
      latitude: latitude,
      longitude: longitude,
    );
    _spaces.insert(0, space);
    _emitAll();
    return space;
  }

  @override
  Future<void> updateSpace({
    required ParkingSpace space,
    required String title,
    required String address,
    required String description,
    required double hourlyRate,
    required List<String> amenities,
    required bool isListed,
    required String availableStartTime,
    required String availableEndTime,
    required DateTime availableStartDate,
    double? latitude,
    double? longitude,
  }) async {
    final index = _spaces.indexWhere((s) => s.id == space.id);
    if (index == -1) return;
    _spaces[index] = space.copyWith(
      title: title.trim(),
      address: address.trim(),
      description: description.trim(),
      hourlyRate: hourlyRate,
      amenities: amenities,
      isListed: isListed,
      availableStartTime: availableStartTime,
      availableEndTime: availableEndTime,
      availableStartDate: availableStartDate,
      latitude: latitude ?? space.latitude,
      longitude: longitude ?? space.longitude,
      updatedAt: DateTime.now(),
    );
    _emitAll();
  }

  @override
  Future<void> setSpaceListed({
    required String spaceId,
    required bool isListed,
  }) async {
    final index = _spaces.indexWhere((s) => s.id == spaceId);
    if (index == -1) return;
    _spaces[index] = _spaces[index].copyWith(isListed: isListed);
    _emitAll();
  }

  @override
  Future<void> deleteSpace(String spaceId) async {
    _spaces.removeWhere((s) => s.id == spaceId);
    _emitAll();
  }

  @override
  Future<Booking> rentSpace({
    required ParkingSpace space,
    required AppUser renter,
    required DateTime startTime,
    required DateTime endTime,
    required String vehiclePlate,
  }) async {
    final index = _spaces.indexWhere((s) => s.id == space.id);
    if (index == -1 || !_spaces[index].canBeRented) {
      throw const ParkingActionException('Space unavailable.');
    }
    final hours = endTime.difference(startTime).inHours.clamp(1, 8760);
    final totalPrice = space.hourlyRate * hours;
    final booking = Booking(
      id: 'booking-${_idCounter++}',
      spaceId: space.id,
      spaceTitle: space.title,
      spaceAddress: space.address,
      ownerId: space.ownerId,
      ownerName: space.ownerName,
      renterId: renter.uid,
      renterName: renter.effectiveName,
      renterEmail: renter.email,
      vehiclePlate: vehiclePlate.trim().toUpperCase(),
      hours: hours,
      hourlyRate: space.hourlyRate,
      totalPrice: totalPrice,
      startTime: startTime,
      endTime: endTime,
      status: BookingStatus.active,
      createdAt: DateTime.now(),
    );
    _bookings.insert(0, booking);
    _spaces[index] = _spaces[index].copyWith(activeBookingId: booking.id);
    _emitAll();
    return booking;
  }

  @override
  Future<void> finishBooking({
    required Booking booking,
    required BookingStatus targetStatus,
  }) async {
    final bIndex = _bookings.indexWhere((b) => b.id == booking.id);
    if (bIndex != -1) {
      _bookings[bIndex] = _bookings[bIndex].copyWith(status: targetStatus);
    }
    final sIndex = _spaces.indexWhere((s) => s.id == booking.spaceId);
    if (sIndex != -1 && _spaces[sIndex].activeBookingId == booking.id) {
      _spaces[sIndex] = _spaces[sIndex].copyWith(clearActiveBookingId: true);
    }
    _emitAll();
  }
}

void main() {
  testWidgets(
      'User signs in, rents a space on Tab 1, and lists a space on Tab 2 with 1 account',
      (WidgetTester tester) async {
    final now = DateTime.now();
    final authService = _FakeAuthService();
    final repository = _FakeParkingRepository(
      initialSpaces: [
        ParkingSpace(
          id: 'spot-1',
          ownerId: 'host-sam',
          ownerName: 'Sam Host',
          title: 'Downtown Garage Bay',
          address: '100 Main St',
          description: 'Covered spot near elevator',
          hourlyRate: 5.0,
          amenities: const ['Covered', 'EV Charger'],
          isListed: true,
          activeBookingId: null,
          createdAt: now,
          updatedAt: now,
        ),
      ],
    );

    await tester.pumpWidget(
      MyApp(
        authService: authService,
        parkingRepository: repository,
      ),
    );
    await tester.pumpAndSettle();

    // 1. Starts on AuthPage when signed out.
    expect(find.text('ParkShare'), findsOneWidget);
    expect(find.text('Sign In'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email'),
      'alex@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'password123',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Sign In'));
    await tester.pumpAndSettle();

    // 2. Signed in with 1 account ("Alex Driver") and 2 tabs ("Rent Spot", "My Spaces").
    expect(find.text('Alex Driver'), findsOneWidget);
    expect(find.text('Rent Spot'), findsOneWidget);
    expect(find.text('My Spaces'), findsOneWidget);
    expect(find.text('Downtown Garage Bay'), findsOneWidget);

    // 3. Rent the spot on Tab 1.
    await tester.drag(find.byType(ListView), const Offset(0, -150));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Rent'));
    await tester.pumpAndSettle();

    expect(find.text('Rent Parking Space'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Vehicle license plate'),
      'EV-777',
    );

    await tester.tap(find.text('Confirm & Rent (RM 10.00)'));
    await tester.pumpAndSettle();

    // Automatically switches to My Rentals with the active booking.
    expect(find.text('My Rentals (1)'), findsOneWidget);
    expect(find.textContaining('EV-777'), findsOneWidget);

    // 4. Switch to Tab 2 (My Spaces / Host) under the same account and create a listing.
    await tester.tap(find.text('My Spaces'));
    await tester.pumpAndSettle();

    expect(find.text('Host Your Spaces'), findsOneWidget);
    await tester.tap(find.text('Add Spot'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Space title'),
      'Sunny Home Driveway',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Search Malaysian address'),
      '42 Maple Ave',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Hourly rate (MYR)'),
      '3.50',
    );
    final publishFinder = find.widgetWithText(FilledButton, 'Publish Space');
    await tester.ensureVisible(publishFinder);
    await tester.tap(publishFinder);
    await tester.pumpAndSettle();

    expect(find.text('Sunny Home Driveway'), findsOneWidget);
    expect(find.text('RM 3.50/hr'), findsOneWidget);

    // 5. Switch back to Tab 1 -> Browse Spots and verify own listing is labeled "Your space".
    await tester.tap(find.text('Rent Spot'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Browse Spots'));
    await tester.pumpAndSettle();

    expect(find.text('Sunny Home Driveway'), findsOneWidget);
    expect(find.text('Your space'), findsOneWidget);

    // 6. Sign out via the unified Account dialog.
    await tester.tap(find.text('Alex Driver'));
    await tester.pumpAndSettle();
    expect(find.text('alex@example.com'), findsOneWidget);
    await tester.tap(find.text('Sign Out'));
    await tester.pumpAndSettle();

    expect(find.text('Sign In'), findsOneWidget);
  });

  testWidgets('New user can register an account from AuthPage',
      (WidgetTester tester) async {
    final authService = _FakeAuthService();
    final repository = _FakeParkingRepository();

    await tester.pumpWidget(
      MyApp(
        authService: authService,
        parkingRepository: repository,
      ),
    );
    await tester.pumpAndSettle();

    final createToggle = find.text('New here? Create an account');
    await tester.ensureVisible(createToggle);
    await tester.tap(createToggle);
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Full name'),
      'Taylor Host',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Email'),
      'taylor@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'secret99',
    );
    final createButton = find.widgetWithText(FilledButton, 'Create Account');
    await tester.ensureVisible(createButton);
    await tester.tap(createButton);
    await tester.pumpAndSettle();

    expect(find.text('Taylor Host'), findsOneWidget);
    expect(find.text('Rent Spot'), findsOneWidget);
    expect(find.text('My Spaces'), findsOneWidget);
  });

  testWidgets('Ending a rental frees the spot and updates host bookings',
      (WidgetTester tester) async {
    final now = DateTime.now();
    final authService = _FakeAuthService(
      initialUser: const AppUser(
        uid: 'user-alex',
        email: 'alex@example.com',
        displayName: 'Alex Driver',
      ),
    );
    final spot = ParkingSpace(
      id: 'spot-1',
      ownerId: 'host-sam',
      ownerName: 'Sam Host',
      title: 'Airport Valet Spot',
      address: '88 Terminal Rd',
      description: 'Shuttle included',
      hourlyRate: 6.0,
      amenities: const ['Gated'],
      isListed: true,
      activeBookingId: null,
      createdAt: now,
      updatedAt: now,
    );
    final repository = _FakeParkingRepository(initialSpaces: [spot]);

    await tester.pumpWidget(
      MyApp(
        authService: authService,
        parkingRepository: repository,
      ),
    );
    await tester.pumpAndSettle();

    // Rent the spot.
    await tester.drag(find.byType(ListView), const Offset(0, -150));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Rent'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Vehicle license plate'),
      'FLY-202',
    );
    await tester.tap(find.text('Confirm & Rent (RM 12.00)'));
    await tester.pumpAndSettle();

    expect(find.text('Active'), findsOneWidget);

    // End the rental from My Rentals.
    await tester.tap(find.text('End'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('End Rental'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Completed'), findsOneWidget);

    // Spot is available again in Browse Spots.
    await tester.tap(find.text('Browse Spots'));
    await tester.pumpAndSettle();
    expect(find.text('Airport Valet Spot'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Rent'), findsOneWidget);
  });

  testWidgets('User can sign in with Google from AuthPage',
      (WidgetTester tester) async {
    final authService = _FakeAuthService();
    final repository = _FakeParkingRepository();

    await tester.pumpWidget(
      MyApp(
        authService: authService,
        parkingRepository: repository,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Continue with Google'), findsOneWidget);
    await tester.tap(find.text('Continue with Google'));
    await tester.pumpAndSettle();

    expect(find.text('Google Driver'), findsOneWidget);
    expect(find.text('Rent Spot'), findsOneWidget);
    expect(find.text('My Spaces'), findsOneWidget);
  });
}
