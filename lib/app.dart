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
  State<MyApp> createState() => MyAppState();

  static MyAppState of(BuildContext context) =>
      context.findAncestorStateOfType<MyAppState>()!;
}

class MyAppState extends State<MyApp> {
  late final AuthService _authService =
      widget.authService ?? FirebaseAuthService();
  late final ParkingRepository _parkingRepository =
      widget.parkingRepository ?? FirestoreParkingRepository();

  ThemeMode _themeMode = ThemeMode.system;

  void setThemeMode(ThemeMode mode) {
    setState(() => _themeMode = mode);
  }

  ThemeMode get themeMode => _themeMode;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ParkShare',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1E56A0),
          brightness: Brightness.light,
        ),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1E56A0),
          brightness: Brightness.dark,
        ),
      ),
      themeMode: _themeMode,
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
