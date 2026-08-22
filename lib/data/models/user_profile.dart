enum UserRole {
  admin,
  doctor,
  nurse,
  xrayTech,
  labTech;

  String get displayName {
    switch (this) {
      case UserRole.admin:
        return 'Administrator';
      case UserRole.doctor:
        return 'Medical Doctor';
      case UserRole.nurse:
        return 'Clinical Nurse';
      case UserRole.xrayTech:
        return 'X-Ray Technician';
      case UserRole.labTech:
        return 'Laboratory Technician';
    }
  }

  static UserRole fromString(String? roleStr) {
    if (roleStr == null || roleStr.trim().isEmpty) return UserRole.nurse;
    final clean = roleStr.trim().toLowerCase();
    return UserRole.values.firstWhere(
      (e) => e.name.toLowerCase() == clean,
      orElse: () => UserRole.nurse, // default to nurse role
    );
  }
}

class UserProfile {
  final String uid;
  final String name;
  final String email;
  final UserRole role;
  final String? themeMode; // 'light', 'dark', 'system'
  final String? photoUrl;
  final bool isActive;
  final DateTime? createdAt;

  UserProfile({
    required this.uid,
    required this.name,
    required this.email,
    required this.role,
    this.themeMode,
    this.photoUrl,
    this.isActive = true,
    this.createdAt,
  });

  String get displayName => name;

  UserProfile copyWith({
    String? uid,
    String? name,
    String? email,
    UserRole? role,
    String? themeMode,
    String? photoUrl,
    bool? isActive,
    DateTime? createdAt,
  }) {
    return UserProfile(
      uid: uid ?? this.uid,
      name: name ?? this.name,
      email: email ?? this.email,
      role: role ?? this.role,
      themeMode: themeMode ?? this.themeMode,
      photoUrl: photoUrl ?? this.photoUrl,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'uid': uid,
      'name': name,
      'email': email,
      'role': role.name,
      'themeMode': themeMode,
      'photoUrl': photoUrl,
      'isActive': isActive,
      'createdAt': createdAt?.toIso8601String(),
    };
  }

  factory UserProfile.fromMap(Map<String, dynamic>? map) {
    if (map == null) {
      return UserProfile(
        uid: '',
        name: 'Medical Staff',
        email: '',
        role: UserRole.nurse,
      );
    }
    final uidVal = map['uid']?.toString() ?? '';
    final nameVal = map['name']?.toString() ?? map['displayName']?.toString() ?? 'Medical Staff';
    final emailVal = map['email']?.toString() ?? '';
    final roleVal = UserRole.fromString(map['role']?.toString());
    final themeVal = map['themeMode']?.toString();
    final photoVal = map['photoUrl']?.toString();
    final isActiveVal = map['isActive'] == true || map['isActive'] == null;
    final createdAtVal = map['createdAt'] != null
        ? DateTime.tryParse(map['createdAt'].toString())
        : null;

    return UserProfile(
      uid: uidVal,
      name: nameVal,
      email: emailVal,
      role: roleVal,
      themeMode: themeVal,
      photoUrl: photoVal,
      isActive: isActiveVal,
      createdAt: createdAtVal,
    );
  }
}
