import 'clinical_module.dart';
import 'clinical_service.dart' show ServiceType;
import 'patient.dart';

/// What a row of the complaint list is: what brought the patient, or what a
/// planned visit is for (docs/presenting-complaints-design.md).
enum ComplaintKind {
  complaint,
  purpose;

  String get wire => name;

  String get label => switch (this) {
    ComplaintKind.complaint => 'Complaint',
    ComplaintKind.purpose => 'Visit purpose',
  };

  static ComplaintKind fromWire(Object? raw) =>
      raw == 'purpose' ? ComplaintKind.purpose : ComplaintKind.complaint;
}

/// What a complaint does with a module: puts it on the chart when the visit
/// is registered, or suggests it to the clinician.
enum ComplaintModuleMode {
  attach,
  offer;

  String get wire => name;

  String get label => switch (this) {
    ComplaintModuleMode.attach => 'Adds',
    ComplaintModuleMode.offer => 'Suggests',
  };

  static ComplaintModuleMode fromWire(Object? raw) =>
      raw == 'offer' ? ComplaintModuleMode.offer : ComplaintModuleMode.attach;
}

/// One row of `presenting_complaints` (20261231100000).
class PresentingComplaint {
  /// What a visit stores. Never changes once saved.
  final String code;
  final String name;
  final String? nameAr;

  /// Other words it is found by: "GSW", "bullet".
  final List<String> searchTerms;

  /// The heading it is listed under.
  final String group;
  final ComplaintKind kind;
  final Set<ServiceType> services;

  /// Never written into the visit's one-line summary, which every bench
  /// that names the patient can read; boards show "Confidential complaint".
  final bool confidential;
  final int sortOrder;
  final bool isActive;

  const PresentingComplaint({
    required this.code,
    required this.name,
    this.nameAr,
    this.searchTerms = const [],
    required this.group,
    this.kind = ComplaintKind.complaint,
    this.services = const {ServiceType.er, ServiceType.opd},
    this.confidential = false,
    this.sortOrder = 0,
    this.isActive = true,
  });

  bool offeredIn(ServiceType service) => isActive && services.contains(service);

  PresentingComplaint copyWith({
    String? name,
    String? nameAr,
    bool clearNameAr = false,
    List<String>? searchTerms,
    String? group,
    ComplaintKind? kind,
    Set<ServiceType>? services,
    bool? confidential,
    int? sortOrder,
    bool? isActive,
  }) {
    return PresentingComplaint(
      code: code,
      name: name ?? this.name,
      nameAr: clearNameAr ? null : (nameAr ?? this.nameAr),
      searchTerms: searchTerms ?? this.searchTerms,
      group: group ?? this.group,
      kind: kind ?? this.kind,
      services: services ?? this.services,
      confidential: confidential ?? this.confidential,
      sortOrder: sortOrder ?? this.sortOrder,
      isActive: isActive ?? this.isActive,
    );
  }

  Map<String, dynamic> toMap() => {
    'code': code,
    'name': name,
    'nameAr': nameAr,
    'searchTerms': searchTerms,
    'groupName': group,
    'kind': kind.wire,
    // In a fixed order, so the stored array does not churn.
    'services': ServiceType.values
        .where(services.contains)
        .map((s) => s.name)
        .toList(),
    'confidential': confidential,
    'sortOrder': sortOrder,
    'isActive': isActive,
  };

  factory PresentingComplaint.fromMap(Map<String, dynamic> map) {
    final rawServices = map['services'];
    final services = <ServiceType>{
      if (rawServices is List)
        for (final s in rawServices)
          for (final t in ServiceType.values)
            if (t.name == s?.toString()) t,
    };
    final rawTerms = map['searchTerms'];
    final nameAr = map['nameAr']?.toString().trim();
    return PresentingComplaint(
      code: (map['code'] ?? '').toString(),
      name: (map['name'] ?? '').toString(),
      nameAr: nameAr == null || nameAr.isEmpty ? null : nameAr,
      searchTerms: [
        if (rawTerms is List)
          for (final t in rawTerms)
            if (t != null && t.toString().trim().isNotEmpty)
              t.toString().trim(),
      ],
      group: (map['groupName'] ?? '').toString(),
      kind: ComplaintKind.fromWire(map['kind']),
      // The database refuses an empty list; read an unreadable one as the
      // default rather than as "offered nowhere".
      services: services.isEmpty
          ? const {ServiceType.er, ServiceType.opd}
          : services,
      confidential: map['confidential'] == true,
      sortOrder: (map['sortOrder'] as num?)?.toInt() ?? 0,
      isActive: map['isActive'] != false,
    );
  }

  /// The code's shape, as the database checks it, or null when it is fine.
  static String? codeProblem(String code) {
    if (code.isEmpty) return 'A complaint needs a code';
    if (!RegExp(r'^[A-Z][A-Z0-9_]{1,39}$').hasMatch(code)) {
      return 'Capital letters, digits and _, starting with a letter (2-40)';
    }
    return null;
  }
}

/// One row of `presenting_complaint_modules`: a module a complaint brings.
class ComplaintModuleLink {
  final String complaintCode;

  /// The module's key, kept as stored so a module this build does not know
  /// survives an edit.
  final String moduleKey;
  final ComplaintModuleMode mode;

  const ComplaintModuleLink({
    required this.complaintCode,
    required this.moduleKey,
    this.mode = ComplaintModuleMode.attach,
  });

  ClinicalModule? get module => ClinicalModule.fromWire(moduleKey);

  Map<String, dynamic> toMap() => {
    'complaintCode': complaintCode,
    'moduleKey': moduleKey,
    'mode': mode.wire,
  };

  factory ComplaintModuleLink.fromMap(Map<String, dynamic> map) =>
      ComplaintModuleLink(
        complaintCode: (map['complaintCode'] ?? '').toString(),
        moduleKey: (map['moduleKey'] ?? '').toString(),
        mode: ComplaintModuleMode.fromWire(map['mode']),
      );

  @override
  bool operator ==(Object other) =>
      other is ComplaintModuleLink &&
      other.complaintCode == complaintCode &&
      other.moduleKey == moduleKey &&
      other.mode == mode;

  @override
  int get hashCode => Object.hash(complaintCode, moduleKey, mode);
}

/// One of a visit's complaints (`encounter_complaints`): a complaint from
/// the list with optional detail, or free text alone for one the list does
/// not have. The first of a visit's is its main complaint.
class EncounterComplaint {
  /// The complaint's code, or null for free text.
  final String? code;

  /// "L thigh, 2 h ago"; the whole complaint when there is no code.
  final String? detail;

  const EncounterComplaint({this.code, this.detail})
    : assert(code != null || detail != null);

  bool get isFreeText => code == null;

  EncounterComplaint withDetail(String? detail) {
    final d = detail?.trim();
    return EncounterComplaint(
      code: code,
      detail: d == null || d.isEmpty ? null : d,
    );
  }

  /// As start_er_visit reads it.
  Map<String, dynamic> toMap() => {
    if (code != null) 'code': code,
    if (detail != null) 'detail': detail,
  };

  factory EncounterComplaint.fromMap(Map<String, dynamic> map) {
    final code = map['complaintCode']?.toString() ?? map['code']?.toString();
    final detail = map['detail']?.toString().trim();
    return EncounterComplaint(
      code: code == null || code.isEmpty ? null : code,
      detail: detail == null || detail.isEmpty ? null : detail,
    );
  }

  /// The visit's one-line summary, as `_write_encounter_complaints`
  /// (20261231200000) composes it for `encounters.chief_complaint`: each
  /// complaint's name with its detail, "; " between. A confidential
  /// complaint is "Confidential complaint", without its detail, because the
  /// line is read by every bench that names the patient.
  static String? summaryLine(
    Iterable<EncounterComplaint> complaints,
    PresentingComplaintCatalog catalog,
  ) {
    final parts = <String>[];
    for (final c in complaints) {
      final listed = c.code == null ? null : catalog.byCode(c.code!);
      final String? part;
      if (listed == null) {
        part = c.detail;
      } else if (listed.confidential) {
        part = 'Confidential complaint';
      } else {
        part = c.detail == null ? listed.name : '${listed.name} (${c.detail})';
      }
      if (part != null && !parts.contains(part)) parts.add(part);
    }
    return parts.isEmpty ? null : parts.join('; ');
  }
}

/// What a visit's complaints bring: the modules put on the chart, and the
/// ones only suggested.
class ComplaintModules {
  final List<ClinicalModule> attach;
  final List<ClinicalModule> offer;

  const ComplaintModules({this.attach = const [], this.offer = const []});

  static const none = ComplaintModules();

  bool get isEmpty => attach.isEmpty && offer.isEmpty;
}

/// The complaint list and what each complaint brings, read together.
class PresentingComplaintCatalog {
  final List<PresentingComplaint> complaints;
  final List<ComplaintModuleLink> links;
  final Map<String, PresentingComplaint> _byCode;
  final Map<String, List<ComplaintModuleLink>> _linksByCode;

  PresentingComplaintCatalog({
    required List<PresentingComplaint> complaints,
    this.links = const [],
  }) : complaints = [...complaints]..sort(_compare),
       _byCode = {for (final c in complaints) c.code: c},
       _linksByCode = _index(links);

  static final empty = PresentingComplaintCatalog(complaints: const []);

  static int _compare(PresentingComplaint a, PresentingComplaint b) {
    final bySort = a.sortOrder.compareTo(b.sortOrder);
    return bySort != 0
        ? bySort
        : a.name.toLowerCase().compareTo(b.name.toLowerCase());
  }

  static Map<String, List<ComplaintModuleLink>> _index(
    List<ComplaintModuleLink> links,
  ) {
    final out = <String, List<ComplaintModuleLink>>{};
    for (final l in links) {
      (out[l.complaintCode] ??= []).add(l);
    }
    return out;
  }

  PresentingComplaint? byCode(String code) => _byCode[code];

  List<ComplaintModuleLink> linksFor(String code) =>
      _linksByCode[code] ?? const [];

  /// The groups in the order their first complaint is listed.
  List<String> get groups {
    final seen = <String>{};
    return [
      for (final c in complaints)
        if (seen.add(c.group)) c.group,
    ];
  }

  /// What the [service]'s desk may pick, in list order.
  List<PresentingComplaint> offeredFor(ServiceType service) =>
      complaints.where((c) => c.offeredIn(service)).toList();

  /// [list] under its groups, each group in list order.
  static List<(String, List<PresentingComplaint>)> grouped(
    Iterable<PresentingComplaint> list,
  ) {
    final byGroup = <String, List<PresentingComplaint>>{};
    for (final c in list) {
      (byGroup[c.group] ??= []).add(c);
    }
    return [for (final e in byGroup.entries) (e.key, e.value)];
  }

  /// Every word [c] is found by, lower-cased.
  static List<String> termsOf(PresentingComplaint c) => [
    c.name.toLowerCase(),
    if (c.nameAr != null) c.nameAr!.toLowerCase(),
    for (final t in c.searchTerms) t.toLowerCase(),
    c.code.toLowerCase(),
  ];

  /// The [service]'s complaints matching [query], best first: a name that
  /// starts with it, then a word that does, then anything that contains it.
  /// Every word of the query must match somewhere.
  List<PresentingComplaint> search(String query, ServiceType service) {
    final words = query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    final offered = offeredFor(service);
    if (words.isEmpty) return offered;
    final scored = <(int, int, PresentingComplaint)>[];
    for (final (i, c) in offered.indexed) {
      final terms = termsOf(c);
      if (!words.every((w) => terms.any((t) => t.contains(w)))) continue;
      final first = words.first;
      final name = c.name.toLowerCase();
      final score = name.startsWith(first)
          ? 0
          : terms.any(
              (t) =>
                  t.split(RegExp(r'[\s/()-]+')).any((p) => p.startsWith(first)),
            )
          ? 1
          : 2;
      scored.add((score, i, c));
    }
    scored.sort(
      (a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2),
    );
    return [for (final s in scored) s.$3];
  }

  /// The modules [codes] bring to [patient]'s [service] visit, in the order
  /// the complaints were picked.
  ///
  /// A module is left out when it is switched off, not used in [service], or
  /// not for this patient (Maternity on a male record): registration never
  /// fails over a module. MHPSS is only ever suggested, whatever a row says.
  /// A module one complaint adds and another suggests is added.
  ComplaintModules modulesFor(
    Iterable<String> codes, {
    required ServiceType service,
    Patient? patient,
  }) {
    final attach = <ClinicalModule>[];
    final offer = <ClinicalModule>[];
    for (final code in codes) {
      for (final link in linksFor(code)) {
        final module = link.module;
        if (module == null) continue;
        final def = module.definition;
        if (!def.isOffered || !def.supportsService(service)) continue;
        if (patient != null && !def.availableFor(patient)) continue;
        final adds =
            link.mode == ComplaintModuleMode.attach &&
            module != ClinicalModule.mhpss;
        if (adds) {
          offer.remove(module);
          if (!attach.contains(module)) attach.add(module);
        } else if (!attach.contains(module) && !offer.contains(module)) {
          offer.add(module);
        }
      }
    }
    return ComplaintModules(attach: attach, offer: offer);
  }
}

/// A few rows of the facility's list, for the offline mock database. The
/// real list is seeded by 20261231100000.
const List<PresentingComplaint> kPresentingComplaintSeed = [
  PresentingComplaint(
    code: 'PURP_DSG',
    name: 'Wound dressing',
    group: 'Visit purpose',
    kind: ComplaintKind.purpose,
    services: {ServiceType.opd},
    sortOrder: 10,
  ),
  PresentingComplaint(
    code: 'TRAU_GSW',
    name: 'Gunshot wound',
    searchTerms: ['GSW', 'bullet', 'shot'],
    group: 'Injuries and wounds',
    sortOrder: 220,
  ),
  PresentingComplaint(
    code: 'TRAU_CUT',
    name: 'Cut / laceration',
    searchTerms: ['laceration'],
    group: 'Injuries and wounds',
    sortOrder: 260,
  ),
  PresentingComplaint(
    code: 'TRAU_SV',
    name: 'Sexual violence',
    searchTerms: ['rape', 'sexual assault'],
    group: 'Injuries and wounds',
    confidential: true,
    sortOrder: 390,
  ),
  PresentingComplaint(
    code: 'ENV_BURN',
    name: 'Thermal burn',
    group: 'Burns and poisoning',
    sortOrder: 400,
  ),
  PresentingComplaint(
    code: 'NEUR_SUICIDE',
    name: 'Suicidal attempt / self-harm',
    searchTerms: ['self-harm', 'overdose'],
    group: 'Neurological and mental health',
    sortOrder: 620,
  ),
  PresentingComplaint(
    code: 'OBS_LABOR',
    name: 'Labor / imminent delivery',
    searchTerms: ['labour', 'delivery'],
    group: "Women's health (obstetric and gynecological)",
    sortOrder: 1270,
  ),
  PresentingComplaint(
    code: 'SYS_FEVER',
    name: 'Fever',
    group: 'General and systemic',
    sortOrder: 1740,
  ),
];

const List<ComplaintModuleLink> kComplaintModuleLinkSeed = [
  ComplaintModuleLink(complaintCode: 'TRAU_GSW', moduleKey: 'trauma'),
  ComplaintModuleLink(complaintCode: 'ENV_BURN', moduleKey: 'burns'),
  ComplaintModuleLink(complaintCode: 'OBS_LABOR', moduleKey: 'maternity'),
  ComplaintModuleLink(
    complaintCode: 'NEUR_SUICIDE',
    moduleKey: 'mhpss',
    mode: ComplaintModuleMode.offer,
  ),
  ComplaintModuleLink(
    complaintCode: 'TRAU_SV',
    moduleKey: 'mhpss',
    mode: ComplaintModuleMode.offer,
  ),
];
