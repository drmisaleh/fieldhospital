import 'dart:convert';
import 'master_data_audit_event.dart';
import '../../app/utils/app_datetime_utils.dart';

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
  final List<MasterDataAuditEvent> history;

  UserProfile({
    required this.uid,
    required this.name,
    required this.email,
    required this.role,
    this.themeMode,
    this.photoUrl,
    this.isActive = true,
    this.createdAt,
    this.history = const [],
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
    List<MasterDataAuditEvent>? history,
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
      history: history ?? this.history,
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
      'createdAt': AppDateTimeUtils.toUtcIso(createdAt),
      'history': history.map((e) => e.toMap()).toList(),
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
    final uidVal = map['uid']?.toString() ?? map['id']?.toString() ?? '';
    final nameVal = map['name']?.toString() ?? map['displayName']?.toString() ?? 'Medical Staff';
    final emailVal = map['email']?.toString() ?? '';
    final roleVal = UserRole.fromString(map['role']?.toString());
    final themeVal = map['themeMode']?.toString() ?? map['theme_mode']?.toString();
    final photoVal = map['photoUrl']?.toString() ?? map['photo_url']?.toString();
    final isActiveVal = map['isActive'] == true || map['is_active'] == true || (map['isActive'] == null && map['is_active'] == null);
    final createdAtVal = AppDateTimeUtils.parseToLocal(map['createdAt'] ?? map['created_at']);

    final rawHistory = map['history'];
    List<MasterDataAuditEvent> parsedHistory = [];
    if (rawHistory is List) {
      parsedHistory = rawHistory
          .whereType<Map>()
          .map((e) => MasterDataAuditEvent.fromMap(Map<String, dynamic>.from(e)))
          .toList();
    }

    return UserProfile(
      uid: uidVal,
      name: nameVal,
      email: emailVal,
      role: roleVal,
      themeMode: themeVal,
      photoUrl: photoVal,
      isActive: isActiveVal,
      createdAt: createdAtVal,
      history: parsedHistory,
    );
  }

  String toJson() => json.encode(toMap());

  factory UserProfile.fromJson(String source) => UserProfile.fromMap(json.decode(source));
}
