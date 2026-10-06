import 'dart:math';

/// What a consent is for. The wire value is what `consents.kind` and
/// `consent_templates.kind` hold and never changes.
enum ConsentKind {
  surgery('surgery', 'Surgery'),
  anaesthesia('anaesthesia', 'Anaesthesia'),
  procedure('procedure', 'Procedure'),
  transfusion('transfusion', 'Blood transfusion'),
  amputation('amputation', 'Amputation'),
  photography('photography', 'Clinical photography'),
  againstAdvice('against_advice', 'Leaving against advice'),
  other('other', 'Other');

  const ConsentKind(this.wire, this.label);

  final String wire;
  final String label;

  static ConsentKind fromWire(Object? wire) {
    for (final k in values) {
      if (k.wire == wire) return k;
    }
    return other;
  }
}

/// What the patient (or the person deciding for them) said.
enum ConsentOutcome {
  given('given', 'Consent given'),
  refused('refused', 'Refused'),
  withdrawn('withdrawn', 'Withdrawn'),

  /// No one could consent and the operation could not wait. A second
  /// doctor confirms it afterwards.
  emergencyNoConsent('emergency_no_consent', 'Emergency, without consent');

  const ConsentOutcome(this.wire, this.label);

  final String wire;
  final String label;

  static ConsentOutcome fromWire(Object? wire) {
    for (final o in values) {
      if (o.wire == wire) return o;
    }
    return given;
  }
}

/// Who made the decision.
enum ConsentDecisionMaker {
  patient('patient', 'The patient'),
  guardian('guardian', 'A guardian'),
  nextOfKin('next_of_kin', 'Next of kin'),

  /// An emergency override only.
  none('none', 'Nobody (emergency)');

  const ConsentDecisionMaker(this.wire, this.label);

  final String wire;
  final String label;

  /// Someone deciding for the patient: they are named, with their
  /// relationship and why the patient could not decide.
  bool get isProxy => this == guardian || this == nextOfKin;

  static ConsentDecisionMaker fromWire(Object? wire) {
    for (final d in values) {
      if (d.wire == wire) return d;
    }
    return patient;
  }
}

/// Where the consent was signed.
enum ConsentMethod {
  paper('paper', 'On paper'),
  onScreen('on_screen', 'On the screen');

  const ConsentMethod(this.wire, this.label);

  final String wire;
  final String label;

  static ConsentMethod? fromWire(Object? wire) {
    for (final m in values) {
      if (m.wire == wire) return m;
    }
    return null;
  }
}

/// How the person deciding marked it.
enum ConsentMark {
  signature('signature', 'Signature'),
  thumbprint('thumbprint', 'Thumbprint'),
  drawnMark('drawn_mark', 'A mark (cannot write)'),
  verbalWitnessed('verbal_witnessed', 'Spoken, before a witness'),
  declinedToSign('declined_to_sign', 'Would not sign');

  const ConsentMark(this.wire, this.label);

  final String wire;
  final String label;

  /// A mark, a spoken consent and a refusal to sign need a witness.
  bool get needsWitness => this != signature;

  /// Signed on the screen by the witness rather than the person deciding.
  bool get witnessSigns => this == verbalWitnessed || this == declinedToSign;

  /// A thumbprint is taken on paper; a screen cannot take one reliably.
  bool allowedOn(ConsentMethod method) =>
      this != thumbprint || method == ConsentMethod.paper;

  static ConsentMark? fromWire(Object? wire) {
    for (final m in values) {
      if (m.wire == wire) return m;
    }
    return null;
  }
}

/// What one evidence file is.
enum ConsentEvidenceRole {
  /// A photographed page of the signed paper form.
  page('page', 'Signed form'),
  decisionMaker('decision_maker', 'Signature'),
  witness('witness', 'Witness'),
  interpreter('interpreter', 'Interpreter');

  const ConsentEvidenceRole(this.wire, this.label);

  final String wire;
  final String label;

  static ConsentEvidenceRole? fromWire(Object? wire) {
    for (final r in values) {
      if (r.wire == wire) return r;
    }
    return null;
  }
}

/// The languages a template is offered in, by name. A language without a
/// name here shows its code.
const consentLanguageNames = {
  'en': 'English',
  'ar': 'العربية (Arabic)',
  'fr': 'Français (French)',
};

String consentLanguageName(String code) =>
    consentLanguageNames[code] ?? code.toUpperCase();

Map<String, String> _stringMap(Object? v) => {
  if (v is Map)
    for (final e in v.entries)
      if (e.value is String) e.key.toString(): e.value as String,
};

List<String> _stringList(Object? v) => [
  if (v is List)
    for (final x in v)
      if (x != null) x.toString(),
];

DateTime? _when(Object? v) => v == null ? null : DateTime.tryParse('$v');

/// What a patient is told before they consent, in each language it
/// carries (`consent_templates`). A template that has been used is never
/// edited; a change is a new [version] under the same [code].
class ConsentTemplate {
  final String id;
  final String code;
  final int version;
  final ConsentKind kind;
  final Map<String, String> title;
  final Map<String, String> body;

  /// The same risks, in the same order, in each language.
  final Map<String, List<String>> risks;

  /// Covers repeated operations of its kind in the same encounter.
  final bool coversSeries;
  final bool active;
  final int sortOrder;

  const ConsentTemplate({
    required this.id,
    required this.code,
    this.version = 1,
    required this.kind,
    required this.title,
    required this.body,
    this.risks = const {},
    this.coversSeries = false,
    this.active = true,
    this.sortOrder = 0,
  });

  /// English first, then Arabic and French, then any other, by code.
  List<String> get languages {
    const preferred = ['en', 'ar', 'fr'];
    int rank(String code) {
      final i = preferred.indexOf(code);
      return i == -1 ? preferred.length : i;
    }

    return title.keys.toList()..sort((a, b) {
      final byRank = rank(a).compareTo(rank(b));
      return byRank != 0 ? byRank : a.compareTo(b);
    });
  }

  /// The name staff see: the English title, or the first there is.
  String get name =>
      title['en'] ?? (title.isEmpty ? code : title[languages.first]!);

  String titleIn(String lang) => title[lang] ?? name;
  String bodyIn(String lang) => body[lang] ?? '';
  List<String> risksIn(String lang) => risks[lang] ?? const [];

  static int compare(ConsentTemplate a, ConsentTemplate b) {
    final bySort = a.sortOrder.compareTo(b.sortOrder);
    return bySort != 0 ? bySort : a.name.compareTo(b.name);
  }

  factory ConsentTemplate.fromMap(Map<String, dynamic> map, {String? docId}) =>
      ConsentTemplate(
        id: docId ?? map['id']?.toString() ?? '',
        code: map['code']?.toString() ?? '',
        version: (map['version'] as num?)?.toInt() ?? 1,
        kind: ConsentKind.fromWire(map['kind']),
        title: _stringMap(map['title']),
        body: _stringMap(map['body']),
        risks: {
          if (map['risks'] is Map)
            for (final e in (map['risks'] as Map).entries)
              e.key.toString(): _stringList(e.value),
        },
        coversSeries: map['coversSeries'] == true,
        active: map['active'] != false,
        sortOrder: (map['sortOrder'] as num?)?.toInt() ?? 0,
      );
}

/// One file behind a consent: a photographed page, or a signature drawn
/// on the screen. [path] is the object's path in the private `consents`
/// bucket, never a URL.
class ConsentEvidence {
  final ConsentEvidenceRole role;
  final String path;
  final String sha256;
  final String contentType;

  const ConsentEvidence({
    required this.role,
    required this.path,
    required this.sha256,
    required this.contentType,
  });

  Map<String, dynamic> toWire() => {
    'role': role.wire,
    'path': path,
    'sha256': sha256,
    'content_type': contentType,
  };

  static ConsentEvidence? fromMap(Object? v) {
    if (v is! Map) return null;
    final role = ConsentEvidenceRole.fromWire(v['role']);
    final path = v['path']?.toString();
    if (role == null || path == null || path.isEmpty) return null;
    return ConsentEvidence(
      role: role,
      path: path,
      sha256: v['sha256']?.toString() ?? '',
      contentType:
          v['content_type']?.toString() ??
          v['contentType']?.toString() ??
          'image/png',
    );
  }
}

/// A consent event (`consents`): given, refused, withdrawn, or an
/// emergency override. Rows are never changed, except for the second
/// doctor's confirmation of an override.
class ConsentRecord {
  final String id;

  /// Printed on the paper form, so the photograph and the record match.
  final String reference;
  final String patientId;
  final String encounterId;
  final ConsentKind kind;
  final String? templateId;
  final int? templateVersion;
  final String? language;

  /// The text as it was shown, in [language].
  final String? shownTitle;
  final String? shownBody;
  final List<String> shownRisks;
  final List<String> risksDiscussed;
  final String? otherRisks;
  final String procedureDescription;
  final List<String> actionIds;
  final bool coversSeries;

  final ConsentOutcome outcome;

  /// For a withdrawal: the consent it takes back.
  final String? withdrawsId;

  final ConsentDecisionMaker decisionMaker;
  final String? decisionMakerName;
  final String? relationship;
  final String? capacityNote;
  final String? interpreterName;

  final ConsentMethod? method;
  final ConsentMark? mark;
  final String? witnessName;
  final List<ConsentEvidence> evidence;

  final String? emergencyReason;

  final String obtainedById;
  final String? obtainedByName;
  final DateTime? obtainedAt;
  final String? cosignedByName;
  final DateTime? cosignedAt;

  /// The order consents were recorded in (`consents.seq`): the latest for
  /// an order decides it. Null only for a record built by hand.
  final int? seq;

  const ConsentRecord({
    required this.id,
    required this.reference,
    required this.patientId,
    required this.encounterId,
    required this.kind,
    this.templateId,
    this.templateVersion,
    this.language,
    this.shownTitle,
    this.shownBody,
    this.shownRisks = const [],
    this.risksDiscussed = const [],
    this.otherRisks,
    required this.procedureDescription,
    this.actionIds = const [],
    this.coversSeries = false,
    required this.outcome,
    this.withdrawsId,
    required this.decisionMaker,
    this.decisionMakerName,
    this.relationship,
    this.capacityNote,
    this.interpreterName,
    this.method,
    this.mark,
    this.witnessName,
    this.evidence = const [],
    this.emergencyReason,
    required this.obtainedById,
    this.obtainedByName,
    this.obtainedAt,
    this.cosignedByName,
    this.cosignedAt,
    this.seq,
  });

  bool get isEmergency => outcome == ConsentOutcome.emergencyNoConsent;

  /// An override still waiting for its second doctor.
  bool get awaitsCosign => isEmergency && cosignedAt == null;

  /// The heading it is listed under: the form's title as shown, or the kind.
  String get heading => shownTitle ?? kind.label;

  /// Who decided, as a sentence fragment: "the patient", "Ahmad (father)".
  String get decidedBy {
    switch (decisionMaker) {
      case ConsentDecisionMaker.patient:
        return 'the patient';
      case ConsentDecisionMaker.none:
        return 'nobody';
      case ConsentDecisionMaker.guardian:
      case ConsentDecisionMaker.nextOfKin:
        final who = decisionMakerName ?? decisionMaker.label;
        return relationship == null ? who : '$who ($relationship)';
    }
  }

  /// The consent in a line, as the WHO sign-in reads it: "Given by Khaled
  /// (father) · Arabic · interpreter A. Hassan · on paper · CN-7K4QPR".
  String get summaryLine => [
    switch (outcome) {
      ConsentOutcome.given => 'Given by $decidedBy',
      ConsentOutcome.refused => 'Refused by $decidedBy',
      ConsentOutcome.withdrawn => 'Withdrawn by $decidedBy',
      ConsentOutcome.emergencyNoConsent =>
        cosignedAt == null
            ? 'Emergency override by ${obtainedByName ?? 'a doctor'}, not yet confirmed'
            : 'Emergency override by ${obtainedByName ?? 'a doctor'}, confirmed by ${cosignedByName ?? 'a second doctor'}',
    },
    if (language != null) consentLanguageName(language!),
    if (interpreterName != null) 'interpreter $interpreterName',
    if (method != null) method!.label.toLowerCase(),
    reference,
  ].join(' · ');

  factory ConsentRecord.fromMap(Map<String, dynamic> map, {String? docId}) {
    final shown = map['textShown'] is Map ? map['textShown'] as Map : const {};
    return ConsentRecord(
      id: docId ?? map['id']?.toString() ?? '',
      reference: map['reference']?.toString() ?? '',
      patientId: map['patientId']?.toString() ?? '',
      encounterId: map['encounterId']?.toString() ?? '',
      kind: ConsentKind.fromWire(map['kind']),
      templateId: map['templateId']?.toString(),
      templateVersion: (map['templateVersion'] as num?)?.toInt(),
      language: map['language']?.toString(),
      shownTitle: shown['title']?.toString(),
      shownBody: shown['body']?.toString(),
      shownRisks: _stringList(shown['risks']),
      risksDiscussed: _stringList(map['risksDiscussed']),
      otherRisks: map['otherRisks']?.toString(),
      procedureDescription: map['procedureDescription']?.toString() ?? '',
      actionIds: _stringList(map['actionIds']),
      coversSeries: map['coversSeries'] == true,
      outcome: ConsentOutcome.fromWire(map['outcome']),
      withdrawsId: map['withdrawsId']?.toString(),
      decisionMaker: ConsentDecisionMaker.fromWire(map['decisionMaker']),
      decisionMakerName: map['decisionMakerName']?.toString(),
      relationship: map['relationship']?.toString(),
      capacityNote: map['capacityNote']?.toString(),
      interpreterName: map['interpreterName']?.toString(),
      method: ConsentMethod.fromWire(map['method']),
      mark: ConsentMark.fromWire(map['mark']),
      witnessName: map['witnessName']?.toString(),
      evidence: [
        if (map['evidence'] is List)
          for (final e in map['evidence'] as List) ?ConsentEvidence.fromMap(e),
      ],
      emergencyReason: map['emergencyReason']?.toString(),
      obtainedById: map['obtainedBy']?.toString() ?? '',
      obtainedByName: map['obtainedByName']?.toString(),
      obtainedAt: _when(map['obtainedAt']),
      cosignedByName: map['cosignedByName']?.toString(),
      cosignedAt: _when(map['cosignedAt']),
      seq: (map['seq'] as num?)?.toInt(),
    );
  }

  /// Oldest first, as they were recorded: by [seq] where both have one,
  /// by when they were obtained otherwise.
  static int compare(ConsentRecord a, ConsentRecord b) {
    final sa = a.seq;
    final sb = b.seq;
    if (sa != null && sb != null) return sa.compareTo(sb);
    return (a.obtainedAt ?? DateTime(0)).compareTo(b.obtainedAt ?? DateTime(0));
  }

  /// The ids of the consents in [records] that a later withdrawal took
  /// back.
  static Set<String> withdrawnIds(Iterable<ConsentRecord> records) => {
    for (final r in records)
      if (r.withdrawsId != null) r.withdrawsId!,
  };
}

/// Where an order stands for consent (`consent_coverage`, 20261117100000).
enum ConsentCoverage {
  /// Nothing recorded for it.
  none,
  given,

  /// An emergency override: the operation may go ahead, and a second doctor
  /// confirms it afterwards.
  emergency,
  refused,
  withdrawn;

  /// Whether the operation or procedure may go ahead.
  bool get allows => this == given || this == emergency;
}

/// An order's consent: where it stands, and the consent that decides it.
class ConsentStanding {
  final ConsentCoverage coverage;
  final ConsentRecord? record;

  const ConsentStanding(this.coverage, [this.record]);

  static const none = ConsentStanding(ConsentCoverage.none);

  /// The consent kinds a series consent of which covers an order of
  /// [category] (`ActionCategory.name`): an operation is covered by a
  /// surgery or an amputation consent, a procedure by a procedure consent.
  /// A consent linked to the order covers it whatever its kind.
  static Set<ConsentKind> seriesKindsFor(String category) => switch (category) {
    'surgery' => const {ConsentKind.surgery, ConsentKind.amputation},
    'procedure' => const {ConsentKind.procedure},
    _ => const {},
  };

  /// As consent_coverage works it out: of the encounter's consents that
  /// are for this order - linked to it, or a series consent of its kind -
  /// the latest decides. A given consent later withdrawn is withdrawn.
  static ConsentStanding of({
    required String actionId,
    required String encounterId,
    required String category,
    required Iterable<ConsentRecord> consents,
  }) {
    final series = seriesKindsFor(category);
    final all = consents.where((c) => c.encounterId == encounterId).toList();
    final relevant = [
      for (final c in all)
        if (c.outcome != ConsentOutcome.withdrawn &&
            (c.actionIds.contains(actionId) ||
                (c.coversSeries &&
                    c.outcome == ConsentOutcome.given &&
                    series.contains(c.kind))))
          c,
    ];
    if (relevant.isEmpty) return none;
    relevant.sort((a, b) => ConsentRecord.compare(b, a));
    final latest = relevant.first;
    final withdrawn = ConsentRecord.withdrawnIds(all);
    final coverage = withdrawn.contains(latest.id)
        ? ConsentCoverage.withdrawn
        : switch (latest.outcome) {
            ConsentOutcome.given => ConsentCoverage.given,
            ConsentOutcome.refused => ConsentCoverage.refused,
            _ => ConsentCoverage.emergency,
          };
    return ConsentStanding(coverage, latest);
  }

  /// Whether moving an order of [category] from [from] to [to] waits for
  /// consent, as guard_consent_on_actions holds it: an operation at pre-op
  /// check-in and wheels-in (a stage taken back is not held), a procedure
  /// when it is marked done.
  static bool holds(String category, String? from, String to) {
    if (from == to) return false;
    final before = from ?? '';
    switch (category) {
      case 'surgery':
        return (to == 'preOpCheckedIn' || to == 'inProgress') &&
            !const {'inProgress', 'postOpRecovery', 'completed'}.contains(before);
      case 'procedure':
        return (to == 'performed' || to == 'completed') &&
            !const {'performed', 'completed'}.contains(before);
      default:
        return false;
    }
  }

  /// Why the order may not go ahead, in the server's words; null when it may.
  /// [category] is the order's (`ActionCategory.name`).
  String? refusalFor(String category) {
    final what = category == 'procedure' ? 'this procedure' : 'this operation';
    return switch (coverage) {
      ConsentCoverage.given || ConsentCoverage.emergency => null,
      ConsentCoverage.none =>
        'No consent is recorded for $what. Take consent, or record an '
            'emergency override.',
      ConsentCoverage.refused =>
        'The patient refused $what (${record?.reference}). If they have '
            'changed their mind, take consent again.',
      ConsentCoverage.withdrawn =>
        'Consent for $what was withdrawn (${record?.reference}). Ask again '
            'and record it.',
    };
  }
}

/// A consent as the clinician fills it in, before record_consent checks
/// and stamps it. [error] says, in the server's words, what it would
/// refuse, so the sheet can say so before anything is uploaded.
class ConsentDraft {
  final String reference;
  final String encounterId;
  final ConsentOutcome outcome;
  final String? templateId;
  final String? language;
  final String? withdrawsId;

  /// For an emergency override without a template.
  final ConsentKind? kind;
  final String procedureDescription;
  final List<String> actionIds;
  final List<String> risksDiscussed;
  final String? otherRisks;
  final ConsentDecisionMaker decisionMaker;
  final String? decisionMakerName;
  final String? relationship;
  final String? capacityNote;
  final String? interpreterName;
  final ConsentMethod? method;
  final ConsentMark? mark;
  final String? witnessName;
  final List<ConsentEvidence> evidence;
  final String? emergencyReason;

  const ConsentDraft({
    required this.reference,
    required this.encounterId,
    required this.outcome,
    this.templateId,
    this.language,
    this.withdrawsId,
    this.kind,
    this.procedureDescription = '',
    this.actionIds = const [],
    this.risksDiscussed = const [],
    this.otherRisks,
    required this.decisionMaker,
    this.decisionMakerName,
    this.relationship,
    this.capacityNote,
    this.interpreterName,
    this.method,
    this.mark,
    this.witnessName,
    this.evidence = const [],
    this.emergencyReason,
  });

  ConsentDraft withEvidence(List<ConsentEvidence> evidence) => ConsentDraft(
    reference: reference,
    encounterId: encounterId,
    outcome: outcome,
    templateId: templateId,
    language: language,
    withdrawsId: withdrawsId,
    kind: kind,
    procedureDescription: procedureDescription,
    actionIds: actionIds,
    risksDiscussed: risksDiscussed,
    otherRisks: otherRisks,
    decisionMaker: decisionMaker,
    decisionMakerName: decisionMakerName,
    relationship: relationship,
    capacityNote: capacityNote,
    interpreterName: interpreterName,
    method: method,
    mark: mark,
    witnessName: witnessName,
    evidence: evidence,
    emergencyReason: emergencyReason,
  );

  static bool _blank(String? s) => s == null || s.trim().isEmpty;

  /// The characters a reference is made of: no 0/O or 1/I to misread off a
  /// photograph.
  static const _referenceAlphabet = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';

  /// A new reference, `CN-` and six characters, printed on the paper form
  /// before the record exists.
  static String newReference([Random? random]) {
    final r = random ?? Random.secure();
    final code = List.generate(
      6,
      (_) => _referenceAlphabet[r.nextInt(_referenceAlphabet.length)],
    ).join();
    return 'CN-$code';
  }

  static final referencePattern = RegExp(r'^CN-[0-9A-Z]{6}$');

  /// What record_consent would refuse, checked with the evidence attached
  /// or, with [withEvidence] false, before anything is uploaded. Null when
  /// it would accept it.
  String? error({bool withEvidence = true}) {
    if (!referencePattern.hasMatch(reference)) {
      return 'The consent reference is not valid.';
    }
    final emergency = outcome == ConsentOutcome.emergencyNoConsent;
    final withdrawal = outcome == ConsentOutcome.withdrawn;
    if (withdrawal && _blank(withdrawsId)) {
      return 'Say which consent is being withdrawn.';
    }
    if (!withdrawal && !emergency && _blank(templateId)) {
      return 'Choose the consent form that was explained.';
    }
    if (!withdrawal && !emergency && _blank(language)) {
      return 'Choose the language it was explained in.';
    }
    if (emergency && _blank(templateId) && kind == null) {
      return 'Say what kind of consent this is.';
    }
    if (!withdrawal && _blank(procedureDescription)) {
      return 'Say what is consented to, e.g. "Right below-knee amputation".';
    }
    if (emergency) {
      if (decisionMaker != ConsentDecisionMaker.none) {
        return 'Nobody decides in an emergency override.';
      }
      if (_blank(emergencyReason)) {
        return 'Say why the operation could not wait for consent.';
      }
      return null;
    }
    if (decisionMaker == ConsentDecisionMaker.none) {
      return 'Say who made the decision: the patient, a guardian or the '
          'next of kin.';
    }
    if (decisionMaker.isProxy &&
        (_blank(decisionMakerName) ||
            _blank(relationship) ||
            _blank(capacityNote))) {
      return 'Name the person deciding, their relationship to the patient, '
          'and why the patient could not decide.';
    }
    final method = this.method;
    final mark = this.mark;
    if (method == null || mark == null) {
      return 'Say how the consent was signed.';
    }
    if (!mark.allowedOn(method)) {
      return 'A thumbprint is taken on the paper form.';
    }
    if ((mark.needsWitness || outcome == ConsentOutcome.refused) &&
        _blank(witnessName)) {
      return 'Name the witness.';
    }
    if (!withEvidence) return null;
    final roles = {for (final e in evidence) e.role};
    if (method == ConsentMethod.paper) {
      if (!roles.contains(ConsentEvidenceRole.page)) {
        return 'Photograph the signed form before saving.';
      }
    } else if (mark.witnessSigns) {
      if (!roles.contains(ConsentEvidenceRole.witness)) {
        return 'The witness signs on the screen.';
      }
    } else if (!roles.contains(ConsentEvidenceRole.decisionMaker)) {
      return 'The patient or the person deciding for them signs on the '
          'screen.';
    }
    return null;
  }

  static String? _trim(String? s) => _blank(s) ? null : s!.trim();

  /// record_consent's `p_consent`.
  Map<String, dynamic> toRpc() => {
    'reference': reference,
    'encounter_id': encounterId,
    'outcome': outcome.wire,
    'template_id': ?templateId,
    'language': ?language,
    'withdraws_id': ?withdrawsId,
    'kind': ?kind?.wire,
    'procedure_description': procedureDescription.trim(),
    'action_ids': actionIds,
    'risks_discussed': risksDiscussed,
    'other_risks': ?_trim(otherRisks),
    'decision_maker': decisionMaker.wire,
    'decision_maker_name': ?_trim(decisionMakerName),
    'relationship': ?_trim(relationship),
    'capacity_note': ?_trim(capacityNote),
    'interpreter_name': ?_trim(interpreterName),
    'method': ?method?.wire,
    'mark': ?mark?.wire,
    'witness_name': ?_trim(witnessName),
    'evidence': [for (final e in evidence) e.toWire()],
    'emergency_reason': ?_trim(emergencyReason),
  };
}
