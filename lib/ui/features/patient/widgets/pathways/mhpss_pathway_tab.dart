import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/app_permissions.dart';
import '../../../../../data/models/clinical_module.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/mhpss_catalog.dart';
import '../../../../../data/models/mhpss_episode.dart';
import '../../../../../data/models/mhpss_safety_plan.dart';
import '../../../../../data/models/mhpss_session.dart';
import '../../../../../data/models/mhpss_session_note.dart';
import '../../../../../data/models/patient.dart';
import '../../../../../data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../../../common/widgets/app_toast.dart';
import '../../controllers/patient_controller.dart';
import '../charts/pathway_chart_scaffold.dart';
import 'pathway_lens.dart';

/// The MHPSS lens.
///
/// This is the one tab in the app whose content depends on who is looking,
/// and the difference is deliberate rather than defensive. Everyone sees the
/// shape of the work: that this patient is being supported, how often, what
/// the risk is, and what the safety plan says. Only MHPSS staff see what was
/// said, and in this phase nobody does — the narrative has no table yet.
///
/// Where a sealed note will exist, the contact shows a lock rather than
/// nothing. Absence of a note and absence of permission look identical from
/// here, and a clinician who cannot tell a complete record from an incomplete
/// one cannot know to ask.
class MhpssPathwayTab extends StatefulWidget {
  final Patient patient;
  final ClinicalService encounter;

  const MhpssPathwayTab({
    super.key,
    required this.patient,
    required this.encounter,
  });

  @override
  State<MhpssPathwayTab> createState() => _MhpssPathwayTabState();
}

class _MhpssPathwayTabState extends State<MhpssPathwayTab> {
  final DatabaseService _db = Get.find<DatabaseService>();
  final AuthController _auth = Get.find<AuthController>();

  String? _selectedEpisodeId;

  String? _boundEpisodeId;
  StreamSubscription<List<MhpssSession>>? _sessionSub;
  StreamSubscription<List<MhpssSafetyPlan>>? _planSub;
  List<MhpssSession> _sessions = const [];
  List<MhpssSafetyPlan> _plans = const [];
  Worker? _episodeWorker;

  /// Narratives this user has opened, by contact id.
  ///
  /// Nothing is prefetched. Each one is a deliberate act that writes a row to
  /// mhpss_note_access_log, so opening a file leaves a trace and opening all
  /// of them leaves several — which is the behaviour an access log exists to
  /// make visible.
  final Map<String, MhpssSessionNote> _revealed = {};
  final Set<String> _revealing = {};

  bool get _canRecord =>
      !widget.encounter.isClosed && _auth.can(AppPermissions.recordMhpssSession);

  /// Whether this user is inside the seal.
  ///
  /// A plain [AuthController.can] now, because it no longer lets an
  /// administrator through: 20260922900000 removed that short-circuit from
  /// both sides. The database is still what decides — this only keeps the
  /// chart from offering a button it would refuse.
  bool get _isMhpssStaff => _auth.can(AppPermissions.readMhpssNote);

  static final _date = DateFormat('d MMM yyyy');
  static final _dateTime = DateFormat('d MMM, HH:mm');

  @override
  void initState() {
    super.initState();
    final ctrl = Get.find<PatientController>();
    _rebind(ctrl);
    _episodeWorker = ever(ctrl.openMhpssEpisodes, (_) => _rebind(ctrl));
  }

  @override
  void dispose() {
    _episodeWorker?.dispose();
    _sessionSub?.cancel();
    _planSub?.cancel();
    super.dispose();
  }

  MhpssEpisode? _current(PatientController ctrl) {
    final open = ctrl.openMhpssEpisodesFor(widget.patient.id);
    if (open.isEmpty) return null;
    for (final e in open) {
      if (e.id == _selectedEpisodeId) return e;
    }
    return open.first;
  }

  void _rebind(PatientController ctrl) => _watch(_current(ctrl)?.id);

  void _watch(String? episodeId) {
    if (_boundEpisodeId == episodeId) return;
    _boundEpisodeId = episodeId;
    _sessionSub?.cancel();
    _planSub?.cancel();
    _sessionSub = null;
    _planSub = null;
    if (episodeId == null) {
      _sessions = const [];
      _plans = const [];
      return;
    }
    _sessionSub = LiveSubscription('MHPSS sessions', () => _db.getMhpssSessionsStream(episodeId), (rows) {
      if (mounted) setState(() => _sessions = rows);
    });
    _planSub = LiveSubscription('Safety plans', () => _db.getMhpssSafetyPlansStream(episodeId), (rows) {
      if (mounted) setState(() => _plans = rows);
    });
  }

  MhpssSafetyPlan? get _plan {
    for (final p in _plans) {
      if (p.hasContent) return p;
    }
    return null;
  }

  /// Records what the patient has agreed to.
  ///
  /// Granting is an ordinary edit. Withdrawing is not: the summary goes with
  /// the consent and does not come back, so it is confirmed first and the
  /// dialog says what will be lost rather than asking "are you sure".
  Future<void> _setConsent(
    PatientController ctrl,
    MhpssEpisode episode,
    bool consented,
  ) async {
    if (!consented && episode.isSharingSummary) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Stop sharing the summary?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'The summary will be removed from this chart. It cannot be '
                'brought back, and consenting again later will not restore '
                'it — you would write a new one.',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.grey.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  episode.summaryForChart ?? '',
                  style: const TextStyle(
                    fontSize: 12,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              // The reason somebody might hesitate, answered before they ask.
              const Text(
                'The risk level and the safety plan stay on the chart either '
                'way.',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Keep sharing'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Stop sharing'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }

    // withdrawConsent() drops the summary, and so does the guard in
    // 20260922800000. Both, because a model that could hold the state the
    // database refuses is only a way to be surprised later.
    await ctrl.patientRepo.updateMhpssEpisode(
      consented
          ? episode.copyWith(consentToShareSummary: true)
          : episode.withdrawConsent(),
    );
    if (!mounted) return;
    AppToast.snackbar(
      consented ? 'Consent recorded' : 'No longer shared',
      consented
          ? 'You can write a summary for the treating team.'
          : 'The summary has been removed from the chart.',
    );
  }

  /// Writes the summary the treating team reads.
  ///
  /// Reachable only while consent stands — copyWith would drop the text
  /// otherwise, and the database would refuse it.
  Future<void> _editSummary(
    PatientController ctrl,
    MhpssEpisode episode,
  ) async {
    final controller = TextEditingController(
      text: episode.summaryForChart ?? '',
    );
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Summary for the treating team'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Said on the screen where it matters. This box is not the
              // session note; whatever goes here is read by every clinician
              // with access to the chart.
              const Text(
                'Everyone who can open this chart will read this. Write what '
                'the treating team needs in order to care for this patient — '
                'not what was said.',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                maxLines: 5,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText:
                      'e.g. Being supported after a death in the family. '
                      'Prefers a female clinician. Sleeping poorly.',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Save'),
          ),
        ],
      ),
    );

    if (saved != true || !mounted) return;
    final text = controller.text.trim();
    await ctrl.patientRepo.updateMhpssEpisode(
      text.isEmpty
          ? episode.copyWith(clearSummaryForChart: true)
          : episode.copyWith(summaryForChart: text),
    );
    if (!mounted) return;
    AppToast.snackbar(
      text.isEmpty ? 'Summary removed' : 'Summary saved',
      text.isEmpty
          ? 'Nothing is shown to the treating team now.'
          : 'The treating team can read this.',
    );
  }

  Future<void> _reveal(String sessionId) async {
    if (_revealed.containsKey(sessionId) || _revealing.contains(sessionId)) {
      return;
    }
    setState(() => _revealing.add(sessionId));
    try {
      final note = await Get.find<PatientController>().patientRepo
          .readMhpssNoteForContact(sessionId);
      if (!mounted) return;
      setState(() {
        _revealed[sessionId] = note;
        _revealing.remove(sessionId);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _revealing.remove(sessionId));
      // The database refuses, not the widget. Saying so plainly beats a
      // silent no-op that looks like a broken button.
      AppToast.snackbar(
        'Not available',
        'This note is restricted to the MHPSS team.',
      );
    }
  }

  Future<void> _startEpisode(PatientController ctrl) async {
    final now = DateTime.now();
    await ctrl.patientRepo.addMhpssEpisode(
      MhpssEpisode(
        id: '',
        patientId: widget.patient.id,
        entryRoute: MhpssEntryRoute.wardRound,
        openedEncounterId: widget.encounter.id,
        createdAt: now,
      ),
    );
    if (!mounted) return;
    AppToast.snackbar(
      'MHPSS episode opened',
      'Record the presenting concern and answer the risk question.',
    );
  }

  Future<void> _advance(
    PatientController ctrl,
    MhpssEpisode episode,
    MhpssStatus to,
  ) async {
    // The database refuses this outright at imminent risk; catching it here
    // turns a thrown error into a sentence the counsellor can act on.
    if (to.isResting && episode.riskLevel == MhpssRiskLevel.imminent) {
      AppToast.snackbar(
        'Reassess the risk first',
        'This episode records an imminent risk, so it cannot be closed '
            'while that still stands.',
      );
      return;
    }
    await ctrl.patientRepo.updateMhpssEpisode(episode.copyWith(status: to));
  }

  @override
  Widget build(BuildContext context) {
    final def = ClinicalModule.mhpss.definition;

    return Obx(() {
      final ctrl = Get.find<PatientController>();
      final open = ctrl.openMhpssEpisodesFor(widget.patient.id);

      if (open.isEmpty) {
        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1400),
              child: PathwayEmptyState(
                module: ClinicalModule.mhpss,
                explanation:
                    'No psychosocial support is recorded for this patient. '
                    'An episode follows them between visits, and what a '
                    'treating clinician needs from it — the risk and the '
                    'safety plan — stays visible on this chart.',
                actionLabel: 'Open an MHPSS episode',
                onStart: _canRecord ? () => _startEpisode(ctrl) : null,
              ),
            ),
          ),
        );
      }

      final episode = _current(ctrl)!;
      final seen = _sessions.where((s) => s.attendance.wasSeen).length;

      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1400),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (open.length > 1)
                  PathwaySelector<MhpssEpisode>(
                    pathways: open,
                    selected: episode,
                    accent: def.accent,
                    label: (e) => e.presentingConcerns.isEmpty
                        ? e.entryRoute.displayName
                        : MhpssCatalog.labelFor(
                            MhpssCatalog.concerns,
                            e.presentingConcerns.first,
                          ),
                    onSelected: (e) {
                      setState(() => _selectedEpisodeId = e.id);
                      _rebind(ctrl);
                    },
                  ),
                PathwayPanel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      PathwayHeading(
                        icon: def.icon,
                        accent: def.accent,
                        title: 'Psychosocial support',
                        subtitle:
                            'Opened ${_date.format(episode.createdAt)} · '
                            '${episode.entryRoute.displayName.toLowerCase()}',
                        trailing: [
                          PathwayChip(
                            episode.status.displayName,
                            color: def.accent,
                          ),
                          if (episode.isConfidential)
                            const PathwayChip(
                              'Confidential',
                              color: Color(0xFF7C3AED),
                              icon: LucideIcons.eyeOff,
                            ),
                        ],
                      ),
                      // Risk leads. It is the one thing on this tab a
                      // clinician may need at a glance and at speed.
                      const SizedBox(height: 12),
                      _RiskBanner(
                        level: episode.riskLevel,
                        domains: episode.riskDomains,
                        hasPlan: _plan != null,
                      ),
                      if (episode.presentingConcerns.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final c in episode.presentingConcerns)
                              PathwayChip(
                                MhpssCatalog.labelFor(MhpssCatalog.concerns, c),
                                color: def.accent,
                              ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 16),
                      Wrap(
                        children: [
                          PathwayFact('Contacts', '$seen'),
                          if (_sessions.isNotEmpty)
                            PathwayFact(
                              'Last seen',
                              _date.format(_sessions.last.contactAt),
                            ),
                          if (episode.nextContactDue != null)
                            PathwayFact(
                              'Next contact',
                              _date.format(episode.nextContactDue!),
                            ),
                          if (episode.interpreterUsed)
                            PathwayFact(
                              'Interpreter',
                              episode.language ?? 'Used',
                            ),
                        ],
                      ),
                      if (_canRecord) ...[
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final to in episode.status.next)
                              OutlinedButton(
                                onPressed: () => _advance(ctrl, episode, to),
                                child: Text(to.displayName),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                _SummaryPanel(
                  episode: episode,
                  accent: def.accent,
                  canRecord: _canRecord,
                  onConsentChanged: (v) => _setConsent(ctrl, episode, v),
                  onEditSummary: () => _editSummary(ctrl, episode),
                ),
                _SafetyPlanPanel(plan: _plan, date: _date),
                _ContactLog(
                  sessions: _sessions,
                  format: _dateTime,
                  isMhpssStaff: _isMhpssStaff,
                  revealed: _revealed,
                  revealing: _revealing,
                  onReveal: _reveal,
                ),
              ],
            ),
          ),
        ),
      );
    });
  }
}

/// The risk, and what is in place about it.
class _RiskBanner extends StatelessWidget {
  final MhpssRiskLevel level;
  final List<String> domains;
  final bool hasPlan;

  const _RiskBanner({
    required this.level,
    required this.domains,
    required this.hasPlan,
  });

  Color get _color {
    switch (level) {
      case MhpssRiskLevel.imminent:
        return const Color(0xFFDC2626);
      case MhpssRiskLevel.concern:
        return const Color(0xFFF59E0B);
      case MhpssRiskLevel.none:
        return const Color(0xFF10B981);
      case MhpssRiskLevel.notAssessed:
        return const Color(0xFF64748B);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _color.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                level.isActionable
                    ? LucideIcons.triangleAlert
                    : LucideIcons.shield,
                size: 16,
                color: _color,
              ),
              const SizedBox(width: 6),
              Text(
                'Risk: ${level.displayName}',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                  color: _color,
                ),
              ),
            ],
          ),
          if (level == MhpssRiskLevel.notAssessed)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Nobody has asked yet. That is not the same as no risk.',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ),
          if (domains.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final d in domains)
                  PathwayChip(
                    MhpssCatalog.labelFor(MhpssCatalog.riskDomains, d),
                    color: _color,
                  ),
              ],
            ),
          ],
          if (level.isActionable && !hasPlan)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'No safety plan on file.',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFFDC2626),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The summary the counsellor wrote for the chart, or why there isn't one.
class _SummaryPanel extends StatelessWidget {
  final MhpssEpisode episode;
  final Color accent;
  final bool canRecord;
  final ValueChanged<bool> onConsentChanged;
  final VoidCallback onEditSummary;

  const _SummaryPanel({
    required this.episode,
    required this.accent,
    required this.canRecord,
    required this.onConsentChanged,
    required this.onEditSummary,
  });

  @override
  Widget build(BuildContext context) {
    return PathwayPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PathwayHeading(
            icon: LucideIcons.fileText,
            accent: accent,
            title: 'Summary for the treating team',
            subtitle: episode.consentToShareSummary
                ? 'Shared with this patient\u2019s agreement'
                : 'Not shared',
          ),
          const SizedBox(height: 12),

          if (episode.isSharingSummary)
            Text(episode.summaryForChart!, style: const TextStyle(fontSize: 13))
          else if (!episode.consentToShareSummary)
            // Said plainly rather than left blank. The team should know that
            // a decision was taken, not wonder whether anyone wrote anything.
            const PathwayChartEmpty(
              'This patient has not agreed to a summary being shared. The '
              'risk and the safety plan are shown regardless.',
            )
          else
            const PathwayChartEmpty('No summary has been written yet.'),

          if (canRecord) ...[
            const SizedBox(height: 4),
            const Divider(height: 20),
            // The consent itself, recorded on the chart rather than
            // remembered. Phrased as the patient's decision, because it is
            // theirs and not the counsellor's.
            // PathwayPanel paints its own background, and a ListTile draws
            // its ripple on the nearest Material ancestor — without this the
            // switch would respond to a tap invisibly.
            Material(
              type: MaterialType.transparency,
              child: SwitchListTile(
                value: episode.consentToShareSummary,
                onChanged: onConsentChanged,
                dense: true,
                contentPadding: EdgeInsets.zero,
                activeThumbColor: accent,
                title: const Text(
                  'This patient agrees a summary may be shared with the '
                  'treating team',
                  style: TextStyle(fontSize: 13),
                ),
                subtitle: Text(
                  episode.consentToShareSummary
                      ? 'Turning this off removes the summary from the chart.'
                      : 'The risk level and the safety plan are shared either '
                            'way.',
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ),
            ),
            if (episode.consentToShareSummary)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: onEditSummary,
                  icon: const Icon(LucideIcons.pencil, size: 14),
                  label: Text(
                    episode.isSharingSummary
                        ? 'Edit the summary'
                        : 'Write a summary',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _SafetyPlanPanel extends StatelessWidget {
  final MhpssSafetyPlan? plan;
  final DateFormat date;

  const _SafetyPlanPanel({required this.plan, required this.date});

  @override
  Widget build(BuildContext context) {
    final p = plan;
    return PathwayPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PathwayHeading(
            icon: LucideIcons.shieldCheck,
            accent: const Color(0xFF10B981),
            title: 'Safety plan',
            subtitle: p == null
                ? 'None on file'
                : 'Reviewed ${date.format(p.reviewedAt ?? p.createdAt)}',
            trailing: [
              if (p != null && p.isStale(DateTime.now()))
                const PathwayChip(
                  'Not reviewed for a month',
                  color: Color(0xFFF59E0B),
                  icon: LucideIcons.clock,
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (p == null)
            const PathwayChartEmpty(
              'No safety plan recorded. This section is visible to every '
              'clinician on purpose: the people who need it are the ones on '
              'the ward at three in the morning.',
            )
          else ...[
            if (p.warningSigns != null)
              _Field('Warning signs', p.warningSigns!),
            if (p.copingStrategies != null)
              _Field('What has helped', p.copingStrategies!),
            if (p.meansRestriction != null)
              _Field('Means restriction', p.meansRestriction!),
            if (p.contacts.isNotEmpty)
              _Field(
                'Who to call',
                p.contacts
                    .map(
                      (c) => [
                        c.name,
                        if (c.relationship != null) '(${c.relationship})',
                        if (c.phone != null) c.phone,
                        if (c.whereToFind != null) c.whereToFind,
                      ].join(' '),
                    )
                    .join('\n'),
              ),
          ],
        ],
      ),
    );
  }
}

class _Field extends StatelessWidget {
  final String label;
  final String value;
  const _Field(this.label, this.value);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: const TextStyle(
            fontSize: 9,
            color: Colors.grey,
            letterSpacing: 0.6,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        Text(value, style: const TextStyle(fontSize: 13)),
      ],
    ),
  );
}

/// Every contact, and — where one exists — a lock where the narrative will be.
class _ContactLog extends StatelessWidget {
  final List<MhpssSession> sessions;
  final DateFormat format;
  final bool isMhpssStaff;
  final Map<String, MhpssSessionNote> revealed;
  final Set<String> revealing;
  final Future<void> Function(String sessionId) onReveal;

  const _ContactLog({
    required this.sessions,
    required this.format,
    required this.isMhpssStaff,
    required this.revealed,
    required this.revealing,
    required this.onReveal,
  });

  @override
  Widget build(BuildContext context) {
    return PathwayPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PathwayHeading(
            icon: LucideIcons.messagesSquare,
            accent: const Color(0xFF64748B),
            title: 'Contacts',
            subtitle: '${sessions.length} recorded',
          ),
          const SizedBox(height: 12),
          if (sessions.isEmpty)
            const PathwayChartEmpty('No contacts recorded on this episode yet.')
          else
            for (final s in sessions.reversed)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${format.format(s.contactAt)} · ${s.contactType.displayName}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        if (!s.attendance.wasSeen) s.attendance.displayName,
                        // The fact that this contact was in a group is the
                        // patient's own record and stays here. Who else was
                        // in the room is the roster, and does not.
                        if (s.isGroupContact) 'in a group',
                        if (s.distressLevel != null)
                          s.distressLevel!.displayName,
                        'risk ${s.riskLevel.displayName.toLowerCase()}',
                        if (s.recordedByName != null) s.recordedByName!,
                        if (s.isFreestanding) 'no encounter',
                      ].join(' · '),
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    if (s.functionalImpact.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final f in s.functionalImpact)
                            PathwayChip(
                              MhpssCatalog.labelFor(
                                MhpssCatalog.functionalImpact,
                                f,
                              ),
                              color: const Color(0xFF64748B),
                            ),
                        ],
                      ),
                    ],
                    if (s.pfaActions.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        MhpssCatalog.labelsFor(
                          MhpssCatalog.pfaActions,
                          s.pfaActions,
                        ).join(' · '),
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF10B981),
                        ),
                      ),
                    ],
                    if (s.hasSealedNote) ...[
                      const SizedBox(height: 6),
                      _SealedNotice(
                        isMhpssStaff: isMhpssStaff,
                        note: revealed[s.id],
                        isLoading: revealing.contains(s.id),
                        onReveal: () => onReveal(s.id),
                      ),
                    ],
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

/// Where the narrative is, and who may read it.
///
/// Shown rather than hidden. A clinician who does not know a record exists
/// cannot ask for it, and cannot tell a complete chart from an incomplete one.
class _SealedNotice extends StatelessWidget {
  final bool isMhpssStaff;
  final MhpssSessionNote? note;
  final bool isLoading;
  final VoidCallback onReveal;

  const _SealedNotice({
    required this.isMhpssStaff,
    required this.note,
    required this.isLoading,
    required this.onReveal,
  });

  @override
  Widget build(BuildContext context) {
    const accent = Color(0xFF6366F1);
    final n = note;

    if (n != null) {
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 4),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: accent.withValues(alpha: 0.25)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(LucideIcons.lockOpen, size: 13, color: accent),
                const SizedBox(width: 5),
                Text(
                  '${n.authorName}\u2019s note',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: accent,
                  ),
                ),
                if (n.containsProtectionDisclosure) ...[
                  const SizedBox(width: 8),
                  const PathwayChip(
                    'Protection disclosure',
                    color: Color(0xFFDC2626),
                    icon: LucideIcons.triangleAlert,
                  ),
                ],
              ],
            ),
            const SizedBox(height: 6),
            Text(n.narrative, style: const TextStyle(fontSize: 13)),
            if (n.formulation != null) ...[
              const SizedBox(height: 6),
              Text(
                n.formulation!,
                style: const TextStyle(
                  fontSize: 12,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
            if (n.plan != null) ...[
              const SizedBox(height: 6),
              Text(n.plan!, style: const TextStyle(fontSize: 12)),
            ],
            const SizedBox(height: 6),
            const Text(
              'This read has been recorded.',
              style: TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ],
        ),
      );
    }

    // Not revealed. For everybody else this is where the record ends, and it
    // says so rather than showing nothing: absence of a note and absence of
    // permission look identical from here, and a clinician who cannot tell a
    // complete record from an incomplete one cannot know to ask.
    if (!isMhpssStaff) {
      return const Row(
        children: [
          Icon(LucideIcons.lock, size: 13, color: accent),
          SizedBox(width: 5),
          Text(
            'Session note sealed to the MHPSS team',
            style: TextStyle(
              fontSize: 12,
              fontStyle: FontStyle.italic,
              color: accent,
            ),
          ),
        ],
      );
    }

    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: isLoading ? null : onReveal,
        icon: Icon(
          isLoading ? LucideIcons.loader : LucideIcons.lock,
          size: 13,
          color: accent,
        ),
        label: Text(
          isLoading ? 'Opening\u2026' : 'Open the session note',
          style: const TextStyle(fontSize: 12, color: accent),
        ),
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          minimumSize: const Size(0, 30),
        ),
      ),
    );
  }
}
