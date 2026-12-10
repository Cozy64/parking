import 'package:flutter/material.dart';

import 'models/app_user.dart';
import 'pages/auth_page.dart';
import 'pages/home_shell.dart';
import 'services/auth_service.dart';
import 'services/parking_repository.dart';

class MyApp extends StatefulWidget {
  const MyApp({
    super.key,
    this.authService,
    this.parkingRepository,
  });

  final AuthService? authService;
  final ParkingRepository? parkingRepository;

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  late final AuthService _authService =
      widget.authService ?? FirebaseAuthService();
  late final ParkingRepository _parkingRepository =
      widget.parkingRepository ?? FirestoreParkingRepository();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ParkShare',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1E56A0),
        ),
      ),
      home: StreamBuilder<AppUser?>(
        stream: _authService.authStateChanges,
        initialData: _authService.currentUser,
        builder: (context, snapshot) {
          final user = snapshot.data;
          if (user == null) {
            return AuthPage(authService: _authService);
          }

          return HomeShell(
            user: user,
            authService: _authService,
            parkingRepository: _parkingRepository,
          );
        },
      ),
    );
  }
}
