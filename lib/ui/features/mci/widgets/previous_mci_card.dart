import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../app/routes/app_links.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/mci_incident.dart';
import '../../../../data/models/patient.dart';
import '../controllers/mci_controller.dart';
import 'mci_theme.dart';
import '../../patient/widgets/profile/merge_patient_dialog.dart';

extension MciIncidentTypeUI on MciIncidentType {
  IconData get icon {
    switch (this) {
      case MciIncidentType.trauma:
        return LucideIcons.activity;
      case MciIncidentType.conflict:
        return LucideIcons.shieldAlert;
      case MciIncidentType.explosion:
        return LucideIcons.flame;
      case MciIncidentType.rta:
        return LucideIcons.car;
      case MciIncidentType.outbreak:
        return LucideIcons.biohazard;
      case MciIncidentType.naturalDisaster:
        return LucideIcons.cloudLightning;
      case MciIncidentType.other:
        return LucideIcons.triangleAlert;
    }
  }

  Color get color {
    switch (this) {
      case MciIncidentType.trauma:
        return const Color(0xFFEF4444);
      case MciIncidentType.conflict:
        return const Color(0xFFDC2626);
      case MciIncidentType.explosion:
        return const Color(0xFFF97316);
      case MciIncidentType.rta:
        return const Color(0xFF3B82F6);
      case MciIncidentType.outbreak:
        return const Color(0xFF8B5CF6);
      case MciIncidentType.naturalDisaster:
        return const Color(0xFF0D9488);
      case MciIncidentType.other:
        return const Color(0xFF6B7280);
    }
  }
}

class PreviousMciCard extends StatefulWidget {
  final MciIncident incident;
  final MciIncidentStats stats;
  final List<ClinicalService> encounters;
  final Map<String, Patient> patientsById;

  const PreviousMciCard({
    super.key,
    required this.incident,
    required this.stats,
    required this.encounters,
    required this.patientsById,
  });

  @override
  State<PreviousMciCard> createState() => _PreviousMciCardState();
}

class _PreviousMciCardState extends State<PreviousMciCard> {
  bool _isExpanded = false;

  String _formatDuration(Duration d) {
    if (d.inHours >= 24) {
      final days = d.inDays;
      final hrs = d.inHours % 24;
      return '${days}d ${hrs}h';
    }
    final hrs = d.inHours;
    final mins = d.inMinutes % 60;
    if (hrs > 0) {
      return '${hrs}h ${mins}m';
    }
    return '${mins}m';
  }

  Color _getTriageBg(ErTriageLevel? level) {
    switch (level) {
      case ErTriageLevel.immediate:
        return MciTheme.triageRed;
      case ErTriageLevel.urgent:
        return MciTheme.triageYellow;
      case ErTriageLevel.nonUrgent:
        return MciTheme.triageGreen;
      case ErTriageLevel.expectant:
        return MciTheme.triageBlue;
      case ErTriageLevel.deceased:
        return MciTheme.triageBlack;
      case null:
        return const Color(0xFF64748B);
    }
  }

  Color _getTriageFg(ErTriageLevel? level) {
    switch (level) {
      case ErTriageLevel.urgent:
        return MciTheme.onTriageYellow;
      default:
        return Colors.white;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final incident = widget.incident;
    final stats = widget.stats;

    final duration = incident.stoodDownAt != null
        ? incident.stoodDownAt!.difference(incident.declaredAt)
        : incident.durationSinceDeclared();

    final typeColor = incident.incidentType.color;
    final typeIcon = incident.incidentType.icon;

    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      margin: const EdgeInsets.only(bottom: 14),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── TOP ROW: TYPE ICON, NAME, STATUS & DURATION ───────────────
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: typeColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(typeIcon, color: typeColor, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              incident.name,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: typeColor.withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              incident.incidentType.displayName,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: typeColor,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Tag Prefix: ${incident.tagPrefix} • Declared by ${incident.declaredBy}',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? Colors.grey[400] : Colors.grey[600],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            LucideIcons.checkCircle2,
                            size: 13,
                            color: isDark ? Colors.grey[300] : Colors.grey[700],
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'STOOD DOWN',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.5,
                              color: isDark ? Colors.grey[300] : Colors.grey[700],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Duration: ${_formatDuration(duration)}',
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark ? Colors.grey[400] : Colors.grey[500],
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ],
            ),

            const SizedBox(height: 14),

            // ── TIMELINE DETAIL & OPTIONAL NOTES ─────────────────────────
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0F172A).withValues(alpha: 0.5) : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(LucideIcons.clock, size: 14, color: isDark ? Colors.grey[400] : Colors.grey[500]),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Declared: ${DateFormat('dd MMM yyyy, HH:mm').format(incident.declaredAt)}'
                      '${incident.stoodDownAt != null ? '  •  Stood Down: ${DateFormat('dd MMM yyyy, HH:mm').format(incident.stoodDownAt!)}' : ''}',
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? Colors.grey[300] : Colors.grey[700],
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),

            if (incident.notes != null && incident.notes!.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  'Notes: ${incident.notes!.trim()}',
                  style: TextStyle(
                    fontSize: 12,
                    fontStyle: FontStyle.italic,
                    color: isDark ? Colors.grey[400] : Colors.grey[600],
                  ),
                ),
              ),
            ],

            const SizedBox(height: 14),
            const Divider(height: 1),
            const SizedBox(height: 14),

            // ── METRICS STRIP: PATIENT COUNTS & UNRESOLVED STATUS ─────────
            Wrap(
              spacing: 12,
              runSpacing: 10,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                // Total Patients and mini triage distribution
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: theme.primaryColor.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: theme.primaryColor.withValues(alpha: 0.2),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(LucideIcons.users, size: 16, color: theme.primaryColor),
                          const SizedBox(width: 8),
                          Text(
                            '${stats.totalPatients} ${stats.totalPatients == 1 ? "Patient" : "Patients During MCI"}',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: theme.primaryColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),

                    // Mini triage badges
                    if (stats.totalPatients > 0) ...[
                      _buildTriagePill(ErTriageLevel.immediate, stats.triageCounts[ErTriageLevel.immediate] ?? 0),
                      const SizedBox(width: 4),
                      _buildTriagePill(ErTriageLevel.urgent, stats.triageCounts[ErTriageLevel.urgent] ?? 0),
                      const SizedBox(width: 4),
                      _buildTriagePill(ErTriageLevel.nonUrgent, stats.triageCounts[ErTriageLevel.nonUrgent] ?? 0),
                      if ((stats.triageCounts[ErTriageLevel.expectant] ?? 0) > 0) ...[
                        const SizedBox(width: 4),
                        _buildTriagePill(ErTriageLevel.expectant, stats.triageCounts[ErTriageLevel.expectant] ?? 0),
                      ],
                      if ((stats.triageCounts[ErTriageLevel.deceased] ?? 0) > 0) ...[
                        const SizedBox(width: 4),
                        _buildTriagePill(ErTriageLevel.deceased, stats.triageCounts[ErTriageLevel.deceased] ?? 0),
                      ],
                    ],
                  ],
                ),

                // Unresolved status badge
                _buildUnresolvedStatusBadge(stats, isDark),
              ],
            ),

            const SizedBox(height: 12),

            // ── EXPAND/COLLAPSE CASUALTIES BUTTON ────────────────────────
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => setState(() => _isExpanded = !_isExpanded),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      _isExpanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                      size: 16,
                      color: isDark ? Colors.grey[400] : Colors.grey[600],
                    ),
                    const SizedBox(width: 6),
                    Text(
                      _isExpanded
                          ? 'Hide Casualty Breakdown'
                          : 'View Casualties (${stats.totalPatients})',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.grey[300] : Colors.grey[700],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // ── EXPANDED CASUALTIES LIST ─────────────────────────────────
            if (_isExpanded) ...[
              const SizedBox(height: 12),
              const Divider(height: 1),
              const SizedBox(height: 12),
              if (widget.encounters.isEmpty) ...[
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Center(
                    child: Text(
                      'No casualties were recorded during this incident.',
                      style: TextStyle(
                        fontSize: 13,
                        color: isDark ? Colors.grey[400] : Colors.grey[500],
                      ),
                    ),
                  ),
                ),
              ] else ...[
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: widget.encounters.length,
                  separatorBuilder: (context, index) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final enc = widget.encounters[index];
                    final pat = widget.patientsById[enc.patientId];
                    return _buildCasualtyItem(context, enc, pat, isDark);
                  },
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildTriagePill(ErTriageLevel level, int count) {
    if (count == 0) return const SizedBox.shrink();
    final bg = _getTriageBg(level);
    final fg = _getTriageFg(level);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        '$count ${level.shortName}',
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.bold,
          color: fg,
        ),
      ),
    );
  }

  Widget _buildUnresolvedStatusBadge(MciIncidentStats stats, bool isDark) {
    if (stats.unresolvedPatients > 0) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: const Color(0xFFF59E0B).withValues(alpha: 0.3),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(LucideIcons.triangleAlert, size: 16, color: Color(0xFFD97706)),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '${stats.unresolvedPatients} Unresolved ${stats.unresolvedPatients == 1 ? 'Patient' : 'Patients'}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFFD97706),
                  ),
                ),
                Text(
                  '${stats.activeEncountersCount} in hospital • ${stats.unidentifiedPatientsCount} unidentified',
                  style: TextStyle(
                    fontSize: 11,
                    color: isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF10B981).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: const Color(0xFF10B981).withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: const [
          Icon(LucideIcons.circleCheck, size: 16, color: Color(0xFF059669)),
          SizedBox(width: 8),
          Text(
            'All Patients Resolved',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: Color(0xFF059669),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCasualtyItem(
    BuildContext context,
    ClinicalService enc,
    Patient? pat,
    bool isDark,
  ) {
    final isUndischarged = enc.isOpen;
    final isUnidentified = pat?.isUnidentified ?? false;
    final tag = enc.casualtyTag ?? enc.visitId ?? 'TAG';
    final name = pat?.name ?? 'Unknown Casualty';
    final triageColor = _getTriageBg(enc.triageLevel);
    final triageTextColor = _getTriageFg(enc.triageLevel);
    final canMerge = pat != null &&
        pat.isUnidentified &&
        !pat.isMerged &&
        pat.mergedIntoId == null &&
        pat.identifiedAt == null;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Row(
        children: [
          // Triage badge
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: triageColor,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              enc.triageLevel?.shortName ?? 'ER',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: triageTextColor,
              ),
            ),
          ),
          const SizedBox(width: 10),

          // Casualty tag & Name
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      tag,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        name,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: isUnidentified ? const Color(0xFFD97706) : null,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (isUnidentified) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF59E0B).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: const Text(
                          'UNIDENTIFIED',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFFD97706),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  isUndischarged
                      ? 'Status: Active Visit (In Hospital)'
                      : 'Status: Discharged (${DateFormat('dd MMM HH:mm').format(enc.dischargeDateTime!)})'
                          '${enc.disposition != null ? ' • ${enc.disposition!.displayName}' : ''}',
                  style: TextStyle(
                    fontSize: 11,
                    color: isUndischarged
                        ? const Color(0xFFD97706)
                        : (isDark ? Colors.grey[400] : Colors.grey[600]),
                    fontWeight: isUndischarged ? FontWeight.w600 : FontWeight.normal,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(width: 8),

          // Quick actions
          if (canMerge) ...[
            TextButton.icon(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                foregroundColor: const Color(0xFFD97706),
                backgroundColor: const Color(0xFFF59E0B).withValues(alpha: 0.1),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
              ),
              icon: const Icon(LucideIcons.userCheck, size: 14),
              label: const Text('Merge', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
              onPressed: () => showMergePatientDialog(context, pat),
            ),
            const SizedBox(width: 6),
          ],

          OutlinedButton(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
              side: BorderSide(
                color: isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1),
              ),
            ),
            onPressed: () {
              try {
                context.go(
                  AppLinks.mciEncounter(enc.id),
                  extra: {'patient': pat, 'encounter': enc},
                );
              } catch (_) {}
            },
            child: const Text('Chart', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }
}
