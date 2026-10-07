import '../../app/utils/app_datetime_utils.dart';
import 'clinical_service.dart' show ServiceType;
import 'master_data_audit_event.dart';
import 'patient.dart';

/// One row of `clinical_modules` (20261125200000): what an administrator has
/// said about a module - its name, where it is used, who it is for, whether
/// it is switched on.
///
/// Raw on purpose. What a chart actually shows is the module's
/// [ClinicalModuleDefinition], which lays this row over what the code knows
/// about a built-in module (its page, its pathway, the floor under its
/// genders). Read the definition; write this.
class ClinicalModuleRecord {
  /// The module's key, as `service_lines.capabilities` and `encounters.modules`
  /// hold it. Never changes once saved.
  final String key;
  final String name;
  final String description;

  /// An icon name from `ClinicalModuleIcons`, or null for the default.
  final String? icon;

  /// '#RRGGBB', or null for the default.
  final String? color;

  final Set<ServiceType> services;

  /// Who the module may be attached for; empty means anyone.
  final Set<Gender> genders;

  /// Whether the page is code. Set only by a migration.
  final bool isBuiltIn;
  final bool isActive;
  final int sortOrder;

  /// A composed module that keeps a register of its patients, and its
  /// phases in order (20261208200000). Never a built-in one.
  final bool keepsRegister;
  final List<String> registerPhases;

  /// Who usually coordinates the register; an entry enrolled without a
  /// coordinator takes them (20261210200000).
  final String? registerCoordinatorId;
  final DateTime? createdAt;
  final List<MasterDataAuditEvent> history;

  const ClinicalModuleRecord({
    required this.key,
    required this.name,
    this.description = '',
    this.icon,
    this.color,
    this.services = const {ServiceType.er, ServiceType.opd, ServiceType.admission},
    this.genders = const {},
    this.isBuiltIn = false,
    this.isActive = true,
    this.sortOrder = 0,
    this.keepsRegister = false,
    this.registerPhases = const [],
    this.registerCoordinatorId,
    this.createdAt,
    this.history = const [],
  });

  ClinicalModuleRecord copyWith({
    String? name,
    String? description,
    String? icon,
    String? color,
    Set<ServiceType>? services,
    Set<Gender>? genders,
    bool? isActive,
    int? sortOrder,
    bool? keepsRegister,
    List<String>? registerPhases,
    String? registerCoordinatorId,
    bool clearRegisterCoordinator = false,
    List<MasterDataAuditEvent>? history,
    bool clearIcon = false,
    bool clearColor = false,
  }) {
    return ClinicalModuleRecord(
      key: key,
      name: name ?? this.name,
      description: description ?? this.description,
      icon: clearIcon ? null : (icon ?? this.icon),
      color: clearColor ? null : (color ?? this.color),
      services: services ?? this.services,
      genders: genders ?? this.genders,
      isBuiltIn: isBuiltIn,
      isActive: isActive ?? this.isActive,
      sortOrder: sortOrder ?? this.sortOrder,
      keepsRegister: keepsRegister ?? this.keepsRegister,
      registerPhases: registerPhases ?? this.registerPhases,
      registerCoordinatorId: clearRegisterCoordinator
          ? null
          : (registerCoordinatorId ?? this.registerCoordinatorId),
      createdAt: createdAt,
      history: history ?? this.history,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'key': key,
      'name': name,
      'description': description,
      'icon': icon,
      'color': color,
      // In a fixed order, so the stored arrays do not churn.
      'services': ServiceType.values
          .where(services.contains)
          .map((s) => s.name)
          .toList(),
      'genders': Gender.values
          .where(genders.contains)
          .map((g) => g.name)
          .toList(),
      // Sent so the database can refuse an app-made built-in row; it does.
      'isBuiltIn': isBuiltIn,
      'isActive': isActive,
      'sortOrder': sortOrder,
      'keepsRegister': keepsRegister,
      'registerPhases': registerPhases,
      'registerCoordinatorId': registerCoordinatorId,
      'createdAt': AppDateTimeUtils.toUtcIso(createdAt),
      'history': history.map((e) => e.toMap()).toList(),
    };
  }

  factory ClinicalModuleRecord.fromMap(Map<String, dynamic> map) {
    final rawServices = map['services'];
    final rawGenders = map['genders'];
    final rawHistory = map['history'];
    final services = <ServiceType>{
      if (rawServices is List)
        for (final s in rawServices)
          for (final t in ServiceType.values)
            if (t.name == s?.toString()) t,
    };
    return ClinicalModuleRecord(
      key: (map['key'] ?? '').toString(),
      name: (map['name'] ?? '').toString(),
      description: (map['description'] ?? '').toString(),
      icon: map['icon']?.toString(),
      color: map['color']?.toString(),
      // An empty or unreadable list would make the module usable nowhere;
      // the database refuses one, so read it as the default.
      services: services.isEmpty
          ? const {ServiceType.er, ServiceType.opd, ServiceType.admission}
          : services,
      genders: rawGenders is List
          ? rawGenders.map((g) => Gender.fromString(g?.toString())).toSet()
          : const {},
      isBuiltIn: (map['isBuiltIn'] ?? map['is_built_in']) == true,
      isActive: (map['isActive'] ?? map['is_active']) != false,
      sortOrder: ((map['sortOrder'] ?? map['sort_order'] ?? 0) as num).toInt(),
      keepsRegister: (map['keepsRegister'] ?? map['keeps_register']) == true,
      registerPhases: [
        if ((map['registerPhases'] ?? map['register_phases']) case final List raw)
          for (final p in raw)
            if (p != null && p.toString().trim().isNotEmpty) p.toString(),
      ],
      registerCoordinatorId:
          (map['registerCoordinatorId'] ?? map['register_coordinator_id'])
              ?.toString(),
      createdAt:
          AppDateTimeUtils.parseToLocal(map['createdAt'] ?? map['created_at']),
      history: rawHistory is List
          ? rawHistory
              .whereType<Map>()
              .map((e) =>
                  MasterDataAuditEvent.fromMap(Map<String, dynamic>.from(e)))
              .toList()
          : const [],
    );
  }
}
