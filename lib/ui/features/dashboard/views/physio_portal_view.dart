import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/routes/app_links.dart';
import '../../../../app/routes/app_routes.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_module.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/physio_episode.dart';
import '../../../../data/models/physio_session.dart';
import '../../../../data/models/therapy_group_session.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import '../../workspace/widgets/remembers_portal_view.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';

/// The physiotherapist's own screen.
///
/// The pathways portal answers "who is the hospital still carrying". This one
/// answers the two questions a therapist actually starts the day with: who has
/// been referred to me, and who am I already treating. That is the lab
/// portal's shape rather than the registry's, which is why it is its own
/// route rather than a fourth row over there.
///
/// Tapping a row opens the patient's chart — or, when there is no visit open,
/// their profile. For this portal that fallback is the *common* path, not the
/// exception: a course of physiotherapy runs between encounters by design.
class PhysioPortalTab extends StatefulWidget {
  const PhysioPortalTab({super.key});

  @override
  State<PhysioPortalTab> createState() => _PhysioPortalTabState();
}

enum _PhysioList { referrals, caseload, groups, today }

class _PhysioPortalTabState extends State<PhysioPortalTab>
    with RemembersPortalView {
  final PatientController patientCtrl = Get.find<PatientController>();

  _PhysioList _list = _PhysioList.referrals;
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  // Memoised in initState, never bound from build.
  late final Stream<List<ConsultationActionOrder>> _referralStream;
  late final Stream<List<PhysioSession>> _todayStream;
  late final Stream<List<TherapyGroupSession>> _groupStream;

  static final _date = DateFormat('d MMM yyyy');
  static final _time = DateFormat('HH:mm');

  Color get _accent => ClinicalModule.physiotherapy.definition.accent;

  bool get _canRecord {
    if (!Get.isRegistered<AuthController>()) return false;
    return Get.find<AuthController>().can(AppPermissions.recordPhysioSession);
  }

  @override
  void initState() {
    super.initState();
    final repo = patientCtrl.patientRepo;
    _referralStream = LiveFeeds.stream('Discipline referrals', () => repo.getDisciplineReferralsStream(
        ConsultSpecialty.physiotherapy.wire));
    final now = DateTime.now();
    _todayStream = LiveFeeds.stream('Recent physio sessions', () => repo
        .getRecentPhysioSessionsStream(DateTime(now.year, now.month, now.day)));
    // A month back: a class list is read to see what has been running, not
    // just what ran this morning.
    _groupStream = LiveFeeds.stream('Therapy group sessions', () => repo.getTherapyGroupSessionsStream(
        TherapyDiscipline.physio,
        since: DateTime(now.year, now.month, now.day)
            .subtract(const Duration(days: 30))));
  }

  bool _searchRestored = false;

  /// Show [list] and write it into the URL, which the tab returns to.
  void _showList(_PhysioList list) {
    setState(() => _list = list);
    try {
      context.replace(Uri(
        path: Routes.PHYSIO_PORTAL,
        queryParameters: {'list': list.name},
      ).toString());
    } catch (_) {
      // Without GoRouter (isolated widget tests) there is no URL to keep.
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_searchRestored) {
      _searchRestored = true;
      // The search box is not in the URL: it is usually a patient's name.
      _searchCtrl.text = portalMemory.search;
      _query = portalMemory.search.trim();
    }
    try {
      final param = GoRouterState.of(context).uri.queryParameters['list'];
      final wanted = switch (param) {
        'caseload' => _PhysioList.caseload,
        'groups' => _PhysioList.groups,
        'today' => _PhysioList.today,
        'referrals' => _PhysioList.referrals,
        _ => null,
      };
      if (wanted != null && wanted != _list) _list = wanted;
    } catch (_) {
      // Safe fallback when mounted without GoRouter, as the pathways portal
      // does — it is what lets this mount in an isolated widget test.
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

  bool _matches(Patient? patient, String extra) {
    if (_query.isEmpty) return true;
    final q = _query.toLowerCase();
    return (patient?.matchesSearch(q) ?? false) ||
        extra.toLowerCase().contains(q);
  }

  /// The chart when a visit is open, the profile when it is not.
  void _open(String patientId) {
    final open = chartForModule(
        patientCtrl.allEncounters, patientId, ClinicalModule.physiotherapy);
    if (open != null) {
      context.go(
          AppLinks.encounterModule(open.id, ClinicalModule.physiotherapy));
    } else {
      context.go(AppLinks.patient(patientId));
    }
  }

  /// Accepting a referral opens the course. Deliberately a human step: with
  /// one physiotherapist to eighty beds, "accept, defer or decline with
  /// advice" is the real workflow, and auto-creating an episode would fill
  /// the caseload with patients nobody is treating.
  Future<void> _accept(ConsultationActionOrder referral) async {
    final existing = patientCtrl.openPhysioEpisodesFor(referral.patientId);
    if (existing.isNotEmpty) {
      AppToast.snackbar('Already on the caseload',
          'This patient has an open course. Add the reason to it rather than '
          'starting a second one.');
      return;
    }
    final stumps = patientCtrl.openStumpPathwaysFor(referral.patientId);
    final now = DateTime.now();
    await patientCtrl.patientRepo.addPhysioEpisode(PhysioEpisode(
      id: '',
      patientId: referral.patientId,
      status: PhysioStatus.assessed,
      primaryNeed: stumps.isNotEmpty
          ? PhysioPrimaryNeed.amputation
          : PhysioPrimaryNeed.other,
      referralActionId: referral.id,
      stumpPathwayId: stumps.length == 1 ? stumps.single.id : null,
      openedEncounterId: referral.encounterId,
      createdAt: now,
    ));
    if (!mounted) return;
    AppToast.snackbar('Referral accepted', 'A course has been opened.');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return StreamBuilder<List<ConsultationActionOrder>>(
      stream: _referralStream,
      builder: (context, referralSnap) {
        return StreamBuilder<List<TherapyGroupSession>>(
          stream: _groupStream,
          builder: (context, groupSnap) {
        return StreamBuilder<List<PhysioSession>>(
          stream: _todayStream,
          builder: (context, todaySnap) {
            return Obx(() {
              final episodes = patientCtrl.openPhysioEpisodes.toList();
              final answered = {
                for (final e in episodes)
                  if (e.referralActionId != null) e.referralActionId!,
              };
              // A referral whose course is already open is not a queue item.
              final referrals = (referralSnap.data ?? const [])
                  .where((r) => !answered.contains(r.id))
                  .where((r) => _matches(_patientFor(r.patientId), r.reason))
                  .toList();
              final today = (todaySnap.data ?? const []).toList();
              final groups = (groupSnap.data ?? const []).toList();

              return SingleChildScrollView(
                controller: rememberedScroll('page'),
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Physiotherapy',
                        style: theme.textTheme.headlineMedium),
                    const SizedBox(height: 8),
                    const Text(
                      'Referrals waiting, the courses currently being carried, '
                      'and what was recorded today. A course runs between '
                      'visits, so most of these patients have no encounter '
                      'open.',
                      style: TextStyle(color: Colors.grey),
                    ),
                    const SizedBox(height: 20),
                    _metrics(episodes, referrals.length, today.length),
                    const SizedBox(height: 16),
                    _listPicker(referrals.length, episodes.length,
                        groups.length, today.length),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _searchCtrl,
                      onChanged: (v) {
                        portalMemory.search = v;
                        setState(() => _query = v.trim());
                      },
                      decoration: InputDecoration(
                        hintText: 'Search by patient name, ID or reason',
                        prefixIcon: const Icon(LucideIcons.search, size: 18),
                        isDense: true,
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (_list == _PhysioList.referrals)
                      ..._buildReferrals(referrals)
                    else if (_list == _PhysioList.caseload)
                      ..._buildCaseload(episodes)
                    else if (_list == _PhysioList.groups)
                      ..._buildGroups(groups)
                    else
                      ..._buildToday(today),
                  ],
                ),
              );
            });
          },
        );
          },
        );
      },
    );
  }

  Widget _metrics(List<PhysioEpisode> episodes, int referrals, int today) {
    final now = DateTime.now();
    final overdue = episodes.where((e) => e.isOverdue(now)).length;
    return LayoutBuilder(
      builder: (context, constraints) => GridView.count(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        crossAxisCount: constraints.maxWidth < 700 ? 2 : 4,
        // A ratio fixes the height from the width; the text grows.
        childAspectRatio: 2.6 / AppDimensions.textFactor(context),
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        children: [
          _Tile('New referrals', '$referrals', LucideIcons.inbox, _accent),
          _Tile('Active caseload', '${episodes.length}',
              LucideIcons.activity, _accent),
          _Tile('Review overdue', '$overdue', LucideIcons.triangleAlert,
              overdue > 0 ? const Color(0xFFEF4444) : Colors.grey),
          _Tile('Seen today', '$today', LucideIcons.checkCheck,
              const Color(0xFF10B981)),
        ],
      ),
    );
  }

  Widget _listPicker(int referrals, int caseload, int groups, int today) =>
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _chip('Referrals ($referrals)', _PhysioList.referrals),
          _chip('Caseload ($caseload)', _PhysioList.caseload),
          _chip('Groups ($groups)', _PhysioList.groups),
          _chip('Today ($today)', _PhysioList.today),
        ],
      );

  Widget _chip(String label, _PhysioList list) => ChoiceChip(
        label: Text(label),
        selected: _list == list,
        color: AppChip.fill(context, selected: _accent.withValues(alpha: 0.18)),
        onSelected: (_) => _showList(list),
      );

  // --- Referrals -----------------------------------------------------------

  List<Widget> _buildReferrals(List<ConsultationActionOrder> rows) {
    if (rows.isEmpty) {
      return [
        const _Empty('No physiotherapy referrals waiting.'),
      ];
    }
    return [
      for (final r in rows)
        _Row(
          accent: _accent,
          title: _patientFor(r.patientId)?.name ?? 'Unknown patient',
          subtitle: r.reason,
          // Oldest first, so the wait is the thing worth showing.
          meta: 'Referred ${_date.format(r.createdAt)}'
              '${r.urgency != 'routine' ? ' · ${r.urgency}' : ''}',
          onTap: () => _open(r.patientId),
          trailing: _canRecord
              ? FilledButton.tonal(
                  onPressed: () => _accept(r),
                  child: const Text('Accept'),
                )
              : null,
        ),
    ];
  }

  // --- Caseload ------------------------------------------------------------

  List<Widget> _buildCaseload(List<PhysioEpisode> all) {
    final now = DateTime.now();
    final rows = all
        .where((e) => _matches(_patientFor(e.patientId),
            e.primaryNeed.displayName))
        .toList();

    // Clinical priority: whoever is overdue for review leads, then the
    // newest amputations and cord injuries — the two needs where a delay
    // costs function that does not come back — then the rest.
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
      final aDue = a.nextContactDue;
      final bDue = b.nextContactDue;
      if (aDue != null && bDue != null) return aDue.compareTo(bDue);
      if (aDue != null) return -1;
      if (bDue != null) return 1;
      return b.createdAt.compareTo(a.createdAt);
    });

    if (rows.isEmpty) return [const _Empty('No courses open.')];

    return [
      for (final e in rows)
        _Row(
          accent: _accent,
          title: _patientFor(e.patientId)?.name ?? 'Unknown patient',
          subtitle:
              '${e.primaryNeed.displayName} · ${e.status.displayName}',
          meta: e.nextContactDue == null
              ? 'No review booked'
              : 'Review ${_date.format(e.nextContactDue!)}',
          warn: e.isOverdue(now),
          onTap: () => _open(e.patientId),
        ),
    ];
  }

  // --- Groups --------------------------------------------------------------

  List<Widget> _buildGroups(List<TherapyGroupSession> rows) {
    return [
      if (_canRecord)
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: FilledButton.tonalIcon(
              onPressed: _composeGroup,
              icon: const Icon(LucideIcons.plus, size: 16),
              label: const Text('Record a class'),
            ),
          ),
        ),
      if (rows.isEmpty)
        const _Empty('No classes recorded in the last month.')
      else
        for (final g in rows)
          _Row(
            accent: _accent,
            title: g.title,
            subtitle: [
              g.groupType.displayName,
              // The headcount is the number most group work generates, and
              // often the only one: a class list is the exception.
              '${g.attendeeCount} attended',
              if (g.location != null) g.location!,
            ].join(' \u00b7 '),
            meta: [
              _date.format(g.heldAt),
              if (g.facilitatorName != null) g.facilitatorName!,
            ].join(' \u00b7 '),
            onTap: () {},
          ),
    ];
  }

  /// Recording a class takes four fields, because in practice it is done
  /// standing up after the session with people still leaving the room.
  Future<void> _composeGroup() async {
    final titleCtrl = TextEditingController();
    final countCtrl = TextEditingController(text: '0');
    final locationCtrl = TextEditingController();
    var type = TherapyGroupType.gaitClass;

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: const Text('Record a class'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(
                      labelText: 'What was it?', isDense: true),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<TherapyGroupType>(
                  initialValue: type,
                  isExpanded: true,
                  decoration:
                      const InputDecoration(labelText: 'Kind', isDense: true),
                  items: TherapyGroupType.forDiscipline(
                          TherapyDiscipline.physio)
                      .map((t) => DropdownMenuItem(
                          value: t,
                          child: Text(t.displayName,
                              style: const TextStyle(fontSize: 13))))
                      .toList(),
                  onChanged: (v) => setLocal(() => type = v ?? type),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: countCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                      labelText: 'How many came?', isDense: true),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: locationCtrl,
                  decoration: const InputDecoration(
                      labelText: 'Where?', isDense: true),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Record')),
          ],
        ),
      ),
    );

    if (saved != true || !mounted) return;
    final title = titleCtrl.text.trim();
    if (title.isEmpty) {
      AppToast.snackbar('Give it a name', 'A class with no name is hard to '
          'find again.');
      return;
    }

    final now = DateTime.now();
    await patientCtrl.patientRepo.addTherapyGroupSession(TherapyGroupSession(
      id: '',
      discipline: TherapyDiscipline.physio,
      title: title,
      groupType: type,
      heldAt: now,
      location: locationCtrl.text.trim().isEmpty
          ? null
          : locationCtrl.text.trim(),
      attendeeCount: int.tryParse(countCtrl.text.trim()) ?? 0,
      facilitatorName:
          Get.isRegistered<AuthController>()
              ? Get.find<AuthController>().user.value?.name
              : null,
      createdAt: now,
    ));
    if (!mounted) return;
    AppToast.snackbar('Class recorded',
        'Name anyone whose course it counts towards from their chart.');
  }

  // --- Today ---------------------------------------------------------------

  List<Widget> _buildToday(List<PhysioSession> all) {
    final rows = all
        .where((s) => _matches(_patientFor(s.patientId),
            s.sessionType.displayName))
        .toList();
    if (rows.isEmpty) {
      return [const _Empty('Nothing recorded today yet.')];
    }
    return [
      for (final s in rows)
        _Row(
          accent: _accent,
          title: _patientFor(s.patientId)?.name ?? 'Unknown patient',
          subtitle: [
            s.sessionType.displayName,
            if (!s.attendance.wasSeen) s.attendance.displayName,
            if (s.mobilityLevel != null) s.mobilityLevel!.displayName,
          ].join(' · '),
          meta: [
            _time.format(s.sessionAt),
            if (s.recordedByName != null) s.recordedByName!,
            // Said out loud rather than hidden: a session with no visit open
            // is the normal case here, not a missing link.
            if (s.isFreestanding) 'no encounter',
          ].join(' · '),
          onTap: () => _open(s.patientId),
        ),
    ];
  }
}

class _Empty extends StatelessWidget {
  final String message;
  const _Empty(this.message);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 32),
        child: Center(
          child: Text(message,
              style: const TextStyle(color: Colors.grey, fontSize: 13)),
        ),
      );
}

class _Row extends StatelessWidget {
  final Color accent;
  final String title;
  final String subtitle;
  final String meta;
  final bool warn;
  final VoidCallback onTap;
  final Widget? trailing;

  const _Row({
    required this.accent,
    required this.title,
    required this.subtitle,
    required this.meta,
    required this.onTap,
    this.warn = false,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: warn
              ? const Color(0xFFEF4444).withValues(alpha: 0.5)
              : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
        ),
      ),
      child: ListTile(
        onTap: onTap,
        leading: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(ClinicalModule.physiotherapy.definition.icon,
              size: 16, color: accent),
        ),
        title: Text(title,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(subtitle, style: const TextStyle(fontSize: 12)),
            Text(meta,
                style: TextStyle(
                    fontSize: 11,
                    color: warn ? const Color(0xFFEF4444) : Colors.grey)),
          ],
        ),
        trailing: trailing,
      ),
    );
  }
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
                Text(value,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.bold)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
