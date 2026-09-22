import '../../app/utils/app_datetime_utils.dart';

// What the night nurse needs at three in the morning.
//
// Deliberately in the open layer. A safety plan that only the counsellor can
// read is not a safety plan — the people who need it are the ones on the ward
// at the hour the counsellor is not there. Consent gates the shareable
// summary; it does not gate this.

/// Somebody this person can turn to, and how to reach them.
class SafetyContact {
  final String name;

  /// Who they are to the patient — a sister, a neighbour, the ward sister.
  final String? relationship;
  final String? phone;

  /// Where to find them when there is no phone, which in a camp is usual.
  final String? whereToFind;

  const SafetyContact({
    required this.name,
    this.relationship,
    this.phone,
    this.whereToFind,
  });

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'name': name,
      'relationship': relationship,
      'phone': phone,
      'whereToFind': whereToFind,
    };
    map.removeWhere((_, v) => v == null);
    return map;
  }

  factory SafetyContact.fromMap(Map<String, dynamic> map) => SafetyContact(
        name: (map['name'] ?? '').toString(),
        relationship: map['relationship']?.toString(),
        phone: map['phone']?.toString(),
        whereToFind: (map['whereToFind'] ?? map['where_to_find'])?.toString(),
      );
}

class MhpssSafetyPlan {
  final String id;
  final String episodeId;
  final String patientId;

  /// What this person notices before things get worse, in their own words.
  final String? warningSigns;

  /// What has helped before.
  final String? copingStrategies;

  /// Who to call, in order.
  final List<SafetyContact> contacts;

  /// What has been moved out of reach, and by whom.
  ///
  /// Concrete on purpose: "the kerosene is with her brother" is a safety
  /// plan, "advised to avoid means" is a sentence.
  final String? meansRestriction;

  final DateTime? reviewedAt;
  final String? createdBy;
  final DateTime createdAt;
  final DateTime? updatedAt;

  MhpssSafetyPlan({
    required this.id,
    required this.episodeId,
    required this.patientId,
    this.warningSigns,
    this.copingStrategies,
    this.contacts = const [],
    this.meansRestriction,
    this.reviewedAt,
    this.createdBy,
    required this.createdAt,
    this.updatedAt,
  });

  /// Whether this plan says anything useful yet.
  ///
  /// An empty row is worse than none: it makes a chart look as though somebody
  /// has thought about safety when nobody has.
  bool get hasContent =>
      (warningSigns?.trim().isNotEmpty ?? false) ||
      (copingStrategies?.trim().isNotEmpty ?? false) ||
      (meansRestriction?.trim().isNotEmpty ?? false) ||
      contacts.isNotEmpty;

  /// Whether this plan has been looked at since [staleAfter] ago. A safety
  /// plan written a month ago and never revisited is a document, not a plan.
  bool isStale(DateTime asOf, {Duration staleAfter = const Duration(days: 30)}) {
    final looked = reviewedAt ?? createdAt;
    return asOf.difference(looked) > staleAfter;
  }

  MhpssSafetyPlan copyWith({
    String? id,
    String? episodeId,
    String? patientId,
    String? warningSigns,
    String? copingStrategies,
    List<SafetyContact>? contacts,
    String? meansRestriction,
    DateTime? reviewedAt,
    String? createdBy,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool clearReviewedAt = false,
  }) {
    return MhpssSafetyPlan(
      id: id ?? this.id,
      episodeId: episodeId ?? this.episodeId,
      patientId: patientId ?? this.patientId,
      warningSigns: warningSigns ?? this.warningSigns,
      copingStrategies: copingStrategies ?? this.copingStrategies,
      contacts: contacts ?? this.contacts,
      meansRestriction: meansRestriction ?? this.meansRestriction,
      reviewedAt: clearReviewedAt ? null : (reviewedAt ?? this.reviewedAt),
      createdBy: createdBy ?? this.createdBy,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'episodeId': episodeId,
        'patientId': patientId,
        'warningSigns': warningSigns,
        'copingStrategies': copingStrategies,
        'contacts': contacts.map((c) => c.toMap()).toList(),
        'meansRestriction': meansRestriction,
        'reviewedAt': AppDateTimeUtils.toUtcIso(reviewedAt),
        'createdBy': createdBy,
        'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
        'updatedAt': AppDateTimeUtils.toUtcIso(updatedAt),
      };

  factory MhpssSafetyPlan.fromMap(Map<String, dynamic> map, {String? docId}) {
    final rawContacts = map['contacts'];
    return MhpssSafetyPlan(
      id: docId ?? map['id'] ?? '',
      episodeId: (map['episodeId'] ?? map['episode_id'] ?? '').toString(),
      patientId: (map['patientId'] ?? map['patient_id'] ?? '').toString(),
      warningSigns: map['warningSigns'] ?? map['warning_signs'],
      copingStrategies: map['copingStrategies'] ?? map['coping_strategies'],
      contacts: rawContacts is List
          ? rawContacts
              .whereType<Map>()
              .map((e) => SafetyContact.fromMap(Map<String, dynamic>.from(e)))
              .toList()
          : const [],
      meansRestriction: map['meansRestriction'] ?? map['means_restriction'],
      reviewedAt:
          AppDateTimeUtils.parseToLocal(map['reviewedAt'] ?? map['reviewed_at']),
      createdBy: map['createdBy'] ?? map['created_by'],
      createdAt: AppDateTimeUtils.parseToLocalRequired(
          map['createdAt'] ?? map['created_at']),
      updatedAt:
          AppDateTimeUtils.parseToLocal(map['updatedAt'] ?? map['updated_at']),
    );
  }
}
