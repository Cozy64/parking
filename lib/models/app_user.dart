/// Represents an authenticated user of the parking rental app.
class AppUser {
  const AppUser({
    required this.uid,
    required this.email,
    required this.displayName,
  });

  final String uid;
  final String email;
  final String displayName;

  String get effectiveName =>
      displayName.trim().isNotEmpty ? displayName.trim() : email.split('@').first;

  factory AppUser.fromMap(Map<String, dynamic> map, {required String uid}) {
    return AppUser(
      uid: uid,
      email: (map['email'] as String?) ?? '',
      displayName: (map['displayName'] as String?) ?? '',
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'email': email,
      'displayName': displayName,
    };
  }
}
