import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/drug_product.dart';
import 'package:icrc_fieldhospital/data/models/lab_models.dart';
import 'package:icrc_fieldhospital/data/models/opd_quick_order.dart';
import 'package:icrc_fieldhospital/data/models/outpatient_clinic.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/views/clinical_plan_form_view.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../allergy_plan_gate.dart';
import '../order_row.dart';
import '../../../radiology/widgets/imaging_study_picker.dart';
import '../preset_dose_check.dart';

/// What a quick order of [kind] places, for its icon and hue.
ActionCategory _categoryOf(OpdQuickOrderKind kind) => switch (kind) {
      OpdQuickOrderKind.medication => ActionCategory.medication,
      OpdQuickOrderKind.laboratory => ActionCategory.laboratory,
      OpdQuickOrderKind.radiology => ActionCategory.radiology,
    };

/// OPD Prescriptions & Orders Panel: the visit's clinic's quick orders - one
/// tap for a prescription or an investigation, as the clinic has set them up
/// (Settings › Outpatient clinics) - and the visit's orders, each with its
/// result and the next step on it for whoever may take that step.
class OpdPrescriptionsOrdersPanel extends StatefulWidget {
  final ClinicalService encounter;
  final Patient patient;
  final List<ClinicalAction> actions;
  final bool canEdit;

  /// The encounter's structured lab results, shown on the lab orders.
  final List<LabResult> labResults;

  const OpdPrescriptionsOrdersPanel({
    super.key,
    required this.encounter,
    required this.patient,
    required this.actions,
    this.canEdit = true,
    this.labResults = const [],
  });

  @override
  State<OpdPrescriptionsOrdersPanel> createState() => _OpdPrescriptionsOrdersPanelState();
}

class _OpdPrescriptionsOrdersPanelState extends State<OpdPrescriptionsOrdersPanel> {
  static const _all = 'All';
  String _selectedGroup = _all;
  bool _isPlacingOrder = false;

  /// Placing an order needs create_clinical_plan, as place_orders does (the
  /// actions policies): editing the encounter is not enough. The buttons
  /// were shown to the ward, whose taps came back as a policy error. The
  /// ward gives a verbal order from the Orders tab instead.
  bool get _canOrder =>
      widget.canEdit &&
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().can(AppPermissions.createClinicalPlan);

  /// Whoever carries out nursing care places the clinic's protocol tests
  /// (place_protocol_order) before the doctor sees the patient.
  bool get _canPlaceProtocol =>
      widget.canEdit &&
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().can(AppPermissions.nursingCarePlans);

  /// Places protocol test [entry], in the attending's name.
  Future<void> _placeProtocolOrder(OpdQuickOrder entry) async {
    if (_isPlacingOrder || !Get.isRegistered<DatabaseService>()) return;
    setState(() => _isPlacingOrder = true);
    try {
      await Get.find<DatabaseService>().placeProtocolOrder(
        encounterId: widget.encounter.id,
        quickOrderId: entry.id,
      );
      if (mounted) {
        AppToast.success('Ordered per protocol', '${entry.label} added to the visit');
      }
    } catch (e) {
      if (mounted) {
        AppToast.error('Order not placed', '$e'.replaceFirst('Bad state: ', ''));
      }
    } finally {
      if (mounted) setState(() => _isPlacingOrder = false);
    }
  }

  /// The encounter's order form, open at [section].
  void _openOrderForm({ActionCategory section = ActionCategory.laboratory}) =>
      ClinicalPlanFormView.openOrders(
        context,
        encounterId: widget.encounter.id,
        encounter: widget.encounter,
        patient: widget.patient,
        section: section,
      );

  Future<void> _placeQuickOrder(OpdQuickOrder entry, DrugProduct? product) async {
    if (!Get.isRegistered<DatabaseService>()) return;
    // One tap, one order: a second tap while the first is saving is not
    // another prescription.
    if (_isPlacingOrder) return;
    if (entry.opensForm) {
      _openOrderForm(section: ActionCategory.medication);
      return;
    }
    // A fixed adult dose, for an adult; doxycycline and ciprofloxacin not
    // while pregnancy is possible.
    if (entry.isMedication &&
        !presetDoseAllowed(
          context,
          patient: widget.patient,
          encounter: widget.encounter,
          drug: entry.drugName,
          cautions: entry.cautions,
        )) {
      return;
    }
    setState(() => _isPlacingOrder = true);

    try {
      final db = Get.find<DatabaseService>();
      final auth = Get.find<AuthController>();
      final now = DateTime.now();

      final currentUserId = auth.user.value?.uid ?? 'clinic_doctor';
      final currentUserName = auth.user.value?.name ?? 'Clinic Doctor';
      final detail = entry.detail.trim().isEmpty ? null : entry.detail.trim();

      final ClinicalAction action;
      switch (entry.kind) {
        case OpdQuickOrderKind.medication:
          // An outpatient's medicine goes home with them: a prescription the
          // pharmacy supplies, not doses charted here.
          final regimen = MedicationActionOrder(
            id: '',
            patientId: widget.patient.id,
            encounterId: widget.encounter.id,
            planId: '',
            requestedBy: currentUserName,
            requestedById: currentUserId,
            createdAt: now,
            updatedAt: now,
            priority: ActionPriority.routine,
            orderType: 'start',
            // The quick order's own dose, frequency and course: the detail
            // line used to be taken for the dose ("PO" of "TDS x 5 days"),
            // once a day, until discontinued.
            medication: entry.drugName,
            dose: entry.dose!,
            frequency: entry.frequency ?? 'QD',
            duration: entry.duration,
            route: entry.route ?? product?.defaultRoute ?? 'PO',
            // The regimen in words is how it is taken, not why: it used to be
            // filed as the indication.
            indication: entry.indication,
            instructions: detail,
            therapyCategory: TherapyCategory.medication,
            status: 'active',
          );
          var prescription = regimen.toMedicationOrder().copyWith(
                orderKind: MedicationOrderKind.prescription,
                supplySource: PrescriptionSupply.pharmacy,
              );
          if (product != null) {
            prescription = prescription.copyWith(
              drugProductId: product.id,
              formulation: product.formulation,
            );
          }
          action = MedicationActionOrder.fromMedicationOrder(
            prescription,
            requestedBy: currentUserName,
            requestedById: currentUserId,
          );
        case OpdQuickOrderKind.laboratory:
          action = LabActionOrder(
            id: '',
            patientId: widget.patient.id,
            encounterId: widget.encounter.id,
            planId: '',
            requestedBy: currentUserName,
            requestedById: currentUserId,
            createdAt: now,
            updatedAt: now,
            priority: ActionPriority.routine,
            tests: entry.tests.isEmpty ? [entry.label] : List.of(entry.tests),
            clinicalNotes: detail,
          );
        case OpdQuickOrderKind.radiology:
          final study = entry.imagingStudyIn(imagingCatalogNow());
          action = study != null
              ? RadiologyActionOrder.fromStudy(
                  study,
                  patientId: widget.patient.id,
                  encounterId: widget.encounter.id,
                  requestedBy: currentUserName,
                  requestedById: currentUserId,
                  createdAt: now,
                  laterality: entry.laterality,
                  clinicalIndication: detail,
                )
              : RadiologyActionOrder(
                  id: '',
                  patientId: widget.patient.id,
                  encounterId: widget.encounter.id,
                  planId: '',
                  requestedBy: currentUserName,
                  requestedById: currentUserId,
                  createdAt: now,
                  updatedAt: now,
                  priority: ActionPriority.routine,
                  modality: entry.modality ?? 'Radiology',
                  bodySite: entry.bodySite ?? entry.label,
                  clinicalIndication: detail,
                );
      }

      // Among the encounter's orders outside a plan, not a plan of its own
      // per tap. Checks every new drug against the allergy record first;
      // null when the clinician chose not to go ahead, and nothing was saved.
      final saved = await placeOrdersWithAllergyGate(
        context,
        db: db,
        patientId: widget.patient.id,
        encounterId: widget.encounter.id,
        actions: [action],
      );
      if (saved == null) return;

      if (mounted) {
        AppToast.success('Order placed', '${entry.label} added to the visit');
      }
    } catch (e) {
      if (mounted) {
        AppToast.error('Order not placed', 'Could not place ${entry.label}: $e');
      }
    } finally {
      if (mounted) setState(() => _isPlacingOrder = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // The catalogue is for ordering: a closed visit takes no orders, and
        // keeps only the list of what it had, below.
        if (!widget.encounter.isClosed)
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const AppSectionHeader(
                icon: LucideIcons.pill,
                title: 'Outpatient Prescriptions & Orders',
                tintTitle: false,
              ),
              const SizedBox(height: AppSpacing.md),
              if (Get.isRegistered<PatientController>())
                Obx(() {
                  final patients = Get.find<PatientController>();
                  final clinicId = widget.encounter.clinicId;
                  final clinic = clinicId == null
                      ? null
                      : patients.outpatientClinics.firstWhereOrNull((c) => c.id == clinicId);
                  return _quickOrders(context, clinic, patients.drugProducts.toList());
                })
              else
                _quickOrders(context, null, const []),
              if (_canOrder) ...[
                const SizedBox(height: AppSpacing.md),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: OutlinedButton.icon(
                    key: const Key('opd-full-order-form'),
                    onPressed: () => _openOrderForm(),
                    icon: const Icon(LucideIcons.plus, size: AppDimensions.iconSm),
                    label: const Text('Full order form'),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (!widget.encounter.isClosed)
          const SizedBox(height: AppSpacing.mdPlus),
        _orderList(context),
      ],
    );
  }

  /// The clinic's quick orders under their group chips, or why there are
  /// none.
  Widget _quickOrders(
    BuildContext context,
    OutpatientClinic? clinic,
    List<DrugProduct> products,
  ) {
    final entries = clinic?.quickOrders ?? const <OpdQuickOrder>[];
    if (entries.isEmpty) {
      return AppEmptyState(
        key: const Key('opd-quick-orders-empty'),
        icon: LucideIcons.zap,
        title: clinic == null
            ? 'No quick orders for this visit'
            : 'No quick orders set up for this clinic',
        message: clinic == null
            ? 'This visit is not booked to a clinic. Use the full order form.'
            : 'An administrator sets them up in Settings › Outpatient clinics. '
                'Use the full order form meanwhile.',
      );
    }

    // In the order the clinic lists them.
    final groups = <String>{
      for (final e in entries)
        if (e.group.trim().isNotEmpty) e.group.trim(),
    }.toList();
    final selected = groups.contains(_selectedGroup) ? _selectedGroup : _all;
    final shown = selected == _all
        ? entries
        : entries.where((e) => e.group.trim() == selected).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (groups.length > 1) ...[
          Wrap(
            spacing: AppSpacing.xsPlus,
            runSpacing: AppSpacing.xsPlus,
            children: [
              for (final group in [_all, ...groups])
                ChoiceChip(
                  key: Key('opd-quick-group-$group'),
                  label: Text(group),
                  selected: selected == group,
                  onSelected: (_) => setState(() => _selectedGroup = group),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final entry in shown) _quickOrderTile(context, entry, products),
          ],
        ),
      ],
    );
  }

  Widget _quickOrderTile(
    BuildContext context,
    OpdQuickOrder entry,
    List<DrugProduct> products,
  ) {
    final colors = context.colors;
    final text = context.text;
    final category = _categoryOf(entry.kind);
    final match = entry.formularyMatch(products);
    final listed = match.listed;
    final hue = listed ? category.color : colors.textDisabled;
    // A clinician orders anything the clinic offers; nursing, its protocol
    // tests only.
    final onTap = !listed || _isPlacingOrder
        ? null
        : _canOrder
            ? () => _placeQuickOrder(entry, match.product)
            : entry.isNurseProtocol && _canPlaceProtocol
                ? () => _placeProtocolOrder(entry)
                : null;

    return Semantics(
      button: true,
      enabled: onTap != null,
      child: AppCard(
        key: Key('opd-quick-order-${entry.id}'),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.smPlus,
          vertical: AppSpacing.sm,
        ),
        radius: AppRadius.button,
        color: listed ? AppColors.tint(hue) : colors.fill,
        borderColor: listed ? AppColors.tintBorder(hue) : colors.border,
        onTap: onTap,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xxs),
              child: Icon(category.icon, size: AppDimensions.iconXs, color: hue),
            ),
            const SizedBox(width: AppSpacing.xsPlus),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    entry.label,
                    style: text.cardTitle.copyWith(
                      color: listed ? hue : colors.textDisabled,
                    ),
                  ),
                  if (entry.detail.trim().isNotEmpty)
                    Text(
                      entry.detail,
                      style: text.caption.copyWith(
                        color: listed ? colors.textMuted : colors.textDisabled,
                      ),
                    ),
                  if (entry.isNurseProtocol)
                    Text(
                      'Nurse protocol',
                      key: Key('opd-quick-order-protocol-${entry.id}'),
                      style: text.caption.copyWith(color: colors.textMuted),
                    ),
                  if (!listed)
                    Text(
                      'Not in the formulary',
                      key: Key('opd-quick-order-unlisted-${entry.id}'),
                      style: text.caption.copyWith(color: colors.warningStrong),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The visit's orders, each as the Orders tab shows it: its result once
  /// there is one, and only the next step the viewer may take.
  Widget _orderList(BuildContext context) {
    final actions = widget.actions;
    final done = actions.where((a) => a.isCompleted).length;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSectionHeader(
            icon: LucideIcons.listOrdered,
            title: 'Clinic Orders & Prescriptions',
            tintTitle: false,
            subtitle: actions.isEmpty ? null : '$done of ${actions.length} completed',
            trailing: AppBadge.neutral(context, '${actions.length}'),
          ),
          const SizedBox(height: AppSpacing.smPlus),
          if (actions.isEmpty)
            const AppEmptyState(
              icon: LucideIcons.clipboardList,
              title: 'Nothing ordered yet',
              message: 'No prescriptions or investigations ordered yet for this visit',
            )
          else
            for (var i = 0; i < actions.length; i++) ...[
              if (i > 0) const Divider(height: 1),
              OrderRow(
                key: Key('opd-order-${actions[i].id}'),
                action: actions[i],
                patient: widget.patient,
                encounter: widget.encounter,
                labResults: widget.labResults,
                compact: true,
              ),
            ],
        ],
      ),
    );
  }
}
