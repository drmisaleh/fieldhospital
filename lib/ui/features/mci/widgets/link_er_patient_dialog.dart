import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/patient.dart';
import '../../common/widgets/app_toast.dart';
import '../../dashboard/controllers/dashboard_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import '../controllers/mci_controller.dart';

void showLinkErPatientDialog(BuildContext context, {VoidCallback? onEnrolled}) {
  showDialog(
    context: context,
    builder: (dialogContext) => LinkErPatientDialog(onEnrolled: onEnrolled),
  );
}

class LinkErPatientDialog extends StatefulWidget {
  final VoidCallback? onEnrolled;

  const LinkErPatientDialog({super.key, this.onEnrolled});

  @override
  State<LinkErPatientDialog> createState() => _LinkErPatientDialogState();
}

class _LinkErPatientDialogState extends State<LinkErPatientDialog> {
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _tagController = TextEditingController();
  String? _selectedEncounterId;
  bool _isSubmitting = false;

  @override
  void dispose() {
    _searchController.dispose();
    _tagController.dispose();
    super.dispose();
  }

  Future<void> _enrollEncounter(ClinicalService enc, Patient? patient) async {
    if (!Get.isRegistered<MciController>()) return;
    final mciCtrl = Get.find<MciController>();
    final incident = mciCtrl.liveIncident.value;
    if (incident == null) {
      AppToast.show(
        title: 'No Active MCI',
        message: 'There is no active Mass Casualty Incident.',
        type: ToastType.error,
      );
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final customTag = _tagController.text.trim();
      final tag = await mciCtrl.enrollEncounter(
        encounterId: enc.id,
        tag: customTag.isNotEmpty ? customTag : null,
      );

      if (mounted) {
        Navigator.of(context).pop();
        AppToast.show(
          title: 'Casualty Enrolled',
          message: 'Enrolled ${patient?.name ?? 'patient'} as casualty $tag',
          type: ToastType.success,
        );
        widget.onEnrolled?.call();
      }
    } catch (e) {
      if (mounted) {
        AppToast.show(
          title: 'Enrollment Failed',
          message: 'Could not enroll patient: $e',
          type: ToastType.error,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final dashCtrl = Get.isRegistered<DashboardController>()
        ? Get.find<DashboardController>()
        : null;
    final patientCtrl = Get.isRegistered<PatientController>()
        ? Get.find<PatientController>()
        : null;
    final mciCtrl = Get.isRegistered<MciController>()
        ? Get.find<MciController>()
        : null;
    final incident = mciCtrl?.liveIncident.value;

    final allEncounters = dashCtrl?.allEncounters ?? <ClinicalService>[];
    final patientsById = patientCtrl?.patientsById ?? <String, Patient>{};

    // Candidates: active ER encounters without MCI incident ID
    final query = _searchController.text.trim().toLowerCase();
    final candidates = allEncounters.where((e) {
      if (e.type != ServiceType.er) return false;
      if (e.dischargeDateTime != null) return false;
      if (e.mciIncidentId != null) return false;

      if (query.isNotEmpty) {
        final patient = patientsById[e.patientId];
        final name = patient?.name.toLowerCase() ?? '';
        final natId = patient?.nationalId.toLowerCase() ?? '';
        final bed = (e.bedNumber ?? '').toLowerCase();
        final icrc = (e.icrcId ?? '').toLowerCase();
        if (!name.contains(query) &&
            !natId.contains(query) &&
            !bed.contains(query) &&
            !icrc.contains(query)) {
          return false;
        }
      }
      return true;
    }).toList();

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640, maxHeight: 680),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDC2626).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      LucideIcons.link2,
                      color: Color(0xFFDC2626),
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Link Existing ER Patient to MCI',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                            fontSize: 18,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          incident != null
                              ? 'Active Incident: "${incident.name}" (${incident.tagPrefix}xxx)'
                              : 'Select an active ER visit to enroll into disaster tracking.',
                          style: TextStyle(
                            color: isDark ? Colors.grey[400] : Colors.grey[600],
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(LucideIcons.x, size: 20),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Search Filter
              TextField(
                controller: _searchController,
                decoration: InputDecoration(
                  hintText: 'Search by patient name, national ID, bed, or ICRC ID...',
                  prefixIcon: const Icon(LucideIcons.search, size: 18),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  suffixIcon: _searchController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () => setState(() => _searchController.clear()),
                        )
                      : null,
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 14),

              // Candidate Count & Helper
              Text(
                'ACTIVE ER PATIENTS (${candidates.length} eligible)',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                  color: isDark ? Colors.grey[400] : Colors.grey[600],
                ),
              ),
              const SizedBox(height: 8),

              // Candidate List
              Expanded(
                child: candidates.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              LucideIcons.checkCircle2,
                              size: 44,
                              color: Colors.green.shade400,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'No unlinked active ER patients found',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: isDark ? Colors.grey[300] : Colors.grey[700],
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'All active ER arrivals are already linked or no arrivals match.',
                              style: TextStyle(
                                fontSize: 12,
                                color: isDark ? Colors.grey[400] : Colors.grey[600],
                              ),
                            ),
                          ],
                        ),
                      )
                    : ListView.separated(
                        itemCount: candidates.length,
                        separatorBuilder: (context, index) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final enc = candidates[index];
                          final patient = patientsById[enc.patientId];
                          final isSelected = _selectedEncounterId == enc.id;
                          final triage = enc.triageLevel;
                          final arrivedMinutesAgo =
                              DateTime.now().difference(enc.timestamp).inMinutes;

                          return Container(
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? const Color(0xFFDC2626).withValues(alpha: 0.08)
                                  : (isDark ? const Color(0xFF1E293B) : Colors.white),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isSelected
                                    ? const Color(0xFFDC2626)
                                    : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                                width: isSelected ? 1.5 : 1.0,
                              ),
                            ),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () {
                                setState(() {
                                  _selectedEncounterId = isSelected ? null : enc.id;
                                });
                              },
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Flexible(
                                                    child: Text(
                                                      patient?.name ?? 'Unknown Patient',
                                                      style: const TextStyle(
                                                        fontWeight: FontWeight.bold,
                                                        fontSize: 14,
                                                      ),
                                                      overflow: TextOverflow.ellipsis,
                                                    ),
                                                  ),
                                                  if (patient?.nationalId.isNotEmpty ?? false) ...[
                                                    const SizedBox(width: 6),
                                                    Text(
                                                      '(${patient!.nationalId})',
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        color: isDark ? Colors.grey[400] : Colors.grey[600],
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                              const SizedBox(height: 4),
                                              Wrap(
                                                spacing: 6,
                                                runSpacing: 4,
                                                crossAxisAlignment: WrapCrossAlignment.center,
                                                children: [
                                                  if (triage != null)
                                                    Container(
                                                      padding: const EdgeInsets.symmetric(
                                                          horizontal: 6, vertical: 2),
                                                      decoration: BoxDecoration(
                                                        color: triage.color,
                                                        borderRadius: BorderRadius.circular(4),
                                                      ),
                                                      child: Text(
                                                        triage.shortName,
                                                        style: const TextStyle(
                                                          color: Colors.white,
                                                          fontSize: 10,
                                                          fontWeight: FontWeight.w800,
                                                        ),
                                                      ),
                                                    ),
                                                  Text(
                                                    'Arrived $arrivedMinutesAgo min ago • ${DateFormat('HH:mm').format(enc.timestamp)}',
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      color: isDark ? Colors.grey[400] : Colors.grey[600],
                                                    ),
                                                  ),
                                                  if (enc.bedNumber != null && enc.bedNumber!.isNotEmpty)
                                                    Container(
                                                      padding: const EdgeInsets.symmetric(
                                                          horizontal: 6, vertical: 1),
                                                      decoration: BoxDecoration(
                                                        color: isDark ? Colors.grey[800] : Colors.grey[200],
                                                        borderRadius: BorderRadius.circular(4),
                                                      ),
                                                      child: Text(
                                                        'Bed ${enc.bedNumber}',
                                                        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                        ElevatedButton.icon(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: const Color(0xFFDC2626),
                                            foregroundColor: Colors.white,
                                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                            visualDensity: VisualDensity.compact,
                                          ),
                                          icon: const Icon(LucideIcons.link2, size: 14),
                                          label: const Text('Enroll'),
                                          onPressed: _isSubmitting
                                              ? null
                                              : () => _enrollEncounter(enc, patient),
                                        ),
                                      ],
                                    ),
                                    if (isSelected) ...[
                                      const Divider(height: 16),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: TextField(
                                              controller: _tagController,
                                              decoration: InputDecoration(
                                                isDense: true,
                                                labelText: 'Physical Wristband Tag (Optional)',
                                                hintText: 'Leave empty to auto-assign sequential tag',
                                                border: const OutlineInputBorder(),
                                                contentPadding: const EdgeInsets.symmetric(
                                                    horizontal: 10, vertical: 8),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          ElevatedButton(
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: const Color(0xFFDC2626),
                                              foregroundColor: Colors.white,
                                              padding: const EdgeInsets.symmetric(
                                                  horizontal: 14, vertical: 10),
                                            ),
                                            onPressed: _isSubmitting
                                                ? null
                                                : () => _enrollEncounter(enc, patient),
                                            child: Text(_isSubmitting ? 'Enrolling...' : 'Confirm'),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
