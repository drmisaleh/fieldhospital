import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/drug_product.dart';
import '../../../../data/models/medication_models.dart';
import '../../../../data/models/prescription.dart';
import '../../../../data/services/allergy_conflict_engine.dart';
import '../../../design_system/design_system.dart';
import '../../workspace/widgets/patient_scope.dart';
import '../controllers/patient_controller.dart';
import 'allergy_override_dialog.dart';
import 'formulary_options_list.dart';
import 'drug_allergy_banner.dart';

/// A prescription: a medicine the patient takes at home, from an OPD visit
/// or to take away at discharge.
///
/// Its own form, apart from the one for medicines given here. Nothing is
/// charted, so there is no schedule type, first dose time or infusion to
/// set: what it asks is what goes on the patient's sheet - the medicine,
/// how much, how and how often, for how many days, and who supplies it.
/// The formulary offers only what can be taken at home
/// ([Prescriptions.suitsHome]): no infusions, nothing only given IV or IM.
class PrescriptionFormDialog extends StatefulWidget {
  final String patientId;
  final String encounterId;
  final String planId;
  final String? diagnosisId;

  /// A staged prescription being changed; it keeps its id and version.
  final MedicationOrder? originalOrder;

  /// The drug formulary to search; defaults to PatientController's.
  final List<DrugProduct>? drugProducts;

  final String submitLabel;
  /// Saves it. The dialog waits, closes once it has, and stays open with
  /// what was typed when it throws.
  final FutureOr<void> Function(MedicationOrder order) onSubmit;

  const PrescriptionFormDialog({
    super.key,
    required this.patientId,
    required this.encounterId,
    required this.planId,
    this.diagnosisId,
    this.originalOrder,
    this.drugProducts,
    this.submitLabel = 'Save prescription',
    required this.onSubmit,
  });

  @override
  State<PrescriptionFormDialog> createState() => _PrescriptionFormDialogState();
}

class _PrescriptionFormDialogState extends State<PrescriptionFormDialog> {
  static const _asNeeded = 'PRN';

  /// How often, in the words the patient is told. Hours-apart schedules
  /// are kept for the medicines that need them (an antibiotic every 8
  /// hours); the rest are times a day.
  static const _frequencies = <(String, String)>[
    ('QD', 'Once a day'),
    ('BID', 'Twice a day'),
    ('TID', '3 times a day'),
    ('QID', '4 times a day'),
    ('QHS', 'At bedtime'),
    ('Q6H', 'Every 6 hours'),
    ('Q8H', 'Every 8 hours'),
    ('QOD', 'Every other day'),
    ('QWEEKLY', 'Once a week'),
    (_asNeeded, 'As needed'),
  ];

  static const _courseDays = [3, 5, 7, 10, 14];

  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _nameFocus = FocusNode();
  final _doseCtrl = TextEditingController();
  final _daysCtrl = TextEditingController();
  final _prnForCtrl = TextEditingController();
  final _prnMaxCtrl = TextEditingController();
  final _instructionsCtrl = TextEditingController();

  // The formulary product the name was picked from. [_linkedName] is what
  // the pick put in the name field; typing anything else unlinks it, so a
  // drug typed by name never carries a product it isn't.
  DrugProduct? _drug;
  String? _drugProductId;
  String? _linkedName;

  // Chosen by the prescriber, or by the product they picked; never assumed.
  // "mg, PO, once a day" was set for every new prescription.
  String? _unit;
  String? _route;
  String? _frequency;
  PrescriptionSupply _supply = PrescriptionSupply.pharmacy;
  bool _saving = false;

  /// Why the last save did not go through.
  String? _submitError;

  @override
  void initState() {
    super.initState();
    final o = widget.originalOrder;
    if (o == null) return;
    _nameCtrl.text = o.medicationName;
    _drugProductId = o.drugProductId;
    _drug = DrugFormulary.byId(o.drugProductId, _products());
    if (_drugProductId != null) _linkedName = o.medicationName.trim();
    _doseCtrl.text = o.dose;
    if (DrugFormulary.doseUnits.contains(o.unit)) _unit = o.unit;
    if (Prescriptions.isHomeRoute(o.route)) _route = o.route;
    _frequency = _frequencyOf(o.schedule);
    if (_frequency == _asNeeded) {
      final prnFor = o.schedule.prnIndication;
      if (prnFor != null && prnFor != 'As needed') _prnForCtrl.text = prnFor;
      if (o.schedule.maxDosesPer24h != null) _prnMaxCtrl.text = '${o.schedule.maxDosesPer24h}';
    }
    if (o.course.kind == CourseKind.duration && o.course.durationDays != null) {
      _daysCtrl.text = '${o.course.durationDays}';
    }
    _supply = o.supplySource ?? PrescriptionSupply.pharmacy;
    _instructionsCtrl.text = o.instructions ?? '';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _nameFocus.dispose();
    _doseCtrl.dispose();
    _daysCtrl.dispose();
    _prnForCtrl.dispose();
    _prnMaxCtrl.dispose();
    _instructionsCtrl.dispose();
    super.dispose();
  }

  /// The choice on this form a stored schedule reads as.
  static String _frequencyOf(MedicationSchedule schedule) {
    if (schedule.kind == ScheduleKind.prn) return _asNeeded;
    for (final (code, _) in _frequencies) {
      if (code != _asNeeded && MedicationSchedule.fromPreset(code).formattedSchedule == schedule.formattedSchedule) {
        return code;
      }
    }
    return 'QD';
  }

  /// Every formulary product, archived ones included (a staged order may
  /// name one); searching offers only the active ones taken at home.
  List<DrugProduct> _products() =>
      widget.drugProducts ??
      (Get.isRegistered<PatientController>()
          ? Get.find<PatientController>().drugProducts.toList()
          : const <DrugProduct>[]);

  List<DrugProduct> _homeProducts() => _products().where(Prescriptions.suitsHome).toList();

  /// The routes on offer: the picked product's home routes, or all of them
  /// for a drug typed by name.
  List<String> _routes() {
    final drug = _drug;
    final routes = drug == null ? Prescriptions.homeRoutes : Prescriptions.homeRoutesOf(drug);
    return routes.isEmpty ? Prescriptions.homeRoutes : routes;
  }

  /// The route chosen, while the pick still offers it.
  String? _routeOnOffer() {
    final routes = _routes();
    return routes.contains(_route) ? _route : null;
  }

  void _pick(DrugProduct p) {
    final parsed = DrugProduct.parseStrength(p.strength, p.doseUnit);
    setState(() {
      _drug = p;
      _drugProductId = p.id;
      _linkedName = p.genericName.trim();
      _nameCtrl.text = _linkedName!;
      if (DrugFormulary.doseUnits.contains(p.doseUnit)) _unit = p.doseUnit;
      final routes = Prescriptions.homeRoutesOf(p);
      if (routes.isNotEmpty) _route = routes.first;
      if (parsed != null) {
        _doseCtrl.text = parsed.dose;
        if (DrugFormulary.doseUnits.contains(parsed.unit)) _unit = parsed.unit;
      }
    });
  }

  void _onNameEdited(String text) {
    setState(() {
      if (_drugProductId != null && text.trim() != _linkedName) {
        _drug = null;
        _drugProductId = null;
        _linkedName = null;
      }
    });
  }

  MedicationOrder _order() {
    final name = _nameCtrl.text.trim();
    final asNeeded = _frequency == _asNeeded;
    final prnFor = _prnForCtrl.text.trim();
    final schedule = asNeeded
        ? MedicationSchedule.fromPreset(
            _asNeeded,
            maxDosesPer24h: int.tryParse(_prnMaxCtrl.text.trim()),
            prnIndication: prnFor.isEmpty ? null : prnFor,
          )
        : (_frequency == null
            ? const MedicationSchedule(kind: ScheduleKind.daily)
            : MedicationSchedule.fromPreset(_frequency!));
    final days = int.tryParse(_daysCtrl.text.trim());
    final instructions = _instructionsCtrl.text.trim();
    final orig = widget.originalOrder;
    final now = DateTime.now();
    return MedicationOrder(
      id: orig?.id ?? '',
      patientId: widget.patientId,
      encounterId: widget.encounterId,
      planId: widget.planId,
      diagnosisId: widget.diagnosisId ?? orig?.diagnosisId,
      medicationId: name,
      medicationName: name,
      genericName: _drug?.genericName ?? (_drugProductId != null ? orig?.genericName : null),
      drugProductId: _drugProductId,
      formulation: _drugProductId != null ? (_drug?.formulation ?? orig?.formulation) : null,
      orderKind: MedicationOrderKind.prescription,
      supplySource: _supply,
      dose: _doseCtrl.text.trim(),
      unit: _unit ?? '',
      route: _routeOnOffer() ?? '',
      schedule: schedule,
      course: days == null || days <= 0
          ? const MedicationCourse(kind: CourseKind.untilDiscontinued)
          : MedicationCourse(kind: CourseKind.duration, durationDays: days),
      startAt: orig?.startAt ?? now,
      indication: asNeeded && prnFor.isNotEmpty ? prnFor : orig?.indication,
      instructions: instructions.isEmpty ? null : instructions,
      createdAt: orig?.createdAt ?? now,
      updatedAt: now,
      parentOrderId: orig?.parentOrderId,
      version: orig?.version ?? 1,
    );
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    var order = _order();

    // The drug against the allergy record. The controller checks again on
    // save; asking here tells the prescriber before the form closes.
    List<AllergyConflict> conflicts = const [];
    setState(() => _saving = true);
    try {
      conflicts = await PatientScope.medicationsFor(widget.patientId).checkAllergies(order);
    } catch (_) {
      // No chart session, as in a bare widget test: the controller's own
      // check still runs on save.
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (!mounted) return;
    if (AllergyOverrideDialog.needsAsking(conflicts)) {
      final reason = await AllergyOverrideDialog.show(
        context,
        drugs: [DrugConflicts(order.medicationName, conflicts)],
        administering: false,
      );
      if (!mounted) return;
      if (reason == null || reason.trim().isEmpty) return;
      order = order.copyWith(allergyOverrideReason: reason.trim());
    }

    setState(() => _saving = true);
    try {
      await widget.onSubmit(order);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _submitError = e is StateError ? e.message : '$e';
      });
      return;
    }
    if (!mounted) return;
    setState(() => _saving = false);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final order = _order();
    final estimate = PrescriptionQuantity.estimate(order, _drug);
    final fromPharmacy = _supply == PrescriptionSupply.pharmacy;
    final routes = _routes();
    final route = _routeOnOffer();

    return AppDialog(
      key: const Key('prescription-form'),
      title: widget.originalOrder == null ? 'New prescription' : 'Edit prescription',
      subtitle: 'Taken at home. Nothing is charted on the MAR.',
      icon: LucideIcons.fileText,
      maxWidth: AppDimensions.dialogLarge,
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton.icon(
          key: const Key('save-prescription'),
          onPressed: _saving ? null : _save,
          icon: const Icon(LucideIcons.check, size: AppDimensions.iconSm),
          label: Text(widget.submitLabel),
        ),
      ],
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_submitError != null)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                child: Text(
                  'Not saved: $_submitError',
                  key: const Key('prescription-save-error'),
                  style: context.text.bodySmall.copyWith(color: context.colors.danger),
                ),
              ),
            _nameField(),
            DrugAllergyBanner(
              patientId: widget.patientId,
              encounterId: widget.encounterId,
              medicationName: _nameCtrl.text,
              genericName: _drug?.genericName,
              drugProductId: _drugProductId,
            ),
            const SizedBox(height: AppSpacing.lg),
            _pair(
              TextFormField(
                key: const Key('rx-dose'),
                controller: _doseCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                onChanged: (_) => setState(() {}),
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Dose required' : null,
                decoration: const InputDecoration(labelText: 'Dose *', isDense: true),
              ),
              DropdownButtonFormField<String>(
                key: const Key('rx-unit'),
                isExpanded: true,
                value: _unit,
                decoration: const InputDecoration(labelText: 'Unit *', isDense: true),
                validator: (v) => v == null ? 'Unit required' : null,
                items: [for (final u in DrugFormulary.doseUnits) DropdownMenuItem(value: u, child: Text(u))],
                onChanged: (v) => setState(() => _unit = v ?? _unit),
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            _pair(
              DropdownButtonFormField<String>(
                key: const Key('rx-route'),
                isExpanded: true,
                value: route,
                decoration: const InputDecoration(labelText: 'Route *', isDense: true),
                validator: (v) => v == null ? 'Route required' : null,
                items: [for (final r in routes) DropdownMenuItem(value: r, child: Text(r))],
                onChanged: (v) => setState(() => _route = v ?? _route),
              ),
              DropdownButtonFormField<String>(
                key: const Key('rx-frequency'),
                isExpanded: true,
                value: _frequency,
                decoration: const InputDecoration(labelText: 'How often *', isDense: true),
                validator: (v) => v == null ? 'Frequency required' : null,
                items: [
                  for (final (code, label) in _frequencies) DropdownMenuItem(value: code, child: Text(label)),
                ],
                onChanged: (v) => setState(() => _frequency = v ?? _frequency),
              ),
            ),
            if (_frequency == _asNeeded) ...[
              const SizedBox(height: AppSpacing.lg),
              _pair(
                TextFormField(
                  key: const Key('rx-prn-for'),
                  controller: _prnForCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(labelText: 'For', hintText: 'e.g. pain, fever', isDense: true),
                ),
                TextFormField(
                  key: const Key('rx-prn-max'),
                  controller: _prnMaxCtrl,
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() {}),
                  validator: (v) {
                    final t = v?.trim() ?? '';
                    if (t.isEmpty) return null;
                    final n = int.tryParse(t);
                    return n == null || n <= 0 ? 'A number of times' : null;
                  },
                  decoration: const InputDecoration(labelText: 'At most', suffixText: 'times a day', isDense: true),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            TextFormField(
              key: const Key('rx-days'),
              controller: _daysCtrl,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              validator: (v) {
                final n = int.tryParse(v?.trim() ?? '');
                return n == null || n <= 0 ? 'Enter the days the course runs' : null;
              },
              decoration: const InputDecoration(labelText: 'For how long *', suffixText: 'days', isDense: true),
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final d in _courseDays)
                  ChoiceChip(
                    key: ValueKey('rx-days-$d'),
                    label: Text('$d days'),
                    selected: _daysCtrl.text.trim() == '$d',
                    onSelected: (_) => setState(() => _daysCtrl.text = '$d'),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            Text('Supplied by', style: context.text.label),
            const SizedBox(height: AppSpacing.xs),
            AppTabBar<PrescriptionSupply>(
              tabKey: const Key('rx-supply'),
              selectedValue: _supply,
              items: [for (final s in PrescriptionSupply.values) AppTabItem(value: s, label: s.label)],
              onSelected: (s) => setState(() => _supply = s),
            ),
            const SizedBox(height: AppSpacing.lg),
            TextFormField(
              key: const Key('rx-instructions'),
              controller: _instructionsCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Instructions for the patient',
                hintText: 'e.g. after food, finish the course',
                isDense: true,
              ),
            ),
            if (order.medicationName.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.lg),
              AppCard(
                padding: AppInsets.cardDense,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(Prescriptions.takeHomeLine(order), style: context.text.clinicalValue),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      estimate == null
                          ? (fromPharmacy ? 'Quantity: the pharmacy will work it out' : 'Quantity: not worked out')
                          : '${fromPharmacy ? 'Dispense' : 'Patient needs'}: ${estimate.label}',
                      key: const Key('rx-quantity'),
                      style: context.text.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Two fields side by side, or one above the other when the dialog is
  /// narrow or the text is large.
  Widget _pair(Widget a, Widget b) => LayoutBuilder(
        builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context).scale(1);
          if (constraints.maxWidth / scale < AppDimensions.dialogSmall) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [a, const SizedBox(height: AppSpacing.lg), b],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [Expanded(child: a), const SizedBox(width: AppSpacing.md), Expanded(child: b)],
          );
        },
      );

  /// The medicine, searching the formulary's home medicines as it is
  /// typed. Anything may still be typed: a drug not in the formulary is
  /// prescribed by name.
  Widget _nameField() {
    final products = _products();
    final homeProducts = _homeProducts();
    final typed = _nameCtrl.text.trim().toLowerCase();
    final drug = _drug;
    final colors = context.colors;
    String? helper;
    Color? helperColor;
    if (drug != null && drug.isControlled) {
      helper = 'Controlled drug · From the formulary: ${drug.formulation}';
      helperColor = colors.warningStrong;
    } else if (drug != null) {
      helper = 'From the formulary: ${drug.formulation}';
    } else if (typed.isNotEmpty &&
        products.any((p) => p.isActive && !Prescriptions.suitsHome(p) && p.genericName.trim().toLowerCase() == typed)) {
      helper = 'The formulary has this only for use here (IV, IM or infusion)';
      helperColor = colors.warningStrong;
    } else if (products.isNotEmpty && typed.isNotEmpty) {
      helper = 'Not in the formulary: the pharmacy will see the name as typed';
    }
    return RawAutocomplete<DrugProduct>(
      textEditingController: _nameCtrl,
      focusNode: _nameFocus,
      displayStringForOption: (p) => p.genericName.trim(),
      optionsBuilder: (value) => value.text.trim() == _linkedName
          ? const <DrugProduct>[]
          : DrugFormulary.search(value.text, homeProducts, preferredRoute: 'PO'),
      onSelected: _pick,
      fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) => TextFormField(
        key: const Key('rx-name'),
        controller: controller,
        focusNode: focusNode,
        onChanged: _onNameEdited,
        validator: (v) => (v == null || v.trim().isEmpty) ? 'Medicine required' : null,
        decoration: InputDecoration(
          labelText: 'Medicine *',
          hintText: homeProducts.isEmpty ? null : 'Search the formulary or type a name',
          isDense: true,
          helperText: helper,
          helperStyle: helperColor == null ? null : context.text.helper.copyWith(color: helperColor),
          helperMaxLines: 2,
        ),
      ),
      optionsViewBuilder: (context, onSelected, options) => FormularyOptionsList(
        options: options,
        onSelected: onSelected,
        routesOf: Prescriptions.homeRoutesOf,
      ),
    );
  }
}
