import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/routes/app_links.dart';
import '../../../../app/routes/app_routes.dart';
import '../../../../data/models/clinical_module.dart';
import '../../../../data/models/fracture.dart';
import '../../../../data/models/module_episode.dart';
import '../../../../data/models/pathway_queue.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/pregnancy.dart';
import '../../../../data/models/stoma_pathway.dart';
import '../../../../data/models/stump_pathway.dart';
import '../../../../data/models/physio_episode.dart';
import '../../../../data/models/mhpss_episode.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../patient/widgets/module_register_card.dart' show coordinatorName;
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import '../../workspace/widgets/remembers_portal_view.dart';

/// The waiting lists and cohort registries a longitudinal pathway makes possible.
///
/// Every other portal answers "who is in front of me now". This one answers
/// the question an encounter-scoped record cannot: who is the hospital still
/// carrying between visits. A stoma formed at a laparotomy in January is
/// nobody's problem on any ward until somebody books its takedown, a residual
/// limb on its way to a prosthesis outlives every dressing clinic, and a pregnancy
/// outlives any single antenatal consultation or labour visit.
///
/// It opens on one queue across every register - what wants doing first,
/// whichever pathway it is on - and keeps each register a tap away, in its
/// own clinical order: bookable stomas first, complicated stumps first,
/// active labour and high-risk pregnancies first.
class PathwaysPortalTab extends StatefulWidget {
  const PathwaysPortalTab({super.key});

  @override
  State<PathwaysPortalTab> createState() => _PathwaysPortalTabState();
}

/// [module] is the register of a composed module (20261208200000), which
/// one is in [_PathwaysPortalTabState._registerModule].
enum _PathwayList { queue, stoma, stump, maternity, physio, mhpss, fractures, module }

enum _MaternityPhaseFilter {
  all('All pregnancies'),
  highRisk('High risk'),
  term('Term / Due soon'),
  inLabour('Active labour'),
  thirdTrimester('3rd trimester (≥28w)'),
  earlierTrimesters('1st & 2nd trimester');

  final String displayName;
  const _MaternityPhaseFilter(this.displayName);
}

class _PathwaysPortalTabState extends State<PathwaysPortalTab>
    with RemembersPortalView {
  final PatientController patientCtrl = Get.find<PatientController>();

  _PathwayList _list = _PathwayList.queue;
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  /// null = every phase.
  PathwayUrgency? _urgency;

  /// The composed module whose register is shown, and its phase filter.
  ClinicalModule? _registerModule;
  String? _registerPhase;

  /// Only the entries the signed-in user coordinates.
  bool _registerMine = false;

  String? get _me => Get.isRegistered<AuthController>()
      ? Get.find<AuthController>().user.value?.uid
      : null;
  StomaStatus? _stomaPhase;
  StumpStatus? _stumpPhase;
  FractureStatus? _fracturePhase;
  _MaternityPhaseFilter _maternityPhase = _MaternityPhaseFilter.all;

  static final _date = DateFormat('d MMM yyyy');

  bool _searchRestored = false;

  /// The list and its phase come from the URL, which [_show] keeps up to
  /// date, so a tab switch, a refresh or a link lands on the same list. Read
  /// on every change, since a link may move an open portal to another list.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_searchRestored) {
      _searchRestored = true;
      // The search box is not in the URL: it is usually a patient's name.
      _searchCtrl.text = portalMemory.search;
      _query = portalMemory.search.trim();
    }
    final Map<String, String> params;
    try {
      params = GoRouterState.of(context).uri.queryParameters;
    } catch (_) {
      // Safe fallback when mounted without GoRouter (e.g. isolated widget tests).
      return;
    }
    _list = _PathwayList.values
            .firstWhereOrNull((l) => l.name == params['list']) ??
        _list;
    final phase = params['phase'];
    T? named<T extends Enum>(List<T> values) =>
        values.firstWhereOrNull((v) => v.name == phase);
    switch (_list) {
      case _PathwayList.queue:
        _urgency = named(PathwayUrgency.values);
      case _PathwayList.stoma:
        _stomaPhase = named(StomaStatus.values);
      case _PathwayList.stump:
        _stumpPhase = named(StumpStatus.values);
      case _PathwayList.fractures:
        _fracturePhase = named(FractureStatus.values);
      case _PathwayList.maternity:
        _maternityPhase =
            named(_MaternityPhaseFilter.values) ?? _MaternityPhaseFilter.all;
      case _PathwayList.module:
        _registerModule = ClinicalModule.fromWire(params['module']);
        _registerPhase = phase;
        if (_registerModule == null) _list = _PathwayList.queue;
      case _PathwayList.physio:
      case _PathwayList.mhpss:
        break;
    }
  }

  /// Apply [change] to the list or phase shown, and write both into the URL.
  void _show(VoidCallback change) {
    setState(change);
    final phase = switch (_list) {
      _PathwayList.queue => _urgency?.name,
      _PathwayList.stoma => _stomaPhase?.name,
      _PathwayList.stump => _stumpPhase?.name,
      _PathwayList.fractures => _fracturePhase?.name,
      _PathwayList.maternity => _maternityPhase == _MaternityPhaseFilter.all
          ? null
          : _maternityPhase.name,
      _PathwayList.module => _registerPhase,
      _PathwayList.physio || _PathwayList.mhpss => null,
    };
    final module =
        _list == _PathwayList.module ? _registerModule?.wire : null;
    try {
      context.replace(Uri(
        path: Routes.PATHWAYS_PORTAL,
        queryParameters: {
          'list': _list.name,
          'module': ?module,
          'phase': ?phase,
        },
      ).toString());
    } catch (_) {
      // Without GoRouter (isolated widget tests) there is no URL to keep.
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Patient? _patientFor(String patientId) {
    for (final p in patientCtrl.patients) {
      if (p.id == patientId) return p;
    }
    return null;
  }

  /// Where tapping a row goes: the patient's open chart on the module's own
  /// tab when they have one, otherwise their profile. Between visits there is
  /// no encounter to open, which is the whole reason this list exists.
  void _open(String patientId, ClinicalModule module) {
    final open = chartForModule(patientCtrl.allEncounters, patientId, module);
    if (open != null) {
      context.go(AppLinks.encounterModule(open.id, module));
    } else {
      context.go(AppLinks.patient(patientId));
    }
  }

  static int _daysSince(DateTime from) =>
      DateTime.now().difference(DateTime(from.year, from.month, from.day)).inDays;

  bool _matches(Patient? patient, String extra) {
    if (_query.isEmpty) return true;
    final q = _query.toLowerCase();
    return (patient?.name.toLowerCase().contains(q) ?? false) ||
        patient?.nationalId.toLowerCase().contains(q) == true ||
        extra.toLowerCase().contains(q);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Obx(() {
      final queue = _queueRows();
      final stoma = _stomaRows();
      final stump = _stumpRows();
      final maternity = _maternityRows();
      final fractures = _fractureRows();

      return SingleChildScrollView(
        controller: rememberedScroll('page'),
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Pathways & Registries', style: theme.textTheme.headlineMedium),
            const SizedBox(height: 8),
            const Text(
              'Hospital-wide longitudinal registries carrying patients between encounters: '
              'stomas awaiting takedown, residual limbs undergoing prosthetic rehabilitation, '
              'active antenatal pregnancies, and fractures still being treated.',
              style: TextStyle(color: Colors.grey),
            ),
            const SizedBox(height: 20),
            _listPicker(_queueCount(), stoma.length, stump.length,
                maternity.length, _physioRows().length, _mhpssRows().length,
                fractures.length),
            const SizedBox(height: 16),
            TextField(
              controller: _searchCtrl,
              onChanged: (v) {
                portalMemory.search = v;
                setState(() => _query = v.trim());
              },
              decoration: InputDecoration(
                hintText: 'Search by patient name, ID, or clinical notes',
                prefixIcon: const Icon(LucideIcons.search, size: 18),
                isDense: true,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
            ),
            const SizedBox(height: 16),
            if (_list == _PathwayList.queue)
              ..._buildQueue(queue)
            else if (_list == _PathwayList.module && _registerModule != null)
              ..._buildRegister(_registerModule!)
            else if (_list == _PathwayList.stoma)
              ..._buildStoma(stoma)
            else if (_list == _PathwayList.stump)
              ..._buildStump(stump)
            else if (_list == _PathwayList.physio)
              ..._buildPhysio(_physioRows())
            else if (_list == _PathwayList.mhpss)
              ..._buildMhpss(_mhpssRows())
            else if (_list == _PathwayList.fractures)
              ..._buildFractures(fractures)
            else
              ..._buildMaternity(maternity),
          ],
        ),
      );
    });
  }

  Widget _listPicker(int queueCount, int stomaCount, int stumpCount,
      int maternityCount, int physioCount, int mhpssCount, int fractureCount) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ChoiceChip(
          key: const Key('pathways-list-queue'),
          avatar: Icon(LucideIcons.listChecks,
              size: AppDimensions.iconXs, color: context.colors.accent),
          label: Text('Needs attention ($queueCount)'),
          selected: _list == _PathwayList.queue,
          color: AppChip.fill(context,
              selected: AppColors.tint(context.colors.accent)),
          onSelected: (_) => _show(() => _list = _PathwayList.queue),
        ),
        ChoiceChip(
          key: const Key('pathways-list-stoma'),
          avatar: Icon(ClinicalModule.stomaClosure.definition.icon,
              size: 15, color: ClinicalModule.stomaClosure.definition.accent),
          label: Text('Stoma takedown ($stomaCount)'),
          selected: _list == _PathwayList.stoma,
          color: AppChip.fill(context, selected: ClinicalModule.stomaClosure.definition.accent
              .withValues(alpha: 0.18)),
          onSelected: (_) => _show(() => _list = _PathwayList.stoma),
        ),
        ChoiceChip(
          avatar: Icon(ClinicalModule.stumpRevision.definition.icon,
              size: 15, color: ClinicalModule.stumpRevision.definition.accent),
          label: Text('Prosthetic fitting ($stumpCount)'),
          selected: _list == _PathwayList.stump,
          color: AppChip.fill(context, selected: ClinicalModule.stumpRevision.definition.accent
              .withValues(alpha: 0.18)),
          onSelected: (_) => _show(() => _list = _PathwayList.stump),
        ),
        ChoiceChip(
          avatar: Icon(ClinicalModule.maternity.definition.icon,
              size: 15, color: ClinicalModule.maternity.definition.accent),
          label: Text('Maternity & ANC ($maternityCount)'),
          selected: _list == _PathwayList.maternity,
          color: AppChip.fill(context, selected: ClinicalModule.maternity.definition.accent
              .withValues(alpha: 0.18)),
          onSelected: (_) => _show(() => _list = _PathwayList.maternity),
        ),
        // Here as well as in its own portal, so a surgeon planning a
        // discharge can see the rehabilitation burden without holding
        // access_physio_portal.
        ChoiceChip(
          avatar: Icon(ClinicalModule.physiotherapy.definition.icon,
              size: 15, color: ClinicalModule.physiotherapy.definition.accent),
          label: Text('Physiotherapy ($physioCount)'),
          selected: _list == _PathwayList.physio,
          color: AppChip.fill(context, selected: ClinicalModule.physiotherapy.definition.accent
              .withValues(alpha: 0.18)),
          onSelected: (_) => _show(() => _list = _PathwayList.physio),
        ),
        ChoiceChip(
          avatar: Icon(ClinicalModule.mhpss.definition.icon,
              size: 15, color: ClinicalModule.mhpss.definition.accent),
          label: Text('MHPSS ($mhpssCount)'),
          selected: _list == _PathwayList.mhpss,
          color: AppChip.fill(context, selected: ClinicalModule.mhpss.definition.accent.withValues(alpha: 0.18)),
          onSelected: (_) => _show(() => _list = _PathwayList.mhpss),
        ),
        // The registers of the modules added in Settings, each its own list.
        for (final m in _registerModules())
          ChoiceChip(
            key: ValueKey('pathways-list-module-${m.wire}'),
            avatar: Icon(m.definition.icon,
                size: AppDimensions.iconXs, color: m.definition.accent),
            label: Text('${m.definition.displayName} '
                '(${patientCtrl.openModuleEpisodes.where((e) => e.module == m).length})'),
            selected: _list == _PathwayList.module && _registerModule == m,
            color: AppChip.fill(context,
                selected: AppColors.tint(m.definition.accent)),
            onSelected: (_) => _show(() {
              _list = _PathwayList.module;
              _registerModule = m;
              _registerPhase = null;
            }),
          ),
        ChoiceChip(
          key: const Key('pathways-list-fractures'),
          avatar: Icon(ClinicalModule.orthopaedics.definition.icon,
              size: AppDimensions.iconXs,
              color: ClinicalModule.orthopaedics.definition.accent),
          label: Text('Fractures ($fractureCount)'),
          selected: _list == _PathwayList.fractures,
          color: AppChip.fill(context,
              selected: AppColors.tint(
                  ClinicalModule.orthopaedics.definition.accent)),
          onSelected: (_) => _show(() => _list = _PathwayList.fractures),
        ),
      ],
    );
  }

  // --- Needs attention ----------------------------------------------------
  //
  // One queue across every register (pathway_queue.dart): only the records
  // with a reason to act, most urgent first, then whoever has been carried
  // longest. A record with nothing to do is on its register, not here.

  List<PathwayQueueItem> _allQueue() => pathwayQueue(
        now: DateTime.now(),
        stomas: patientCtrl.openStomaPathways,
        stumps: patientCtrl.openStumpPathways,
        pregnancies: patientCtrl.currentPregnancies,
        labours: patientCtrl.openLabours,
        physio: patientCtrl.openPhysioEpisodes,
        mhpss: patientCtrl.openMhpssEpisodes,
        fractures: patientCtrl.openFractures,
        fixations: patientCtrl.pinnedFixations,
        moduleEpisodes: patientCtrl.openModuleEpisodes
            .where((e) => e.module.definition.isOffered),
      );

  int _queueCount() => _allQueue().length;

  List<PathwayQueueItem> _queueRows() => _allQueue()
      .where((i) => _urgency == null || i.urgency == _urgency)
      .where((i) => _matches(_patientFor(i.patientId),
          '${i.module.definition.displayName} ${i.summary} '
          '${i.reasons.map((r) => r.label).join(' ')}'))
      .toList();

  Color _toneColor(PathwayTone tone) => switch (tone) {
        PathwayTone.danger => context.colors.dangerStrong,
        PathwayTone.warning => context.colors.warningStrong,
        PathwayTone.success => context.colors.successStrong,
        PathwayTone.neutral => context.colors.textMuted,
      };

  List<Widget> _buildQueue(List<PathwayQueueItem> rows) {
    final colors = context.colors;
    final all = _allQueue();
    int count(PathwayUrgency u) => all.where((i) => i.urgency == u).length;
    final accent = colors.accent;

    return [
      _summaryRow([
        _Tile(PathwayUrgency.actNow.label, '${count(PathwayUrgency.actNow)}',
            LucideIcons.siren,
            count(PathwayUrgency.actNow) > 0
                ? colors.dangerStrong
                : colors.textMuted),
        _Tile('Overdue / stuck', '${count(PathwayUrgency.overdue)}',
            LucideIcons.triangleAlert,
            count(PathwayUrgency.overdue) > 0
                ? colors.warningStrong
                : colors.textMuted),
        _Tile('Ready for next step', '${count(PathwayUrgency.ready)}',
            LucideIcons.check, colors.successStrong),
        _Tile(PathwayUrgency.waiting.label, '${count(PathwayUrgency.waiting)}',
            LucideIcons.hourglass, colors.textMuted),
      ]),
      const SizedBox(height: AppSpacing.lg),
      Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.sm,
        children: [
          _phaseChip('All', _urgency == null,
              () => _show(() => _urgency = null), accent),
          for (final u in PathwayUrgency.values)
            _phaseChip(u.label, _urgency == u,
                () => _show(() => _urgency = u), accent),
        ],
      ),
      const SizedBox(height: AppSpacing.lg),
      if (rows.isEmpty)
        const _Empty('Nothing on any pathway needs attention.')
      else
        for (final i in rows) _queueRow(i),
    ];
  }

  Widget _queueRow(PathwayQueueItem item) {
    final def = item.module.definition;
    final patient = _patientFor(item.patientId);
    return KeyedSubtree(
      key: ValueKey('pathway-queue-${item.module.wire}-${item.recordId}'),
      child: _PathwayRow(
        accent: def.accent,
        icon: def.icon,
        title: patient?.name ?? 'Unknown patient',
        subtitle: [def.displayName, if (item.summary.isNotEmpty) item.summary]
            .join(' · '),
        waitedDays: _daysSince(item.since),
        chips: [
          for (final r in item.reasons)
            _RowChip(r.label, _toneColor(r.tone),
                r.urgency == PathwayUrgency.actNow
                    ? LucideIcons.triangleAlert
                    : null),
        ],
        onTap: () => _open(item.patientId, item.module),
      ),
    );
  }

  // --- A composed module's register ---------------------------------------
  //
  // Every open entry on a module's register (20261208200000): overdue first,
  // then by the date each is next due, then whoever has been carried
  // longest. Its phases are the module's, named in Settings.

  List<ClinicalModule> _registerModules() => [
        for (final m in ClinicalModule.values)
          if (m.definition.isOffered && m.definition.keepsRegister) m,
      ];

  List<Widget> _buildRegister(ClinicalModule module) {
    final colors = context.colors;
    final def = module.definition;
    final now = DateTime.now();
    final all = patientCtrl.openModuleEpisodes
        .where((e) => e.module == module)
        .toList();
    final me = _me;
    final mine = all.where((e) => me != null && e.coordinatorId == me).length;
    final rows = all
        .where((e) => _registerPhase == null || e.phase == _registerPhase)
        .where((e) => !_registerMine || (me != null && e.coordinatorId == me))
        .where((e) => _matches(_patientFor(e.patientId),
            '${e.phase ?? ''} ${e.enrolledFor ?? ''} ${e.notes ?? ''}'))
        .toList()
      ..sort((a, b) {
        final aOver = a.isOverdue(now), bOver = b.isOverdue(now);
        if (aOver != bOver) return aOver ? -1 : 1;
        final ad = a.nextDue, bd = b.nextDue;
        if (ad != null && bd != null && ad != bd) return ad.compareTo(bd);
        if ((ad == null) != (bd == null)) return ad == null ? 1 : -1;
        return a.createdAt.compareTo(b.createdAt);
      });
    final overdue = all.where((e) => e.isOverdue(now)).length;
    final paused =
        all.where((e) => e.status == ModuleEpisodeStatus.paused).length;
    final unbooked = all
        .where((e) =>
            e.status == ModuleEpisodeStatus.active && e.nextDue == null)
        .length;

    return [
      _summaryRow([
        _Tile('On the register', '${all.length}', def.icon, def.accent),
        _Tile('Review overdue', '$overdue', LucideIcons.triangleAlert,
            overdue > 0 ? colors.dangerStrong : colors.textMuted),
        _Tile('No date booked', '$unbooked', LucideIcons.calendarX,
            unbooked > 0 ? colors.warningStrong : colors.textMuted),
        _Tile('Paused', '$paused', LucideIcons.pause, colors.textMuted),
      ]),
      const SizedBox(height: AppSpacing.lg),
      Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.sm,
        children: [
          FilterChip(
            key: const Key('pathways-register-mine'),
            label: Text('My patients ($mine)'),
            selected: _registerMine,
            onSelected: (on) => setState(() => _registerMine = on),
          ),
          if (def.registerPhases.isNotEmpty) ...[
            _phaseChip('All phases', _registerPhase == null,
                () => _show(() => _registerPhase = null), def.accent),
            for (final p in def.registerPhases)
              _phaseChip(p, _registerPhase == p,
                  () => _show(() => _registerPhase = p), def.accent),
          ],
        ],
      ),
      const SizedBox(height: AppSpacing.lg),
      if (rows.isEmpty)
        _Empty('Nobody is on the ${def.displayName} register.')
      else
        for (final e in rows) _registerRow(e, now),
    ];
  }

  Widget _registerRow(ModuleEpisode e, DateTime now) {
    final colors = context.colors;
    final def = e.module.definition;
    final patient = _patientFor(e.patientId);
    final overdue = e.isOverdue(now);
    return KeyedSubtree(
      key: ValueKey('pathway-register-${e.id}'),
      child: _PathwayRow(
        accent: def.accent,
        icon: def.icon,
        title: patient?.name ?? 'Unknown patient',
        subtitle: [
          if (e.enrolledFor?.isNotEmpty ?? false) e.enrolledFor!,
          e.coordinatorId == null
              ? 'no coordinator'
              : 'coordinator ${coordinatorName(e.coordinatorId!)}',
          'on the register since ${_date.format(e.createdAt)}',
        ].join(' · '),
        waitedDays: _daysSince(e.createdAt),
        chips: [
          if (e.phase != null) _RowChip(e.phase!, def.accent, null),
          if (e.status == ModuleEpisodeStatus.paused)
            _RowChip(e.status.label, colors.textMuted, LucideIcons.pause),
          if (e.nextDue != null)
            _RowChip(
              overdue
                  ? 'Review overdue (${_date.format(e.nextDue!)})'
                  : 'Next ${_date.format(e.nextDue!)}',
              overdue ? colors.dangerStrong : colors.textMuted,
              overdue ? LucideIcons.triangleAlert : LucideIcons.calendar,
            ),
        ],
        onTap: () => _open(e.patientId, e.module),
      ),
    );
  }

  // --- Fractures -----------------------------------------------------------
  //
  // Every fracture still being treated, hospital-wide (20261128200000): the
  // fixators and casts the hospital carries between ward and clinic. A pin
  // site overdue for care comes first - it is the one thing on this list a
  // nurse can fix today - then a fracture that is not healing as it should,
  // then the open ones, then whoever has been carried longest.

  static const _healingProblems = {
    FractureStatus.delayedUnion,
    FractureStatus.nonUnion,
    FractureStatus.malunion,
  };

  /// Whether any device on [fracture] is past its pin-site care.
  bool _pinCareOverdue(Fracture fracture, DateTime now) =>
      patientCtrl.pinnedFixations.any((x) =>
          x.fractureId == fracture.id &&
          (x.pinCareDueAt?.isBefore(now) ?? false));

  DateTime _fractureSince(Fracture f) => f.injuredOn ?? f.createdAt;

  List<Fracture> _fractureRows() {
    final now = DateTime.now();
    final rows = patientCtrl.openFractures.where((f) {
      if (_fracturePhase != null && f.status != _fracturePhase) return false;
      return _matches(_patientFor(f.patientId),
          '${f.label} ${f.openSummary} ${f.status.label} ${f.notes ?? ''}');
    }).toList();
    int rank(Fracture f) => _pinCareOverdue(f, now)
        ? 0
        : _healingProblems.contains(f.status)
            ? 1
            : f.isOpen
                ? 2
                : 3;
    rows.sort((a, b) {
      final byRank = rank(a).compareTo(rank(b));
      return byRank != 0
          ? byRank
          : _fractureSince(a).compareTo(_fractureSince(b));
    });
    return rows;
  }

  List<Widget> _buildFractures(List<Fracture> rows) {
    final colors = context.colors;
    final now = DateTime.now();
    final all = patientCtrl.openFractures;
    final open = all.where((f) => f.isOpen).length;
    final problems =
        all.where((f) => _healingProblems.contains(f.status)).length;
    final overdue = all.where((f) => _pinCareOverdue(f, now)).length;
    final accent = ClinicalModule.orthopaedics.definition.accent;

    return [
      _summaryRow([
        _Tile('Being treated', '${all.length}', LucideIcons.bone, accent),
        _Tile('Open fractures', '$open', LucideIcons.triangleAlert,
            colors.dangerStrong),
        _Tile('Not healing well', '$problems', LucideIcons.activity,
            colors.warningStrong),
        _Tile('Pin care overdue', '$overdue', LucideIcons.alarmClock,
            overdue > 0 ? colors.dangerStrong : colors.textMuted),
      ]),
      const SizedBox(height: AppSpacing.lg),
      Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.sm,
        children: [
          _phaseChip('All', _fracturePhase == null,
              () => _show(() => _fracturePhase = null), accent),
          for (final s in FractureStatus.values)
            if (!s.isEnd)
              _phaseChip(s.label, _fracturePhase == s,
                  () => _show(() => _fracturePhase = s), accent),
        ],
      ),
      const SizedBox(height: AppSpacing.lg),
      if (rows.isEmpty)
        const _Empty('No fracture is being treated.')
      else
        for (final f in rows) _fractureRow(f, accent, now),
    ];
  }

  Widget _fractureRow(Fracture f, Color accent, DateTime now) {
    final colors = context.colors;
    final patient = _patientFor(f.patientId);
    final on = [
      for (final x in patientCtrl.pinnedFixations)
        if (x.fractureId == f.id) x.method.label,
    ];
    return KeyedSubtree(
      key: ValueKey('pathway-fracture-${f.id}'),
      child: _PathwayRow(
        accent: accent,
        icon: ClinicalModule.orthopaedics.definition.icon,
        title: patient?.name ?? 'Unknown patient',
        subtitle: [
          f.label,
          if (f.injuredOn != null) 'injured ${_date.format(f.injuredOn!)}',
          if (on.isNotEmpty) on.join(', '),
        ].join(' · '),
        waitedDays: _daysSince(_fractureSince(f)),
        chips: [
          if (_pinCareOverdue(f, now))
            _RowChip('Pin care overdue', colors.dangerStrong,
                LucideIcons.alarmClock),
          _RowChip(f.openSummary,
              f.isOpen ? colors.dangerStrong : colors.textMuted, null),
          _RowChip(
            f.status.label,
            _healingProblems.contains(f.status) ? colors.warningStrong : accent,
            null,
          ),
          _RowChip(f.weightBearing.short, colors.accent,
              LucideIcons.footprints),
        ],
        onTap: () => _open(f.patientId, ClinicalModule.orthopaedics),
      ),
    );
  }

  // --- MHPSS ---------------------------------------------------------------
  //
  // Count and risk band only. This portal is read by the whole hospital, and
  // "who is the hospital carrying" is a fair question here; "what is wrong
  // with them" is not, and belongs on the chart of whoever may see it.
  //
  // No filtering happens below. A confidential episode never reaches this
  // list unless the reader is MHPSS or the named safety contact, because the
  // select policy decides — so the count on the chip is already the count
  // this reader may know about, and a badge cannot disclose what a list
  // hides.

  List<MhpssEpisode> _mhpssRows() {
    final now = DateTime.now();
    final rows = patientCtrl.openMhpssEpisodes
        .where((e) => _matches(_patientFor(e.patientId), ''))
        .toList();
    rows.sort((a, b) {
      final byRisk = b.riskLevel.severity.compareTo(a.riskLevel.severity);
      if (byRisk != 0) return byRisk;
      final aOver = a.isOverdue(now), bOver = b.isOverdue(now);
      if (aOver != bOver) return aOver ? -1 : 1;
      return a.createdAt.compareTo(b.createdAt);
    });
    return rows;
  }

  List<Widget> _buildMhpss(List<MhpssEpisode> rows) {
    final all = patientCtrl.openMhpssEpisodes;
    final now = DateTime.now();
    final imminent =
        all.where((e) => e.riskLevel == MhpssRiskLevel.imminent).length;
    final concern =
        all.where((e) => e.riskLevel == MhpssRiskLevel.concern).length;
    final overdue = all.where((e) => e.isOverdue(now)).length;
    final accent = ClinicalModule.mhpss.definition.accent;

    return [
      _summaryRow([
        _Tile('Open episodes', '${all.length}', LucideIcons.heartHandshake,
            accent),
        _Tile('Imminent risk', '$imminent', LucideIcons.triangleAlert,
            imminent > 0 ? const Color(0xFFDC2626) : Colors.grey),
        _Tile('Concern', '$concern', LucideIcons.shield,
            concern > 0 ? const Color(0xFFF59E0B) : Colors.grey),
        _Tile('Contact overdue', '$overdue', LucideIcons.clock,
            overdue > 0 ? const Color(0xFFF59E0B) : Colors.grey),
      ]),
      const SizedBox(height: 16),
      if (rows.isEmpty)
        const _Empty('No psychosocial episode is being carried.')
      else
        for (final e in rows) _mhpssRow(e, accent),
    ];
  }

  Widget _mhpssRow(MhpssEpisode episode, Color accent) {
    final patient = _patientFor(episode.patientId);
    final risky = episode.riskLevel.isActionable;
    return _PathwayRow(
      accent: accent,
      icon: ClinicalModule.mhpss.definition.icon,
      title: patient?.name ?? 'Unknown patient',
      // Deliberately not the presenting concern.
      subtitle: 'Supported since ${_date.format(episode.createdAt)}',
      waitedDays: _daysSince(episode.createdAt),
      chips: [
        _RowChip(episode.status.displayName, accent, null),
        if (risky)
          _RowChip(
            'Risk: ${episode.riskLevel.displayName.toLowerCase()}',
            episode.riskLevel == MhpssRiskLevel.imminent
                ? const Color(0xFFDC2626)
                : const Color(0xFFF59E0B),
            LucideIcons.triangleAlert,
          ),
      ],
      onTap: () => _open(episode.patientId, ClinicalModule.mhpss),
      actionIcon: LucideIcons.filePen,
    );
  }

  // --- Physiotherapy caseload ---------------------------------------------

  List<PhysioEpisode> _physioRows() {
    final now = DateTime.now();
    final rows = patientCtrl.openPhysioEpisodes
        .where((e) =>
            _matches(_patientFor(e.patientId), e.primaryNeed.displayName))
        .toList();

    // Overdue reviews first, then the needs where a delay costs function that
    // does not come back.
    int rank(PhysioEpisode e) {
      if (e.isOverdue(now)) return 0;
      if (e.primaryNeed == PhysioPrimaryNeed.amputation ||
          e.primaryNeed == PhysioPrimaryNeed.spinalCordInjury) {
        return 1;
      }
      return 2;
    }

    rows.sort((a, b) {
      final byRank = rank(a).compareTo(rank(b));
      if (byRank != 0) return byRank;
      return a.createdAt.compareTo(b.createdAt);
    });
    return rows;
  }

  List<Widget> _buildPhysio(List<PhysioEpisode> rows) {
    final all = patientCtrl.openPhysioEpisodes;
    final now = DateTime.now();
    final overdue = all.where((e) => e.isOverdue(now)).length;
    final limbs = all.where((e) => e.isLimbCourse).length;
    // Referred or seen once but not yet started: the gap between a referral
    // being accepted and treatment beginning is the one this list can see.
    final awaiting = all
        .where((e) =>
            e.status == PhysioStatus.referred || e.status == PhysioStatus.assessed)
        .length;
    final accent = ClinicalModule.physiotherapy.definition.accent;

    return [
      _summaryRow([
        _Tile('Open courses', '${all.length}', LucideIcons.activity, accent),
        _Tile('Review overdue', '$overdue', LucideIcons.triangleAlert,
            overdue > 0 ? const Color(0xFFEF4444) : Colors.grey),
        _Tile('For a residual limb', '$limbs', LucideIcons.personStanding,
            const Color(0xFF7C3AED)),
        _Tile('Not yet assessed', '$awaiting', LucideIcons.clock,
            awaiting > 0 ? const Color(0xFFF59E0B) : Colors.grey),
      ]),
      const SizedBox(height: 16),
      if (rows.isEmpty)
        const _Empty('No course of physiotherapy is being carried.')
      else
        for (final e in rows) _physioRow(e, accent),
    ];
  }

  Widget _physioRow(PhysioEpisode episode, Color accent) {
    final patient = _patientFor(episode.patientId);
    final overdue = episode.isOverdue(DateTime.now());
    return _PathwayRow(
      accent: accent,
      icon: ClinicalModule.physiotherapy.definition.icon,
      title: patient?.name ?? 'Unknown patient',
      subtitle: '${episode.primaryNeed.displayName} · opened '
          '${_date.format(episode.createdAt)}',
      waitedDays: _daysSince(episode.createdAt),
      chips: [
        _RowChip(episode.status.displayName, accent, null),
        if (overdue)
          const _RowChip('Review overdue', Color(0xFFEF4444),
              LucideIcons.triangleAlert),
        if (episode.isLimbCourse)
          const _RowChip('Limb', Color(0xFF7C3AED), LucideIcons.link),
      ],
      onTap: () => _open(episode.patientId, ClinicalModule.physiotherapy),
      actionIcon: LucideIcons.filePen,
    );
  }
  // --- Stoma takedown ------------------------------------------------------

  List<StomaPathway> _stomaRows() {
    final rows = patientCtrl.openStomaPathways.where((p) {
      if (_stomaPhase != null && p.status != _stomaPhase) return false;
      return _matches(_patientFor(p.patientId), p.label);
    }).toList();

    // Bookable first, then whoever has waited longest. A surgeon building a
    // list reads the top of this and stops.
    rows.sort((a, b) {
      final aReady = a.isTakedownReady && a.status == StomaStatus.readyForTakedown;
      final bReady = b.isTakedownReady && b.status == StomaStatus.readyForTakedown;
      if (aReady != bReady) return aReady ? -1 : 1;
      return a.creationDate.compareTo(b.creationDate);
    });
    return rows;
  }

  List<Widget> _buildStoma(List<StomaPathway> rows) {
    final all = patientCtrl.openStomaPathways;
    final ready = all
        .where((p) =>
            p.isTakedownReady && p.status == StomaStatus.readyForTakedown)
        .length;
    final awaiting =
        all.where((p) => p.status == StomaStatus.awaitingContrastStudy).length;
    final longest = all.isEmpty
        ? 0
        : all
            .map((p) => _daysSince(p.creationDate))
            .reduce((a, b) => a > b ? a : b);
    final accent = ClinicalModule.stomaClosure.definition.accent;

    return [
      _summaryRow([
        _Tile('Open stomas', '${all.length}', LucideIcons.circleDot, accent),
        _Tile('Ready to book', '$ready', LucideIcons.check,
            const Color(0xFF10B981)),
        _Tile('Awaiting study', '$awaiting', LucideIcons.hourglass,
            const Color(0xFFF59E0B)),
        _Tile('Longest wait', '$longest days', LucideIcons.clock,
            longest >= 180 ? const Color(0xFFEF4444) : Colors.grey),
      ]),
      const SizedBox(height: 16),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _phaseChip('All phases', _stomaPhase == null,
              () => _show(() => _stomaPhase = null), accent),
          for (final s in StomaStatus.values)
            if (s != StomaStatus.closed)
              _phaseChip(s.displayName, _stomaPhase == s,
                  () => _show(() => _stomaPhase = s), accent),
        ],
      ),
      const SizedBox(height: 16),
      if (rows.isEmpty)
        const _Empty('No stoma is waiting to be closed.')
      else
        for (final p in rows) _stomaRow(p, accent),
    ];
  }

  Widget _stomaRow(StomaPathway pathway, Color accent) {
    final patient = _patientFor(pathway.patientId);
    final waited = _daysSince(pathway.creationDate);
    final bookable =
        pathway.isTakedownReady && pathway.status == StomaStatus.readyForTakedown;

    return _PathwayRow(
      accent: accent,
      icon: ClinicalModule.stomaClosure.definition.icon,
      title: patient?.name ?? 'Unknown patient',
      subtitle: '${pathway.label} · formed '
          '${_date.format(pathway.creationDate)}',
      waitedDays: waited,
      chips: [
        if (bookable)
          const _RowChip('Ready to book', Color(0xFF10B981), LucideIcons.check)
        else
          _RowChip(pathway.status.displayName, accent, null),
        _clearanceChip(pathway.clearanceStatus),
      ],
      onTap: () => _open(pathway.patientId, ClinicalModule.stomaClosure),
      actionIcon: LucideIcons.fileCheck2,
      onActionTap: () => _showUpdateStomaStudyDialog(context, pathway),
    );
  }

  _RowChip _clearanceChip(DistalClearance clearance) {
    switch (clearance) {
      case DistalClearance.clear:
        return const _RowChip(
            'Study clear', Color(0xFF10B981), LucideIcons.check);
      case DistalClearance.strictured:
      case DistalClearance.leaking:
        return _RowChip('Study: ${clearance.displayName.toLowerCase()}',
            const Color(0xFFEF4444), LucideIcons.triangleAlert);
      case DistalClearance.pending:
        return const _RowChip(
            'Study pending', Color(0xFFF59E0B), LucideIcons.hourglass);
      case DistalClearance.notDone:
        return const _RowChip('No study yet', Colors.grey, null);
    }
  }

  // --- Prosthetic fitting --------------------------------------------------

  List<StumpPathway> _stumpRows() {
    final rows = patientCtrl.openStumpPathways.where((p) {
      if (_stumpPhase != null && p.status != _stumpPhase) return false;
      return _matches(_patientFor(p.patientId), p.label);
    }).toList();

    // A limb needing revision blocks everything downstream, so it comes first;
    // then, as with stomas, whoever has waited longest.
    rows.sort((a, b) {
      final aBlocked = a.status == StumpStatus.revisionRequired;
      final bBlocked = b.status == StumpStatus.revisionRequired;
      if (aBlocked != bBlocked) return aBlocked ? -1 : 1;
      return a.amputationDate.compareTo(b.amputationDate);
    });
    return rows;
  }

  List<Widget> _buildStump(List<StumpPathway> rows) {
    final all = patientCtrl.openStumpPathways;
    final revision =
        all.where((p) => p.status == StumpStatus.revisionRequired).length;
    final fitting =
        all.where((p) => p.status == StumpStatus.prostheticFitting).length;
    final longest = all.isEmpty
        ? 0
        : all
            .map((p) => _daysSince(p.amputationDate))
            .reduce((a, b) => a > b ? a : b);
    final accent = ClinicalModule.stumpRevision.definition.accent;

    return [
      _summaryRow([
        _Tile('Open limbs', '${all.length}', LucideIcons.personStanding, accent),
        _Tile('Need revision', '$revision', LucideIcons.triangleAlert,
            const Color(0xFFEF4444)),
        _Tile('In fitting', '$fitting', LucideIcons.check,
            const Color(0xFF10B981)),
        _Tile('Longest wait', '$longest days', LucideIcons.clock,
            longest >= 180 ? const Color(0xFFEF4444) : Colors.grey),
      ]),
      const SizedBox(height: 16),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _phaseChip('All phases', _stumpPhase == null,
              () => _show(() => _stumpPhase = null), accent),
          for (final s in StumpStatus.values)
            _phaseChip(s.displayName, _stumpPhase == s,
                () => _show(() => _stumpPhase = s), accent),
        ],
      ),
      const SizedBox(height: 16),
      if (rows.isEmpty)
        const _Empty('No residual limb is being followed.')
      else
        for (final p in rows) _stumpRow(p, accent),
    ];
  }

  Widget _stumpRow(StumpPathway pathway, Color accent) {
    final patient = _patientFor(pathway.patientId);
    return _PathwayRow(
      accent: accent,
      icon: ClinicalModule.stumpRevision.definition.icon,
      title: patient?.name ?? 'Unknown patient',
      subtitle: '${pathway.label} · amputated '
          '${_date.format(pathway.amputationDate)}',
      waitedDays: _daysSince(pathway.amputationDate),
      chips: [
        _RowChip(
          pathway.status.displayName,
          pathway.status == StumpStatus.revisionRequired
              ? const Color(0xFFEF4444)
              : accent,
          null,
        ),
        if (pathway.boneProminencePresent)
          const _RowChip('Bone prominence', Color(0xFFF59E0B),
              LucideIcons.triangleAlert),
        if ((pathway.phantomPainSeverity ?? 0) >= 7)
          _RowChip('Phantom pain ${pathway.phantomPainSeverity}/10',
              const Color(0xFFEF4444), null),
      ],
      onTap: () => _open(pathway.patientId, ClinicalModule.stumpRevision),
      actionIcon: LucideIcons.filePen,
      onActionTap: () => _showUpdateStumpDialog(context, pathway),
    );
  }

  // --- Maternity & Antenatal Care Registry ---------------------------------

  List<Pregnancy> _maternityRows() {
    final now = DateTime.now();
    final rows = patientCtrl.currentPregnancies.where((p) {
      if (!p.isActive) return false;
      final inLabour = patientCtrl.openLabours.any(
          (l) => l.pregnancyId == p.id || l.patientId == p.patientId);
      final gestationDays = p.gestationDaysOn(now) ?? 0;
      final daysToEdd = p.effectiveEdd
          ?.difference(DateTime(now.year, now.month, now.day))
          .inDays;

      switch (_maternityPhase) {
        case _MaternityPhaseFilter.all:
          break;
        case _MaternityPhaseFilter.highRisk:
          if (p.riskFactors.isEmpty) return false;
          break;
        case _MaternityPhaseFilter.term:
          final isTerm =
              gestationDays >= 259 || (daysToEdd != null && daysToEdd <= 14);
          if (!isTerm) return false;
          break;
        case _MaternityPhaseFilter.inLabour:
          if (!inLabour) return false;
          break;
        case _MaternityPhaseFilter.thirdTrimester:
          if (gestationDays < 196) return false;
          break;
        case _MaternityPhaseFilter.earlierTrimesters:
          if (gestationDays >= 196) return false;
          break;
      }

      final searchExtra =
          '${p.riskFactors.join(" ")} ${p.notes ?? ""} ${p.bloodGroup ?? ""}';
      return _matches(_patientFor(p.patientId), searchExtra);
    }).toList();

    // Sort order:
    // 1. In active labour first
    // 2. High risk next
    // 3. Near term (by earliest EDD)
    // 4. By creation date
    rows.sort((a, b) {
      final aLabour = patientCtrl.openLabours
          .any((l) => l.pregnancyId == a.id || l.patientId == a.patientId);
      final bLabour = patientCtrl.openLabours
          .any((l) => l.pregnancyId == b.id || l.patientId == b.patientId);
      if (aLabour != bLabour) return aLabour ? -1 : 1;

      final aRisk = a.riskFactors.isNotEmpty;
      final bRisk = b.riskFactors.isNotEmpty;
      if (aRisk != bRisk) return aRisk ? -1 : 1;

      final aEdd = a.effectiveEdd;
      final bEdd = b.effectiveEdd;
      if (aEdd != null && bEdd != null) {
        return aEdd.compareTo(bEdd);
      } else if (aEdd != null) {
        return -1;
      } else if (bEdd != null) {
        return 1;
      }

      return b.createdAt.compareTo(a.createdAt);
    });

    return rows;
  }

  List<Widget> _buildMaternity(List<Pregnancy> rows) {
    final all =
        patientCtrl.currentPregnancies.where((p) => p.isActive).toList();
    final now = DateTime.now();
    final highRiskCount = all.where((p) => p.riskFactors.isNotEmpty).length;
    final termCount = all.where((p) {
      final days = p.gestationDaysOn(now) ?? 0;
      final daysToEdd = p.effectiveEdd
          ?.difference(DateTime(now.year, now.month, now.day))
          .inDays;
      return days >= 259 || (daysToEdd != null && daysToEdd <= 14);
    }).length;
    final inLabourCount = all.where((p) => patientCtrl.openLabours
        .any((l) => l.pregnancyId == p.id || l.patientId == p.patientId)).length;
    final accent = ClinicalModule.maternity.definition.accent;

    return [
      _summaryRow([
        _Tile('Active Pregnancies', '${all.length}', LucideIcons.baby, accent),
        _Tile('High Risk', '$highRiskCount', LucideIcons.triangleAlert,
            const Color(0xFFEF4444)),
        _Tile('Term / Due Soon', '$termCount', LucideIcons.calendarClock,
            const Color(0xFFF59E0B)),
        _Tile('In Active Labour', '$inLabourCount', LucideIcons.activity,
            inLabourCount > 0 ? const Color(0xFF10B981) : Colors.grey),
      ]),
      const SizedBox(height: 16),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final f in _MaternityPhaseFilter.values)
            _phaseChip(f.displayName, _maternityPhase == f,
                () => _show(() => _maternityPhase = f), accent),
        ],
      ),
      const SizedBox(height: 16),
      if (rows.isEmpty)
        const _Empty('No active pregnancy matches the current filters.')
      else
        for (final p in rows) _pregnancyRow(p, accent),
    ];
  }

  Widget _pregnancyRow(Pregnancy pregnancy, Color accent) {
    final patient = _patientFor(pregnancy.patientId);
    final now = DateTime.now();
    final inLabour = patientCtrl.openLabours.any(
        (l) => l.pregnancyId == pregnancy.id || l.patientId == pregnancy.patientId);
    final gestation = pregnancy.gestationLabelOn(now);
    final daysToEdd = pregnancy.effectiveEdd
        ?.difference(DateTime(now.year, now.month, now.day))
        .inDays;

    String eddText;
    if (pregnancy.effectiveEdd != null) {
      if (daysToEdd == null) {
        eddText = 'EDD: ${_date.format(pregnancy.effectiveEdd!)}';
      } else if (daysToEdd < 0) {
        eddText = 'EDD: ${_date.format(pregnancy.effectiveEdd!)} (${-daysToEdd}d overdue)';
      } else if (daysToEdd == 0) {
        eddText = 'EDD: Today';
      } else {
        eddText = 'EDD: ${_date.format(pregnancy.effectiveEdd!)} (in ${daysToEdd}d)';
      }
    } else {
      eddText = 'EDD: Unset';
    }

    final subtitle = [
      'Gestation: ${gestation ?? "Unknown"}',
      eddText,
      if (pregnancy.obstetricSummary.isNotEmpty) pregnancy.obstetricSummary,
    ].join(' · ');

    final isRhNegative = pregnancy.rhesus == Rhesus.negative;

    return _PathwayRow(
      accent: accent,
      icon: inLabour ? LucideIcons.activity : LucideIcons.baby,
      title: patient != null
          ? '${patient.name} (${patient.age}y) · ${patient.nationalId}'
          : 'Unknown patient',
      subtitle: subtitle,
      trailingValue: inLabour ? 'LABOUR' : (gestation ?? '--'),
      trailingLabel: inLabour ? 'ACTIVE' : 'GESTATION',
      trailingColor: inLabour
          ? const Color(0xFF10B981)
          : (pregnancy.riskFactors.isNotEmpty ? const Color(0xFFEF4444) : null),
      chips: [
        if (inLabour)
          const _RowChip('In Active Labour', Color(0xFF10B981), LucideIcons.activity),
        if (pregnancy.obstetricSummary.isNotEmpty)
          _RowChip(pregnancy.obstetricSummary, accent, null),
        if (pregnancy.bloodGroup != null || pregnancy.rhesus != null)
          _RowChip(
            '${pregnancy.bloodGroup ?? ""}${pregnancy.rhesus != null ? " ${pregnancy.rhesus!.displayName}" : ""}'
                .trim(),
            isRhNegative ? const Color(0xFFEF4444) : Colors.grey,
            isRhNegative ? LucideIcons.alertCircle : null,
          ),
        for (final rf in pregnancy.riskFactors)
          _RowChip(rf, const Color(0xFFEF4444), LucideIcons.triangleAlert),
      ],
      onTap: () => _open(pregnancy.patientId, ClinicalModule.maternity),
      actionIcon: LucideIcons.edit3,
      onActionTap: () => _showUpdatePregnancyDialog(context, pregnancy),
    );
  }

  // --- Quick Action Dialogs ------------------------------------------------

  void _showUpdateStomaStudyDialog(BuildContext context, StomaPathway pathway) {
    final patient = _patientFor(pathway.patientId);
    StomaStatus selectedStatus = pathway.status;
    DistalClearance selectedClearance = pathway.clearanceStatus;
    final notesCtrl = TextEditingController(text: pathway.notes ?? '');

    showDialog(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Row(
            children: [
              Icon(ClinicalModule.stomaClosure.definition.icon,
                  size: 20, color: ClinicalModule.stomaClosure.definition.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Update Stoma Pathway · ${patient?.name ?? "Patient"}',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Pathway Status',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                DropdownButtonFormField<StomaStatus>(
                  initialValue: selectedStatus,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: StomaStatus.values
                      .map((s) => DropdownMenuItem(
                            value: s,
                            child: Text(s.displayName, style: const TextStyle(fontSize: 13)),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDialogState(() => selectedStatus = v);
                  },
                ),
                const SizedBox(height: 14),
                const Text('Distal Loopogram Clearance',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                DropdownButtonFormField<DistalClearance>(
                  initialValue: selectedClearance,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: DistalClearance.values
                      .map((c) => DropdownMenuItem(
                            value: c,
                            child: Text(c.displayName, style: const TextStyle(fontSize: 13)),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      setDialogState(() {
                        selectedClearance = v;
                        if (v == DistalClearance.clear && selectedStatus == StomaStatus.awaitingContrastStudy) {
                          selectedStatus = StomaStatus.readyForTakedown;
                        }
                      });
                    }
                  },
                ),
                const SizedBox(height: 14),
                const Text('Clinical Notes',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                TextField(
                  controller: notesCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    hintText: 'e.g. contrast study normal, anastomosis patent',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final updated = pathway.copyWith(
                  status: selectedStatus,
                  clearanceStatus: selectedClearance,
                  notes: notesCtrl.text.trim().isEmpty ? pathway.notes : notesCtrl.text.trim(),
                  updatedAt: DateTime.now(),
                );
                await patientCtrl.patientRepo.updateStomaPathway(updated);
                if (context.mounted) {
                  Navigator.of(dialogCtx).pop();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Stoma takedown status updated.'),
                      backgroundColor: Color(0xFF10B981),
                    ),
                  );
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  void _showUpdateStumpDialog(BuildContext context, StumpPathway pathway) {
    final patient = _patientFor(pathway.patientId);
    StumpStatus selectedStatus = pathway.status;
    bool boneProminence = pathway.boneProminencePresent;
    int phantomPain = pathway.phantomPainSeverity ?? 0;
    final notesCtrl = TextEditingController(text: pathway.notes ?? '');

    showDialog(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Row(
            children: [
              Icon(ClinicalModule.stumpRevision.definition.icon,
                  size: 20, color: ClinicalModule.stumpRevision.definition.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Update Residual Limb · ${patient?.name ?? "Patient"}',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Rehab Phase',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                DropdownButtonFormField<StumpStatus>(
                  initialValue: selectedStatus,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: StumpStatus.values
                      .map((s) => DropdownMenuItem(
                            value: s,
                            child: Text(s.displayName, style: const TextStyle(fontSize: 13)),
                          ))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDialogState(() => selectedStatus = v);
                  },
                ),
                const SizedBox(height: 14),
                SwitchListTile(
                  title: const Text('Bone Prominence Present',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  subtitle: const Text('Spur or protrusion blocking fitting',
                      style: TextStyle(fontSize: 11, color: Colors.grey)),
                  value: boneProminence,
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  onChanged: (v) => setDialogState(() {
                    boneProminence = v;
                    if (v && selectedStatus != StumpStatus.revisionRequired) {
                      selectedStatus = StumpStatus.revisionRequired;
                    }
                  }),
                ),
                const SizedBox(height: 10),
                Text('Phantom Pain Severity: $phantomPain/10',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                Slider(
                  value: phantomPain.toDouble(),
                  min: 0,
                  max: 10,
                  divisions: 10,
                  label: '$phantomPain',
                  activeColor: phantomPain >= 7
                      ? const Color(0xFFEF4444)
                      : ClinicalModule.stumpRevision.definition.accent,
                  onChanged: (v) => setDialogState(() => phantomPain = v.round()),
                ),
                const SizedBox(height: 10),
                const Text('Clinical Notes',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                TextField(
                  controller: notesCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    hintText: 'e.g. good conical shape, referred to ICRC limb centre',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final updated = pathway.copyWith(
                  status: selectedStatus,
                  boneProminencePresent: boneProminence,
                  phantomPainSeverity: phantomPain,
                  notes: notesCtrl.text.trim().isEmpty ? pathway.notes : notesCtrl.text.trim(),
                  updatedAt: DateTime.now(),
                );
                await patientCtrl.patientRepo.updateStumpPathway(updated);
                if (context.mounted) {
                  Navigator.of(dialogCtx).pop();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Residual limb status updated.'),
                      backgroundColor: Color(0xFF10B981),
                    ),
                  );
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  void _showUpdatePregnancyDialog(BuildContext context, Pregnancy pregnancy) {
    final patient = _patientFor(pregnancy.patientId);
    PregnancyStatus selectedStatus = pregnancy.status;
    final List<String> selectedRisks = List<String>.from(pregnancy.riskFactors);
    final notesCtrl = TextEditingController(text: pregnancy.notes ?? '');

    showDialog(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Row(
            children: [
              Icon(ClinicalModule.maternity.definition.icon,
                  size: 20, color: ClinicalModule.maternity.definition.accent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Update Maternity Care · ${patient?.name ?? "Patient"}',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Pregnancy Status',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  DropdownButtonFormField<PregnancyStatus>(
                    initialValue: selectedStatus,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: PregnancyStatus.values
                        .map((s) => DropdownMenuItem(
                              value: s,
                              child: Text(s.displayName, style: const TextStyle(fontSize: 13)),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setDialogState(() => selectedStatus = v);
                    },
                  ),
                  const SizedBox(height: 14),
                  const Text('High-Risk Obstetric Flags',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: Pregnancy.commonRiskFactors.map((rf) {
                      final has = selectedRisks.contains(rf);
                      return FilterChip(
                        label: Text(rf, style: const TextStyle(fontSize: 11)),
                        selected: has,
                        color: AppChip.fill(context, selected: const Color(0xFFEF4444).withValues(alpha: 0.18)),
                        checkmarkColor: const Color(0xFFEF4444),
                        onSelected: (sel) => setDialogState(() {
                          if (sel) {
                            selectedRisks.add(rf);
                          } else {
                            selectedRisks.remove(rf);
                          }
                        }),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  const Text('Clinical Notes',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  TextField(
                    controller: notesCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      hintText: 'e.g. cephalic, normal fetal movement, booking ultrasound verified',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final updated = pregnancy.copyWith(
                  status: selectedStatus,
                  riskFactors: selectedRisks,
                  notes: notesCtrl.text.trim().isEmpty ? pregnancy.notes : notesCtrl.text.trim(),
                  updatedAt: DateTime.now(),
                  endedAt: selectedStatus != PregnancyStatus.active ? DateTime.now() : null,
                );
                await patientCtrl.patientRepo.updatePregnancy(updated);
                if (context.mounted) {
                  Navigator.of(dialogCtx).pop();
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Maternity record updated.'),
                      backgroundColor: Color(0xFF10B981),
                    ),
                  );
                }
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  // --- Shared furniture ----------------------------------------------------

  Widget _summaryRow(List<_Tile> tiles) => LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth < 700 ? 2 : 4;
          return GridView.count(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisCount: columns,
            // A ratio fixes the height from the width; the text grows.
            childAspectRatio: 2.6 / AppDimensions.textFactor(context),
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            children: tiles,
          );
        },
      );

  Widget _phaseChip(
          String label, bool selected, VoidCallback onTap, Color accent) =>
      ChoiceChip(
        label: Text(label, style: const TextStyle(fontSize: 12)),
        selected: selected,
        color: AppChip.fill(context, selected: accent.withValues(alpha: 0.18)),
        onSelected: (_) => onTap(),
      );
}

class _Tile extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color color;

  const _Tile(this.label, this.value, this.icon, this.color);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 16, color: color),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label.toUpperCase(),
                    style: const TextStyle(
                        fontSize: 9,
                        color: Colors.grey,
                        letterSpacing: 0.6,
                        fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(value,
                      style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: color)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RowChip extends StatelessWidget {
  final String label;
  final Color color;
  final IconData? icon;

  const _RowChip(this.label, this.color, this.icon);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.45)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 11, color: color),
              const SizedBox(width: 4),
            ],
            Text(label,
                style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: color)),
          ],
        ),
      );
}

class _PathwayRow extends StatelessWidget {
  final Color accent;
  final IconData icon;
  final String title;
  final String subtitle;
  final int? waitedDays;
  final String? trailingValue;
  final String? trailingLabel;
  final Color? trailingColor;
  final List<Widget> chips;
  final VoidCallback onTap;
  final VoidCallback? onActionTap;
  final IconData? actionIcon;

  const _PathwayRow({
    required this.accent,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.waitedDays,
    this.trailingValue,
    this.trailingLabel,
    this.trailingColor,
    required this.chips,
    required this.onTap,
    this.onActionTap,
    this.actionIcon,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final stale = (waitedDays ?? 0) >= 180;
    final val = trailingValue ?? (waitedDays != null ? '$waitedDays' : '--');
    final lbl = trailingLabel ?? 'DAYS WAITING';
    final col = trailingColor ?? (stale ? const Color(0xFFEF4444) : null);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0)),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 17, color: accent),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(title,
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.bold)),
                      const SizedBox(height: 2),
                      Text(subtitle,
                          style: const TextStyle(
                              fontSize: 12, color: Colors.grey)),
                      const SizedBox(height: 6),
                      Wrap(spacing: 6, runSpacing: 4, children: chips),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(val,
                        style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: col)),
                    Text(lbl,
                        style: const TextStyle(
                            fontSize: 8.5,
                            color: Colors.grey,
                            letterSpacing: 0.5,
                            fontWeight: FontWeight.w600)),
                  ],
                ),
                if (onActionTap != null) ...[
                  const SizedBox(width: 8),
                  IconButton(
                    icon: Icon(actionIcon ?? LucideIcons.settings2, size: 16),
                    onPressed: onActionTap,
                    tooltip: 'Update Record',
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  final String message;
  const _Empty(this.message);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 40),
        child: Center(
          child: Text(message,
              style: const TextStyle(fontSize: 13, color: Colors.grey)),
        ),
      );
}
