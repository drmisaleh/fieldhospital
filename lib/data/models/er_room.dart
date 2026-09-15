import 'dart:convert';

import 'package:flutter/material.dart';

import 'clinical_service.dart';
import 'master_data_audit_event.dart';
import 'service_line.dart';
import '../../app/utils/app_datetime_utils.dart';

/// A room in the emergency department — Red, Yellow, Maternity ER… — as a
/// row the admin manages.
///
/// A room is where the patient is; `ErTriageLevel` stays how sick they are.
/// [defaultTriage] only lets registration suggest a room from the triage
/// chosen, it never forces one: a red patient may wait in yellow when red is
/// full. [serviceLineId] ties the room to a team, e.g. Maternity.
class ErRoom {
  final String id;
  final String name;
  final String code;
  final int capacity;
  final ErTriageLevel? defaultTriage;
  final String? serviceLineId;

  /// '#RRGGBB'; falls back to the default triage's colour when null.
  final String? color;
  final int sortOrder;
  final bool isActive;
  final DateTime createdAt;
  final List<MasterDataAuditEvent> history;

  ErRoom({
    required this.id,
    required this.name,
    required this.code,
    this.capacity = 0,
    this.defaultTriage,
    this.serviceLineId,
    this.color,
    this.sortOrder = 0,
    this.isActive = true,
    required this.createdAt,
    this.history = const [],
  });

  Color? get displayColor => parseHexColor(color) ?? defaultTriage?.color;

  ErRoom copyWith({
    String? id,
    String? name,
    String? code,
    int? capacity,
    ErTriageLevel? defaultTriage,
    String? serviceLineId,
    String? color,
    int? sortOrder,
    bool? isActive,
    DateTime? createdAt,
    List<MasterDataAuditEvent>? history,
    bool clearDefaultTriage = false,
    bool clearServiceLineId = false,
    bool clearColor = false,
  }) {
    return ErRoom(
      id: id ?? this.id,
      name: name ?? this.name,
      code: code ?? this.code,
      capacity: capacity ?? this.capacity,
      defaultTriage: clearDefaultTriage ? null : (defaultTriage ?? this.defaultTriage),
      serviceLineId: clearServiceLineId ? null : (serviceLineId ?? this.serviceLineId),
      color: clearColor ? null : (color ?? this.color),
      sortOrder: sortOrder ?? this.sortOrder,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
      history: history ?? this.history,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'code': code,
      'capacity': capacity,
      'defaultTriage': defaultTriage?.name,
      'serviceLineId': serviceLineId,
      'color': color,
      'sortOrder': sortOrder,
      'isActive': isActive,
      'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      'history': history.map((e) => e.toMap()).toList(),
    };
  }

  factory ErRoom.fromMap(Map<String, dynamic> map, {String? docId}) {
    final rawHistory = map['history'];
    return ErRoom(
      id: docId ?? map['id'] ?? '',
      name: map['name'] ?? '',
      code: map['code'] ?? '',
      capacity: ((map['capacity'] ?? 0) as num).toInt(),
      defaultTriage: ErTriageLevel.fromString(map['defaultTriage'] ?? map['default_triage']),
      serviceLineId: map['serviceLineId'] ?? map['service_line_id'],
      color: map['color'],
      sortOrder: ((map['sortOrder'] ?? map['sort_order'] ?? 0) as num).toInt(),
      isActive: map['isActive'] ?? map['is_active'] ?? true,
      createdAt: AppDateTimeUtils.parseToLocalRequired(map['createdAt'] ?? map['created_at']),
      history: rawHistory is List
          ? rawHistory
              .whereType<Map>()
              .map((e) => MasterDataAuditEvent.fromMap(Map<String, dynamic>.from(e)))
              .toList()
          : const [],
    );
  }

  String toJson() => json.encode(toMap());

  factory ErRoom.fromJson(String source) => ErRoom.fromMap(json.decode(source));
}
