import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../dashboard/controllers/dashboard_controller.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../../../data/services/database_service.dart';
import '../../../widgets/attachment_section.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

class RadiologyFormView extends StatefulWidget {
  final Map<String, dynamic>? extra;
  final String? requestId;
  const RadiologyFormView({super.key, this.extra, this.requestId});

  @override
  State<RadiologyFormView> createState() => _RadiologyFormViewState();
}

class _RadiologyFormViewState extends State<RadiologyFormView> {
  late Patient patient;
  late ClinicalService encounter;
  RadiologyActionOrder? existingRequest;
  late bool isRequestingMode;

  /// Whether the order, its visit or its patient is still being read: a
  /// link opened for an order the live worklist does not hold, or before
  /// the patients have arrived.
  bool _hydrating = false;

  final findingsCtrl = TextEditingController();
  final techNotesCtrl = TextEditingController();

  /// Whether the report holds a finding a clinician must act on now, and
  /// what it is. It raises a critical alert, and the report is signed off
  /// only with what was done about it.
  bool _critical = false;
  final criticalCtrl = TextEditingController();

  List<String> attachments = [];
  bool isInitialized = false;
  bool _isSaving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!isInitialized) {
      // Priority: constructor extra → GoRouter extra → Navigator RouteSettings → Get.arguments
      GoRouterState? routerState;
      try {
        routerState = GoRouterState.of(context);
      } catch (_) {}
      final routerExtra = routerState?.extra as Map<String, dynamic>?;
      final navArgs = ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
      final Map<String, dynamic> args =
          widget.extra ?? routerExtra ?? navArgs ?? (Get.arguments as Map<String, dynamic>? ?? {});

      final reqIdFromPath = widget.requestId ?? routerState?.pathParameters['requestId'];

      Patient? resolvedPatient = args['patient'] as Patient?;
      ClinicalService? resolvedEncounter = args['encounter'] as ClinicalService?;
      RadiologyActionOrder? resolvedExistingRequest = args['existingRequest'] as RadiologyActionOrder?;

      // Hydration from address bar path parameter if direct URL refresh or link
      if ((resolvedPatient == null || resolvedEncounter == null) &&
          reqIdFromPath != null &&
          reqIdFromPath != 'new' &&
          Get.isRegistered<DashboardController>()) {
        final dashCtrl = Get.find<DashboardController>();
        final patientCtrl = Get.find<PatientController>();

        final foundReq = dashCtrl.allRadiologyRequests.firstWhereOrNull((r) => r.id == reqIdFromPath);
        if (foundReq != null) {
          resolvedExistingRequest = foundReq;
          resolvedEncounter = dashCtrl.allEncounters.firstWhereOrNull((e) => e.id == foundReq.encounterId);
          resolvedPatient = patientCtrl.patients.firstWhereOrNull((p) => p.id == foundReq.patientId);
        }
      }

      patient = resolvedPatient ??
          Patient(
            id: 'unknown',
            name: 'Unknown Patient',
            gender: Gender.other,
            dateOfBirth: DateTime.now(),
            nationalId: '',
            phoneNumbers: const [],
            createdAt: DateTime.now(),
            updatedAt: DateTime.now(),
          );

      encounter = resolvedEncounter ??
          ClinicalService(
            id: 'unknown',
            patientId: patient.id,
            type: ServiceType.opd,
            timestamp: DateTime.now(),
            createdBy: 'unknown',
          );

      existingRequest = resolvedExistingRequest;
      // Imaging is ordered from the chart, from the imaging catalog; this
      // page only reports a request. It used to order from a list of its own.
      isRequestingMode = resolvedExistingRequest == null;
      _fillFrom(existingRequest);

      // What was not to hand is read: the order, its visit, its patient.
      final missing = resolvedExistingRequest == null || resolvedPatient == null || resolvedEncounter == null;
      if (missing && reqIdFromPath != null && reqIdFromPath != 'new') {
        _hydrating = true;
        _hydrate(reqIdFromPath, order: resolvedExistingRequest, patient: resolvedPatient, encounter: resolvedEncounter);
      }

      isInitialized = true;
    }
  }

  void _fillFrom(RadiologyActionOrder? request) {
    if (request == null) return;
    findingsCtrl.text = request.result ?? '';
    techNotesCtrl.text = request.technicianNotes ?? '';
    attachments = List<String>.from(request.attachments);
    _critical = request.criticalFinding != null;
    criticalCtrl.text = request.criticalFinding ?? '';
  }

  /// Reads order [id] and what it needs that was not to hand. The patient
  /// is the one the patient list brings (a department reads the patients it
  /// has orders for); it is waited for a little, as the list may still be
  /// arriving.
  Future<void> _hydrate(
    String id, {
    RadiologyActionOrder? order,
    Patient? patient,
    ClinicalService? encounter,
  }) async {
    try {
      final db = Get.find<DatabaseService>();
      final found = order ?? await db.getRadiologyRequest(id);
      if (found == null) return;
      final enc = encounter ??
          (Get.isRegistered<DashboardController>()
              ? Get.find<DashboardController>().allEncounters.firstWhereOrNull((e) => e.id == found.encounterId)
              : null) ??
          await db.getEncounterById(found.encounterId);
      final patients = Get.find<PatientController>().patients;
      final who = patient ??
          patients.firstWhereOrNull((p) => p.id == found.patientId) ??
          await patients.stream
              .map((list) => list.firstWhereOrNull((p) => p.id == found.patientId))
              .firstWhere((p) => p != null)
              .timeout(const Duration(seconds: 10), onTimeout: () => null);
      if (!mounted) return;
      setState(() {
        existingRequest = found;
        isRequestingMode = false;
        if (enc != null) encounter = enc;
        if (who != null) this.patient = who;
        if (order == null) _fillFrom(found);
      });
    } catch (e) {
      debugPrint('RadiologyFormView: request $id: $e');
    } finally {
      if (mounted) setState(() => _hydrating = false);
    }
  }

  @override
  void dispose() {
    findingsCtrl.dispose();
    techNotesCtrl.dispose();
    criticalCtrl.dispose();
    super.dispose();
  }

  /// Cancelled from the chart before it was done: no report is filed on it
  /// (cancel_order; the database refuses one too).
  bool get _withdrawn => !isRequestingMode && (existingRequest?.isWithdrawn ?? false);

  String? get _withdrawnReason => existingRequest?.cancelReason ?? existingRequest?.discontinueReason;

  Future<void> _submitForm() async {
    if (_isSaving || _withdrawn) return;

    final patientCtrl = Get.find<PatientController>();

    if (isRequestingMode) return;
    // Submitting / Updating Radiology Findings
    final findings = findingsCtrl.text.trim();
    final notes = techNotesCtrl.text.trim();

    if (findings.isEmpty && attachments.isEmpty) {
      AppToast.snackbar('Input Required', 'Please enter imaging findings or attach scan images/reports.');
      return;
    }
    final criticalFinding = _critical ? criticalCtrl.text.trim() : '';
    if (_critical && criticalFinding.isEmpty) {
      AppToast.snackbar(
        'Critical finding',
        'Say what the critical finding is: it is what the clinicians are alerted with.',
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      // A copy of the order, so what was ordered - the study, its side,
      // bedside or not - is kept with the report.
      final updatedReq = existingRequest!.copyWith(
        updatedAt: DateTime.now(),
        status: 'completed',
        // As typed, emptied too: a copy keeps a value it is handed null for.
        reportSummary: findings,
        technicianNotes: notes,
        completedAt: DateTime.now(),
        attachments: attachments,
        criticalFinding: criticalFinding,
      );

      // Kept open when it was not saved, with what was typed.
      final saved = await patientCtrl.updateRadiologyRequest(updatedReq);

      if (saved && mounted) {
        Navigator.of(context).pop();
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Radiology Order & Findings'),
        centerTitle: false,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16.0),
            child: ElevatedButton.icon(
              onPressed: _isSaving || _withdrawn || isRequestingMode || _hydrating ? null : _submitForm,
              icon: _isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(LucideIcons.check, size: 16),
              label: const Text('Save Findings'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.actionBright,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              ),
            ),
          ),
        ],
      ),
      body: _hydrating
          ? const Center(
              child: AppLoadingState(
                key: Key('radiology-form-loading'),
                message: 'Loading the request…',
              ),
            )
          : SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 850),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header Patient Summary Card
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppTheme.actionBright.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppTheme.actionBright.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Row(
                      children: [
                        const CircleAvatar(
                          backgroundColor: AppTheme.actionBright,
                          foregroundColor: Colors.white,
                          radius: 20,
                          child: Icon(LucideIcons.scanLine, size: 20),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                patient.name,
                                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'ICRC ID: ${encounter.icrcId ?? "N/A"}  •  ${encounter.type.name.toUpperCase()}',
                                style: const TextStyle(fontSize: 12, color: Colors.grey),
                              ),
                            ],
                          ),
                        ),
                        if (existingRequest != null)
                          AppBadge(
                            label: existingRequest!.isCompleted
                                ? 'Completed'
                                : (_withdrawn ? 'Cancelled' : 'Pending'),
                            color: existingRequest!.isCompleted
                                ? context.colors.success
                                : (_withdrawn ? context.colors.textMuted : context.colors.warning),
                            uppercase: true,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  if (_withdrawn) ...[
                    AppInset(
                      key: const Key('radiology-form-cancelled'),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(LucideIcons.ban, size: AppDimensions.iconSm, color: context.colors.textMuted),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              'Cancelled from the chart'
                              '${_withdrawnReason == null ? '' : ': $_withdrawnReason'}. '
                              'No report is filed on a cancelled study; the ward places a new request if it is wanted.',
                              style: context.text.bodySmall.copyWith(color: context.colors.textBody),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                  ],

                  if (isRequestingMode) ...[
                    const AppEmptyState(
                      key: Key('radiology-form-not-found'),
                      icon: LucideIcons.scanLine,
                      title: 'This imaging request was not found.',
                      message: "Imaging is ordered from the patient's chart, from the imaging catalog.",
                    ),
                  ] else ...[
                    // Findings & Results Submission Card
                    Card(
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Radiology Findings & Impression',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.actionBright,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Requested: ${DateFormat('yyyy-MM-dd HH:mm').format(existingRequest!.timestamp)}',
                              style: const TextStyle(fontSize: 12, color: Colors.grey),
                            ),
                            if (existingRequest!.scheduledAt case final bookedAt?)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  'Booked for: ${DateFormat('yyyy-MM-dd HH:mm').format(bookedAt)}',
                                  key: const Key('radiology-form-booked'),
                                  style: context.text.caption.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: AppTheme.actionBright,
                                  ),
                                ),
                              ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: existingRequest!.tests.map((t) => Chip(
                                label: Text(t, style: const TextStyle(fontSize: 11)),
                                backgroundColor: isDark ? const Color(0xFF334155) : Colors.grey.shade100,
                              )).toList(),
                            ),
                            const Divider(height: 24),
                            TextField(
                              key: const Key('radiology-form-findings'),
                              controller: findingsCtrl,
                              maxLines: 5,
                              decoration: const InputDecoration(
                                labelText: 'Clinical Findings & Diagnostic Impression',
                                hintText: 'Enter detailed radiology examination findings...',
                                border: OutlineInputBorder(),
                              ),
                            ),
                            const SizedBox(height: 16),
                            TextField(
                              key: const Key('radiology-form-notes'),
                              controller: techNotesCtrl,
                              maxLines: 2,
                              decoration: const InputDecoration(
                                labelText: 'Technician Notes (Optional)',
                                hintText: 'e.g. motion artifact, contrast volume...',
                                border: OutlineInputBorder(),
                              ),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            // A finding a clinician must act on now: the
                            // ordering clinician and whoever orders on duty
                            // are alerted, and it is signed off only with
                            // what was done about it.
                            SwitchListTile(
                              key: const Key('imaging-critical-switch'),
                              contentPadding: EdgeInsets.zero,
                              value: _critical,
                              activeThumbColor: context.colors.danger,
                              onChanged: (v) => setState(() => _critical = v),
                              title: const Text('Critical finding'),
                              subtitle: const Text(
                                'Needs a clinician to act now. Alerts the ordering clinician '
                                'and whoever is ordering on duty.',
                              ),
                            ),
                            if (_critical)
                              TextField(
                                key: const Key('imaging-critical-field'),
                                controller: criticalCtrl,
                                textCapitalization: TextCapitalization.sentences,
                                decoration: const InputDecoration(
                                  labelText: 'What is critical',
                                  hintText: 'e.g. Left tension pneumothorax',
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),

                  // Radiology Attachments & X-Ray Scans Card
                  Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: AttachmentSection(
                        attachments: attachments,
                        title: 'X-Ray Images, Scan Photos & PDF Reports',
                        onAttachmentsChanged: (urls) {
                          setState(() {
                            attachments = urls;
                          });
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 32),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
