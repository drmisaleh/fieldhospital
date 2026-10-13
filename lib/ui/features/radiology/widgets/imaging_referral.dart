import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:fieldhospital/data/services/facility_identity.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/patient.dart';
import '../../../design_system/design_system.dart';
import '../../auth/controllers/auth_controller.dart';

/// What was recorded as a study's patient was referred for it.
typedef ImagingReferral = ({String facility, DateTime? appointmentAt, bool printLetter});

/// A referred study's outside report, as entered here.
typedef OutsideImagingReport = ({
  String facility,
  DateTime performedAt,
  String findings,
  String? criticalFinding,
});

/// Refers a study the hospital does not do: the receiving hospital - the
/// catalog's usual one to begin with - and the appointment there, when one
/// was made. Pops an [ImagingReferral], or null.
class ReferImagingDialog extends StatefulWidget {
  const ReferImagingDialog({super.key, required this.order, this.now});

  final RadiologyActionOrder order;
  final DateTime? now;

  @override
  State<ReferImagingDialog> createState() => _ReferImagingDialogState();
}

class _ReferImagingDialogState extends State<ReferImagingDialog> {
  late final _facility = TextEditingController(text: widget.order.referralFacility ?? '');
  DateTime? _appointment;
  bool _print = true;
  String? _error;

  @override
  void dispose() {
    _facility.dispose();
    super.dispose();
  }

  Future<void> _pickAppointment() async {
    final now = widget.now ?? DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: _appointment ?? now,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 180)),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 9, minute: 0));
    if (!mounted) return;
    setState(() => _appointment = DateTime(day.year, day.month, day.day, time?.hour ?? 0, time?.minute ?? 0));
  }

  void _save() {
    final facility = _facility.text.trim();
    if (facility.isEmpty) {
      setState(() => _error = 'Name the hospital the patient is referred to.');
      return;
    }
    Navigator.of(context).pop((facility: facility, appointmentAt: _appointment, printLetter: _print));
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      key: const Key('refer-imaging-dialog'),
      title: 'Refer out',
      subtitle: '${widget.order.title} is not done here.',
      icon: LucideIcons.truck,
      maxWidth: AppDimensions.dialogMedium,
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const Key('refer-imaging-save'), onPressed: _save, child: const Text('Mark referred')),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('refer-imaging-facility'),
            controller: _facility,
            decoration: const InputDecoration(labelText: 'Referred to *', hintText: 'The hospital that will do the study'),
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                key: const Key('refer-imaging-appointment'),
                icon: const Icon(LucideIcons.calendarClock, size: AppDimensions.iconSm),
                label: Text(
                  _appointment == null
                      ? 'Add appointment'
                      : 'Appointment ${DateFormat('EEE d MMM HH:mm').format(_appointment!)}',
                  softWrap: true,
                ),
                onPressed: _pickAppointment,
              ),
              if (_appointment != null)
                TextButton(onPressed: () => setState(() => _appointment = null), child: const Text('Clear')),
            ],
          ),
          CheckboxListTile(
            key: const Key('refer-imaging-print'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('Print the referral letter'),
            value: _print,
            onChanged: (v) => setState(() => _print = v ?? false),
          ),
          if (_error != null) Text(_error!, key: const Key('refer-imaging-error'), style: context.text.error),
        ],
      ),
    );
  }
}

/// A referred study's report from the hospital that did it: where, when,
/// what it found, and any critical finding the team is alerted to. Entered
/// by the ordering team or imaging staff; signed off as any result. Pops an
/// [OutsideImagingReport], or null.
class OutsideImagingReportDialog extends StatefulWidget {
  const OutsideImagingReportDialog({super.key, required this.order, this.now});

  final RadiologyActionOrder order;
  final DateTime? now;

  @override
  State<OutsideImagingReportDialog> createState() => _OutsideImagingReportDialogState();
}

class _OutsideImagingReportDialogState extends State<OutsideImagingReportDialog> {
  late final _facility = TextEditingController(text: widget.order.referralFacility ?? '');
  final _findings = TextEditingController();
  final _critical = TextEditingController();
  /// The appointment's day, once it has come; today otherwise - a report is
  /// not of a study still to be done.
  late DateTime _performed = () {
    final now = widget.now ?? DateTime.now();
    final appointment = widget.order.appointmentAt;
    return appointment != null && appointment.isBefore(now) ? appointment : now;
  }();
  bool _isCritical = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_facility, _findings, _critical]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDay() async {
    final now = widget.now ?? DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: _performed.isAfter(now) ? now : _performed,
      firstDate: widget.order.createdAt.subtract(const Duration(days: 1)),
      lastDate: now,
    );
    if (day != null) setState(() => _performed = day);
  }

  void _save() {
    final facility = _facility.text.trim();
    final findings = _findings.text.trim();
    if (facility.isEmpty || findings.isEmpty) {
      setState(() => _error = 'Say where it was done and what the report says.');
      return;
    }
    if (_isCritical && _critical.text.trim().isEmpty) {
      setState(() => _error = 'Say what the critical finding is: it is what the team is alerted with.');
      return;
    }
    Navigator.of(context).pop((
      facility: facility,
      performedAt: _performed,
      findings: findings,
      criticalFinding: _isCritical ? _critical.text.trim() : null,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      key: const Key('outside-report-dialog'),
      title: 'Enter outside report',
      subtitle: widget.order.title,
      icon: LucideIcons.fileText,
      maxWidth: AppDimensions.dialogMedium,
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const Key('outside-report-save'), onPressed: _save, child: const Text('Save report')),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('outside-report-facility'),
            controller: _facility,
            decoration: const InputDecoration(labelText: 'Done at *'),
          ),
          const SizedBox(height: AppSpacing.sm),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton.icon(
              key: const Key('outside-report-date'),
              icon: const Icon(LucideIcons.calendar, size: AppDimensions.iconSm),
              label: Text('Done on ${DateFormat('EEE d MMM yyyy').format(_performed)}', softWrap: true),
              onPressed: _pickDay,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            key: const Key('outside-report-findings'),
            controller: _findings,
            minLines: 4,
            maxLines: null,
            decoration: const InputDecoration(labelText: 'Report: findings and impression *', alignLabelWithHint: true),
          ),
          SwitchListTile(
            key: const Key('outside-report-critical'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Critical finding: alert the team'),
            value: _isCritical,
            onChanged: (v) => setState(() => _isCritical = v),
          ),
          if (_isCritical)
            TextField(
              key: const Key('outside-report-critical-finding'),
              controller: _critical,
              maxLines: null,
              decoration: const InputDecoration(labelText: 'Critical finding', isDense: true),
            ),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(_error!, key: const Key('outside-report-error'), style: context.text.error),
          ],
        ],
      ),
    );
  }
}

/// Type on the printed letter: points on paper, not the screen's scale.
pw.TextStyle _pdfText(double size, {bool bold = false, PdfColor? color}) =>
    pw.TextStyle(fontSize: size, fontWeight: bold ? pw.FontWeight.bold : null, color: color);

/// The referral letter the patient carries to the hospital doing [order]:
/// who they are, what is asked and why, and who asked.
Future<Uint8List> imagingReferralPdf(
  RadiologyActionOrder order, {
  Patient? patient,
  required String facility,
  DateTime? appointmentAt,
  DateTime? printedAt,
}) async {
  final when = DateFormat('d MMM yyyy HH:mm');
  final printed = printedAt ?? DateTime.now();
  pw.Widget row(String label, String value) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 3),
        child: pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.SizedBox(width: 130, child: pw.Text(label, style: const pw.TextStyle(color: PdfColors.grey700))),
            pw.Expanded(child: pw.Text(value)),
          ],
        ),
      );
  final doc = pw.Document(title: 'Imaging referral', creator: FacilityIdentity.currentName);
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(40),
    build: (_) => [
      pw.Text(FacilityIdentity.currentName, style: _pdfText(12, color: PdfColors.grey700)),
      pw.SizedBox(height: 4),
      pw.Text('Imaging referral', style: _pdfText(22, bold: true)),
      pw.SizedBox(height: 4),
      pw.Text('To: $facility', style: _pdfText(14, bold: true)),
      if (appointmentAt != null) pw.Text('Appointment: ${when.format(appointmentAt)}'),
      pw.Divider(),
      if (patient != null) ...[
        row('Patient', patient.name),
        if (patient.mrn != null) row('Record number', patient.mrnLabel),
        row('Age, sex', '${patient.ageString}, ${patient.gender.displayName}'),
      ],
      pw.SizedBox(height: 8),
      row('Study requested', order.title),
      row('Priority', order.priority.displayName),
      if (order.clinicalIndication != null) row('Clinical indication', order.clinicalIndication!),
      row('Requested by', orderRequesterName(order)),
      row('Requested on', when.format(order.createdAt)),
      pw.SizedBox(height: 16),
      pw.Text('Please send the report back with the patient, or to the referring team.'),
      pw.SizedBox(height: 40),
      pw.Text('Signature ____________________________'),
      pw.SizedBox(height: 8),
      pw.Text('Printed ${when.format(printed)}', style: _pdfText(9, color: PdfColors.grey700)),
    ],
  ));
  return doc.save();
}

/// Opens the system's print dialog for [order]'s referral letter.
Future<void> printImagingReferral(
  RadiologyActionOrder order, {
  Patient? patient,
  required String facility,
  DateTime? appointmentAt,
}) =>
    Printing.layoutPdf(
      name: 'Imaging referral - ${patient?.name ?? order.title}',
      onLayout: (_) => imagingReferralPdf(order, patient: patient, facility: facility, appointmentAt: appointmentAt),
    );
