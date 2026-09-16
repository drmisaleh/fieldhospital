import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/routes/app_links.dart';
import '../../../../data/models/clinical_module.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/stoma_pathway.dart';
import '../../../../data/models/stump_pathway.dart';
import '../../patient/controllers/patient_controller.dart';

/// The waiting lists a longitudinal pathway makes possible.
///
/// Every other portal answers "who is in front of me now". This one answers
/// the question an encounter-scoped record cannot: who is the hospital still
/// carrying between visits. A stoma formed at a laparotomy in January is
/// nobody's problem on any ward until somebody books its takedown, and until
/// now nothing in the app could list those patients at all.
///
/// The order is the point. Patients whose contrast study came back clear can
/// be booked today and come first; after them, whoever has waited longest.
/// That is the order a surgeon builds a list in.
class PathwaysPortalTab extends StatefulWidget {
  const PathwaysPortalTab({super.key});

  @override
  State<PathwaysPortalTab> createState() => _PathwaysPortalTabState();
}

enum _PathwayList { stoma, stump }

class _PathwaysPortalTabState extends State<PathwaysPortalTab> {
  final PatientController patientCtrl = Get.find<PatientController>();

  _PathwayList _list = _PathwayList.stoma;
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  /// null = every phase.
  StomaStatus? _stomaPhase;
  StumpStatus? _stumpPhase;

  static final _date = DateFormat('d MMM yyyy');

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
  void _open(String patientId, EncounterTab tab) {
    ClinicalService? open;
    for (final e in patientCtrl.allEncounters) {
      if (e.patientId != patientId || e.dischargeDateTime != null) continue;
      if (open == null || e.timestamp.isAfter(open.timestamp)) open = e;
    }
    if (open != null) {
      context.go(AppLinks.encounter(open.id, tab: tab));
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
      final stoma = _stomaRows();
      final stump = _stumpRows();

      return SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Pathways', style: theme.textTheme.headlineMedium),
            const SizedBox(height: 8),
            const Text(
              'Patients the hospital is still carrying between visits: stomas '
              'waiting to be closed, and residual limbs on their way to a '
              'prosthesis.',
              style: TextStyle(color: Colors.grey),
            ),
            const SizedBox(height: 20),
            _listPicker(stoma.length, stump.length),
            const SizedBox(height: 16),
            TextField(
              controller: _searchCtrl,
              onChanged: (v) => setState(() => _query = v.trim()),
              decoration: InputDecoration(
                hintText: 'Search by patient name or ID',
                prefixIcon: const Icon(LucideIcons.search, size: 18),
                isDense: true,
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
            ),
            const SizedBox(height: 16),
            if (_list == _PathwayList.stoma)
              ..._buildStoma(stoma)
            else
              ..._buildStump(stump),
          ],
        ),
      );
    });
  }

  Widget _listPicker(int stomaCount, int stumpCount) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ChoiceChip(
          avatar: Icon(ClinicalModule.stomaClosure.definition.icon,
              size: 15, color: ClinicalModule.stomaClosure.definition.accent),
          label: Text('Stoma takedown ($stomaCount)'),
          selected: _list == _PathwayList.stoma,
          selectedColor: ClinicalModule.stomaClosure.definition.accent
              .withValues(alpha: 0.18),
          onSelected: (_) => setState(() => _list = _PathwayList.stoma),
        ),
        ChoiceChip(
          avatar: Icon(ClinicalModule.stumpRevision.definition.icon,
              size: 15, color: ClinicalModule.stumpRevision.definition.accent),
          label: Text('Prosthetic fitting ($stumpCount)'),
          selected: _list == _PathwayList.stump,
          selectedColor: ClinicalModule.stumpRevision.definition.accent
              .withValues(alpha: 0.18),
          onSelected: (_) => setState(() => _list = _PathwayList.stump),
        ),
      ],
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
              () => setState(() => _stomaPhase = null), accent),
          for (final s in StomaStatus.values)
            if (s != StomaStatus.closed)
              _phaseChip(s.displayName, _stomaPhase == s,
                  () => setState(() => _stomaPhase = s), accent),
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
      onTap: () => _open(pathway.patientId, EncounterTab.stoma),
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
              () => setState(() => _stumpPhase = null), accent),
          for (final s in StumpStatus.values)
            _phaseChip(s.displayName, _stumpPhase == s,
                () => setState(() => _stumpPhase = s), accent),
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
      onTap: () => _open(pathway.patientId, EncounterTab.stump),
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
            childAspectRatio: 2.6,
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
        selectedColor: accent.withValues(alpha: 0.18),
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
  final int waitedDays;
  final List<Widget> chips;
  final VoidCallback onTap;

  const _PathwayRow({
    required this.accent,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.waitedDays,
    required this.chips,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Six months is when a takedown stops being a plan and starts being a
    // patient nobody has looked at.
    final stale = waitedDays >= 180;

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
                    Text('$waitedDays',
                        style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: stale ? const Color(0xFFEF4444) : null)),
                    const Text('DAYS WAITING',
                        style: TextStyle(
                            fontSize: 8.5,
                            color: Colors.grey,
                            letterSpacing: 0.5,
                            fontWeight: FontWeight.w600)),
                  ],
                ),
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
