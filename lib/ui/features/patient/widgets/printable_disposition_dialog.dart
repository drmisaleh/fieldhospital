import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/clinical_service.dart';

/// Interactive dialog providing a printable, official ICRC Discharge Summary.
class PrintableDischargeSummaryDialog extends StatelessWidget {
  final Patient patient;
  final ClinicalService encounter;
  final DispositionActionOrder? dispositionOrder;
  final List<String> activeDiagnoses;
  final String clinicianName;

  const PrintableDischargeSummaryDialog({
    super.key,
    required this.patient,
    required this.encounter,
    this.dispositionOrder,
    this.activeDiagnoses = const [],
    this.clinicianName = 'Attending Clinician',
  });

  static Future<void> show(
    BuildContext context, {
    required Patient patient,
    required ClinicalService encounter,
    DispositionActionOrder? dispositionOrder,
    List<String> activeDiagnoses = const [],
    String clinicianName = 'Attending Clinician',
  }) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => PrintableDischargeSummaryDialog(
        patient: patient,
        encounter: encounter,
        dispositionOrder: dispositionOrder,
        activeDiagnoses: activeDiagnoses,
        clinicianName: clinicianName,
      ),
    );
  }

  // What was confirmed at the bedside, falling back to what was ordered.
  String? get _condition =>
      dispositionOrder?.execution?.conditionAtDischarge ??
      dispositionOrder?.conditionAtDisposition;
  List<String>? get _takeHomeMeds =>
      dispositionOrder?.execution?.takeHomeMedications ??
      dispositionOrder?.takeHomeMedications;
  String? get _instructions =>
      dispositionOrder?.execution?.instructions ?? dispositionOrder?.instructions;

  String _generatePlainText() {
    final df = DateFormat('yyyy-MM-dd HH:mm');
    final dischargeDateStr = encounter.dischargeDateTime != null
        ? df.format(encounter.dischargeDateTime!)
        : (dispositionOrder?.createdAt != null
            ? df.format(dispositionOrder!.createdAt)
            : 'Pending');

    final buffer = StringBuffer();
    buffer.writeln('========================================================');
    buffer.writeln('   ICRC FIELD HOSPITAL — PATIENT DISCHARGE SUMMARY');
    buffer.writeln('========================================================');
    buffer.writeln('Patient Name: ${patient.name}');
    buffer.writeln('ICRC / Hospital ID: ${patient.id}');
    buffer.writeln('Age / Gender: ${patient.ageString} • ${patient.gender.displayName}');
    buffer.writeln('Blood Group: ${patient.bloodGroup ?? "Unknown"}');
    buffer.writeln('Admission Date: ${df.format(encounter.admissionDateTime ?? encounter.timestamp)}');
    buffer.writeln('Discharge Date: $dischargeDateStr');
    buffer.writeln('Encounter Type: ${encounter.type.displayName}');
    buffer.writeln('Condition at Discharge: ${_condition ?? "Stable / Improved"}');
    buffer.writeln('--------------------------------------------------------');
    buffer.writeln('DIAGNOSES:');
    if (activeDiagnoses.isNotEmpty) {
      for (final dx in activeDiagnoses) {
        buffer.writeln('  • $dx');
      }
    } else {
      buffer.writeln('  • Clinical Evaluation Completed');
    }
    buffer.writeln('--------------------------------------------------------');
    final meds = _takeHomeMeds;
    if (meds != null && meds.isNotEmpty) {
      buffer.writeln('TAKE-HOME MEDICATIONS:');
      for (final med in meds) {
        buffer.writeln('  • $med');
      }
      buffer.writeln('--------------------------------------------------------');
    }
    buffer.writeln('DISCHARGE INSTRUCTIONS & WARNING SIGNS:');
    buffer.writeln(_instructions ??
        'Continue prescribed medications. Keep surgical wounds clean and dry. Return immediately if you experience fever, severe pain, or bleeding.');
    buffer.writeln('--------------------------------------------------------');
    if (dispositionOrder?.followUpDate != null || dispositionOrder?.targetClinicName != null) {
      buffer.writeln('FOLLOW-UP APPOINTMENT:');
      buffer.writeln('  Clinic: ${dispositionOrder?.targetClinicName ?? "OPD"}');
      if (dispositionOrder?.followUpDate != null) {
        buffer.writeln('  Date: ${df.format(dispositionOrder!.followUpDate!)}');
      }
      buffer.writeln('--------------------------------------------------------');
    }
    buffer.writeln('Discharging Clinician: $clinicianName');
    buffer.writeln('Signature: ___________________________');
    buffer.writeln('========================================================');
    return buffer.toString();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final df = DateFormat('MMMM dd, yyyy • HH:mm');
    final dischargeDateStr = encounter.dischargeDateTime != null
        ? df.format(encounter.dischargeDateTime!)
        : (dispositionOrder?.createdAt != null
            ? df.format(dispositionOrder!.createdAt)
            : 'Pending Sign-off');

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      backgroundColor: isDark ? const Color(0xFF0F172A) : Colors.white,
      child: Container(
        width: 780,
        constraints: const BoxConstraints(maxHeight: 880),
        padding: const EdgeInsets.all(28),
        child: Column(
          children: [
            // Action Bar
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(LucideIcons.printer, size: 20, color: Color(0xFF10B981)),
                    ),
                    const SizedBox(width: 12),
                    const Text(
                      'Discharge Summary Document',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: _generatePlainText()));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Discharge Summary copied to clipboard'),
                            duration: Duration(seconds: 2),
                          ),
                        );
                      },
                      icon: const Icon(LucideIcons.copy, size: 15),
                      label: const Text('Copy Text'),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      icon: const Icon(LucideIcons.x, size: 20),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Divider(height: 1),
            const SizedBox(height: 16),

            // Printable Paper Container
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E293B) : const Color(0xFFFAFAFA),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                  ),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Official Header
                      Center(
                        child: Column(
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  width: 28,
                                  height: 28,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFEF4444),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Center(
                                    child: Icon(Icons.add, color: Colors.white, size: 20),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                const Text(
                                  'ICRC FIELD HOSPITAL',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 1.2,
                                    color: Color(0xFFEF4444),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'CLINICAL DISCHARGE SUMMARY & PATIENT HANDOVER',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 0.5,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Medical Records & Patient Administration Services',
                              style: TextStyle(fontSize: 11, color: isDark ? Colors.grey[400] : const Color(0xFF64748B)),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Divider(thickness: 1.5),
                      const SizedBox(height: 12),

                      // Patient Demographic Summary Grid
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF0F172A) : Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                        ),
                        child: Wrap(
                          spacing: 24,
                          runSpacing: 10,
                          children: [
                            _buildInfoItem('Patient Name', patient.name),
                            _buildInfoItem('ICRC Patient ID', patient.id.substring(0, patient.id.length.clamp(0, 8))),
                            _buildInfoItem('Age / Gender', '${patient.ageString} • ${patient.gender.displayName}'),
                            _buildInfoItem('Blood Group', patient.bloodGroup ?? 'Unknown'),
                            _buildInfoItem('Admission Date', df.format(encounter.admissionDateTime ?? encounter.timestamp)),
                            _buildInfoItem('Discharge Date', dischargeDateStr),
                            _buildInfoItem('Condition at Discharge', _condition ?? 'Stable / Good'),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Diagnoses
                      const Text(
                        '1. Primary Diagnoses & Clinical Impression',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF0F172A) : Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                        ),
                        child: activeDiagnoses.isNotEmpty
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: activeDiagnoses.map((d) => Padding(
                                  padding: const EdgeInsets.only(bottom: 4),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      const Text('• ', style: TextStyle(fontWeight: FontWeight.bold)),
                                      Expanded(child: Text(d, style: const TextStyle(fontSize: 13))),
                                    ],
                                  ),
                                )).toList(),
                              )
                            : const Text('Clinical encounter completed and evaluated.', style: TextStyle(fontSize: 13)),
                      ),
                      const SizedBox(height: 16),

                      // Take-Home Medications Table
                      if (_takeHomeMeds?.isNotEmpty ?? false) ...[
                        const Text(
                          '2. Take-Home Medications & Prescriptions',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981).withValues(alpha: 0.06),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.3)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: _takeHomeMeds!.map((med) => Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Icon(LucideIcons.pill, size: 14, color: Color(0xFF10B981)),
                                  const SizedBox(width: 8),
                                  Expanded(child: Text(med, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))),
                                ],
                              ),
                            )).toList(),
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],

                      // Discharge Instructions
                      const Text(
                        '3. Discharge Instructions & Alarm Warning Signs',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF0F172A) : Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                        ),
                        child: Text(
                          _instructions ??
                              'Take all medications as prescribed. Keep surgical dressings clean and dry. Report to emergency immediately if you experience high fever, severe acute pain, wound redness/discharge, or persistent shortness of breath.',
                          style: const TextStyle(fontSize: 13, height: 1.4),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Follow-up Appointment
                      if (dispositionOrder?.followUpDate != null || dispositionOrder?.targetClinicName != null) ...[
                        const Text(
                          '4. Outpatient Follow-up Appointment',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0D9488).withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFF0D9488).withValues(alpha: 0.3)),
                          ),
                          child: Row(
                            children: [
                              const Icon(LucideIcons.calendarCheck, size: 18, color: Color(0xFF0D9488)),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  '${dispositionOrder?.targetClinicName ?? "Outpatient Clinic"}${dispositionOrder?.followUpDate != null ? " on ${df.format(dispositionOrder!.followUpDate!)}" : ""}',
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF0D9488)),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 24),
                      ],

                      // Signatures Footer
                      const Divider(),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Attending Clinician: $clinicianName', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                              const SizedBox(height: 4),
                              Text('Date: ${DateFormat("yyyy-MM-dd").format(DateTime.now())}', style: TextStyle(fontSize: 11, color: isDark ? Colors.grey[400] : const Color(0xFF64748B))),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              const Text('Signature / Stamp:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                              const SizedBox(height: 16),
                              Container(width: 160, height: 1, color: isDark ? Colors.grey[600] : Colors.grey[400]),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoItem(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label.toUpperCase(),
          style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Color(0xFF64748B), letterSpacing: 0.5),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }
}

/// Interactive dialog providing a printable, official ICRC Inter-Facility Referral Handover Letter.
class PrintableReferralLetterDialog extends StatelessWidget {
  final Patient patient;
  final ClinicalService encounter;
  final DispositionActionOrder? dispositionOrder;
  final ReferralActionOrder? referralOrder;
  final List<String> activeDiagnoses;
  final String clinicianName;

  const PrintableReferralLetterDialog({
    super.key,
    required this.patient,
    required this.encounter,
    this.dispositionOrder,
    this.referralOrder,
    this.activeDiagnoses = const [],
    this.clinicianName = 'Attending Clinician',
  });

  static Future<void> show(
    BuildContext context, {
    required Patient patient,
    required ClinicalService encounter,
    DispositionActionOrder? dispositionOrder,
    ReferralActionOrder? referralOrder,
    List<String> activeDiagnoses = const [],
    String clinicianName = 'Attending Clinician',
  }) {
    return showDialog<void>(
      context: context,
      builder: (ctx) => PrintableReferralLetterDialog(
        patient: patient,
        encounter: encounter,
        dispositionOrder: dispositionOrder,
        referralOrder: referralOrder,
        activeDiagnoses: activeDiagnoses,
        clinicianName: clinicianName,
      ),
    );
  }

  // Each detail comes from the older referral order if that is what this is,
  // else from what was confirmed at handover, else from the disposition order.
  static String? _given(String? value) =>
      (value != null && value.trim().isNotEmpty) ? value : null;

  DispositionExecution? get _done => dispositionOrder?.execution;

  String get targetFacility =>
      _given(referralOrder?.targetFacility) ??
      _given(_done?.receivingFacility) ??
      _given(dispositionOrder?.receivingFacility) ??
      'Specialized Referral Facility';

  String get targetDepartment =>
      _given(referralOrder?.targetDepartment) ??
      _given(dispositionOrder?.targetDepartment) ??
      'Emergency / Surgery';

  String get receivingPhysician =>
      _given(referralOrder?.receivingPhysician) ??
      _given(_done?.receivingPhysician) ??
      _given(dispositionOrder?.receivingPhysician) ??
      'On-Duty Medical Officer';

  String get receivingContact =>
      _given(referralOrder?.receivingContact) ??
      _given(_done?.receivingContact) ??
      _given(dispositionOrder?.receivingContact) ??
      'N/A';

  String get transportMode =>
      _given(referralOrder?.transportMode) ??
      _given(_done?.transportMode) ??
      _given(dispositionOrder?.transportMode) ??
      'ICRC Ambulance';

  String get escortPersonnel =>
      _given(referralOrder?.escortPersonnel) ??
      _given(_done?.escortPersonnel) ??
      _given(dispositionOrder?.escortPersonnel) ??
      'Paramedic';

  String? get enRouteSupport =>
      _given(referralOrder?.enRouteSupport) ??
      _given(_done?.enRouteSupport) ??
      _given(dispositionOrder?.enRouteSupport);

  String get conditionAtTransfer =>
      _done?.conditionAtDischarge ??
      dispositionOrder?.conditionAtDisposition ??
      'Stable for Transport';

  DateTime get transferDateTime =>
      referralOrder?.createdAt ??
      dispositionOrder?.executedAt ??
      dispositionOrder?.dispatchedAt ??
      dispositionOrder?.createdAt ??
      DateTime.now();

  String get handoverSummary =>
      _given(referralOrder?.clinicalSummary) ??
      _given(referralOrder?.reason) ??
      _given(dispositionOrder?.transferReason) ??
      _given(dispositionOrder?.dischargeSummary) ??
      _given(dispositionOrder?.instructions) ??
      'Patient requires tertiary-level surgical/intensive management.';

  String _generatePlainText() {
    final df = DateFormat('yyyy-MM-dd HH:mm');
    final buffer = StringBuffer();
    buffer.writeln('========================================================');
    buffer.writeln('   ICRC FIELD HOSPITAL — INTER-FACILITY REFERRAL LETTER');
    buffer.writeln('========================================================');
    buffer.writeln('To Facility: $targetFacility');
    buffer.writeln('Target Department: $targetDepartment');
    buffer.writeln('Receiving Physician: $receivingPhysician');
    buffer.writeln('Receiving Contact: $receivingContact');
    buffer.writeln('--------------------------------------------------------');
    buffer.writeln('PATIENT DETAILS:');
    buffer.writeln('  Name: ${patient.name}');
    buffer.writeln('  ICRC ID: ${patient.id}');
    buffer.writeln('  Age / Gender: ${patient.ageString} • ${patient.gender.displayName}');
    buffer.writeln('  Blood Group: ${patient.bloodGroup ?? "Unknown"}');
    buffer.writeln('  Arrival at Field Hospital: ${df.format(encounter.admissionDateTime ?? encounter.timestamp)}');
    buffer.writeln('  Transfer Date & Time: ${df.format(transferDateTime)}');
    buffer.writeln('  Condition at Transfer: $conditionAtTransfer');
    buffer.writeln('--------------------------------------------------------');
    buffer.writeln('TRANSPORT & MEDICAL ESCORT LOGISTICS:');
    buffer.writeln('  Transport Mode: $transportMode');
    buffer.writeln('  Escort Personnel: $escortPersonnel');
    if (enRouteSupport != null && enRouteSupport!.isNotEmpty) {
      buffer.writeln('  En-route Medical Support: $enRouteSupport');
    }
    buffer.writeln('--------------------------------------------------------');
    buffer.writeln('PRIMARY DIAGNOSES & CLINICAL REASON FOR TRANSFER:');
    if (activeDiagnoses.isNotEmpty) {
      for (final dx in activeDiagnoses) {
        buffer.writeln('  • $dx');
      }
    }
    buffer.writeln('Reason / Handover Summary:');
    buffer.writeln(handoverSummary);
    buffer.writeln('--------------------------------------------------------');
    buffer.writeln('Referring Clinician: $clinicianName');
    buffer.writeln('Signature: ___________________________');
    buffer.writeln('========================================================');
    return buffer.toString();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final df = DateFormat('MMMM dd, yyyy • HH:mm');

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      backgroundColor: isDark ? const Color(0xFF0F172A) : Colors.white,
      child: Container(
        width: 780,
        constraints: const BoxConstraints(maxHeight: 880),
        padding: const EdgeInsets.all(28),
        child: Column(
          children: [
            // Action Bar
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFD97706).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(LucideIcons.landmark, size: 20, color: Color(0xFFD97706)),
                    ),
                    const SizedBox(width: 12),
                    const Text(
                      'Inter-Facility Referral Handover Letter',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                Row(
                  children: [
                    OutlinedButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: _generatePlainText()));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Referral Letter copied to clipboard'),
                            duration: Duration(seconds: 2),
                          ),
                        );
                      },
                      icon: const Icon(LucideIcons.copy, size: 15),
                      label: const Text('Copy Text'),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      icon: const Icon(LucideIcons.x, size: 20),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Divider(height: 1),
            const SizedBox(height: 16),

            // Paper Sheet
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E293B) : const Color(0xFFFAFAFA),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                  ),
                ),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Header
                      Center(
                        child: Column(
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  width: 28,
                                  height: 28,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFEF4444),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Center(
                                    child: Icon(Icons.add, color: Colors.white, size: 20),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                const Text(
                                  'ICRC FIELD HOSPITAL',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 1.2,
                                    color: Color(0xFFEF4444),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'OFFICIAL MEDICAL REFERRAL & HANDOVER DOSSIER',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Divider(thickness: 1.5),
                      const SizedBox(height: 12),

                      // Destination & Receiving Hospital Box
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD97706).withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFD97706).withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          children: [
                            const Icon(LucideIcons.landmark, size: 22, color: Color(0xFFD97706)),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'TO: $targetFacility',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFFD97706)),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Target Dept: $targetDepartment • Attn: $receivingPhysician${receivingContact.isNotEmpty && receivingContact != "N/A" ? " ($receivingContact)" : ""}',
                                    style: TextStyle(fontSize: 12, color: isDark ? Colors.grey[300] : const Color(0xFF475569)),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Patient Demographics
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF0F172A) : Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                        ),
                        child: Wrap(
                          spacing: 24,
                          runSpacing: 10,
                          children: [
                            _buildInfoItem('Patient Name', patient.name),
                            _buildInfoItem('ICRC ID', patient.id.substring(0, patient.id.length.clamp(0, 8))),
                            _buildInfoItem('Age / Gender', '${patient.ageString} • ${patient.gender.displayName}'),
                            _buildInfoItem('Blood Group', patient.bloodGroup ?? 'Unknown'),
                            _buildInfoItem('Transfer Date', df.format(transferDateTime)),
                            _buildInfoItem('Transfer Condition', conditionAtTransfer),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Transport & Escort Logistics
                      const Text(
                        '1. Transport & Medical Escort Logistics',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF0F172A) : Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                        ),
                        child: Wrap(
                          spacing: 24,
                          runSpacing: 8,
                          children: [
                            _buildInfoItem('Transport Mode', transportMode),
                            _buildInfoItem('Medical Escort', escortPersonnel),
                            if (enRouteSupport != null && enRouteSupport!.isNotEmpty)
                              _buildInfoItem('En-route Support', enRouteSupport!),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Clinical Indication & Reason
                      const Text(
                        '2. Clinical Indication & Reason for Transfer',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                      const SizedBox(height: 6),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF0F172A) : Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                        ),
                        child: Text(
                          handoverSummary,
                          style: const TextStyle(fontSize: 13, height: 1.4),
                        ),
                      ),
                      const SizedBox(height: 24),

                      // Signatures Footer
                      const Divider(),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Referring Clinician: $clinicianName', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                              const SizedBox(height: 4),
                              Text('Date: ${DateFormat("yyyy-MM-dd HH:mm").format(DateTime.now())}', style: TextStyle(fontSize: 11, color: isDark ? Colors.grey[400] : const Color(0xFF64748B))),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              const Text('Referring Doctor Signature:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                              const SizedBox(height: 16),
                              Container(width: 160, height: 1, color: isDark ? Colors.grey[600] : Colors.grey[400]),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoItem(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label.toUpperCase(),
          style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Color(0xFF64748B), letterSpacing: 0.5),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }
}
