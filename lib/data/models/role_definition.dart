import 'dart:convert';
import 'app_permissions.dart';
import '../../app/utils/app_datetime_utils.dart';

class RoleDefinition {
  final String id;
  final String name;
  final String? description;
  final bool isSystem;
  final List<String> permissions;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const RoleDefinition({
    required this.id,
    required this.name,
    this.description,
    this.isSystem = false,
    this.permissions = const [],
    this.createdAt,
    this.updatedAt,
  });

  /// Whether this role holds [code].
  ///
  /// [AppRoles.admin] used to return true here for anything at all, which
  /// meant a misspelled permission silently passed for administrators and a
  /// grant they did not hold was indistinguishable from one they did. Admin
  /// now holds its permissions explicitly, in the row, like every other role.
  bool hasPermission(String code) => permissions.contains(code);

  RoleDefinition copyWith({
    String? id,
    String? name,
    String? description,
    bool? isSystem,
    List<String>? permissions,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return RoleDefinition(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      isSystem: isSystem ?? this.isSystem,
      permissions: permissions ?? this.permissions,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'is_system': isSystem,
      'permissions': permissions,
      'created_at': AppDateTimeUtils.toUtcIso(createdAt),
      'updated_at': AppDateTimeUtils.toUtcIso(updatedAt),
    };
  }

  factory RoleDefinition.fromMap(Map<String, dynamic>? map) {
    if (map == null) {
      return const RoleDefinition(
        id: 'nurse',
        name: 'Clinical Nurse',
        isSystem: true,
      );
    }

    final rawPerms = map['permissions'];
    List<String> parsedPerms = [];
    if (rawPerms is List) {
      parsedPerms = rawPerms.map((e) => e.toString()).toList();
    }

    return RoleDefinition(
      id: map['id']?.toString() ?? '',
      name: map['name']?.toString() ?? 'Unnamed Role',
      description: map['description']?.toString(),
      isSystem: map['is_system'] == true || map['isSystem'] == true,
      permissions: parsedPerms,
      createdAt: AppDateTimeUtils.parseToLocal(map['created_at'] ?? map['createdAt']),
      updatedAt: AppDateTimeUtils.parseToLocal(map['updated_at'] ?? map['updatedAt']),
    );
  }

  String toJson() => json.encode(toMap());

  factory RoleDefinition.fromJson(String source) => RoleDefinition.fromMap(json.decode(source));

  @override
  String toString() => 'RoleDefinition(id: $id, name: $name, permissions: ${permissions.length})';

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is RoleDefinition && other.id == id);

  @override
  int get hashCode => id.hashCode;
}
