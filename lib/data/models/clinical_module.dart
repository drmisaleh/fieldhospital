import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../app/routes/app_links.dart';
import 'clinical_service.dart' show ClinicalService, ServiceType;
import 'patient.dart';

/// A documentation layer a chart can carry: the specialised tab, order sets
/// and flowsheet sections a module adds on top of the base encounter.
///
/// A module's *capability* is code — somebody has to write the tab — but
/// which service line carries it is a row in `service_lines.capabilities`,
/// and which chart carries it is a row in `encounters.modules`. So this enum
/// grows only when a new specialty is actually built, and no line is ever
/// named in code (see the same rule in `service_line.dart`).
///
/// Unknown wire strings are dropped rather than thrown: a newer build in the
/// field may write a module this one has not been told about, and the older
/// build must keep opening those charts.
enum ClinicalModule {
  maternity('maternity'),
  stomaClosure('stoma_closure'),
  stumpRevision('stump_revision'),
  burns('burns'),
  pediatrics('pediatrics'),
  trauma('trauma'),
  physiotherapy('physiotherapy'),
  mhpss('mhpss');

  const ClinicalModule(this.wire);

  /// The value stored in `capabilities` / `modules`. Stable: renaming one
  /// orphans every row that holds it.
  final String wire;

  /// The module named by [wire], or null when this build knows none.
  static ClinicalModule? fromWire(String? wire) {
    if (wire == null) return null;
    final clean = wire.trim().toLowerCase();
    for (final m in values) {
      if (m.wire == clean || m.name.toLowerCase() == clean) return m;
    }
    return null;
  }

  /// Parses a `text[]` column (or any list) into modules, dropping anything
  /// unknown, de-duplicating, and returning them in enum order so two equal
  /// sets always compare and render the same way.
  static List<ClinicalModule> parseList(dynamic raw) {
    if (raw is! List) return const [];
    final found = <ClinicalModule>{};
    for (final entry in raw) {
      final m = fromWire(entry?.toString());
      if (m != null) found.add(m);
    }
    return values.where(found.contains).toList();
  }

  /// The same, but preserving the difference between "no override" (null) and
  /// "an override that happens to be empty" ([]) — which is what lets a chart
  /// drop every module its service line brings.
  static List<ClinicalModule>? parseNullableList(dynamic raw) =>
      raw == null ? null : parseList(raw);

  static List<String> toWire(Iterable<ClinicalModule> modules) =>
      modules.map((m) => m.wire).toList();

  ClinicalModuleDefinition get definition => ClinicalModuleDefinition.of(this);

  /// Whether this module is valid for [serviceType].
  bool supportsService(ServiceType serviceType) =>
      definition.supportsService(serviceType);
}

/// The longitudinal, patient-scoped record a module is a lens onto. A module
/// with no pathway documents only the visit in front of you.
enum ClinicalPathwayKind { pregnancy, stoma, stump, physiotherapy, mhpss }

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

  const ModuleSuggestionContext({
    this.lineWindowFits = false,
    this.hasCurrentPregnancy = false,
    this.hasOpenStomaPathway = false,
    this.hasOpenStumpPathway = false,
    this.hasOpenPhysioEpisode = false,
    this.hasOpenMhpssEpisode = false,
  });
}

/// What one module adds to a chart.
@immutable
class ClinicalModuleDefinition {
  final ClinicalModule module;
  final String displayName;

  /// One line, shown under the name in the `+ Module` menu.
  final String description;

  final IconData icon;
  final Color accent;

  /// The chart tab this module injects, or null when none is written yet. A
  /// tab-less module still contributes order sets and flowsheet sections, and
  /// still shows its chip — it just has no page of its own.
  final EncounterTab? tab;

  /// The pathway this module binds today's visit to, or null when it has no
  /// longitudinal record behind it.
  final ClinicalPathwayKind? pathway;

  /// The care services (ER, OPD, Inpatient Admission) where this module is
  /// clinically appropriate.
  final Set<ServiceType> supportedServices;

  /// The genders this module may ever be attached for; empty means anyone.
  /// A hard gate, not advice: maternity records on a man's chart are a data
  /// error. A value rather than a predicate so it can be shown as well as
  /// enforced (see [eligibilitySummary]). Age is not here: a window is the
  /// service line's to set, and only ever advisory.
  final Set<Gender> genders;

  /// Whether to offer this module unprompted. Advisory only, and never asked
  /// once the chart has made an explicit choice of its own.
  final bool Function(Patient patient, ModuleSuggestionContext context)
      suggestsFor;

  const ClinicalModuleDefinition({
    required this.module,
    required this.displayName,
    required this.description,
    required this.icon,
    required this.accent,
    this.tab,
    this.pathway,
    this.supportedServices = const {
      ServiceType.er,
      ServiceType.opd,
      ServiceType.admission,
    },
    this.genders = const {},
    required this.suggestsFor,
  });

  /// Whether this module may ever be attached to [patient].
  bool availableFor(Patient patient) =>
      genders.isEmpty || genders.contains(patient.gender);

  /// Who the module may be attached for, e.g. 'Female only' or 'All patients'.
  String get eligibilitySummary => genders.isEmpty
      ? 'All patients'
      : '${genders.map((g) => g.displayName).join(' / ')} only';

  /// Whether this module is clinically valid for [serviceType].
  bool supportsService(ServiceType serviceType) =>
      supportedServices.contains(serviceType);

  /// Human-readable summary of where this module operates (e.g. 'ER • Inpatient').
  String get serviceScopeSummary {
    if (supportedServices.length == ServiceType.values.length) {
      return 'All Services';
    }
    return supportedServices.map((s) {
      switch (s) {
        case ServiceType.er:
          return 'ER';
        case ServiceType.opd:
          return 'OPD';
        case ServiceType.admission:
          return 'Inpatient';
      }
    }).join(' • ');
  }

  static ClinicalModuleDefinition of(ClinicalModule module) =>
      _registry[module]!;

  /// Every module, in enum order.
  static List<ClinicalModuleDefinition> get all =>
      ClinicalModule.values.map(of).toList();

  /// Modules valid for [serviceType], in enum order.
  static List<ClinicalModuleDefinition> forService(ServiceType serviceType) =>
      all.where((d) => d.supportsService(serviceType)).toList();

  /// The module whose page [tab] is, or null for one of the chart's own tabs.
  static ClinicalModule? moduleOfTab(EncounterTab tab) {
    for (final d in all) {
      if (d.tab == tab) return d.module;
    }
    return null;
  }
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
// Top-level functions rather than closures so the registry below can stay a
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

/// A course already running, or a residual limb on its way to a prosthesis.
///
/// The stump clause is the useful half: StumpStatus ends in prostheticFitting
/// and rehabilitated, which are this discipline's work, so an open limb is a
/// standing reason to offer the module. Still only an offer — a patient
/// admitted with malaria who happens to have an old amputation should not
/// have a physiotherapy tab appear on that chart uninvited.
bool _suggestsPhysiotherapy(Patient patient, ModuleSuggestionContext context) =>
    context.hasOpenPhysioEpisode || context.hasOpenStumpPathway;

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

const Map<ClinicalModule, ClinicalModuleDefinition> _registry = {
  ClinicalModule.maternity: ClinicalModuleDefinition(
    module: ClinicalModule.maternity,
    displayName: 'Maternity',
    description: 'Pregnancy, partograph, delivery and the newborn',
    icon: LucideIcons.baby,
    accent: Color(0xFFDB2777),
    tab: EncounterTab.maternity,
    pathway: ClinicalPathwayKind.pregnancy,
    supportedServices: {
      ServiceType.er,
      ServiceType.opd,
      ServiceType.admission,
    },
    genders: {Gender.female},
    suggestsFor: _suggestsMaternity,
  ),
  ClinicalModule.stomaClosure: ClinicalModuleDefinition(
    module: ClinicalModule.stomaClosure,
    displayName: 'Stoma Closure',
    description: 'A diverting stoma, its contrast study and its takedown',
    icon: LucideIcons.circleDot,
    accent: Color(0xFF0891B2),
    tab: EncounterTab.stoma,
    pathway: ClinicalPathwayKind.stoma,
    supportedServices: {
      ServiceType.opd,
      ServiceType.admission,
    },
    suggestsFor: _suggestsStoma,
  ),
  ClinicalModule.stumpRevision: ClinicalModuleDefinition(
    module: ClinicalModule.stumpRevision,
    displayName: 'Stump Revision',
    description: 'A residual limb, its revision and prosthetic fitting',
    icon: LucideIcons.personStanding,
    accent: Color(0xFF7C3AED),
    tab: EncounterTab.stump,
    pathway: ClinicalPathwayKind.stump,
    supportedServices: {
      ServiceType.opd,
      ServiceType.admission,
    },
    suggestsFor: _suggestsStump,
  ),
  ClinicalModule.burns: ClinicalModuleDefinition(
    module: ClinicalModule.burns,
    displayName: 'Burns',
    description: 'Burn surface area and fluid resuscitation',
    icon: LucideIcons.flame,
    accent: Color(0xFFEA580C),
    tab: EncounterTab.burns,
    supportedServices: {
      ServiceType.er,
      ServiceType.admission,
    },
    suggestsFor: _never,
  ),
  // Declared, attachable and configurable on a service line, but with no tab
  // of their own yet. They suggest nothing until they have something to show:
  // an offer that leads to an empty page is worse than no offer.
  ClinicalModule.pediatrics: ClinicalModuleDefinition(
    module: ClinicalModule.pediatrics,
    displayName: 'Paediatrics',
    description: 'Growth, feeding and nutritional status',
    icon: LucideIcons.toyBrick,
    accent: Color(0xFF0284C7),
    tab: EncounterTab.pediatrics,
    supportedServices: {
      ServiceType.er,
      ServiceType.opd,
      ServiceType.admission,
    },
    suggestsFor: _never,
  ),
  ClinicalModule.trauma: ClinicalModuleDefinition(
    module: ClinicalModule.trauma,
    displayName: 'Trauma',
    description: 'Injury pattern, scoring and damage control',
    icon: LucideIcons.siren,
    accent: Color(0xFFDC2626),
    tab: EncounterTab.trauma,
    supportedServices: {
      ServiceType.er,
      ServiceType.admission,
    },
    suggestsFor: _never,
  ),
  // No ER. A course of rehabilitation cannot start in a resus bay, and chest
  // physiotherapy on a ventilated patient is inpatient work — so this matches
  // stomaClosure and stumpRevision rather than burns.
  ClinicalModule.physiotherapy: ClinicalModuleDefinition(
    module: ClinicalModule.physiotherapy,
    displayName: 'Physiotherapy',
    description: 'Function, goals and the road back to walking',
    icon: LucideIcons.activity,
    accent: Color(0xFF059669),
    tab: EncounterTab.physiotherapy,
    pathway: ClinicalPathwayKind.physiotherapy,
    supportedServices: {
      ServiceType.opd,
      ServiceType.admission,
    },
    suggestsFor: _suggestsPhysiotherapy,
  ),
  // All three services, unlike physiotherapy. The ER is a real MHPSS
  // setting -- acute distress, a death told to a family, psychological first
  // aid after a mass casualty, the survivor of sexual violence who arrives at
  // night -- and the ER surface gets a first-aid strip rather than this tab.
  ClinicalModule.mhpss: ClinicalModuleDefinition(
    module: ClinicalModule.mhpss,
    displayName: 'MHPSS',
    description: 'Psychosocial support, risk and safety planning',
    icon: LucideIcons.heartHandshake,
    accent: Color(0xFF6366F1),
    tab: EncounterTab.mhpss,
    pathway: ClinicalPathwayKind.mhpss,
    supportedServices: {
      ServiceType.er,
      ServiceType.opd,
      ServiceType.admission,
    },
    suggestsFor: _suggestsMhpss,
  ),
};
