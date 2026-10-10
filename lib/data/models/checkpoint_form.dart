import 'clinical_action_models.dart' show ActionCategory;
import 'clinical_module.dart';
import 'clinical_service.dart';
import 'surgical_procedure.dart';

/// How a checkpoint form field is answered. The wire value is what
/// `checkpoint_forms.fields[].type` holds and never changes.
enum CheckpointFieldType {
  text('text', 'Short text'),
  longText('long_text', 'Long text'),
  number('number', 'Number'),
  integer('integer', 'Whole number'),
  date('date', 'Date'),
  datetime('datetime', 'Date & time'),
  yesNo('yes_no', 'Yes / No'),
  singleChoice('single_choice', 'Single choice'),
  multiChoice('multi_choice', 'Multiple choice');

  const CheckpointFieldType(this.wire, this.label);

  final String wire;
  final String label;

  bool get hasOptions => this == singleChoice || this == multiChoice;
  bool get isNumeric => this == number || this == integer;
  bool get isTemporal => this == date || this == datetime;

  static CheckpointFieldType? fromWire(Object? wire) {
    for (final t in values) {
      if (t.wire == wire) return t;
    }
    return null;
  }
}

/// A key or code for something an administrator labelled [label]:
/// snake_case of its words, made unique against [taken] with a numeric
/// suffix. "Date of injury" becomes `date_of_injury`. A label with no
/// letters or digits becomes [fallback]; a key that would start with a
/// digit is prefixed with it, unless [mayStartWithDigit] (option codes).
String checkpointKeyFromLabel(
  String label, {
  Set<String> taken = const {},
  String fallback = 'field',
  bool mayStartWithDigit = false,
}) {
  final words = label
      .toLowerCase()
      .split(RegExp(r'[^a-z0-9]+'))
      .where((w) => w.isNotEmpty)
      .toList();
  var key = words.isEmpty ? fallback : words.join('_');
  if (!mayStartWithDigit && RegExp(r'^[0-9]').hasMatch(key)) {
    key = '${fallback}_$key';
  }
  if (key.length > 56) key = key.substring(0, 56);
  var candidate = key;
  var n = 2;
  while (taken.contains(candidate)) {
    candidate = '${key}_${n++}';
  }
  return candidate;
}

/// One option of a choice field. The code is what an answer stores; the
/// label is what a clinician sees and may be corrected freely.
class CheckpointFormOption {
  final String code;
  final String label;

  /// Hidden from new answers; answers that already hold it keep it.
  final bool retired;

  const CheckpointFormOption({
    required this.code,
    required this.label,
    this.retired = false,
  });

  CheckpointFormOption copyWith({String? label, bool? retired}) =>
      CheckpointFormOption(
        code: code,
        label: label ?? this.label,
        retired: retired ?? this.retired,
      );

  Map<String, dynamic> toMap() => {
    'code': code,
    'label': label.trim(),
    if (retired) 'retired': true,
  };

  static CheckpointFormOption? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final code = raw['code']?.toString().trim() ?? '';
    if (code.isEmpty) return null;
    final label = raw['label']?.toString().trim() ?? '';
    return CheckpointFormOption(
      code: code,
      label: label.isEmpty ? code : label,
      retired: raw['retired'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CheckpointFormOption &&
      other.code == code &&
      other.label == label &&
      other.retired == retired;

  @override
  int get hashCode => Object.hash(code, label, retired);
}

/// One question on a checkpoint form.
///
/// The key is the identity: a response stores its value under it, so it
/// never changes once the form has answers. Everything else an
/// administrator may edit; a field with answers is retired, never removed,
/// and keeps its type (checkpoint_forms_guard).
class CheckpointFormField {
  final String key;
  final String label;
  final CheckpointFieldType type;
  final bool required;
  final String? help;

  /// For a number: the unit shown beside it, and its limits.
  final String? unit;
  final num? min;
  final num? max;

  /// For a date or a date and time: whether it may be later than now. Off
  /// by default, because a checkpoint records what has happened.
  final bool allowFuture;
  final List<CheckpointFormOption> options;

  /// Hidden from new answers; responses that hold a value keep it.
  final bool retired;

  const CheckpointFormField({
    required this.key,
    required this.label,
    required this.type,
    this.required = false,
    this.help,
    this.unit,
    this.min,
    this.max,
    this.allowFuture = false,
    this.options = const [],
    this.retired = false,
  });

  /// The options a new answer may pick.
  List<CheckpointFormOption> get liveOptions => [
    for (final o in options)
      if (!o.retired) o,
  ];

  CheckpointFormOption? optionFor(String code) {
    for (final o in options) {
      if (o.code == code) return o;
    }
    return null;
  }

  CheckpointFormField copyWith({
    String? label,
    CheckpointFieldType? type,
    bool? required,
    String? help,
    bool clearHelp = false,
    String? unit,
    bool clearUnit = false,
    num? min,
    bool clearMin = false,
    num? max,
    bool clearMax = false,
    bool? allowFuture,
    List<CheckpointFormOption>? options,
    bool? retired,
  }) => CheckpointFormField(
    key: key,
    label: label ?? this.label,
    type: type ?? this.type,
    required: required ?? this.required,
    help: clearHelp ? null : (help ?? this.help),
    unit: clearUnit ? null : (unit ?? this.unit),
    min: clearMin ? null : (min ?? this.min),
    max: clearMax ? null : (max ?? this.max),
    allowFuture: allowFuture ?? this.allowFuture,
    options: options ?? this.options,
    retired: retired ?? this.retired,
  );

  /// The shape `checkpoint_forms.fields[]` holds. Only what applies to the
  /// type is written, so changing a field's type in the editor leaves no
  /// stale limits or options behind.
  Map<String, dynamic> toMap() => {
    'key': key,
    'label': label.trim(),
    'type': type.wire,
    if (required) 'required': true,
    if (help != null && help!.trim().isNotEmpty) 'help': help!.trim(),
    if (type.isNumeric && unit != null && unit!.trim().isNotEmpty)
      'unit': unit!.trim(),
    if (type.isNumeric && min != null) 'min': min,
    if (type.isNumeric && max != null) 'max': max,
    if (type.isTemporal && allowFuture) 'allow_future': true,
    if (type.hasOptions) 'options': [for (final o in options) o.toMap()],
    if (retired) 'retired': true,
  };

  static CheckpointFormField? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final key = raw['key']?.toString().trim() ?? '';
    final type = CheckpointFieldType.fromWire(raw['type']);
    if (key.isEmpty || type == null) return null;
    final label = raw['label']?.toString().trim() ?? '';
    String? text(Object? v) {
      final s = v?.toString().trim();
      return s == null || s.isEmpty ? null : s;
    }

    return CheckpointFormField(
      key: key,
      label: label.isEmpty ? key : label,
      type: type,
      required: raw['required'] == true,
      help: text(raw['help']),
      unit: text(raw['unit']),
      min: raw['min'] is num ? raw['min'] as num : null,
      max: raw['max'] is num ? raw['max'] as num : null,
      allowFuture: raw['allow_future'] == true,
      options: [
        if (raw['options'] is List)
          for (final o in raw['options'] as List)
            ?CheckpointFormOption.fromMap(o),
      ],
      retired: raw['retired'] == true,
    );
  }

  static List<CheckpointFormField> listFrom(Object? raw) => [
    if (raw is List)
      for (final item in raw) ?fromMap(item),
  ];

  /// Whether [value] counts as no answer: null, blank text, an empty list.
  static bool isBlank(Object? value) =>
      value == null ||
      (value is String && value.trim().isEmpty) ||
      (value is List && value.isEmpty);

  /// Why [value] is not a valid answer, or null when it is. The same rules
  /// save_checkpoint_form_response applies, so a clinician sees the problem
  /// beside the field rather than after saving. [signing] enforces
  /// [required]; a draft may be incomplete. [prior] is the value the
  /// response already holds, which may use a retired option.
  String? validate(
    Object? value, {
    bool signing = false,
    Object? prior,
    DateTime? now,
  }) {
    if (isBlank(value)) {
      return signing && required && !retired ? '$label is required.' : null;
    }
    final clock = now ?? DateTime.now();
    switch (type) {
      case CheckpointFieldType.text:
      case CheckpointFieldType.longText:
        return value is String ? null : '$label must be text.';
      case CheckpointFieldType.number:
      case CheckpointFieldType.integer:
        // "NaN", "Infinity" and "1e400" parse as numbers no answer can be.
        if (value is! num || !value.isFinite) return '$label must be a number.';
        if (type == CheckpointFieldType.integer && value != value.truncate()) {
          return '$label must be a whole number.';
        }
        if (min != null && value < min!) {
          return '$label cannot be below ${formatNumber(min!)}.';
        }
        if (max != null && value > max!) {
          return '$label cannot be above ${formatNumber(max!)}.';
        }
        return null;
      case CheckpointFieldType.date:
        final day = value is String ? parseDate(value) : null;
        if (day == null) return '$label must be a date.';
        // A day of grace, as the server allows: the clinician's today may
        // be the server's tomorrow.
        final limit = DateTime(clock.year, clock.month, clock.day + 1);
        if (!allowFuture && day.isAfter(limit)) {
          return '$label cannot be in the future.';
        }
        return null;
      case CheckpointFieldType.datetime:
        final when = value is String ? DateTime.tryParse(value) : null;
        if (when == null) return '$label must be a date and time.';
        if (!allowFuture &&
            when.isAfter(clock.add(const Duration(minutes: 5)))) {
          return '$label cannot be in the future.';
        }
        return null;
      case CheckpointFieldType.yesNo:
        return value is bool ? null : '$label must be yes or no.';
      case CheckpointFieldType.singleChoice:
      case CheckpointFieldType.multiChoice:
        final picked = type == CheckpointFieldType.singleChoice
            ? (value is String ? [value] : null)
            : (value is List ? value : null);
        if (picked == null) return '$label takes one of its options.';
        final seen = <Object?>{};
        for (final code in picked) {
          if (!seen.add(code)) return '$label lists an option twice.';
          final option = code is String ? optionFor(code) : null;
          final heldBefore =
              prior == code || (prior is List && prior.contains(code));
          if (option == null || (option.retired && !heldBefore)) {
            return '"$code" is not an option of $label.';
          }
        }
        return null;
    }
  }

  /// [value] as a clinician reads it: an option's label rather than its
  /// code, a date as a date. Null for no answer.
  String? display(Object? value) {
    if (isBlank(value)) return null;
    switch (type) {
      case CheckpointFieldType.text:
      case CheckpointFieldType.longText:
        return value.toString();
      case CheckpointFieldType.number:
      case CheckpointFieldType.integer:
        final n = value is num ? formatNumber(value) : value.toString();
        return unit == null ? n : '$n $unit';
      case CheckpointFieldType.date:
        final d = value is String ? parseDate(value) : null;
        return d == null ? value.toString() : formatDate(d);
      case CheckpointFieldType.datetime:
        final d = value is String ? DateTime.tryParse(value)?.toLocal() : null;
        return d == null ? value.toString() : formatDateTime(d);
      case CheckpointFieldType.yesNo:
        return value == true ? 'Yes' : 'No';
      case CheckpointFieldType.singleChoice:
        return optionFor(value.toString())?.label ?? value.toString();
      case CheckpointFieldType.multiChoice:
        final codes = value is List ? value : [value];
        return [
          for (final c in codes) optionFor(c.toString())?.label ?? c.toString(),
        ].join(', ');
    }
  }

  /// A `YYYY-MM-DD` answer as a local date, or null.
  static DateTime? parseDate(String value) {
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value);
    if (m == null) return null;
    final y = int.parse(m[1]!), mo = int.parse(m[2]!), d = int.parse(m[3]!);
    final day = DateTime(y, mo, d);
    return day.year == y && day.month == mo && day.day == d ? day : null;
  }

  /// The wire form of a date answer.
  static String dateToWire(DateTime day) =>
      '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';

  /// The wire form of a date-and-time answer: UTC, ISO 8601.
  static String dateTimeToWire(DateTime when) => when.toUtc().toIso8601String();

  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static String formatDate(DateTime d) =>
      '${d.day.toString().padLeft(2, '0')} ${_months[d.month - 1]} ${d.year}';

  static String formatDateTime(DateTime d) =>
      '${formatDate(d)} ${d.hour.toString().padLeft(2, '0')}:'
      '${d.minute.toString().padLeft(2, '0')}';

  /// 3 rather than 3.0; 2.5 as it is.
  static String formatNumber(num n) =>
      n == n.truncate() ? n.truncate().toString() : n.toString();

  @override
  bool operator ==(Object other) =>
      other is CheckpointFormField &&
      other.key == key &&
      other.label == label &&
      other.type == type &&
      other.required == required &&
      other.help == help &&
      other.unit == unit &&
      other.min == min &&
      other.max == max &&
      other.allowFuture == allowFuture &&
      _listEquals(other.options, options) &&
      other.retired == retired;

  @override
  int get hashCode => Object.hash(
    key,
    label,
    type,
    required,
    help,
    unit,
    min,
    max,
    allowFuture,
    Object.hashAll(options),
    retired,
  );
}

/// A filter a checkpoint rule can take; see [CheckpointEvent.filters].
enum CheckpointFilter {
  serviceLines('service_line_ids', 'Service lines'),
  serviceTypes('service_types', 'Encounter types'),
  actionCategories('action_categories', 'Order categories'),
  specialties('specialties', 'Specialties'),
  regions('regions', 'Body regions'),
  keywords('keywords', 'Procedure keywords'),
  pathwayKinds('pathway_kinds', 'Pathways');

  const CheckpointFilter(this.wire, this.label);

  final String wire;
  final String label;
}

/// The point in an encounter at which a form falls due.
enum CheckpointEvent {
  arrival('arrival', 'On arrival', 'When the encounter is opened'),
  triage('triage', 'At triage', 'When a triage level is first set'),
  admission('admission', 'On admission', 'When the patient is admitted'),
  joinedServiceLine(
    'joined_service_line',
    'On joining a service line',
    'When the encounter moves to one of the chosen service lines',
  ),
  operationSigned(
    'operation_signed',
    'After an operation',
    "When an operation's report is signed; once per operation",
  ),
  actionOrdered('action_ordered', 'When an order is placed', 'Once per order'),
  actionCompleted(
    'action_completed',
    'When an order is completed',
    'Once per order',
  ),
  pathwayStarted(
    'pathway_started',
    'When a pathway starts',
    'Stoma, stump, pregnancy, fracture, physiotherapy or MHPSS; once per '
        'pathway',
  ),
  dischargePlanned(
    'discharge_planned',
    'Before discharge',
    'When a disposition is ordered',
  ),
  manual('manual', 'Started by hand', 'Offered on the chart; never due');

  const CheckpointEvent(this.wire, this.label, this.hint);

  final String wire;
  final String label;
  final String hint;

  /// The filters that mean something for this event. Every event can be
  /// narrowed by service line and encounter type.
  List<CheckpointFilter> get filters => switch (this) {
    operationSigned => const [
      CheckpointFilter.serviceLines,
      CheckpointFilter.serviceTypes,
      CheckpointFilter.specialties,
      CheckpointFilter.regions,
      CheckpointFilter.keywords,
    ],
    actionOrdered || actionCompleted => const [
      CheckpointFilter.serviceLines,
      CheckpointFilter.serviceTypes,
      CheckpointFilter.actionCategories,
      CheckpointFilter.keywords,
    ],
    pathwayStarted => const [
      CheckpointFilter.serviceLines,
      CheckpointFilter.serviceTypes,
      CheckpointFilter.pathwayKinds,
    ],
    joinedServiceLine => const [
      CheckpointFilter.serviceLines,
      CheckpointFilter.serviceTypes,
    ],
    _ => const [CheckpointFilter.serviceLines, CheckpointFilter.serviceTypes],
  };

  /// Whether a form is filled once per thing that happened (each
  /// operation, each order, each pathway) rather than once per encounter.
  bool get perSource =>
      this == operationSigned ||
      this == actionOrdered ||
      this == actionCompleted ||
      this == pathwayStarted;

  static CheckpointEvent? fromWire(Object? wire) {
    for (final e in values) {
      if (e.wire == wire) return e;
    }
    return null;
  }
}

/// One rule for when a form falls due: an event, narrowed by filters. An
/// empty filter matches everything.
class CheckpointTrigger {
  final CheckpointEvent event;
  final List<String> serviceLineIds;
  final List<ServiceType> serviceTypes;
  final List<ActionCategory> actionCategories;
  final List<String> specialties;
  final List<AnatomicalRegion> regions;
  final List<String> keywords;
  final List<ClinicalPathwayKind> pathwayKinds;

  const CheckpointTrigger({
    required this.event,
    this.serviceLineIds = const [],
    this.serviceTypes = const [],
    this.actionCategories = const [],
    this.specialties = const [],
    this.regions = const [],
    this.keywords = const [],
    this.pathwayKinds = const [],
  });

  CheckpointTrigger copyWith({
    CheckpointEvent? event,
    List<String>? serviceLineIds,
    List<ServiceType>? serviceTypes,
    List<ActionCategory>? actionCategories,
    List<String>? specialties,
    List<AnatomicalRegion>? regions,
    List<String>? keywords,
    List<ClinicalPathwayKind>? pathwayKinds,
  }) => CheckpointTrigger(
    event: event ?? this.event,
    serviceLineIds: serviceLineIds ?? this.serviceLineIds,
    serviceTypes: serviceTypes ?? this.serviceTypes,
    actionCategories: actionCategories ?? this.actionCategories,
    specialties: specialties ?? this.specialties,
    regions: regions ?? this.regions,
    keywords: keywords ?? this.keywords,
    pathwayKinds: pathwayKinds ?? this.pathwayKinds,
  );

  /// The shape `checkpoint_forms.triggers[]` holds. Only filters that apply
  /// to the event and are set are written.
  Map<String, dynamic> toMap() {
    final applies = event.filters.toSet();
    final map = <String, dynamic>{'event': event.wire};
    void put(CheckpointFilter f, List<String> v) {
      if (applies.contains(f) && v.isNotEmpty) map[f.wire] = v;
    }

    put(CheckpointFilter.serviceLines, serviceLineIds);
    put(CheckpointFilter.serviceTypes, [for (final t in serviceTypes) t.name]);
    put(CheckpointFilter.actionCategories, [
      for (final c in actionCategories) c.name,
    ]);
    put(CheckpointFilter.specialties, specialties);
    put(CheckpointFilter.regions, [for (final r in regions) r.value]);
    put(CheckpointFilter.keywords, keywords);
    put(CheckpointFilter.pathwayKinds, [for (final k in pathwayKinds) k.name]);
    return map;
  }

  static CheckpointTrigger? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final event = CheckpointEvent.fromWire(raw['event']);
    if (event == null) return null;
    List<String> strings(CheckpointFilter f) => [
      if (raw[f.wire] is List)
        for (final v in raw[f.wire] as List)
          if (v != null && v.toString().trim().isNotEmpty) v.toString().trim(),
    ];
    List<T> known<T>(
      CheckpointFilter f,
      List<T> values,
      String Function(T) wire,
    ) {
      final codes = strings(f).toSet();
      return [
        for (final v in values)
          if (codes.contains(wire(v))) v,
      ];
    }

    return CheckpointTrigger(
      event: event,
      serviceLineIds: strings(CheckpointFilter.serviceLines),
      serviceTypes: known(
        CheckpointFilter.serviceTypes,
        ServiceType.values,
        (t) => t.name,
      ),
      actionCategories: known(
        CheckpointFilter.actionCategories,
        ActionCategory.values,
        (c) => c.name,
      ),
      specialties: strings(CheckpointFilter.specialties),
      regions: known(
        CheckpointFilter.regions,
        AnatomicalRegion.values,
        (r) => r.value,
      ),
      keywords: strings(CheckpointFilter.keywords),
      pathwayKinds: known(
        CheckpointFilter.pathwayKinds,
        ClinicalPathwayKind.values,
        (k) => k.name,
      ),
    );
  }

  static List<CheckpointTrigger> listFrom(Object? raw) => [
    if (raw is List)
      for (final item in raw) ?fromMap(item),
  ];

  @override
  bool operator ==(Object other) =>
      other is CheckpointTrigger &&
      other.toMap().toString() == toMap().toString();

  @override
  int get hashCode => toMap().toString().hashCode;
}

/// A form an administrator builds (`checkpoint_forms`): typed fields, and
/// the rules for when an encounter needs it filled in.
class CheckpointForm {
  final String id;

  /// The form's identity; responses are filed under it. Never changes.
  final String code;
  final String name;
  final String? description;
  final List<CheckpointFormField> fields;
  final List<CheckpointTrigger> triggers;

  /// A due form that is not signed holds discharge.
  final bool requiredForDischarge;

  /// The ways of leaving a due, unsigned form holds when
  /// [requiredForDischarge]; a death or leaving against advice never is.
  final Set<EncounterDisposition> holdsDispositions;
  final bool active;
  final int sortOrder;

  /// Bumped by the database whenever [fields] change.
  final int version;

  /// The module whose page lists this form, or null. Where the form is
  /// found, not when it falls due: [triggers] say that.
  final ClinicalModule? clinicalModule;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const CheckpointForm({
    required this.id,
    required this.code,
    required this.name,
    this.description,
    this.fields = const [],
    this.triggers = const [],
    this.requiredForDischarge = false,
    this.holdsDispositions = defaultHoldsDispositions,
    this.active = true,
    this.sortOrder = 0,
    this.version = 1,
    this.clinicalModule,
    this.createdAt,
    this.updatedAt,
  });

  /// The dispositions a form may hold, in the order the editor offers them
  /// (checkpoint_forms_holds_dispositions_holdable).
  static const holdableDispositions = [
    EncounterDisposition.dischargeHome,
    EncounterDisposition.scheduleOpd,
    EncounterDisposition.referToHospital,
    EncounterDisposition.inpatientAdmission,
  ];

  /// What a form holds unless an administrator says otherwise: every
  /// planned way of leaving but an admission.
  static const defaultHoldsDispositions = {
    EncounterDisposition.dischargeHome,
    EncounterDisposition.scheduleOpd,
    EncounterDisposition.referToHospital,
  };

  /// [raw] as a list of disposition names; [defaultHoldsDispositions] when
  /// it is not a list (a row from before 20261230500000).
  static Set<EncounterDisposition> holdsDispositionsFrom(Object? raw) {
    if (raw is! List) return defaultHoldsDispositions;
    final names = {for (final v in raw) '$v'};
    return {
      for (final d in holdableDispositions)
        if (names.contains(d.name)) d,
    };
  }

  /// The fields a new answer is asked.
  List<CheckpointFormField> get liveFields => [
    for (final f in fields)
      if (!f.retired) f,
  ];

  CheckpointFormField? fieldFor(String key) {
    for (final f in fields) {
      if (f.key == key) return f;
    }
    return null;
  }

  /// Whether this form only ever starts by hand.
  bool get isManualOnly =>
      triggers.every((t) => t.event == CheckpointEvent.manual);

  /// Whether every rule is filled once per operation, order or pathway:
  /// such a form is filled from what made it due, not started on the
  /// encounter by hand.
  bool get isPerSourceOnly =>
      triggers.isNotEmpty && triggers.every((t) => t.event.perSource);

  /// Whether this form is meant for an encounter of [type] on
  /// [serviceLineId]: a form with no rules is meant for every encounter;
  /// otherwise some rule's encounter-type and service-line filters must
  /// both let it through (an empty filter lets everything through).
  bool appliesTo(ServiceType type, String? serviceLineId) =>
      triggers.isEmpty ||
      triggers.any(
        (t) =>
            (t.serviceTypes.isEmpty || t.serviceTypes.contains(type)) &&
            (t.serviceLineIds.isEmpty ||
                (serviceLineId != null &&
                    t.serviceLineIds.contains(serviceLineId))),
      );

  CheckpointForm copyWith({
    String? id,
    String? name,
    String? description,
    bool clearDescription = false,
    List<CheckpointFormField>? fields,
    List<CheckpointTrigger>? triggers,
    bool? requiredForDischarge,
    Set<EncounterDisposition>? holdsDispositions,
    bool? active,
    int? sortOrder,
    int? version,
    ClinicalModule? clinicalModule,
    bool clearClinicalModule = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => CheckpointForm(
    id: id ?? this.id,
    code: code,
    name: name ?? this.name,
    description: clearDescription ? null : (description ?? this.description),
    fields: fields ?? this.fields,
    triggers: triggers ?? this.triggers,
    requiredForDischarge: requiredForDischarge ?? this.requiredForDischarge,
    holdsDispositions: holdsDispositions ?? this.holdsDispositions,
    active: active ?? this.active,
    sortOrder: sortOrder ?? this.sortOrder,
    version: version ?? this.version,
    clinicalModule: clearClinicalModule
        ? null
        : (clinicalModule ?? this.clinicalModule),
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  /// camelCase at the top, as every model's toMap; the jsonb columns keep
  /// the snake_case shape the database checks.
  Map<String, dynamic> toMap() => {
    'id': id,
    'code': code,
    'name': name.trim(),
    'description': (description?.trim().isEmpty ?? true)
        ? null
        : description!.trim(),
    'fields': [for (final f in fields) f.toMap()],
    'triggers': [for (final t in triggers) t.toMap()],
    'requiredForDischarge': requiredForDischarge,
    'holdsDispositions': [
      for (final d in holdableDispositions)
        if (holdsDispositions.contains(d)) d.name,
    ],
    'active': active,
    'sortOrder': sortOrder,
    // Always sent, so taking the tag off reaches the column.
    'clinicalModule': clinicalModule?.wire,
  };

  factory CheckpointForm.fromMap(Map<String, dynamic> map, {String? docId}) {
    DateTime? when(Object? v) => v == null ? null : DateTime.tryParse('$v');
    final description = map['description']?.toString().trim();
    return CheckpointForm(
      id: docId ?? map['id']?.toString() ?? '',
      code: map['code']?.toString() ?? '',
      name: map['name']?.toString() ?? '',
      description: description == null || description.isEmpty
          ? null
          : description,
      fields: CheckpointFormField.listFrom(map['fields']),
      triggers: CheckpointTrigger.listFrom(map['triggers']),
      requiredForDischarge: map['requiredForDischarge'] == true,
      holdsDispositions: holdsDispositionsFrom(map['holdsDispositions']),
      active: map['active'] != false,
      sortOrder: (map['sortOrder'] as num?)?.toInt() ?? 0,
      version: (map['version'] as num?)?.toInt() ?? 1,
      clinicalModule: ClinicalModule.fromWire(
        (map['clinicalModule'] ?? map['clinical_module'])?.toString(),
      ),
      createdAt: when(map['createdAt']),
      updatedAt: when(map['updatedAt']),
    );
  }

  /// Active first, then by sort order, then by name.
  static int compare(CheckpointForm a, CheckpointForm b) {
    if (a.active != b.active) return a.active ? -1 : 1;
    final bySort = a.sortOrder.compareTo(b.sortOrder);
    if (bySort != 0) return bySort;
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  }

  static final _keyPattern = RegExp(r'^[a-z][a-z0-9_]{0,62}$');
  static final _codePattern = RegExp(r'^[a-z0-9][a-z0-9_]{0,62}$');

  /// Why this form cannot be saved, in words, or null when it can. The
  /// same checks as checkpoint_form_schema_errors, plus one the server
  /// leaves to the editor: a form asks at least one question.
  String? schemaError() {
    if (name.trim().isEmpty) return 'Give the form a name.';
    if (!_keyPattern.hasMatch(code)) {
      return 'The form code "$code" must start with a letter and use '
          'lower-case letters, digits and underscores.';
    }
    final keys = <String>{};
    for (final f in fields) {
      if (!_keyPattern.hasMatch(f.key)) {
        return 'The field key "${f.key}" must start with a letter and use '
            'lower-case letters, digits and underscores.';
      }
      if (!keys.add(f.key)) return 'Two fields share the key "${f.key}".';
      if (f.label.trim().isEmpty) return 'Every field needs a label.';
      if (f.type.isNumeric &&
          f.min != null &&
          f.max != null &&
          f.min! > f.max!) {
        return 'The lowest value of "${f.label}" is above its highest.';
      }
      if (f.type.hasOptions) {
        final codes = <String>{};
        for (final o in f.options) {
          if (!_codePattern.hasMatch(o.code)) {
            return 'An option of "${f.label}" has the code "${o.code}"; use '
                'lower-case letters, digits and underscores.';
          }
          if (!codes.add(o.code)) {
            return 'Two options of "${f.label}" share the code "${o.code}".';
          }
          if (o.label.trim().isEmpty) {
            return 'Every option of "${f.label}" needs a label.';
          }
        }
        if (!f.retired && f.liveOptions.isEmpty) {
          return 'The choice "${f.label}" needs at least one option.';
        }
      }
    }
    if (liveFields.isEmpty) return 'Add at least one field.';
    if (requiredForDischarge && holdsDispositions.isEmpty) {
      return 'Choose at least one way of leaving that the form holds.';
    }
    return null;
  }

  /// Why [next] may not replace [previous] once [previous] has answers:
  /// a field or option removed, or a field's type changed. Null when it
  /// may. The same rule as checkpoint_forms_guard.
  static String? answeredChangeError(
    CheckpointForm previous,
    CheckpointForm next,
  ) {
    for (final old in previous.fields) {
      final now = next.fieldFor(old.key);
      if (now == null) {
        return 'The field "${old.label}" has answers; retire it instead of '
            'removing it.';
      }
      if (now.type != old.type) {
        return 'The field "${old.label}" has answers, so its type cannot '
            'change. Retire it and add a new field.';
      }
      for (final o in old.options) {
        if (now.optionFor(o.code) == null) {
          return 'The option "${o.label}" of "${old.label}" has answers; '
              'retire it instead of removing it.';
        }
      }
    }
    return null;
  }
}

/// Whether a response is still being filled in or has been signed.
enum CheckpointResponseStatus {
  draft('draft'),
  signed('signed'),

  /// Marked not applicable, with a reason: done, as signed is.
  waived('waived'),

  /// Its answers moved to history; the prompt is owed again where due.
  enteredInError('entered_in_error');

  const CheckpointResponseStatus(this.wire);

  final String wire;

  /// Signed or marked not applicable: what the discharge hold asks for.
  bool get isDone => this == signed || this == waived;

  static CheckpointResponseStatus fromWire(Object? wire) {
    for (final s in values) {
      if (s.wire == wire) return s;
    }
    return draft;
  }
}

/// What a response was filled in for: the encounter itself, one order
/// (an operation is a surgery order), or one pathway.
enum CheckpointSourceType {
  encounter,
  action,
  pathway;

  static CheckpointSourceType fromWire(Object? wire) {
    for (final s in values) {
      if (s.name == wire) return s;
    }
    return encounter;
  }
}

/// An earlier version of a response, kept when it was amended or marked
/// entered in error (checkpoint_response_version). Versions from before
/// 20261230600000 hold only the answers, the form version and the signer.
class CheckpointResponseVersion {
  final Map<String, dynamic> values;
  final int formVersion;

  /// The form as this version was asked; empty for an older version.
  final String? snapshotName;
  final List<CheckpointFormField> snapshotFields;
  final CheckpointResponseStatus status;

  /// Why it stood as it did (not applicable, or why it was last amended).
  final String? reason;
  final String? enteredByName;
  final DateTime? enteredAt;
  final String? signedByName;
  final DateTime? signedAt;

  /// Who replaced it, when, and why.
  final String? replacedByName;
  final DateTime? replacedAt;
  final String? replacedReason;

  const CheckpointResponseVersion({
    required this.values,
    required this.formVersion,
    this.snapshotName,
    this.snapshotFields = const [],
    this.status = CheckpointResponseStatus.signed,
    this.reason,
    this.enteredByName,
    this.enteredAt,
    this.signedByName,
    this.signedAt,
    this.replacedByName,
    this.replacedAt,
    this.replacedReason,
  });

  Map<String, dynamic> toMap() => {
    'values': values,
    'form_version': formVersion,
    'form_snapshot': {
      'name': snapshotName,
      'fields': [for (final f in snapshotFields) f.toMap()],
    },
    'status': status.wire,
    'reason': reason,
    'entered_by_name': enteredByName,
    'entered_at': enteredAt?.toUtc().toIso8601String(),
    'signed_by_name': signedByName,
    'signed_at': signedAt?.toUtc().toIso8601String(),
    'replaced_by_name': replacedByName,
    'replaced_at': replacedAt?.toUtc().toIso8601String(),
    'replaced_reason': replacedReason,
  };

  static CheckpointResponseVersion? fromMap(Object? raw) {
    if (raw is! Map) return null;
    DateTime? when(Object? v) => v == null ? null : DateTime.tryParse('$v');
    final snapshot = raw['form_snapshot'] is Map
        ? raw['form_snapshot'] as Map
        : const {};
    return CheckpointResponseVersion(
      values: raw['values'] is Map
          ? Map<String, dynamic>.from(raw['values'] as Map)
          : const {},
      formVersion: (raw['form_version'] as num?)?.toInt() ?? 1,
      snapshotName: snapshot['name']?.toString(),
      snapshotFields: CheckpointFormField.listFrom(snapshot['fields']),
      status: raw['status'] == null
          ? CheckpointResponseStatus.signed
          : CheckpointResponseStatus.fromWire(raw['status']),
      reason: raw['reason']?.toString(),
      enteredByName: raw['entered_by_name']?.toString(),
      enteredAt: when(raw['entered_at']),
      signedByName: raw['signed_by_name']?.toString(),
      signedAt: when(raw['signed_at']),
      replacedByName: raw['replaced_by_name']?.toString(),
      replacedAt: when(raw['replaced_at']),
      replacedReason: raw['replaced_reason']?.toString(),
    );
  }
}

/// One filled checkpoint form (`checkpoint_form_responses`). Saved only by
/// save_checkpoint_form_response.
class CheckpointFormResponse {
  final String id;
  final String formId;
  final int formVersion;
  final String encounterId;
  final String patientId;
  final CheckpointSourceType sourceType;
  final String? sourceId;

  /// {field key: value}; see [CheckpointFormField.validate] for the shapes.
  final Map<String, dynamic> values;

  /// The form's name and fields as they were when this was last saved, so
  /// it reads the same after the form is edited.
  final String snapshotName;
  final List<CheckpointFormField> snapshotFields;
  final CheckpointResponseStatus status;
  final String? enteredByName;
  final DateTime? enteredAt;
  final String? signedByName;
  final DateTime? signedAt;
  final DateTime? amendedAt;
  final List<CheckpointResponseVersion> history;

  /// Why it stands as it does: not applicable, entered in error, or why it
  /// was last amended.
  final String? reason;

  /// Last saved after the visit was discharged: an owed prompt finished
  /// late.
  final bool afterClose;

  /// The version a save is based on (save_checkpoint_form_response's
  /// p_based_on): a save made from an older one is refused.
  final DateTime? updatedAt;

  const CheckpointFormResponse({
    required this.id,
    required this.formId,
    required this.formVersion,
    required this.encounterId,
    required this.patientId,
    this.sourceType = CheckpointSourceType.encounter,
    this.sourceId,
    this.values = const {},
    required this.snapshotName,
    this.snapshotFields = const [],
    this.status = CheckpointResponseStatus.draft,
    this.enteredByName,
    this.enteredAt,
    this.signedByName,
    this.signedAt,
    this.amendedAt,
    this.history = const [],
    this.reason,
    this.afterClose = false,
    this.updatedAt,
  });

  bool get isSigned => status == CheckpointResponseStatus.signed;
  bool get isWaived => status == CheckpointResponseStatus.waived;
  bool get isEnteredInError =>
      status == CheckpointResponseStatus.enteredInError;

  /// Signed or marked not applicable: changed only by an amendment.
  bool get isDone => status.isDone;
  bool get isAmended => amendedAt != null;

  /// The row's shape, camelCase at the top as [fromMap] reads it.
  Map<String, dynamic> toMap() => {
    'id': id,
    'formId': formId,
    'formVersion': formVersion,
    'encounterId': encounterId,
    'patientId': patientId,
    'sourceType': sourceType.name,
    'sourceId': sourceId,
    'values': values,
    'formSnapshot': {
      'name': snapshotName,
      'fields': [for (final f in snapshotFields) f.toMap()],
    },
    'status': status.wire,
    'enteredByName': enteredByName,
    'enteredAt': enteredAt?.toUtc().toIso8601String(),
    'signedByName': signedByName,
    'signedAt': signedAt?.toUtc().toIso8601String(),
    'amendedAt': amendedAt?.toUtc().toIso8601String(),
    'history': [for (final h in history) h.toMap()],
    'reason': reason,
    'afterClose': afterClose,
    'updatedAt': updatedAt?.toUtc().toIso8601String(),
  };

  factory CheckpointFormResponse.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    DateTime? when(Object? v) => v == null ? null : DateTime.tryParse('$v');
    final snapshot = map['formSnapshot'] is Map
        ? map['formSnapshot'] as Map
        : const {};
    return CheckpointFormResponse(
      id: docId ?? map['id']?.toString() ?? '',
      formId: map['formId']?.toString() ?? '',
      formVersion: (map['formVersion'] as num?)?.toInt() ?? 1,
      encounterId: map['encounterId']?.toString() ?? '',
      patientId: map['patientId']?.toString() ?? '',
      sourceType: CheckpointSourceType.fromWire(map['sourceType']),
      sourceId: map['sourceId']?.toString(),
      values: map['values'] is Map
          ? Map<String, dynamic>.from(map['values'] as Map)
          : const {},
      snapshotName: snapshot['name']?.toString() ?? '',
      snapshotFields: CheckpointFormField.listFrom(snapshot['fields']),
      status: CheckpointResponseStatus.fromWire(map['status']),
      enteredByName: map['enteredByName']?.toString(),
      enteredAt: when(map['enteredAt']),
      signedByName: map['signedByName']?.toString(),
      signedAt: when(map['signedAt']),
      amendedAt: when(map['amendedAt']),
      history: [
        if (map['history'] is List)
          for (final h in map['history'] as List)
            ?CheckpointResponseVersion.fromMap(h),
      ],
      reason: map['reason']?.toString(),
      afterClose: map['afterClose'] == true,
      updatedAt: when(map['updatedAt']),
    );
  }
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// What happened on an encounter that a rule can match: an order, its
/// category and status, and for an operation its procedures. The facts
/// [CheckpointFormDue.evaluate] reads; the server reads the same from
/// actions and surgery_procedures.
class CheckpointActionFact {
  final String id;
  final ActionCategory category;
  final String status;
  final String title;

  /// For an operation: each procedure's name, region (its wire value) and
  /// specialty.
  final List<({String name, String region, String? specialty})> procedures;

  const CheckpointActionFact({
    required this.id,
    required this.category,
    required this.status,
    required this.title,
    this.procedures = const [],
  });
}

/// What one visit still owes, for a board: a row of
/// checkpoint_forms_due_summary. Only visits owing something have one.
class CheckpointDueSummary {
  final String encounterId;

  /// Obliged prompts neither signed nor marked not applicable.
  final int toFill;

  /// How many of those hold discharge.
  final int holding;

  /// Since when the oldest of them is due, when known.
  final DateTime? dueSince;

  const CheckpointDueSummary({
    required this.encounterId,
    required this.toFill,
    this.holding = 0,
    this.dueSince,
  });

  factory CheckpointDueSummary.fromMap(Map<String, dynamic> map) =>
      CheckpointDueSummary(
        encounterId: map['encounter_id']?.toString() ?? '',
        toFill: (map['to_fill'] as num?)?.toInt() ?? 0,
        holding: (map['holding'] as num?)?.toInt() ?? 0,
        dueSince: map['due_since'] == null
            ? null
            : DateTime.tryParse('${map['due_since']}'),
      );

  /// The summary of [due], as the server counts it; null when nothing is
  /// left to fill in.
  static CheckpointDueSummary? of(
    String encounterId,
    List<CheckpointFormDue> due,
  ) {
    final open = [
      for (final d in due)
        if (!d.suggested && !d.isDone) d,
    ];
    if (open.isEmpty) return null;
    DateTime? since;
    for (final d in open) {
      final at = d.dueSince;
      if (at != null && (since == null || at.isBefore(since))) since = at;
    }
    return CheckpointDueSummary(
      encounterId: encounterId,
      toFill: open.length,
      holding: open.where((d) => d.requiredForDischarge).length,
      dueSince: since,
    );
  }
}

/// One checkpoint form an encounter owes, for one source, and how far it
/// has got: a row of checkpoint_forms_due.
class CheckpointFormDue {
  final String formId;
  final String formCode;
  final String formName;
  final bool requiredForDischarge;

  /// Made due only by a procedure keyword: listed, never holding discharge.
  final bool suggested;
  final CheckpointSourceType sourceType;
  final String? sourceId;

  /// The operation, order or pathway it is for; null for the encounter.
  final String? sourceLabel;
  final String? responseId;
  final CheckpointResponseStatus? responseStatus;

  /// The form's [CheckpointForm.holdsDispositions].
  final Set<EncounterDisposition> holdsDispositions;

  /// When what made it due happened; null when not known (a visit frozen
  /// before 20261230700000).
  final DateTime? dueSince;

  const CheckpointFormDue({
    required this.formId,
    required this.formCode,
    required this.formName,
    this.requiredForDischarge = false,
    this.suggested = false,
    this.sourceType = CheckpointSourceType.encounter,
    this.sourceId,
    this.sourceLabel,
    this.responseId,
    this.responseStatus,
    this.holdsDispositions = CheckpointForm.defaultHoldsDispositions,
    this.dueSince,
  });

  /// How long something has waited, said briefly: "45 min", "3 h",
  /// "2 days".
  static String waitLabel(Duration wait) {
    if (wait.inMinutes < 1) return 'just now';
    if (wait.inMinutes < 60) return '${wait.inMinutes} min';
    if (wait.inHours < 48) return '${wait.inHours} h';
    return '${wait.inDays} days';
  }

  bool get isSigned => responseStatus == CheckpointResponseStatus.signed;

  /// Signed or marked not applicable.
  bool get isDone => responseStatus?.isDone ?? false;

  /// Nothing filed for it yet, or what was filed was entered in error.
  bool get needsFilling =>
      responseId == null ||
      responseStatus == CheckpointResponseStatus.enteredInError;

  /// Whether this holds some way of leaving: required, obliged and neither
  /// signed nor marked not applicable.
  bool get holdsDischarge => requiredForDischarge && !suggested && !isDone;

  /// Whether this stops a discharge with [disposition], as
  /// checkpoint_forms_hold_discharge decides it.
  bool holds(EncounterDisposition disposition) =>
      holdsDischarge && holdsDispositions.contains(disposition);

  /// Its name, with what it is for: "After surgery (Laparotomy)".
  String get title =>
      sourceLabel == null ? formName : '$formName ($sourceLabel)';

  factory CheckpointFormDue.fromMap(Map<String, dynamic> map) =>
      CheckpointFormDue(
        formId: map['form_id']?.toString() ?? '',
        formCode: map['form_code']?.toString() ?? '',
        formName: map['form_name']?.toString() ?? '',
        requiredForDischarge: map['required_for_discharge'] == true,
        suggested: map['suggested'] == true,
        sourceType: CheckpointSourceType.fromWire(map['source_type']),
        sourceId: map['source_id']?.toString(),
        sourceLabel: map['source_label']?.toString(),
        responseId: map['response_id']?.toString(),
        responseStatus: map['response_status'] == null
            ? null
            : CheckpointResponseStatus.fromWire(map['response_status']),
        holdsDispositions: CheckpointForm.holdsDispositionsFrom(
          map['holds_dispositions'],
        ),
        dueSince: map['due_since'] == null
            ? null
            : DateTime.tryParse('${map['due_since']}'),
      );

  /// What [encounter] owes, worked out as checkpoint_forms_due_for works it
  /// out, from the facts given. Pathways are not among them: the server
  /// alone matches a pathway rule.
  static List<CheckpointFormDue> evaluate({
    required ClinicalService encounter,
    required List<CheckpointForm> forms,
    required List<CheckpointFormResponse> responses,
    List<CheckpointActionFact> actions = const [],
  }) {
    String low(String s) => s.trim().toLowerCase();
    bool anyIn(List<String> filter, String value) =>
        filter.isEmpty || filter.map(low).contains(low(value));
    bool keywordIn(List<String> keywords, Iterable<String> texts) => keywords
        .any((kw) => texts.any((t) => t.toLowerCase().contains(low(kw))));
    const cancelled = {'cancelled', 'discontinued', 'withdrawn', 'rejected'};

    // (form, source type, source id) -> (label, suggested by every rule)
    final owed = <(String, CheckpointSourceType, String?), (String?, bool)>{};
    final since = <(String, CheckpointSourceType, String?), DateTime>{};
    DateTime? encounterAt;
    void hit(
      CheckpointForm f,
      CheckpointSourceType type,
      String? id,
      String? label,
      bool suggested,
    ) {
      final key = (f.id, type, id);
      final before = owed[key];
      owed[key] = (before?.$1 ?? label, (before?.$2 ?? true) && suggested);
      // Due since the first reason; the mock knows the visit's times only.
      final at = type == CheckpointSourceType.encounter
          ? encounterAt
          : null;
      final had = since[key];
      if (at != null && (had == null || at.isBefore(had))) since[key] = at;
    }

    for (final f in forms.where((f) => f.active)) {
      for (final t in f.triggers) {
        if (t.event == CheckpointEvent.manual) continue;
        if (t.serviceTypes.isNotEmpty &&
            !t.serviceTypes.contains(encounter.type)) {
          continue;
        }
        if (t.serviceLineIds.isNotEmpty &&
            !t.serviceLineIds.contains(encounter.serviceLineId)) {
          continue;
        }
        // A keyword suggests only where it is read: an operation or order.
        final suggested =
            t.keywords.isNotEmpty &&
            t.event.filters.contains(CheckpointFilter.keywords);
        const enc = CheckpointSourceType.encounter;
        encounterAt = t.event == CheckpointEvent.admission
            ? (encounter.admissionDateTime ?? encounter.timestamp)
            : encounter.timestamp;
        switch (t.event) {
          case CheckpointEvent.arrival:
            // A visit still booked has not arrived.
            if (encounter.isAdmissionScheduled != true) {
              hit(f, enc, null, null, suggested);
            }
          case CheckpointEvent.triage:
            if (encounter.triageLevel != null) {
              hit(f, enc, null, null, suggested);
            }
          case CheckpointEvent.admission:
            // An outpatient visit is never admitted: its
            // admissionDateTime holds the booking.
            if (encounter.type == ServiceType.admission ||
                (encounter.admissionDateTime != null &&
                    encounter.type != ServiceType.opd)) {
              hit(f, enc, null, null, suggested);
            }
          case CheckpointEvent.joinedServiceLine:
            if (encounter.serviceLineId != null) {
              hit(f, enc, null, null, suggested);
            }
          case CheckpointEvent.dischargePlanned:
            if (actions.any(
              (a) =>
                  a.category == ActionCategory.disposition &&
                  !{'cancelled', 'discontinued'}.contains(a.status),
            )) {
              hit(f, enc, null, null, suggested);
            }
          case CheckpointEvent.operationSigned:
            for (final a in actions) {
              if (a.category != ActionCategory.surgery ||
                  a.status != 'completed') {
                continue;
              }
              final specialties = t.specialties;
              final regions = [for (final r in t.regions) r.value];
              if (specialties.isNotEmpty &&
                  !a.procedures.any(
                    (p) =>
                        p.specialty != null && anyIn(specialties, p.specialty!),
                  )) {
                continue;
              }
              if (regions.isNotEmpty &&
                  !a.procedures.any((p) => anyIn(regions, p.region))) {
                continue;
              }
              if (t.keywords.isNotEmpty &&
                  !keywordIn(t.keywords, [
                    a.title,
                    for (final p in a.procedures) p.name,
                  ])) {
                continue;
              }
              hit(f, CheckpointSourceType.action, a.id, a.title, suggested);
            }
          case CheckpointEvent.actionOrdered:
          case CheckpointEvent.actionCompleted:
            for (final a in actions) {
              if (t.actionCategories.isNotEmpty &&
                  !t.actionCategories.contains(a.category)) {
                continue;
              }
              final counts = t.event == CheckpointEvent.actionCompleted
                  ? const {'completed', 'executed'}.contains(a.status)
                  : !cancelled.contains(a.status);
              if (!counts) continue;
              if (t.keywords.isNotEmpty && !keywordIn(t.keywords, [a.title])) {
                continue;
              }
              hit(f, CheckpointSourceType.action, a.id, a.title, suggested);
            }
          case CheckpointEvent.pathwayStarted:
          case CheckpointEvent.manual:
            break;
        }
      }
    }

    final byForm = {for (final f in forms) f.id: f};
    final due = [
      for (final MapEntry(key: (formId, type, id), value: (label, suggested))
          in owed.entries)
        () {
          final f = byForm[formId]!;
          final r = responses
              .where(
                (r) =>
                    r.formId == formId &&
                    r.encounterId == encounter.id &&
                    r.sourceType == type &&
                    r.sourceId == id,
              )
              .firstOrNull;
          return CheckpointFormDue(
            formId: formId,
            formCode: f.code,
            formName: f.name,
            requiredForDischarge: f.requiredForDischarge,
            holdsDispositions: f.holdsDispositions,
            suggested: suggested,
            sourceType: type,
            sourceId: id,
            sourceLabel: label,
            responseId: r?.id,
            responseStatus: r?.status,
            dueSince: since[(formId, type, id)],
          );
        }(),
    ];
    // As the server orders them: what holds discharge first.
    due.sort((a, b) {
      if (a.requiredForDischarge != b.requiredForDischarge) {
        return a.requiredForDischarge ? -1 : 1;
      }
      if (a.suggested != b.suggested) return a.suggested ? 1 : -1;
      final byName = a.formName.compareTo(b.formName);
      return byName != 0
          ? byName
          : (a.sourceLabel ?? '').compareTo(b.sourceLabel ?? '');
    });
    return due;
  }
}
