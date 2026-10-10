import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/routes/app_links.dart';
import 'clinical_module_record.dart';
import 'clinical_service.dart' show ClinicalService, ServiceType;
import 'patient.dart';
import 'service_line.dart' show parseHexColor;

/// A documentation layer a chart can carry: a page of its own, and the order
/// sets, checkpoint forms and note types that come with it.
///
/// Which modules exist is a catalogue (`clinical_modules`, 20261125200000):
/// an administrator names them, says where they are used and who they are
/// for, switches them off, and adds new ones. Eight are built in - their page
/// is code, and they are the named constants below. Any other key is a
/// composed module, whose page is assembled from catalogue rows tagged with
/// it (see [ModulePage.composed]).
///
/// One instance per key, so two modules are the same object exactly when
/// their keys are equal. A key this build has never heard of is still a module: it may be a
/// row added since, or one a newer build wrote. It is kept, so saving a chart
/// or a line never loses it, and shown only once the catalogue describes it
/// ([ClinicalModuleDefinition.isOffered]).
@immutable
final class ClinicalModule {
  const ClinicalModule._(this.wire);

  /// The key, as `capabilities`, `modules` and `clinical_modules.key` hold
  /// it. Stable: a module's key never changes.
  final String wire;

  static const maternity = ClinicalModule._('maternity');
  static const stomaClosure = ClinicalModule._('stoma_closure');
  static const stumpRevision = ClinicalModule._('stump_revision');
  static const burns = ClinicalModule._('burns');
  static const pediatrics = ClinicalModule._('pediatrics');
  static const trauma = ClinicalModule._('trauma');
  static const physiotherapy = ClinicalModule._('physiotherapy');
  static const mhpss = ClinicalModule._('mhpss');
  static const orthopaedics = ClinicalModule._('orthopaedics');

  /// The modules whose page is code, in the order they were built.
  static const builtIns = <ClinicalModule>[
    maternity,
    stomaClosure,
    stumpRevision,
    burns,
    pediatrics,
    trauma,
    physiotherapy,
    mhpss,
    orthopaedics,
  ];

  static final Map<String, ClinicalModule> _interned = {
    for (final m in builtIns) m.wire: m,
  };

  /// The Dart names the built-ins had as an enum, which
  /// clinical_plan_templates.clinical_module held until 7eb9268.
  static const _dartNames = {
    'stomaclosure': 'stoma_closure',
    'stumprevision': 'stump_revision',
  };

  static final _keyPattern = RegExp(r'^[a-z][a-z0-9_]{1,39}$');

  /// Whether [key] is shaped like a module key (the database's own check).
  static bool isValidKey(String key) => _keyPattern.hasMatch(key);

  /// Chart addresses a new module's key may not take: a composed module's
  /// tab lives at /encounters/:id/<key>, beside these. The database refuses
  /// the same list (clinical_modules_key_not_a_route); the chart's own tab
  /// names are refused through [EncounterTab.fromSlug].
  static const reservedKeys = {
    'vital',
    'anthropometric',
    'plan',
    'order',
    'module',
    'new',
    'edit',
  };

  /// Why [key] cannot name a new module, or null when it can.
  static String? keyProblem(String key) {
    if (!isValidKey(key)) {
      return 'Lowercase letters, digits and _, starting with a letter '
          '(2-40 characters)';
    }
    if (reservedKeys.contains(key) || EncounterTab.fromSlug(key) != null) {
      return '"$key" is already a chart address';
    }
    return null;
  }

  /// The module [wire] names, or null when it is not a module key at all.
  static ClinicalModule? fromWire(String? wire) {
    if (wire == null) return null;
    var clean = wire.trim().toLowerCase();
    clean = _dartNames[clean] ?? clean;
    if (!isValidKey(clean)) return null;
    return _interned.putIfAbsent(clean, () => ClinicalModule._(clean));
  }

  /// Every module the catalogue or this build describes, in display order -
  /// switched-off ones included. What to offer on a chart is
  /// `values.where((m) => m.definition.isOffered)`.
  static List<ClinicalModule> get values => ClinicalModuleCatalog.modules;

  /// Parses a `text[]` column (or any list) into modules, keeping keys this
  /// build does not know, de-duplicating, and ordering them so two equal sets
  /// always compare the same: built-ins first in their own order, then the
  /// rest by key. Not by the catalogue's order, which an administrator can
  /// change under a value that has already been read.
  static List<ClinicalModule> parseList(dynamic raw) {
    if (raw is! List) return const [];
    final found = <ClinicalModule>{};
    for (final entry in raw) {
      final m = fromWire(entry?.toString());
      if (m != null) found.add(m);
    }
    return found.toList()..sort(_stableOrder);
  }

  static int _stableOrder(ClinicalModule a, ClinicalModule b) {
    final ia = builtIns.indexOf(a);
    final ib = builtIns.indexOf(b);
    if (ia >= 0 || ib >= 0) {
      if (ia < 0) return 1;
      if (ib < 0) return -1;
      return ia.compareTo(ib);
    }
    return a.wire.compareTo(b.wire);
  }

  /// The same, but preserving the difference between "no override" (null) and
  /// "an override that happens to be empty" ([]) — which is what lets a chart
  /// drop every module its service line brings.
  static List<ClinicalModule>? parseNullableList(dynamic raw) =>
      raw == null ? null : parseList(raw);

  static List<String> toWire(Iterable<ClinicalModule> modules) =>
      modules.map((m) => m.wire).toList();

  ClinicalModuleDefinition get definition =>
      ClinicalModuleCatalog.definitionOf(this);

  /// Whether this module is valid for [serviceType].
  bool supportsService(ServiceType serviceType) =>
      definition.supportsService(serviceType);

  bool get isBuiltIn => builtIns.contains(this);

  // No == or hashCode: there is one instance per key (the constants above,
  // and [fromWire] interning the rest; the constructor is private), so
  // identity is equality - and const maps and sets may still hold modules.

  @override
  String toString() => 'ClinicalModule($wire)';
}

/// The page a module shows on a chart. The built-in ones are code; a
/// composed page is the same code for every module, filled from the
/// catalogue rows tagged with the module.
enum ModulePage {
  maternity(EncounterTab.maternity),
  stoma(EncounterTab.stoma),
  stump(EncounterTab.stump),
  burns(EncounterTab.burns),
  trauma(EncounterTab.trauma),
  pediatrics(EncounterTab.pediatrics),
  physiotherapy(EncounterTab.physiotherapy),
  mhpss(EncounterTab.mhpss),
  orthopaedics(EncounterTab.orthopaedics),
  composed(null);

  const ModulePage(this.tab);

  /// The chart's own tab for a built-in page. A composed page has none: its
  /// tab is addressed by the module's key.
  final EncounterTab? tab;
}

/// The longitudinal, patient-scoped record a module is a lens onto. A module
/// with no pathway documents only the visit in front of you.
enum ClinicalPathwayKind { pregnancy, stoma, stump, physiotherapy, mhpss, fracture }

/// Why a module is on a chart, as `encounters.module_sources` holds it
/// (20261205200000). The database keeps it consistent with the chart's
/// modules, so an older build that writes the modules alone cannot leave
/// one without a reason.
enum ModuleSource {
  /// The service line's default when the chart was opened.
  line,

  /// The patient's own record: a pregnancy on file.
  record,

  /// A suggestion the clinician accepted.
  suggested,

  /// Added by hand.
  manual,

  /// Added by the visit's presenting complaint when it was registered
  /// (20261231200000).
  complaint,

  /// Taken off by a clinician. Not offered again on this chart, and not put
  /// back by the line or the record.
  removed;

  String get wire => name;

  static ModuleSource? fromWire(Object? raw) {
    for (final s in values) {
      if (s.wire == raw) return s;
    }
    return null;
  }

  /// Keyed by module wire value, so a module this build does not know keeps
  /// its reason through a save.
  static Map<String, ModuleSource> parseMap(dynamic raw) {
    if (raw is! Map) return const {};
    return {
      for (final e in raw.entries)
        if (fromWire(e.value) case final source?) e.key.toString(): source,
    };
  }

  static Map<String, String> toWireMap(Map<String, ModuleSource> sources) =>
      {for (final e in sources.entries) e.key: e.value.wire};
}

/// The facts a suggestion may consult. Deliberately plain booleans rather
/// than the models they came from: it keeps this file free of service lines
/// and pathways, and keeps the predicates pure and trivially testable.
class ModuleSuggestionContext {
  /// Whether some active service line that carries this module is a sensible
  /// fit for the patient — the line's own gender and age window, evaluated by
  /// the caller. This is what keeps "a child under five" configuration rather
  /// than a constant in code.
  final bool lineWindowFits;

  final bool hasCurrentPregnancy;
  final bool hasOpenStomaPathway;
  final bool hasOpenStumpPathway;
  final bool hasOpenPhysioEpisode;
  final bool hasOpenMhpssEpisode;
  final bool hasOpenFracture;

  /// Injuries on the body map of this visit, or of the ER visit it was
  /// admitted from.
  final bool hasRecordedInjuries;

  const ModuleSuggestionContext({
    this.lineWindowFits = false,
    this.hasCurrentPregnancy = false,
    this.hasOpenStomaPathway = false,
    this.hasOpenStumpPathway = false,
    this.hasOpenPhysioEpisode = false,
    this.hasOpenMhpssEpisode = false,
    this.hasOpenFracture = false,
    this.hasRecordedInjuries = false,
  });
}

/// What one module adds to a chart: its catalogue row laid over what the
/// code knows about it.
@immutable
class ClinicalModuleDefinition {
  final ClinicalModule module;
  final String displayName;

  /// One line, shown under the name in the `+ Module` menu.
  final String description;

  final IconData icon;

  /// The icon's catalogue name, for an editor to show as picked.
  final String iconKey;
  final Color accent;

  /// The page the module shows.
  final ModulePage page;

  /// The pathway this module binds today's visit to, or null when it has no
  /// longitudinal record behind it.
  final ClinicalPathwayKind? pathway;

  /// The care services (ER, OPD, Inpatient Admission) where this module is
  /// used.
  final Set<ServiceType> supportedServices;

  /// The genders this module may ever be attached for; empty means anyone.
  /// A hard gate, not advice: maternity records on a man's chart are a data
  /// error. Age is not here: a window is the service line's to set, and only
  /// ever advisory.
  final Set<Gender> genders;

  /// Switched on at this facility. A switched-off module stays on the charts
  /// and lines that name it, hidden, and comes back if switched on again.
  final bool isActive;

  /// Whether anything describes this module: a catalogue row, or the code
  /// for a built-in. A key known to neither is kept but never shown.
  final bool isKnown;

  final int sortOrder;

  /// A composed module that follows its patients between visits, on a
  /// register of its own (module_episodes, 20261208200000). A built-in
  /// module has its pathway instead.
  final bool keepsRegister;

  /// The register's phases, in order; empty when it has none.
  final List<String> registerPhases;

  /// Who usually coordinates the register, or null.
  final String? registerCoordinatorId;

  /// Whether to offer this module unprompted. Advisory only, and never asked
  /// once the chart has made an explicit choice of its own.
  final bool Function(Patient patient, ModuleSuggestionContext context)
      suggestsFor;

  const ClinicalModuleDefinition({
    required this.module,
    required this.displayName,
    required this.description,
    required this.icon,
    required this.iconKey,
    required this.accent,
    required this.page,
    this.pathway,
    required this.supportedServices,
    this.genders = const {},
    this.isActive = true,
    this.isKnown = true,
    this.sortOrder = 0,
    this.keepsRegister = false,
    this.registerPhases = const [],
    this.registerCoordinatorId,
    required this.suggestsFor,
  });

  /// Whether this module may be shown, offered or attached at all.
  bool get isOffered => isKnown && isActive;

  bool get isComposed => page == ModulePage.composed;

  /// A built-in page's own chart tab; null for a composed page, whose tab is
  /// [tabSlug].
  EncounterTab? get tab => page.tab;

  /// The chart tab's address: `/encounters/:id/<tabSlug>`.
  String get tabSlug => tab?.slug ?? module.wire;

  /// Whether this module may ever be attached to [patient].
  ///
  /// A patient recorded as other is never kept out: that is where the
  /// recorded sex does not settle the anatomy (20261207200000).
  bool availableFor(Patient patient) =>
      genders.isEmpty ||
      genders.contains(patient.gender) ||
      patient.gender == Gender.other;

  /// Whether a clinician may still put this module on [patient]'s chart,
  /// with a reason, although it is not usually for them.
  ///
  /// Not Maternity, or any module whose records hang on a pregnancy: one
  /// cannot be recorded for a patient recorded as male, so the recorded sex
  /// is corrected first.
  bool allowsReasonFor(Patient patient) =>
      !availableFor(patient) && pathway != ClinicalPathwayKind.pregnancy;

  /// Who the module may be attached for, e.g. 'Female only' or 'All patients'.
  String get eligibilitySummary => genders.isEmpty
      ? 'All patients'
      : '${Gender.values.where(genders.contains).map((g) => g.displayName).join(' / ')} only';

  /// Whether this module is used on [serviceType].
  bool supportsService(ServiceType serviceType) =>
      supportedServices.contains(serviceType);

  /// Where this module is used, e.g. 'ER • Inpatient'.
  String get serviceScopeSummary {
    if (supportedServices.length == ServiceType.values.length) {
      return 'All Services';
    }
    return [
      for (final s in [ServiceType.er, ServiceType.opd, ServiceType.admission])
        if (supportedServices.contains(s))
          switch (s) {
            ServiceType.er => 'ER',
            ServiceType.opd => 'OPD',
            ServiceType.admission => 'Inpatient',
          },
    ].join(' • ');
  }

  static ClinicalModuleDefinition of(ClinicalModule module) =>
      module.definition;

  /// Every module the catalogue or this build describes, in display order.
  static List<ClinicalModuleDefinition> get all =>
      ClinicalModule.values.map(of).toList();

  /// Modules on offer for [serviceType], in display order.
  static List<ClinicalModuleDefinition> forService(ServiceType serviceType) =>
      all.where((d) => d.isOffered && d.supportsService(serviceType)).toList();

  /// The built-in module whose page [tab] is, or null for one of the
  /// chart's own tabs.
  static ClinicalModule? moduleOfTab(EncounterTab tab) {
    for (final m in ClinicalModule.builtIns) {
      if (m.definition.tab == tab) return m;
    }
    return null;
  }

  /// The module a chart tab address names: a built-in page's tab, or a
  /// composed module's key. Null for the chart's own tabs and for anything
  /// that is not a module key.
  static ClinicalModule? moduleOfSlug(String? slug) {
    if (slug == null) return null;
    final tab = EncounterTab.fromSlug(slug);
    if (tab != null) return moduleOfTab(tab);
    final m = ClinicalModule.fromWire(slug);
    // A built-in's tab is its EncounterTab slug, never its key; and the
    // chart's other addresses (vital, plan, ...) are not modules.
    if (m == null || m.isBuiltIn || ClinicalModule.keyProblem(m.wire) != null) {
      return null;
    }
    return m;
  }
}

/// The catalogue the definitions are read from. Loaded by PatientController
/// from `clinical_modules` as it streams; until then (or against a database
/// without the table) the built-ins describe themselves from code.
///
/// Static because a definition is read from models with no controller at
/// hand. Whoever reads definitions in a reactive builder should also read
/// PatientController.clinicalModules, which changes when this does.
abstract final class ClinicalModuleCatalog {
  static Map<String, ClinicalModuleRecord> _records = const {};
  static final Map<ClinicalModule, ClinicalModuleDefinition> _cache = {};
  static List<ClinicalModule>? _ordered;
  static bool _loaded = false;

  /// Whether the catalogue has arrived. Until it has, a key nobody
  /// describes may yet be described, so it is not ruled out.
  static bool get isLoaded => _loaded;

  /// Replaces the catalogue with [records].
  static void load(Iterable<ClinicalModuleRecord> records) {
    _loaded = true;
    final next = <String, ClinicalModuleRecord>{};
    for (final r in records) {
      final m = ClinicalModule.fromWire(r.key);
      if (m != null) next[m.wire] = r;
    }
    _records = next;
    _cache.clear();
    _ordered = null;
  }

  /// Back to describing only the built-ins, from code, as before the
  /// catalogue arrives. For tests.
  static void reset() {
    load(const []);
    _loaded = false;
  }

  /// The row behind [module], or null when there is none.
  static ClinicalModuleRecord? recordOf(ClinicalModule module) =>
      _records[module.wire];

  /// The built-ins and every catalogued module, in display order.
  static List<ClinicalModule> get modules {
    return _ordered ??= () {
      final all = <ClinicalModule>{
        ...ClinicalModule.builtIns,
        for (final key in _records.keys) ClinicalModule.fromWire(key)!,
      }.toList();
      all.sort((a, b) {
        final da = definitionOf(a);
        final db = definitionOf(b);
        final byOrder = da.sortOrder.compareTo(db.sortOrder);
        return byOrder != 0
            ? byOrder
            : da.displayName.toLowerCase().compareTo(db.displayName.toLowerCase());
      });
      return List<ClinicalModule>.unmodifiable(all);
    }();
  }

  static ClinicalModuleDefinition definitionOf(ClinicalModule module) =>
      _cache.putIfAbsent(module, () => _build(module));

  static ClinicalModuleDefinition _build(ClinicalModule module) {
    final spec = _builtIns[module];
    final row = _records[module.wire];

    // Nothing describes it, or the row says built-in and this build has no
    // page for it (a newer build's module): keep it, show nothing.
    if (spec == null && (row == null || row.isBuiltIn)) {
      return ClinicalModuleDefinition(
        module: module,
        displayName: row?.name ?? _titleCase(module.wire),
        description: row?.description ?? '',
        icon: ClinicalModuleIcons.fallback,
        iconKey: ClinicalModuleIcons.fallbackKey,
        accent: _unknownAccent,
        page: ModulePage.composed,
        supportedServices: const {},
        isActive: false,
        isKnown: false,
        sortOrder: 1 << 20,
        suggestsFor: _never,
      );
    }

    final iconKey =
        row?.icon ?? spec?.iconKey ?? ClinicalModuleIcons.fallbackKey;
    final name = row?.name.trim() ?? '';
    return ClinicalModuleDefinition(
      module: module,
      displayName:
          name.isNotEmpty ? name : (spec?.name ?? _titleCase(module.wire)),
      description: row?.description ?? spec?.description ?? '',
      icon: ClinicalModuleIcons.of(iconKey),
      iconKey: iconKey,
      accent: parseHexColor(row?.color) ?? spec?.accent ?? _composedAccent,
      page: spec?.page ?? ModulePage.composed,
      pathway: spec?.pathway,
      supportedServices: row?.services ?? spec!.services,
      genders: _genders(spec?.genderFloor ?? const {}, row?.genders),
      isActive: row?.isActive ?? true,
      sortOrder: row?.sortOrder ??
          (ClinicalModule.builtIns.indexOf(module) + 1) * 10,
      keepsRegister: spec == null && (row?.keepsRegister ?? false),
      registerPhases: spec == null ? (row?.registerPhases ?? const []) : const [],
      registerCoordinatorId: spec == null ? row?.registerCoordinatorId : null,
      suggestsFor: spec?.suggestsFor ?? _never,
    );
  }

  /// A row may narrow a built-in's floor (Maternity's women) but never widen
  /// it; the database holds the same line.
  static Set<Gender> _genders(Set<Gender> floor, Set<Gender>? row) {
    if (row == null || row.isEmpty) return floor;
    if (floor.isEmpty) return row;
    final narrowed = row.intersection(floor);
    return narrowed.isEmpty ? floor : narrowed;
  }

  static String _titleCase(String key) => key
      .split('_')
      .where((w) => w.isNotEmpty)
      .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
      .join(' ');

  static const _composedAccent = Color(0xFF0D9488);
  static const _unknownAccent = Color(0xFF64748B);
}

/// The icons a module may wear, by the name `clinical_modules.icon` stores.
/// A short list on purpose: an editor shows them all as a picker.
abstract final class ClinicalModuleIcons {
  static const fallbackKey = 'blocks';
  static const fallback = LucideIcons.blocks;

  static const Map<String, IconData> all = {
    'blocks': LucideIcons.blocks,
    'baby': LucideIcons.baby,
    'circle_dot': LucideIcons.circleDot,
    'person_standing': LucideIcons.personStanding,
    'flame': LucideIcons.flame,
    'toy_brick': LucideIcons.toyBrick,
    'siren': LucideIcons.siren,
    'activity': LucideIcons.activity,
    'heart_handshake': LucideIcons.heartHandshake,
    'bandage': LucideIcons.bandage,
    'bone': LucideIcons.bone,
    'stethoscope': LucideIcons.stethoscope,
    'heart_pulse': LucideIcons.heartPulse,
    'brain': LucideIcons.brain,
    'eye': LucideIcons.eye,
    'ear': LucideIcons.ear,
    'pill': LucideIcons.pill,
    'syringe': LucideIcons.syringe,
    'droplet': LucideIcons.droplet,
    'apple': LucideIcons.apple,
    'scale': LucideIcons.scale,
    'microscope': LucideIcons.microscope,
    'shield_plus': LucideIcons.shieldPlus,
    'accessibility': LucideIcons.accessibility,
    'venus': LucideIcons.venus,
    'users': LucideIcons.users,
    'thermometer': LucideIcons.thermometer,
    'wind': LucideIcons.wind,
    'footprints': LucideIcons.footprints,
    'hand': LucideIcons.hand,
    'clipboard_list': LucideIcons.clipboardList,
  };

  static IconData of(String? key) => all[key] ?? fallback;
}

/// What the code knows about a built-in module: its page and pathway, the
/// floor under its genders, how it suggests itself, and the defaults its
/// catalogue row was seeded with.
class _BuiltInSpec {
  final String name;
  final String description;
  final String iconKey;
  final Color accent;
  final ModulePage page;
  final ClinicalPathwayKind? pathway;
  final Set<ServiceType> services;
  final Set<Gender> genderFloor;
  final bool Function(Patient patient, ModuleSuggestionContext context)
      suggestsFor;

  const _BuiltInSpec({
    required this.name,
    required this.description,
    required this.iconKey,
    required this.accent,
    required this.page,
    this.pathway,
    required this.services,
    this.genderFloor = const {},
    required this.suggestsFor,
  });
}

/// The chart a link to [module]'s record should open for [patientId]: their
/// latest visit still under way of a kind the module is used in. A booked
/// visit has not started and a cancelled one never will, so neither counts;
/// nor does an ER visit for a module the ER does not use, which would only
/// open on a tab the chart cannot show.
///
/// Null when there is no such visit: between visits the patient's profile is
/// the place to go.
ClinicalService? chartForModule(
  Iterable<ClinicalService> encounters,
  String patientId,
  ClinicalModule module,
) {
  ClinicalService? best;
  for (final e in encounters) {
    if (e.patientId != patientId || !e.isOpen) continue;
    if (e.isAdmissionScheduled == true) continue;
    if (!module.supportsService(e.type)) continue;
    if (best == null || e.timestamp.isAfter(best.timestamp)) best = e;
  }
  return best;
}

// ---------------------------------------------------------------------------
// Predicates
//
// Top-level functions rather than closures so the specs below can stay a
// const map, and so each rule can be named and read on its own.
// ---------------------------------------------------------------------------

bool _never(Patient patient, ModuleSuggestionContext context) => false;

/// A pregnancy already on file, or a service line that would take her: the
/// window lives in the line's row, so a Maternity line configured 12-55 makes
/// the offer without any age appearing in code.
bool _suggestsMaternity(Patient patient, ModuleSuggestionContext context) =>
    context.hasCurrentPregnancy || context.lineWindowFits;

/// An open stoma is a fact, not a guess — but it is still only an offer. A
/// patient admitted with malaria who happens to carry a stoma should not have
/// a stoma tab appear on that chart uninvited.
bool _suggestsStoma(Patient patient, ModuleSuggestionContext context) =>
    context.hasOpenStomaPathway;

bool _suggestsStump(Patient patient, ModuleSuggestionContext context) =>
    context.hasOpenStumpPathway;

/// A course already running, a residual limb on its way to a prosthesis, or
/// a fracture being treated.
///
/// The stump and fracture clauses are the useful half: StumpStatus ends in
/// prostheticFitting and rehabilitated, and a fracture ends in getting the
/// patient weight-bearing again - this discipline's work either way, so
/// either is a standing reason to offer the module. Orthopaedics no longer
/// brings it to every chart (20261206200000); this is how it reaches the
/// ones that need it. Still only an offer - a patient admitted with malaria
/// who happens to have an old amputation should not have a physiotherapy tab
/// appear on that chart uninvited.
bool _suggestsPhysiotherapy(Patient patient, ModuleSuggestionContext context) =>
    context.hasOpenPhysioEpisode ||
    context.hasOpenStumpPathway ||
    context.hasOpenFracture;

/// Injuries on the body map of this visit or the ER visit it came from.
/// General Surgery no longer
/// brings Trauma to every chart (20261206200000): a hernia repair does not
/// need an injury score, and the patient who arrived wounded has their
/// injuries mapped in the ER before they reach a ward.
bool _suggestsTrauma(Patient patient, ModuleSuggestionContext context) =>
    context.hasRecordedInjuries;

/// A course already running, and nothing else.
///
/// Deliberately narrower than physiotherapy's, which reads an open stump as a
/// standing reason to offer itself. There is no equivalent clinical fact here
/// that should make the app raise the subject on its own: a chart sprouting
/// an MHPSS tab because somebody's diagnosis looked distressing would be the
/// app deciding, in front of whoever is holding the tablet, that this patient
/// needs a counsellor.
bool _suggestsMhpss(Patient patient, ModuleSuggestionContext context) =>
    context.hasOpenMhpssEpisode;

/// A fracture still being treated. Only an offer, like the stoma: a patient
/// with a healing wrist admitted for something else need not have the tab.
bool _suggestsOrthopaedics(Patient patient, ModuleSuggestionContext context) =>
    context.hasOpenFracture;

// The defaults here are what 20261125200000 seeded; the row wins once it
// has loaded. Where each is used was a clinical call when it was built:
// stoma, stump and physiotherapy are not ER work (a course of rehabilitation
// does not start in a resus bay); burns and trauma are not outpatient work;
// MHPSS is all three - acute distress, a death told to a family, the survivor
// of sexual violence who arrives at night.
const Map<ClinicalModule, _BuiltInSpec> _builtIns = {
  ClinicalModule.maternity: _BuiltInSpec(
    name: 'Maternity',
    description: 'Pregnancy, partograph, delivery and the newborn',
    iconKey: 'baby',
    accent: Color(0xFFDB2777),
    page: ModulePage.maternity,
    pathway: ClinicalPathwayKind.pregnancy,
    services: {ServiceType.er, ServiceType.opd, ServiceType.admission},
    genderFloor: {Gender.female},
    suggestsFor: _suggestsMaternity,
  ),
  ClinicalModule.stomaClosure: _BuiltInSpec(
    name: 'Stoma Closure',
    description: 'A diverting stoma, its contrast study and its takedown',
    iconKey: 'circle_dot',
    accent: Color(0xFF0891B2),
    page: ModulePage.stoma,
    pathway: ClinicalPathwayKind.stoma,
    services: {ServiceType.opd, ServiceType.admission},
    suggestsFor: _suggestsStoma,
  ),
  ClinicalModule.stumpRevision: _BuiltInSpec(
    name: 'Stump Revision',
    description: 'A residual limb, its revision and prosthetic fitting',
    iconKey: 'person_standing',
    accent: Color(0xFF7C3AED),
    page: ModulePage.stump,
    pathway: ClinicalPathwayKind.stump,
    services: {ServiceType.opd, ServiceType.admission},
    suggestsFor: _suggestsStump,
  ),
  ClinicalModule.burns: _BuiltInSpec(
    name: 'Burns',
    description: 'Burn surface area and fluid resuscitation',
    iconKey: 'flame',
    accent: Color(0xFFEA580C),
    page: ModulePage.burns,
    services: {ServiceType.er, ServiceType.admission},
    suggestsFor: _never,
  ),
  ClinicalModule.pediatrics: _BuiltInSpec(
    name: 'Paediatrics',
    description: 'Growth, feeding and nutritional status',
    iconKey: 'toy_brick',
    accent: Color(0xFF0284C7),
    page: ModulePage.pediatrics,
    services: {ServiceType.er, ServiceType.opd, ServiceType.admission},
    suggestsFor: _never,
  ),
  ClinicalModule.trauma: _BuiltInSpec(
    name: 'Trauma',
    description: 'Injury pattern, scoring and damage control',
    iconKey: 'siren',
    accent: Color(0xFFDC2626),
    page: ModulePage.trauma,
    services: {ServiceType.er, ServiceType.admission},
    suggestsFor: _suggestsTrauma,
  ),
  ClinicalModule.physiotherapy: _BuiltInSpec(
    name: 'Physiotherapy',
    description: 'Function, goals and the road back to walking',
    iconKey: 'activity',
    accent: Color(0xFF059669),
    page: ModulePage.physiotherapy,
    pathway: ClinicalPathwayKind.physiotherapy,
    services: {ServiceType.opd, ServiceType.admission},
    suggestsFor: _suggestsPhysiotherapy,
  ),
  ClinicalModule.mhpss: _BuiltInSpec(
    name: 'MHPSS',
    description: 'Psychosocial support, risk and safety planning',
    iconKey: 'heart_handshake',
    accent: Color(0xFF6366F1),
    page: ModulePage.mhpss,
    pathway: ClinicalPathwayKind.mhpss,
    services: {ServiceType.er, ServiceType.opd, ServiceType.admission},
    suggestsFor: _suggestsMhpss,
  ),
  // All three services: a backslab goes on in the ER, a fixator is nursed
  // on the ward, and the clinic advances the weight bearing.
  ClinicalModule.orthopaedics: _BuiltInSpec(
    name: 'Orthopaedics',
    description:
        'Fractures, their fixation, pin-site care and neurovascular checks',
    iconKey: 'bone',
    accent: Color(0xFF2563EB),
    page: ModulePage.orthopaedics,
    pathway: ClinicalPathwayKind.fracture,
    services: {ServiceType.er, ServiceType.opd, ServiceType.admission},
    suggestsFor: _suggestsOrthopaedics,
  ),
};
