import 'dart:convert';
import 'app_permissions.dart';
export 'role_display.dart' show RoleDisplay, RoleStringExtension;
import 'master_data_audit_event.dart';
import '../../app/utils/app_datetime_utils.dart';

class UserProfile {
  final String uid;
  final String name;
  final String email;
  final String role; // Dynamic role identifier (references roles.id)
  final String? roleDisplayName;
  final String? themeMode; // 'light', 'dark', 'system'

  /// The text size this person picked, as a multiplier on the platform's:
  /// 1.0 is 100%. One of `AppTextScale.options`.
  final double textScale;
  final String? photoUrl;
  final bool isActive;
  final DateTime? createdAt;
  final List<MasterDataAuditEvent> history;
  final List<String> assignedWardIds;

  UserProfile({
    required this.uid,
    required this.name,
    required this.email,
    required this.role,
    this.roleDisplayName,
    this.themeMode,
    this.textScale = 1.0,
    this.photoUrl,
    this.isActive = true,
    this.createdAt,
    this.history = const [],
    this.assignedWardIds = const [],
  });

  String get displayName => name;
  bool get isAdmin => role.trim().toLowerCase() == AppRoles.admin;
  bool get isDoctor => role.trim().toLowerCase() == 'doctor' || role.trim().toLowerCase() == 'surgeon';
  bool get isNurse => role.trim().toLowerCase() == 'nurse';

  UserProfile copyWith({
    String? uid,
    String? name,
    String? email,
    String? role,
    String? roleDisplayName,
    String? themeMode,
    double? textScale,
    String? photoUrl,
    bool? isActive,
    DateTime? createdAt,
    List<MasterDataAuditEvent>? history,
    List<String>? assignedWardIds,
  }) {
    return UserProfile(
      uid: uid ?? this.uid,
      name: name ?? this.name,
      email: email ?? this.email,
      role: role ?? this.role,
      roleDisplayName: roleDisplayName ?? this.roleDisplayName,
      themeMode: themeMode ?? this.themeMode,
      textScale: textScale ?? this.textScale,
      photoUrl: photoUrl ?? this.photoUrl,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
      history: history ?? this.history,
      assignedWardIds: assignedWardIds ?? this.assignedWardIds,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'uid': uid,
      'name': name,
      'email': email,
      'role': role,
      'roleDisplayName': roleDisplayName,
      'themeMode': themeMode,
      'textScale': textScale,
      'photoUrl': photoUrl,
      'isActive': isActive,
      'createdAt': AppDateTimeUtils.toUtcIso(createdAt),
      'history': history.map((e) => e.toMap()).toList(),
      'assignedWardIds': assignedWardIds,
      'assigned_ward_ids': assignedWardIds,
    };
  }

  factory UserProfile.fromMap(Map<String, dynamic>? map) {
    if (map == null) {
      return UserProfile(
        uid: '',
        name: 'Medical Staff',
        email: '',
        role: 'nurse',
      );
    }
    final uidVal = map['uid']?.toString() ?? map['id']?.toString() ?? '';
    final nameVal = map['name']?.toString() ?? map['displayName']?.toString() ?? 'Medical Staff';
    final emailVal = map['email']?.toString() ?? '';
    final roleVal = map['role']?.toString() ?? 'nurse';
    final roleDisplayNameVal = map['roleDisplayName']?.toString() ?? map['role_name']?.toString();
    final themeVal = map['themeMode']?.toString() ?? map['theme_mode']?.toString();
    final rawScale = map['textScale'] ?? map['text_scale'];
    final textScaleVal = rawScale is num
        ? rawScale.toDouble()
        : double.tryParse(rawScale?.toString() ?? '') ?? 1.0;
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

    final rawWards = map['assignedWardIds'] ?? map['assigned_ward_ids'];
    List<String> parsedWards = [];
    if (rawWards is List) {
      parsedWards = rawWards.map((e) => e.toString()).toList();
    }

    return UserProfile(
      uid: uidVal,
      name: nameVal,
      email: emailVal,
      role: roleVal,
      roleDisplayName: roleDisplayNameVal,
      themeMode: themeVal,
      textScale: textScaleVal,
      photoUrl: photoVal,
      isActive: isActiveVal,
      createdAt: createdAtVal,
      history: parsedHistory,
      assignedWardIds: parsedWards,
    );
  }

  String toJson() => json.encode(toMap());

  factory UserProfile.fromJson(String source) => UserProfile.fromMap(json.decode(source));
}
