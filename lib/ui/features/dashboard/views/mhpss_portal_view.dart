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
import '../../../../data/models/mhpss_catalog.dart';
import '../../../../data/models/mhpss_episode.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/therapy_group_session.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import '../../workspace/widgets/remembers_portal_view.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';

/// The counsellor's own screen.
///
/// Everything this lists is already filtered by the database: a confidential
/// episode reaches this list only if the person looking is MHPSS or the named
/// safety contact. So the counts are honest for whoever is reading them, and
/// there is no client-side hiding to get wrong.
///
/// Ordered by danger. Imminent risk leads, then concern, then whoever is
/// overdue. A caseload is read from the top and abandoned, and this is the
/// one in this app where that matters most.
class MhpssPortalTab extends StatefulWidget {
  const MhpssPortalTab({super.key});

  @override
  State<MhpssPortalTab> createState() => _MhpssPortalTabState();
}

enum _MhpssList { referrals, caseload, groups }

class _MhpssPortalTabState extends State<MhpssPortalTab>
    with RemembersPortalView {
  final PatientController patientCtrl = Get.find<PatientController>();

  _MhpssList _list = _MhpssList.caseload;
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  late final Stream<List<ConsultationActionOrder>> _referralStream;
  late final Stream<List<TherapyGroupSession>> _groupStream;

  static final _date = DateFormat('d MMM yyyy');

  Color get _accent => ClinicalModule.mhpss.definition.accent;

  bool get _canRecord {
    if (!Get.isRegistered<AuthController>()) return false;
    return Get.find<AuthController>().can(AppPermissions.recordMhpssSession);
  }

  @override
  void initState() {
    super.initState();
    final repo = patientCtrl.patientRepo;
    _referralStream =
        LiveFeeds.stream('Discipline referrals', () => repo.getDisciplineReferralsStream(ConsultSpecialty.mhpss.wire));
    final now = DateTime.now();
    _groupStream = LiveFeeds.stream('Therapy group sessions', () => repo.getTherapyGroupSessionsStream(
      TherapyDiscipline.mhpss,
      since: DateTime(now.year, now.month, now.day)
          .subtract(const Duration(days: 30)),
    ));
  }

  bool _searchRestored = false;

  /// Show [list] and write it into the URL, which the tab returns to.
  void _showList(_MhpssList list) {
    setState(() => _list = list);
    try {
      context.replace(Uri(
        path: Routes.MHPSS_PORTAL,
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
        'referrals' => _MhpssList.referrals,
        'caseload' => _MhpssList.caseload,
        'groups' => _MhpssList.groups,
        _ => null,
      };
      if (wanted != null && wanted != _list) _list = wanted;
    } catch (_) {
      // Mounted without a router, as the pathways portal also allows.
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

  /// The chart the patient's MHPSS work is on, or their profile between
  /// visits.
  void _open(String patientId) {
    final open = chartForModule(
        patientCtrl.allEncounters, patientId, ClinicalModule.mhpss);
    if (open != null) {
      context.go(AppLinks.encounter(open.id, tab: EncounterTab.mhpss));
    } else {
      context.go(AppLinks.patient(patientId));
    }
  }

  Future<void> _accept(ConsultationActionOrder referral) async {
    final existing = patientCtrl.openMhpssEpisodesFor(referral.patientId);
    if (existing.isNotEmpty) {
      AppToast.snackbar('Already engaged',
          'This patient has an open episode. Add the concern to it rather '
          'than opening a second.');
      return;
    }
    final now = DateTime.now();
    await patientCtrl.patientRepo.addMhpssEpisode(MhpssEpisode(
      id: '',
      patientId: referral.patientId,
      status: MhpssStatus.engaged,
      entryRoute: MhpssEntryRoute.clinicalReferral,
      referralActionId: referral.id,
      openedEncounterId: referral.encounterId,
      createdAt: now,
    ));
    if (!mounted) return;
    AppToast.snackbar('Referral accepted',
        'An episode is open. Answer the risk question at the first contact.');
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
            return Obx(() {
              final episodes = patientCtrl.openMhpssEpisodes.toList();
              final answered = {
                for (final e in episodes)
                  if (e.referralActionId != null) e.referralActionId!,
              };
              final referrals = (referralSnap.data ?? const [])
                  .where((r) => !answered.contains(r.id))
                  .where((r) => _matches(_patientFor(r.patientId), r.reason))
                  .toList();
              final groups = (groupSnap.data ?? const []).toList();

              return SingleChildScrollView(
                controller: rememberedScroll('page'),
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Mental health & psychosocial support',
                        style: theme.textTheme.headlineMedium),
                    const SizedBox(height: 8),
                    const Text(
                      'Referrals waiting, the episodes being carried, and the '
                      'groups run in the last month. Ordered by risk.',
                      style: TextStyle(color: Colors.grey),
                    ),
                    const SizedBox(height: 20),
                    _metrics(episodes, referrals.length, groups.length),
                    const SizedBox(height: 16),
                    _listPicker(
                        referrals.length, episodes.length, groups.length),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _searchCtrl,
                      onChanged: (v) {
                        portalMemory.search = v;
                        setState(() => _query = v.trim());
                      },
                      decoration: InputDecoration(
                        hintText: 'Search by patient name or ID',
                        prefixIcon: const Icon(LucideIcons.search, size: 18),
                        isDense: true,
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (_list == _MhpssList.referrals)
                      ..._buildReferrals(referrals)
                    else if (_list == _MhpssList.caseload)
                      ..._buildCaseload(episodes)
                    else
                      ..._buildGroups(groups),
                  ],
                ),
              );
            });
          },
        );
      },
    );
  }

  Widget _metrics(List<MhpssEpisode> episodes, int referrals, int groups) {
    final now = DateTime.now();
    final imminent = episodes
        .where((e) => e.riskLevel == MhpssRiskLevel.imminent)
        .length;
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
          // The tile that leads, because it is the one somebody is looking
          // for when they open this at two in the morning.
          _Tile('At imminent risk', '$imminent', LucideIcons.triangleAlert,
              imminent > 0 ? const Color(0xFFDC2626) : Colors.grey),
          _Tile('Open episodes', '${episodes.length}',
              LucideIcons.heartHandshake, _accent),
          _Tile('Contact overdue', '$overdue', LucideIcons.clock,
              overdue > 0 ? const Color(0xFFF59E0B) : Colors.grey),
          _Tile('Referrals waiting', '$referrals', LucideIcons.inbox, _accent),
        ],
      ),
    );
  }

  Widget _listPicker(int referrals, int caseload, int groups) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _chip('Caseload ($caseload)', _MhpssList.caseload),
          _chip('Referrals ($referrals)', _MhpssList.referrals),
          _chip('Groups ($groups)', _MhpssList.groups),
        ],
      );

  Widget _chip(String label, _MhpssList list) => ChoiceChip(
        label: Text(label),
        selected: _list == list,
        color: AppChip.fill(context, selected: _accent.withValues(alpha: 0.18)),
        onSelected: (_) => _showList(list),
      );

  // --- Caseload ------------------------------------------------------------

  List<Widget> _buildCaseload(List<MhpssEpisode> all) {
    final now = DateTime.now();
    final rows = all
        .where((e) => _matches(_patientFor(e.patientId),
            MhpssCatalog.labelsFor(
                    MhpssCatalog.concerns, e.presentingConcerns)
                .join(' ')))
        .toList();

    // Danger first, and within it whoever has waited longest for contact.
    rows.sort((a, b) {
      final byRisk = b.riskLevel.severity.compareTo(a.riskLevel.severity);
      if (byRisk != 0) return byRisk;
      final aOver = a.isOverdue(now), bOver = b.isOverdue(now);
      if (aOver != bOver) return aOver ? -1 : 1;
      final aDue = a.nextContactDue, bDue = b.nextContactDue;
      if (aDue != null && bDue != null) return aDue.compareTo(bDue);
      if (aDue != null) return -1;
      if (bDue != null) return 1;
      return a.createdAt.compareTo(b.createdAt);
    });

    if (rows.isEmpty) return [const _Empty('No episodes open.')];

    return [
      for (final e in rows)
        _Row(
          accent: _accent,
          title: _patientFor(e.patientId)?.name ?? 'Unknown patient',
          subtitle: [
            e.status.displayName,
            if (e.presentingConcerns.isNotEmpty)
              MhpssCatalog.labelFor(
                  MhpssCatalog.concerns, e.presentingConcerns.first),
          ].join(' · '),
          meta: [
            'Risk ${e.riskLevel.displayName.toLowerCase()}',
            if (e.nextContactDue != null)
              'next ${_date.format(e.nextContactDue!)}'
            else
              'no contact booked',
          ].join(' · '),
          warn: e.riskLevel.isActionable || e.isOverdue(now),
          badge: e.isConfidential ? 'Confidential' : null,
          onTap: () => _open(e.patientId),
        ),
    ];
  }

  // --- Referrals -----------------------------------------------------------

  List<Widget> _buildReferrals(List<ConsultationActionOrder> rows) {
    if (rows.isEmpty) return [const _Empty('No MHPSS referrals waiting.')];
    return [
      for (final r in rows)
        _Row(
          accent: _accent,
          title: _patientFor(r.patientId)?.name ?? 'Unknown patient',
          subtitle: r.reason,
          meta: 'Referred ${_date.format(r.createdAt)}',
          onTap: () => _open(r.patientId),
          trailing: _canRecord
              ? FilledButton.tonal(
                  onPressed: () => _accept(r), child: const Text('Accept'))
              : null,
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
              label: const Text('Record a group'),
            ),
          ),
        ),
      if (rows.isEmpty)
        const _Empty('No groups recorded in the last month.')
      else
        for (final g in rows)
          _Row(
            accent: _accent,
            title: g.title,
            subtitle: [
              g.groupType.displayName,
              // Usually the only number group work generates.
              '${g.attendeeCount} attended',
              if (g.location != null) g.location!,
            ].join(' · '),
            meta: [
              _date.format(g.heldAt),
              if (g.facilitatorName != null) g.facilitatorName!,
            ].join(' · '),
            onTap: () {},
          ),
    ];
  }

  Future<void> _composeGroup() async {
    final titleCtrl = TextEditingController();
    final countCtrl = TextEditingController(text: '0');
    final locationCtrl = TextEditingController();
    var type = TherapyGroupType.psychoeducation;

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocal) => AlertDialog(
          title: const Text('Record a group'),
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
                  items: TherapyGroupType.forDiscipline(TherapyDiscipline.mhpss)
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
                const SizedBox(height: 10),
                const Text(
                  'Most groups have no patient list, and that is a complete '
                  'record. Name somebody only when it counts towards their '
                  'own episode.',
                  style: TextStyle(fontSize: 11, color: Colors.grey),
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
      AppToast.snackbar('Give it a name',
          'A group with no name is hard to find again.');
      return;
    }

    final now = DateTime.now();
    await patientCtrl.patientRepo.addTherapyGroupSession(TherapyGroupSession(
      id: '',
      discipline: TherapyDiscipline.mhpss,
      title: title,
      groupType: type,
      heldAt: now,
      location:
          locationCtrl.text.trim().isEmpty ? null : locationCtrl.text.trim(),
      attendeeCount: int.tryParse(countCtrl.text.trim()) ?? 0,
      facilitatorName: Get.isRegistered<AuthController>()
          ? Get.find<AuthController>().user.value?.name
          : null,
      createdAt: now,
    ));
    if (!mounted) return;
    AppToast.snackbar('Group recorded', 'Name anyone it counts towards from '
        'their own chart.');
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
  final String? badge;
  final VoidCallback onTap;
  final Widget? trailing;

  const _Row({
    required this.accent,
    required this.title,
    required this.subtitle,
    required this.meta,
    required this.onTap,
    this.warn = false,
    this.badge,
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
              ? const Color(0xFFDC2626).withValues(alpha: 0.5)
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
          child: Icon(ClinicalModule.mhpss.definition.icon,
              size: 16, color: accent),
        ),
        title: Row(
          children: [
            Flexible(
              child: Text(title,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontWeight: FontWeight.w600, fontSize: 14)),
            ),
            if (badge != null) ...[
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF7C3AED).withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(badge!,
                    style: const TextStyle(
                        fontSize: 10, color: Color(0xFF7C3AED))),
              ),
            ],
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(subtitle, style: const TextStyle(fontSize: 12)),
            Text(meta,
                style: TextStyle(
                    fontSize: 11,
                    color: warn ? const Color(0xFFDC2626) : Colors.grey)),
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
