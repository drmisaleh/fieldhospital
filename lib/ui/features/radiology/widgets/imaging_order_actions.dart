import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/services/database_service.dart';
import '../../../design_system/design_system.dart';
import 'imaging_findings_dialogs.dart';
import 'imaging_referral.dart';

export 'imaging_referral.dart' show printImagingReferral;

/// The steps an imaging order is taken through outside the radiographer's
/// report form - from its row on the chart and from the radiology portal
/// alike. Each returns whether the order was changed.

/// A doctor's ultrasound, reported by the doctor who performed it: it is
/// completed with the findings, for the ordering doctor to sign off.
Future<bool> reportUltrasound(BuildContext context, RadiologyActionOrder order) async {
  final report = await showDialog<UltrasoundReport>(
    context: context,
    builder: (_) => UltrasoundReportDialog(orderTitle: order.title),
  );
  if (report == null) return false;
  final now = DateTime.now();
  try {
    await Get.find<DatabaseService>().updateRadiologyRequest(order.copyWith(
      status: 'completed',
      updatedAt: now,
      completedAt: now,
      reportSummary: report.findings,
      criticalFinding: report.criticalFinding,
    ));
    AppToast.success('Findings recorded', order.title);
    return true;
  } catch (e) {
    AppToast.error('Findings not recorded', e is StateError ? e.message : '$e');
    return false;
  }
}

/// A study done elsewhere: the patient is referred, with the receiving
/// hospital and any appointment, and the letter printed to carry.
Future<bool> referImagingOrder(BuildContext context, RadiologyActionOrder order, {Patient? patient}) async {
  final referral = await showDialog<ImagingReferral>(
    context: context,
    builder: (_) => ReferImagingDialog(order: order),
  );
  if (referral == null) return false;
  final now = DateTime.now();
  try {
    await Get.find<DatabaseService>().updateRadiologyRequest(order.copyWith(
      status: 'referred',
      updatedAt: now,
      referralFacility: referral.facility,
      referredAt: now,
      appointmentAt: referral.appointmentAt,
    ));
    AppToast.success('Referred', '${order.title} to ${referral.facility}');
  } catch (e) {
    AppToast.error('Not referred', e is StateError ? e.message : '$e');
    return false;
  }
  if (referral.printLetter) {
    await printImagingReferral(
      order,
      patient: patient,
      facility: referral.facility,
      appointmentAt: referral.appointmentAt,
    );
  }
  return true;
}

/// A referred study's report from the hospital that did it, which completes
/// it for the ordering doctor to sign off.
Future<bool> enterOutsideImagingReport(BuildContext context, RadiologyActionOrder order) async {
  final report = await showDialog<OutsideImagingReport>(
    context: context,
    builder: (_) => OutsideImagingReportDialog(order: order),
  );
  if (report == null) return false;
  final now = DateTime.now();
  try {
    await Get.find<DatabaseService>().updateRadiologyRequest(order.copyWith(
      status: 'completed',
      updatedAt: now,
      completedAt: now,
      referralFacility: report.facility,
      outsidePerformedAt: report.performedAt,
      reportSummary: report.findings,
      criticalFinding: report.criticalFinding,
    ));
    AppToast.success('Outside report entered', order.title);
    return true;
  } catch (e) {
    AppToast.error('Report not entered', e is StateError ? e.message : '$e');
    return false;
  }
}
