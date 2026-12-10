import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../models/app_user.dart';

/// Abstraction for user authentication across the parking app.
abstract interface class AuthService {
  Stream<AppUser?> get authStateChanges;

  AppUser? get currentUser;

  Future<AppUser> signIn({
    required String email,
    required String password,
  });

  Future<AppUser> register({
    required String email,
    required String password,
    required String displayName,
  });

  Future<AppUser> signInWithGoogle();

  Future<void> sendPasswordResetEmail(String email);

  Future<void> signOut();
}

/// User-facing authentication exception with a readable message.
class AuthFailure implements Exception {
  const AuthFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Firebase Auth + Firestore profile implementation of [AuthService].
class FirebaseAuthService implements AuthService {
  FirebaseAuthService({
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;

  @override
  Stream<AppUser?> get authStateChanges =>
      _auth.userChanges().map(_toAppUser);

  @override
  AppUser? get currentUser => _toAppUser(_auth.currentUser);

  @override
  Future<AppUser> signIn({
    required String email,
    required String password,
  }) async {
    try {
      final credential = await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final user = _toAppUser(credential.user);
      if (user == null) {
        throw const AuthFailure('Sign in failed. Please try again.');
      }
      await _upsertUserProfile(user);
      return user;
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_mapFirebaseError(e));
    }
  }

  @override
  Future<AppUser> register({
    required String email,
    required String password,
    required String displayName,
  }) async {
    try {
      final credential = await _auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
      final firebaseUser = credential.user;
      if (firebaseUser == null) {
        throw const AuthFailure('Account creation failed. Please try again.');
      }

      final trimmedName = displayName.trim();
      if (trimmedName.isNotEmpty) {
        await firebaseUser.updateDisplayName(trimmedName);
        await firebaseUser.reload();
      }

      final updatedUser = _toAppUser(_auth.currentUser ?? firebaseUser) ??
          AppUser(
            uid: firebaseUser.uid,
            email: email.trim(),
            displayName: trimmedName,
          );
      await _upsertUserProfile(updatedUser);
      return updatedUser;
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_mapFirebaseError(e));
    }
  }

  @override
  Future<AppUser> signInWithGoogle() async {
    try {
      final provider = GoogleAuthProvider()
        ..addScope('email')
        ..addScope('profile');

      final credential = kIsWeb
          ? await _auth.signInWithPopup(provider)
          : await _auth.signInWithProvider(provider);

      final user = _toAppUser(credential.user);
      if (user == null) {
        throw const AuthFailure('Google sign-in failed. Please try again.');
      }
      await _upsertUserProfile(user);
      return user;
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_mapFirebaseError(e));
    }
  }

  @override
  Future<void> sendPasswordResetEmail(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
    } on FirebaseAuthException catch (e) {
      throw AuthFailure(_mapFirebaseError(e));
    }
  }

  @override
  Future<void> signOut() => _auth.signOut();

  Future<void> _upsertUserProfile(AppUser user) async {
    try {
      await _firestore.collection('users').doc(user.uid).set(
        {
          ...user.toMap(),
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    } catch (_) {
      // Profile sync failure should not block authentication.
    }
  }

  AppUser? _toAppUser(User? user) {
    if (user == null) {
      return null;
    }
    return AppUser(
      uid: user.uid,
      email: user.email ?? '',
      displayName: user.displayName ?? '',
    );
  }

  String _mapFirebaseError(FirebaseAuthException error) {
    return switch (error.code) {
      'invalid-email' => 'Please enter a valid email address.',
      'user-disabled' => 'This account has been disabled.',
      'user-not-found' ||
      'wrong-password' ||
      'invalid-credential' =>
        'Incorrect email or password.',
      'email-already-in-use' =>
        'An account already exists for that email address.',
      'weak-password' => 'Password must be at least 6 characters long.',
      'popup-closed-by-user' ||
      'cancelled-popup-request' ||
      'user-cancelled' =>
        'Google sign-in was cancelled.',
      'popup-blocked' =>
        'Sign-in popup was blocked by your browser. Allow popups and try again.',
      'account-exists-with-different-credential' =>
        'An account already exists with this email using a different sign-in method.',
      'operation-not-allowed' =>
        'This sign-in method is not enabled in Firebase Authentication.',
      'unsupported-platform' =>
        'Google sign-in via this flow is not supported on this platform.',
      'too-many-requests' =>
        'Too many attempts. Please wait a moment and try again.',
      'network-request-failed' =>
        'Network error. Check your connection and try again.',
      _ => error.message ?? 'Authentication failed (${error.code}).',
    };
  }
}
