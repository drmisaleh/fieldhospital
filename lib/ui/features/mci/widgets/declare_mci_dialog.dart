import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/mci_incident.dart';
import '../controllers/mci_controller.dart';
import '../../common/widgets/app_toast.dart';

import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/patient.dart';
import '../../dashboard/controllers/dashboard_controller.dart';
import '../../patient/controllers/patient_controller.dart';

void showDeclareMciDialog(BuildContext context, {VoidCallback? onDeclared}) {
  showDialog(
    context: context,
    builder: (dialogContext) => DeclareMciDialog(onDeclared: onDeclared),
  );
}

void confirmStandDownMci(
  BuildContext context,
  MciController ctrl,
  MciIncident incident, {
  VoidCallback? onStoodDown,
}) {
  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Stand Down MCI Incident?'),
      content: Text(
        'This will conclude "${incident.name}" and return the hospital to normal operating procedures.\n\n'
        'All recorded casualty tags and triage histories will be preserved.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFFB71C1C),
            foregroundColor: Colors.white,
          ),
          onPressed: () async {
            Navigator.pop(ctx);
            try {
              await ctrl.standDownMci();
              AppToast.show(
                title: 'MCI Stood Down',
                message: 'Incident "${incident.name}" stood down. Returned to standby.',
                type: ToastType.info,
              );
              onStoodDown?.call();
            } catch (e) {
              AppToast.show(
                title: 'Error',
                message: 'Failed to stand down incident: $e',
                type: ToastType.error,
              );
            }
          },
          child: const Text('Stand Down Incident'),
        ),
      ],
    ),
  );
}

class DeclareMciDialog extends StatefulWidget {
  final VoidCallback? onDeclared;

  const DeclareMciDialog({super.key, this.onDeclared});

  @override
  State<DeclareMciDialog> createState() => _DeclareMciDialogState();
}

class _MciIncidentDraftItem {
  final TextEditingController nameController = TextEditingController();
  final TextEditingController notesController = TextEditingController();
  MciIncidentType type = MciIncidentType.trauma;

  void dispose() {
    nameController.dispose();
    notesController.dispose();
  }
}

class _DeclareMciDialogState extends State<DeclareMciDialog> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _operationNameController = TextEditingController();
  late final TextEditingController _tagPrefixController;
  final List<_MciIncidentDraftItem> _incidents = [];

  bool _isSubmitting = false;
  final Set<String> _selectedEncounterIds = <String>{};

  @override
  void initState() {
    super.initState();
    _incidents.add(_MciIncidentDraftItem());

    final mciCtrl = Get.isRegistered<MciController>()
        ? Get.find<MciController>()
        : null;
    final defaultPrefix = mciCtrl?.defaultNextTagPrefix ??
        'MCI-${DateFormat('ddMMM').format(DateTime.now()).toUpperCase()}-01-';
    _tagPrefixController = TextEditingController(text: defaultPrefix);
  }

  @override
  void dispose() {
    _operationNameController.dispose();
    _tagPrefixController.dispose();
    for (final inc in _incidents) {
      inc.dispose();
    }
    super.dispose();
  }

  void _addIncident() {
    setState(() {
      _incidents.add(_MciIncidentDraftItem());
    });
  }

  void _removeIncident(int index) {
    if (_incidents.length <= 1) return;
    setState(() {
      final removed = _incidents.removeAt(index);
      removed.dispose();
    });
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (!Get.isRegistered<MciController>()) return;

    final mciCtrl = Get.find<MciController>();
    if (!mciCtrl.canDeclareMci) {
      AppToast.show(
        title: 'Permission Denied',
        message: 'You do not have permission to declare an MCI incident.',
        type: ToastType.error,
      );
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final firstIncident = _incidents.first;
      final overallName = _operationNameController.text.trim().isNotEmpty
          ? _operationNameController.text.trim()
          : firstIncident.nameController.text.trim();

      var prefix = _tagPrefixController.text.trim().toUpperCase();
      if (prefix.isNotEmpty && !prefix.endsWith('-')) {
        prefix = '$prefix-';
      }

      final eventsData = _incidents
          .map((inc) => {
                'name': inc.nameController.text.trim(),
                'incident_type': inc.type.toWire(),
                if (inc.notesController.text.trim().isNotEmpty)
                  'notes': inc.notesController.text.trim(),
              })
          .toList();

      final newIncidentId = await mciCtrl.declareMci(
        name: overallName,
        incidentType: firstIncident.type.toWire(),
        notes: firstIncident.notesController.text.trim().isNotEmpty
            ? firstIncident.notesController.text.trim()
            : null,
        tagPrefix: prefix.isNotEmpty ? prefix : null,
        events: eventsData,
      );

      int enrolledCount = 0;
      if (_selectedEncounterIds.isNotEmpty) {
        for (final encId in _selectedEncounterIds) {
          try {
            await mciCtrl.enrollEncounter(
              encounterId: encId,
              incidentId: newIncidentId,
            );
            enrolledCount++;
          } catch (e) {
            debugPrint('Failed to enroll forerunner encounter $encId: $e');
          }
        }
      }

      if (mounted) {
        Navigator.of(context).pop();
        AppToast.show(
          title: 'MCI Declared',
          message: enrolledCount > 0
              ? 'MCI active with ${_incidents.length} incident(s). Enrolled $enrolledCount pre-incident casualties.'
              : 'Mass Casualty Incident active with ${_incidents.length} incident(s). Tag prefix: $prefix',
          type: ToastType.success,
        );
        widget.onDeclared?.call();
      }
    } catch (e) {
      if (mounted) {
        AppToast.show(
          title: 'Declaration Failed',
          message: 'Could not declare incident: $e',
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
    final allEncounters = dashCtrl?.allEncounters ?? <ClinicalService>[];
    final patientsById = patientCtrl?.patientsById ?? <String, Patient>{};

    final candidateEncounters = allEncounters.where((e) {
      if (e.type != ServiceType.er) return false;
      if (e.dischargeDateTime != null) return false;
      if (e.mciIncidentId != null) return false;
      return true;
    }).toList();

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 660, maxHeight: 820),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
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
                        LucideIcons.triangleAlert,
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
                            'Declare Mass Casualty Incident',
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                              fontSize: 18,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Activates casualty triage board, rapid intake, and tactical command telemetry.',
                            style: TextStyle(
                              color: isDark ? Colors.grey[400] : Colors.grey[600],
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                // Overall Declaration & Tag Prefix Configuration
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: TextFormField(
                              controller: _operationNameController,
                              decoration: const InputDecoration(
                                labelText: 'MCI Operation / Overall Title (Optional)',
                                hintText: 'Defaults to 1st incident if empty',
                                border: OutlineInputBorder(),
                                prefixIcon: Icon(LucideIcons.shieldAlert, size: 18),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 2,
                            child: TextFormField(
                              controller: _tagPrefixController,
                              decoration: const InputDecoration(
                                labelText: 'Casualty Tag Prefix *',
                                hintText: 'e.g. MCI-19SEP-01-',
                                border: OutlineInputBorder(),
                                prefixIcon: Icon(LucideIcons.qrCode, size: 18),
                                isDense: true,
                              ),
                              validator: (val) {
                                if (val == null || val.trim().isEmpty) {
                                  return 'Prefix required';
                                }
                                return null;
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Sequential tag prefix prevents wristband collisions if more than one MCI is declared today.',
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark ? Colors.grey[400] : Colors.grey[600],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // Incidents Section Header
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'INCIDENTS / MECHANISMS OF INJURY (${_incidents.length})',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.5,
                              color: isDark ? Colors.grey[300] : Colors.grey[800],
                            ),
                          ),
                          Text(
                            'Casualties can be attributed to specific incidents during Rapid Intake.',
                            style: TextStyle(
                              fontSize: 11,
                              color: isDark ? Colors.grey[400] : Colors.grey[600],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    TextButton.icon(
                      onPressed: _addIncident,
                      icon: const Icon(LucideIcons.plus, size: 16),
                      label: const Text('Add Incident'),
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFFDC2626),
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // List of Incident Draft Cards
                ..._incidents.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final inc = entry.value;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF0F172A) : Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
                        width: 1.2,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFFDC2626).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                'Incident #${idx + 1}',
                                style: const TextStyle(
                                  color: Color(0xFFDC2626),
                                  fontWeight: FontWeight.w800,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                            if (_incidents.length > 1)
                              IconButton(
                                icon: const Icon(LucideIcons.trash2, size: 16, color: Colors.red),
                                tooltip: 'Remove this incident',
                                onPressed: () => _removeIncident(idx),
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(),
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 3,
                              child: TextFormField(
                                controller: inc.nameController,
                                autofocus: idx == 0,
                                decoration: const InputDecoration(
                                  labelText: 'Incident Name / Location *',
                                  hintText: 'e.g. North Highway Collision',
                                  border: OutlineInputBorder(),
                                  prefixIcon: Icon(LucideIcons.mapPin, size: 18),
                                  isDense: true,
                                ),
                                validator: (value) {
                                  if (value == null || value.trim().isEmpty) {
                                    return 'Incident name is required';
                                  }
                                  return null;
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 2,
                              child: DropdownButtonFormField<MciIncidentType>(
                                initialValue: inc.type,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Type',
                                  border: OutlineInputBorder(),
                                  prefixIcon: Icon(LucideIcons.flame, size: 18),
                                  isDense: true,
                                ),
                                items: MciIncidentType.values.map((type) {
                                  return DropdownMenuItem(
                                    value: type,
                                    child: Text(type.displayName, overflow: TextOverflow.ellipsis),
                                  );
                                }).toList(),
                                onChanged: (val) {
                                  if (val != null) setState(() => inc.type = val);
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: inc.notesController,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'Notes / Briefing (Optional)',
                            hintText: 'e.g. Expected 20-30 casualties, blast injuries, burns',
                            border: OutlineInputBorder(),
                            alignLabelWithHint: true,
                            isDense: true,
                          ),
                        ),
                      ],
                    ),
                  );
                }),
                const SizedBox(height: 6),

                // Pre-Incident ER Admissions Checklist
                if (candidateEncounters.isNotEmpty) ...[
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  const Icon(LucideIcons.userCheck, size: 16, color: Color(0xFFDC2626)),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      'Include Recent ER Arrivals (${candidateEncounters.length})',
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                TextButton(
                                  onPressed: () {
                                    setState(() {
                                      _selectedEncounterIds
                                          .addAll(candidateEncounters.map((e) => e.id));
                                    });
                                  },
                                  child: const Text('Select All', style: TextStyle(fontSize: 11)),
                                ),
                                TextButton(
                                  onPressed: () {
                                    setState(() {
                                      _selectedEncounterIds.clear();
                                    });
                                  },
                                  child: const Text('Clear', style: TextStyle(fontSize: 11)),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Select patients currently in ER to enroll as disaster casualties while preserving their verified identities and clinical charts.',
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark ? Colors.grey[400] : Colors.grey[600],
                          ),
                        ),
                        const SizedBox(height: 10),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 200),
                          child: ListView.separated(
                            shrinkWrap: true,
                            itemCount: candidateEncounters.length,
                            separatorBuilder: (context, index) => const Divider(height: 1),
                            itemBuilder: (context, index) {
                              final enc = candidateEncounters[index];
                              final patient = patientsById[enc.patientId];
                              final isChecked = _selectedEncounterIds.contains(enc.id);
                              final triage = enc.triageLevel;
                              final arrivedMinutesAgo =
                                  DateTime.now().difference(enc.timestamp).inMinutes;

                              return Material(
                                color: Colors.transparent,
                                child: CheckboxListTile(
                                  value: isChecked,
                                  dense: true,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0),
                                  onChanged: (val) {
                                    setState(() {
                                      if (val == true) {
                                        _selectedEncounterIds.add(enc.id);
                                      } else {
                                        _selectedEncounterIds.remove(enc.id);
                                      }
                                    });
                                  },
                                  title: Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          patient?.name ?? 'Unknown Patient',
                                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      if (enc.bedNumber != null && enc.bedNumber!.isNotEmpty) ...[
                                        const SizedBox(width: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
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
                                    ],
                                  ),
                                  subtitle: Row(
                                    children: [
                                      if (triage != null) ...[
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                          decoration: BoxDecoration(
                                            color: triage.color,
                                            borderRadius: BorderRadius.circular(3),
                                          ),
                                          child: Text(
                                            triage.shortName,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 9,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                      ],
                                      Text(
                                        'Arrived $arrivedMinutesAgo min ago',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: isDark ? Colors.grey[400] : Colors.grey[600],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // Actions
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    ),
                    const SizedBox(width: 12),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFDC2626),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      onPressed: _isSubmitting ? null : _submit,
                      icon: _isSubmitting
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(LucideIcons.shieldAlert, size: 18),
                      label: Text(
                        _isSubmitting ? 'Declaring...' : 'Declare MCI Incident',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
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
