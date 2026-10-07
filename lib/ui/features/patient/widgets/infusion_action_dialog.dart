import 'package:flutter/material.dart';

import 'witness_badge_check.dart';
import '../../../../data/models/staff_credentials.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/fluid_calculators.dart';
import '../../../../data/models/medication_models.dart';
import '../../auth/controllers/auth_controller.dart';
import '../controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

enum InfusionActionMode {
  start,
  titrate,
  changeBag,
  pause,
  resume,
  stop,
}

class InfusionActionDialog extends StatefulWidget {
  final MedicationOrder order;
  final InfusionActionMode initialMode;
  final Function({
    required InfusionActionMode mode,
    required String rate,
    String? administeredBy,
    String? administeredById,
    String? witness,
    String? witnessId,
    String? witnessAttestationId,
    String? lineSite,
    String? pumpChannel,
    String? rationale,
    String? vitalTrigger,
    double? bagVolumeMl,
    String? fluidLot,
    DateTime? actionTime,
    String? notes,
  }) onActionCompleted;

  const InfusionActionDialog({
    super.key,
    required this.order,
    this.initialMode = InfusionActionMode.titrate,
    required this.onActionCompleted,
  });

  @override
  State<InfusionActionDialog> createState() => _InfusionActionDialogState();
}

class _InfusionActionDialogState extends State<InfusionActionDialog> {
  final _formKey = GlobalKey<FormState>();

  late InfusionActionMode _currentMode;
  late TextEditingController _rateController;

  /// Set when a burn order's rate was recomputed for a start now.
  String? _burnRateNote;

  static String _fmtRate(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);
  String? _administeredById;
  /// The second person's badge-and-PIN check, when one is made.
  WitnessAttestation? _witness;
  late TextEditingController _lineSiteController;
  late TextEditingController _pumpChannelController;
  late TextEditingController _rationaleController;
  late TextEditingController _vitalTriggerController;
  late TextEditingController _bagVolumeController;
  late TextEditingController _fluidLotController;
  late TextEditingController _notesController;

  DateTime _actionTime = DateTime.now();

  static const List<String> _commonLineSites = [
    'Peripheral IV — Left Forearm',
    'Peripheral IV — Right Forearm',
    'Peripheral IV — Left Hand',
    'Peripheral IV — Right Hand',
    'Central Venous Catheter (CVC) — Right IJ',
    'Central Venous Catheter (CVC) — Subclavian',
    'Peripherally Inserted Central Catheter (PICC)',
    'Femoral Line',
  ];

  static const List<String> _commonPumpChannels = [
    'Channel A (Main)',
    'Channel B',
    'Channel C',
    'Syringe Pump 1',
    'Syringe Pump 2',
    'Gravity Drip (Controlled)',
  ];

  static const List<String> _commonTitrationReasons = [
    'MAP / Blood Pressure Target adjustment',
    'Blood Glucose protocol adjustment',
    'Sedation level / RASS target titration',
    'Anticoagulation / PTT target adjustment',
    'Analgesia / Pain score titration',
    'Routine weaning trial',
  ];

  @override
  void initState() {
    super.initState();
    _currentMode = widget.initialMode;

    // A resume starts from the rate it was paused at - the one the nurse
    // had titrated to - not the prescribed one: noradrenaline titrated to
    // 15 mL/h and paused for a line change came back at 5.
    final currentRateStr = (_currentMode == InfusionActionMode.resume
            ? widget.order.infusionState?.pausedAtRate
            : null) ??
        widget.order.currentInfusionRate ??
        widget.order.infusionRate ??
        widget.order.schedule.infusionRate ??
        '';

    // Strip out letters for the number field if needed
    var rawRateNum = currentRateStr.split(' ').first;

    // A burn order's rate was worked out when it was prescribed, from the
    // time since the burn at that moment. Started hours later, the same
    // first-phase volume has to go in over less time, so the rate is worked
    // out again for a start now and the nurse confirms it.
    final profile = widget.order.fluidProfile;
    if ((_currentMode == InfusionActionMode.start || _currentMode == InfusionActionMode.resume) &&
        profile?.purpose == FluidPurpose.burnResuscitation &&
        profile?.burnTime != null &&
        profile?.tbsaPercent != null &&
        profile?.weightKgUsed != null) {
      final now = DateTime.now();
      final burn = FluidCalc.parkland(
        weightKg: profile!.weightKgUsed!,
        tbsaPercent: profile.tbsaPercent!,
        burnTime: profile.burnTime!,
        asOf: now,
        givenMl: (profile.burnFluidGivenMl ?? 0) +
            (widget.order.infusionState?.totalVolumeInfusedMl ?? 0),
      );
      final rate = burn.currentRateMlPerHr;
      if (rate != null && rate > 0) {
        final recomputed = _fmtRate(rate);
        if (recomputed != rawRateNum) {
          _burnRateNote = 'Parkland, for a start now: $recomputed mL/hr. '
              'The order was written at ${rawRateNum.isEmpty ? 'no rate' : '$rawRateNum mL/hr'} '
              'for an earlier start. Confirm the rate before starting.';
        }
        rawRateNum = recomputed;
      }
    }

    _rateController = TextEditingController(text: rawRateNum);
    final currentUser = Get.isRegistered<AuthController>() ? Get.find<AuthController>().user.value : null;
    _administeredById = currentUser?.uid;
    // Where the line is, which pump and why are the nurse's to say. They were
    // written in - "Peripheral IV - Left Forearm" on a CVC bag change - and
    // a written-in reason satisfied the required pause and stop reasons.
    _lineSiteController = TextEditingController();
    _pumpChannelController = TextEditingController();
    _rationaleController = TextEditingController();
    _vitalTriggerController = TextEditingController();
    // The order's own volume when it is dosed in mL, else its carrier bag's.
    final orderVolume = widget.order.unit.trim().toLowerCase() == 'ml'
        ? double.tryParse(widget.order.dose.trim())
        : null;
    final carrierVolume = RegExp(r'^\s*(\d+)\s*ml\b', caseSensitive: false)
        .firstMatch(widget.order.carrierFluid ?? '')
        ?.group(1);
    _bagVolumeController = TextEditingController(
      text: orderVolume != null
          ? (orderVolume == orderVolume.roundToDouble()
              ? orderVolume.toInt().toString()
              : orderVolume.toString())
          : (carrierVolume ?? ''),
    );
    _fluidLotController = TextEditingController();
    _notesController = TextEditingController();
  }

  @override
  void dispose() {
    _rateController.dispose();
    _lineSiteController.dispose();
    _pumpChannelController.dispose();
    _rationaleController.dispose();
    _vitalTriggerController.dispose();
    _bagVolumeController.dispose();
    _fluidLotController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final order = widget.order;
    final colors = context.colors;
    final dosingUnit = order.dosingUnit ?? order.schedule.dosingUnit ?? 'mL/hr';
    final targetGoal = order.titrationTarget ?? order.schedule.titrationTarget;
    final modeColor = _getModeColor(_currentMode);

    // The shell is the design system's dialog: header, a body that scrolls
    // with it, and actions that wrap at a large text size.
    return AppDialog(
      title: 'Continuous Infusion MAR Workflow',
      subtitle:
          '${order.medicationName} • ${order.dose} ${order.unit}${order.carrierFluid != null ? ' in ${order.carrierFluid}' : ''}',
      icon: _getModeIcon(_currentMode),
      color: modeColor,
      maxWidth: AppDimensions.dialogLarge,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          style: AppButtonStyles.filledIn(modeColor, foreground: colors.onAccent),
          icon: Icon(_getModeIcon(_currentMode), size: AppDimensions.iconSm),
          label: Text(
            _getSubmitButtonText(_currentMode),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          onPressed: _saving ? null : () => _submitAction(),
        ),
      ],
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Action Mode Tabs / Selector. They wrap onto a second line
            // rather than scroll sideways out of sight.
            Wrap(
              spacing: AppSpacing.xsPlus,
              runSpacing: AppSpacing.xsPlus,
              children: [
                _buildModeChip(InfusionActionMode.start, 'Start Infusion', LucideIcons.play),
                _buildModeChip(InfusionActionMode.titrate, 'Titrate Rate', LucideIcons.sliders),
                _buildModeChip(InfusionActionMode.changeBag, 'Change Bag', LucideIcons.refreshCw),
                _buildModeChip(InfusionActionMode.pause, 'Pause / Hold', LucideIcons.pause),
                _buildModeChip(InfusionActionMode.resume, 'Resume', LucideIcons.playCircle),
                _buildModeChip(InfusionActionMode.stop, 'Stop / Wean', LucideIcons.square),
              ],
            ),

            const SizedBox(height: AppSpacing.md),
            const Divider(),
            const SizedBox(height: AppSpacing.sm),

            // Target/guardrail banner — shown whenever either a
            // titration target OR rate guardrails are prescribed,
            // not only when a target is set (guardrails must
            // always be visible; they're enforced on submit
            // regardless of whether this banner is shown).
            if ((targetGoal != null && targetGoal.isNotEmpty) || order.minInfusionRate != null) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
                margin: const EdgeInsets.only(bottom: AppSpacing.md),
                decoration: BoxDecoration(
                  color: AppColors.tint(colors.info),
                  borderRadius: AppRadius.buttonAll,
                  border: Border.all(color: AppColors.tintBorder(colors.info)),
                ),
                child: Row(
                  children: [
                    Icon(LucideIcons.target, size: AppDimensions.iconSm, color: colors.accent),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        [
                          if (targetGoal != null && targetGoal.isNotEmpty) 'Prescribed Target Goal: $targetGoal',
                          if (order.minInfusionRate != null) 'Rate Limits: ${order.minInfusionRate} – ${order.maxInfusionRate}',
                        ].join(' • '),
                        style: context.text.bodySmall.copyWith(
                          fontWeight: FontWeight.w600,
                          color: colors.infoStrong,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // Action-Specific Body
            if (_currentMode == InfusionActionMode.start) ...[
              _buildStartFields(dosingUnit),
            ] else if (_currentMode == InfusionActionMode.titrate) ...[
              _buildTitrateFields(dosingUnit),
            ] else if (_currentMode == InfusionActionMode.changeBag) ...[
              _buildChangeBagFields(),
            ] else if (_currentMode == InfusionActionMode.pause) ...[
              _buildPauseFields(),
            ] else if (_currentMode == InfusionActionMode.resume) ...[
              _buildResumeFields(dosingUnit),
            ] else if (_currentMode == InfusionActionMode.stop) ...[
              _buildStopFields(),
            ],

            // A co-signer proves it with their badge and PIN here.
            WitnessBadgeCheck(
              key: const Key('infusion-witness'),
              orderId: widget.order.id,
              required: _needsWitness,
              label: _needsWitness ? 'Dual-nurse witness (high-alert infusion)' : 'Dual-nurse witness (optional)',
              onChanged: (w) => setState(() {
                _witness = w;
                if (w != null) _witnessMissing = false;
              }),
            ),
            if (_witnessMissing && _needsWitness)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Text(
                  'A high-alert infusion is started, re-rated and resumed with a second person: '
                  'ask them to check it, scan their badge and enter their PIN.',
                  key: const Key('infusion-witness-missing'),
                  style: context.text.bodySmall.copyWith(color: context.colors.danger),
                ),
              ),
            const SizedBox(height: AppSpacing.md),

            // Clinical Notes
            TextFormField(
              controller: _notesController,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Bedside Nursing Notes / Observations',
                hintText: 'e.g. Infusion running smoothly, site soft and non-tender, patient stable',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildModeChip(InfusionActionMode mode, String label, IconData icon) {
    final isSel = _currentMode == mode;
    final color = _getModeColor(mode);
    final onColor = context.colors.onAccent;

    // The icon is the chip's avatar and the label its own text, so the chip
    // lays the label out in the room it has instead of a Row overflowing it
    // at a large text size. The fill shows the selection; no checkmark over
    // the icon.
    return ChoiceChip(
      selected: isSel,
      showCheckmark: false,
      avatar: Icon(icon, size: AppDimensions.iconXs, color: isSel ? onColor : color),
      label: Text(label, style: AppTypography.bodySmall.copyWith(fontWeight: isSel ? FontWeight.bold : FontWeight.normal)),
      color: AppChip.fill(context, selected: color, unselected: AppColors.tint(color)),
      labelStyle: TextStyle(color: isSel ? onColor : color),
      onSelected: (sel) {
        if (sel) setState(() => _currentMode = mode);
      },
    );
  }

  /// A tinted notice box: the hue's tint behind, its border round, the icon
  /// and the text in its strong shade.
  Widget _notice({Key? key, required IconData icon, required Color hue, required Color strong, required String text,
      double iconSize = AppDimensions.iconMd, bool bold = true, EdgeInsetsGeometry? margin}) {
    return Container(
      key: key,
      padding: const EdgeInsets.all(AppSpacing.md),
      margin: margin,
      decoration: BoxDecoration(
        color: AppColors.tint(hue),
        borderRadius: AppRadius.buttonAll,
        border: Border.all(color: AppColors.tintBorder(hue)),
      ),
      child: Row(
        children: [
          Icon(icon, size: iconSize, color: strong),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              text,
              style: context.text.bodySmall.copyWith(
                fontWeight: bold ? FontWeight.w600 : null,
                color: strong,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Two fields side by side, or one under the other when the dialog is
  /// narrow at the user's text size, so the labels and the typed values are
  /// not squeezed.
  Widget _fieldPair(Widget first, Widget second) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth / AppDimensions.textFactor(context) < 420) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [first, const SizedBox(height: AppSpacing.md), second],
          );
        }
        return Row(
          children: [
            Expanded(child: first),
            const SizedBox(width: AppSpacing.md),
            Expanded(child: second),
          ],
        );
      },
    );
  }

  Widget _buildStartFields(String dosingUnit) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_burnRateNote != null) ...[
          _notice(
            key: const Key('burn-rate-note'),
            icon: LucideIcons.flame,
            hue: colors.warning,
            strong: colors.warningStrong,
            text: _burnRateNote!,
            iconSize: AppDimensions.iconSm,
            bold: false,
            margin: const EdgeInsets.only(bottom: AppSpacing.smPlus),
          ),
        ],
        _fieldPair(
          TextFormField(
            controller: _rateController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Initial Running Rate ($dosingUnit) *',
              prefixIcon: const Icon(LucideIcons.activity, size: AppDimensions.iconSm),
              border: const OutlineInputBorder(),
              isDense: true,
            ),
            validator: (v) => (v == null || v.trim().isEmpty) ? 'Rate required' : null,
          ),
          DropdownButtonFormField<String>(
            isExpanded: true,
            value: _commonPumpChannels.contains(_pumpChannelController.text)
                ? _pumpChannelController.text
                : _commonPumpChannels.first,
            decoration: const InputDecoration(
              labelText: 'Pump Channel / Device *',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            items: _commonPumpChannels.map((ch) {
              return DropdownMenuItem(value: ch, child: Text(ch, overflow: TextOverflow.ellipsis));
            }).toList(),
            onChanged: (val) {
              if (val != null) setState(() => _pumpChannelController.text = val);
            },
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        DropdownButtonFormField<String>(
          isExpanded: true,
          value: _commonLineSites.contains(_lineSiteController.text)
              ? _lineSiteController.text
              : _commonLineSites.first,
          decoration: const InputDecoration(
            labelText: 'IV Catheter / Line Site *',
            prefixIcon: Icon(LucideIcons.gitCommit, size: AppDimensions.iconSm),
            border: OutlineInputBorder(),
            isDense: true,
          ),
          items: _commonLineSites.map((site) {
            return DropdownMenuItem(value: site, child: Text(site, overflow: TextOverflow.ellipsis));
          }).toList(),
          onChanged: (val) {
            if (val != null) setState(() => _lineSiteController.text = val);
          },
        ),
      ],
    );
  }

  Widget _buildTitrateFields(String dosingUnit) {
    final colors = context.colors;
    final currentRate = widget.order.currentInfusionRate ?? widget.order.infusionRate ?? '10 $dosingUnit';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppInset(
          bordered: false,
          child: Row(
            children: [
              Icon(LucideIcons.info, size: AppDimensions.iconSm, color: colors.textSecondary),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Current Running Rate: $currentRate',
                  style: context.text.clinicalValue,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        _fieldPair(
          TextFormField(
            controller: _rateController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'New Titrated Rate ($dosingUnit) *',
              prefixIcon: Icon(LucideIcons.sliders, size: AppDimensions.iconSm, color: colors.accent),
              border: const OutlineInputBorder(),
              isDense: true,
            ),
            validator: (v) => (v == null || v.trim().isEmpty) ? 'New rate required' : null,
          ),
          TextFormField(
            controller: _vitalTriggerController,
            decoration: const InputDecoration(
              labelText: 'Vital / Lab Trigger',
              hintText: 'e.g. MAP 58 mmHg, BG 240',
              prefixIcon: Icon(LucideIcons.gauge, size: AppDimensions.iconSm),
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        DropdownButtonFormField<String>(
          key: const Key('infusion-titration-reason'),
          isExpanded: true,
          value: _commonTitrationReasons.contains(_rationaleController.text)
              ? _rationaleController.text
              : null,
          validator: (v) => v == null ? 'Choose why it is titrated' : null,
          decoration: const InputDecoration(
            labelText: 'Titration Rationale / Protocol Reason *',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          items: _commonTitrationReasons.map((r) {
            return DropdownMenuItem(value: r, child: Text(r, overflow: TextOverflow.ellipsis));
          }).toList(),
          onChanged: (val) {
            if (val != null) setState(() => _rationaleController.text = val);
          },
        ),
      ],
    );
  }

  Widget _buildChangeBagFields() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _fieldPair(
          TextFormField(
            controller: _bagVolumeController,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'New Bag Volume (mL) *',
              hintText: 'e.g. 500 or 1000',
              prefixIcon: Icon(LucideIcons.droplets, size: AppDimensions.iconSm),
              border: OutlineInputBorder(),
              isDense: true,
            ),
            validator: (v) => (v == null || v.trim().isEmpty) ? 'Bag volume required' : null,
          ),
          TextFormField(
            controller: _fluidLotController,
            decoration: const InputDecoration(
              labelText: 'Fluid Lot # / Barcode',
              hintText: 'e.g. LOT-84920',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPauseFields() {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _notice(
          icon: LucideIcons.alertTriangle,
          hue: colors.warning,
          strong: colors.warningStrong,
          text: 'Infusion will be placed ON HOLD. Remember to resume once procedure/transport is finished.',
        ),
        const SizedBox(height: AppSpacing.md),
        TextFormField(
          controller: _rationaleController,
          decoration: const InputDecoration(
            labelText: 'Reason for Temporary Pause / Hold *',
            hintText: 'e.g. Off-floor for CT scan, Blood product running via same line',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          validator: (v) => (v == null || v.trim().isEmpty) ? 'Reason required' : null,
        ),
      ],
    );
  }

  Widget _buildResumeFields(String dosingUnit) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextFormField(
          controller: _rateController,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Verified Resumption Rate ($dosingUnit) *',
            prefixIcon: Icon(LucideIcons.playCircle, size: AppDimensions.iconSm, color: context.colors.successStrong),
            border: const OutlineInputBorder(),
            isDense: true,
          ),
          validator: (v) => (v == null || v.trim().isEmpty) ? 'Resumption rate required' : null,
        ),
      ],
    );
  }

  Widget _buildStopFields() {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _notice(
          icon: LucideIcons.alertOctagon,
          hue: colors.danger,
          strong: colors.dangerStrong,
          text: 'This will discontinue the active continuous infusion order and finalize cumulative volume.',
        ),
        const SizedBox(height: AppSpacing.md),
        TextFormField(
          controller: _rationaleController,
          decoration: const InputDecoration(
            labelText: 'Clinical Reason for Discontinuation / Weaning *',
            hintText: 'e.g. Hemodynamically stable, Weaned to 0, Transition to oral',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          validator: (v) => (v == null || v.trim().isEmpty) ? 'Reason required' : null,
        ),
      ],
    );
  }

  /// Parses the leading numeric portion of a stored guardrail string (e.g.
  /// "0.02 mcg/kg/min" -> 0.02). Guardrails are always recorded in the same
  /// dosingUnit as the rate itself, so a direct numeric comparison against
  /// the entered rate is sufficient — no cross-unit conversion needed.
  double? _parseGuardrailValue(String? combined) {
    if (combined == null || combined.trim().isEmpty) return null;
    final match = RegExp(r'^[\d.]+').firstMatch(combined.trim());
    if (match == null) return null;
    return double.tryParse(match.group(0)!);
  }

  /// While the event is being recorded: the dialog closes only once it is.
  bool _saving = false;

  /// A high-alert infusion's start, rate change and resumption need an
  /// independent double check (record_infusion_event refuses them without).
  bool get _needsWitness {
    final id = widget.order.drugProductId;
    if (id == null || !Get.isRegistered<PatientController>()) return false;
    final p = Get.find<PatientController>().drugProducts.firstWhereOrNull((d) => d.id == id);
    return (p?.isHighAlert ?? false) &&
        (_currentMode == InfusionActionMode.start ||
            _currentMode == InfusionActionMode.titrate ||
            _currentMode == InfusionActionMode.resume);
  }

  bool _witnessMissing = false;

  Future<void> _submitAction() async {
    if (_needsWitness && _witness == null) {
      setState(() => _witnessMissing = true);
      return;
    }
    if (!_formKey.currentState!.validate()) return;

    final dosingUnit = widget.order.dosingUnit ?? widget.order.schedule.dosingUnit ?? 'mL/hr';
    final enteredRate = double.tryParse(_rateController.text.trim());

    // Guardrails are enforced for any mode that sets a new running rate.
    // Pause/changeBag/stop don't set a rate, so they're exempt.
    final isRateSettingMode = _currentMode == InfusionActionMode.start ||
        _currentMode == InfusionActionMode.titrate ||
        _currentMode == InfusionActionMode.resume;

    String? guardrailOverrideNote;
    if (isRateSettingMode && enteredRate != null) {
      final minRate = _parseGuardrailValue(widget.order.minInfusionRate ?? widget.order.schedule.minInfusionRate);
      final maxRate = _parseGuardrailValue(widget.order.maxInfusionRate ?? widget.order.schedule.maxInfusionRate);
      final belowMin = minRate != null && enteredRate < minRate;
      final aboveMax = maxRate != null && enteredRate > maxRate;

      if (belowMin || aboveMax) {
        final limitText = belowMin
            ? 'below the prescribed minimum of $minRate $dosingUnit'
            : 'above the prescribed maximum of $maxRate $dosingUnit';
        final reason = await _promptGuardrailOverrideReason(
          'Entered rate ${_rateController.text.trim()} $dosingUnit is $limitText.',
        );
        if (reason == null || reason.trim().isEmpty) {
          return; // Declined — rate is NOT applied.
        }
        guardrailOverrideNote = 'RATE GUARDRAIL OVERRIDDEN ($limitText): ${reason.trim()}';
      }
    }

    if (!mounted) return;

    final rateWithUnit = '${_rateController.text.trim()} $dosingUnit';
    final combinedNotes = [
      if (guardrailOverrideNote != null) guardrailOverrideNote,
      if (_notesController.text.trim().isNotEmpty) _notesController.text.trim(),
    ].join(' • ');

    final authCtrl = Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;
    final activeUser = authCtrl?.user.value;
    final effectiveAdministeredById = _administeredById ?? activeUser?.uid;

    setState(() => _saving = true);
    final result = await widget.onActionCompleted(
      mode: _currentMode,
      rate: rateWithUnit,
      administeredById: effectiveAdministeredById,
      witnessId: _witness?.witnessId,
      witnessAttestationId: _witness?.id,
      lineSite: _orNull(_lineSiteController.text),
      pumpChannel: _orNull(_pumpChannelController.text),
      rationale: _orNull(_rationaleController.text),
      vitalTrigger: _vitalTriggerController.text.trim(),
      bagVolumeMl: double.tryParse(_bagVolumeController.text.trim()),
      fluidLot: _orNull(_fluidLotController.text),
      actionTime: _actionTime,
      notes: combinedNotes.isNotEmpty ? combinedNotes : null,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    // Kept open when it was not recorded; the chart has said why.
    if (result == false) return;
    Navigator.of(context).pop();
  }

  /// What was typed, or nothing: an empty field is not a value.
  static String? _orNull(String text) => text.trim().isEmpty ? null : text.trim();

  Future<String?> _promptGuardrailOverrideReason(String message) {
    final reasonController = TextEditingController();
    return showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Row(
          children: [
            Icon(LucideIcons.shieldAlert, color: ctx.colors.dangerStrong),
            const SizedBox(width: AppSpacing.sm),
            const Expanded(child: Text('Rate Outside Prescribed Limits')),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(message),
            const SizedBox(height: AppSpacing.md),
            Text(
              'Overriding requires a clinical justification. This will be recorded to the audit trail.',
              style: ctx.text.bodySmall.copyWith(color: ctx.colors.textMuted),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              controller: reasonController,
              autofocus: true,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Override Reason *',
                hintText: 'e.g. Physician verbally ordered rate outside standard range',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('Cancel — Do Not Apply'),
          ),
          FilledButton(
            style: AppButtonStyles.destructive(ctx),
            onPressed: () {
              if (reasonController.text.trim().isEmpty) return;
              Navigator.of(ctx).pop(reasonController.text.trim());
            },
            child: const Text('Override & Apply'),
          ),
        ],
      ),
    );
  }

  /// Each mode's hue. Titrate keeps its blue: it is a mode's meaning, not the
  /// accent (test/action_colour_test.dart counts it).
  Color _getModeColor(InfusionActionMode mode) {
    final colors = context.colors;
    switch (mode) {
      case InfusionActionMode.start:
      case InfusionActionMode.resume:
        return colors.successStrong;
      case InfusionActionMode.titrate:
        return const Color(0xFF2563EB);
      case InfusionActionMode.changeBag:
        return AppPalette.violet600;
      case InfusionActionMode.pause:
        return colors.warningStrong;
      case InfusionActionMode.stop:
        return colors.dangerStrong;
    }
  }

  IconData _getModeIcon(InfusionActionMode mode) {
    switch (mode) {
      case InfusionActionMode.start:
        return LucideIcons.play;
      case InfusionActionMode.titrate:
        return LucideIcons.sliders;
      case InfusionActionMode.changeBag:
        return LucideIcons.refreshCw;
      case InfusionActionMode.pause:
        return LucideIcons.pause;
      case InfusionActionMode.resume:
        return LucideIcons.playCircle;
      case InfusionActionMode.stop:
        return LucideIcons.square;
    }
  }

  String _getSubmitButtonText(InfusionActionMode mode) {
    switch (mode) {
      case InfusionActionMode.start:
        return 'Initiate Infusion';
      case InfusionActionMode.titrate:
        return 'Confirm Rate Titration';
      case InfusionActionMode.changeBag:
        return 'Record Bag Change';
      case InfusionActionMode.pause:
        return 'Pause Infusion';
      case InfusionActionMode.resume:
        return 'Resume Infusion';
      case InfusionActionMode.stop:
        return 'Finalize & Stop Infusion';
    }
  }
}
