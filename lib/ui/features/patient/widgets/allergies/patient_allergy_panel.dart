import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../../data/models/allergen_catalog.dart';
import '../../../../../data/models/app_permissions.dart';
import '../../../../../data/models/patient.dart';
import '../../../../../data/models/patient_allergy.dart';
import '../../../../../data/services/database_service.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../../../common/widgets/app_toast.dart';
import '../../controllers/patient_controller.dart';
import 'allergy_entry_dialog.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';

/// Opens [patient]'s allergy record (docs/allergy-design.md): what they
/// react to, how sure we are, and whether anyone has asked. Recording needs
/// record_allergy; confirming, refuting and striking out need
/// verify_allergy. Nothing is deleted: every removal is a reason on the
/// row's history.
Future<void> showAllergyRecord(BuildContext context, Patient patient, {String? encounterId}) =>
    showDialog<void>(
      context: context,
      builder: (_) => PatientAllergyPanel(patient: patient, encounterId: encounterId),
    );

class PatientAllergyPanel extends StatefulWidget {
  final Patient patient;
  final String? encounterId;

  const PatientAllergyPanel({super.key, required this.patient, this.encounterId});

  @override
  State<PatientAllergyPanel> createState() => _PatientAllergyPanelState();
}

class _PatientAllergyPanelState extends State<PatientAllergyPanel> {
  late final DatabaseService _db = Get.find<DatabaseService>();
  late final Stream<List<PatientAllergy>> _rows = LiveFeeds.stream('Patient allergies', () => _db.getPatientAllergiesStream(widget.patient.id));
  bool _showRemoved = false;
  bool _busy = false;

  AllergyCatalog get _catalog =>
      Get.isRegistered<PatientController>() ? Get.find<PatientController>().allergyCatalog : AllergyCatalog.seeded;

  bool _can(String permission) =>
      !Get.isRegistered<AuthController>() || Get.find<AuthController>().canAny([permission]);

  bool get _canRecord => _can(AppPermissions.recordAllergy);
  bool get _canVerify => _can(AppPermissions.verifyAllergy);

  /// The patient as the database last said, so the status follows each save.
  Patient get _patient {
    if (!Get.isRegistered<PatientController>()) return widget.patient;
    return Get.find<PatientController>().patients.firstWhereOrNull((p) => p.id == widget.patient.id) ??
        widget.patient;
  }

  Future<void> _run(Future<void> Function() action, {String? done}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      if (done != null) AppToast.snackbar('Allergy record', done);
    } catch (e) {
      AppToast.snackbar(
        'Not saved',
        e is StateError ? e.message : (e is ArgumentError ? '${e.message}' : '$e'),
        backgroundColor: const Color(0xFFDC2626),
        colorText: Colors.white,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _askReason(String title, String hint) =>
      showDialog<String>(context: context, builder: (_) => _ReasonDialog(title: title, hint: hint));

  Future<void> _add() async {
    final row = await showAllergyEntryDialog(
      context,
      patientId: widget.patient.id,
      catalog: _catalog,
      encounterId: widget.encounterId,
    );
    if (row == null) return;
    await _run(() => _db.addPatientAllergy(row), done: '${row.substance} recorded.');
  }

  Future<void> _edit(PatientAllergy a) async {
    final row = await showAllergyEntryDialog(
      context,
      patientId: widget.patient.id,
      catalog: _catalog,
      existing: a,
      encounterId: widget.encounterId,
    );
    if (row == null) return;
    await _run(() => _db.updatePatientAllergy(row), done: '${row.substance} updated.');
  }

  Future<void> _act(PatientAllergy a, _RowAction action) async {
    switch (action) {
      case _RowAction.edit:
        return _edit(a);
      case _RowAction.confirm:
        return _run(
          () => _db.updatePatientAllergy(a.copyWith(verificationStatus: AllergyVerificationStatus.confirmed)),
          done: '${a.substance} confirmed.',
        );
      case _RowAction.refute:
        final r = await _askReason('Refute ${a.substance}?', 'e.g. tolerated amoxicillin in 2025 without reaction');
        if (r == null) return;
        return _run(
          () => _db.updatePatientAllergy(
              a.copyWith(verificationStatus: AllergyVerificationStatus.refuted, statusReason: r)),
          done: '${a.substance} refuted.',
        );
      case _RowAction.inactivate:
        final r = await _askReason('Mark ${a.substance} inactive?', 'e.g. desensitised; no longer applies');
        if (r == null) return;
        return _run(
          () => _db.updatePatientAllergy(a.copyWith(clinicalStatus: AllergyClinicalStatus.inactive, statusReason: r)),
          done: '${a.substance} marked inactive.',
        );
      case _RowAction.resolve:
        final r = await _askReason('Mark ${a.substance} resolved?', 'e.g. outgrown; tolerated since');
        if (r == null) return;
        return _run(
          () => _db.updatePatientAllergy(a.copyWith(clinicalStatus: AllergyClinicalStatus.resolved, statusReason: r)),
          done: '${a.substance} marked resolved.',
        );
      case _RowAction.enteredInError:
        final r = await _askReason(
          'Strike out ${a.substance} as entered in error?',
          'e.g. recorded on the wrong patient. This cannot be undone.',
        );
        if (r == null) return;
        return _run(
          () => _db.updatePatientAllergy(
              a.copyWith(verificationStatus: AllergyVerificationStatus.enteredInError, statusReason: r)),
          done: '${a.substance} struck out.',
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 680, maxHeight: size.height * 0.85),
        child: StreamBuilder<List<PatientAllergy>>(
          stream: _rows,
          builder: (context, snap) {
            final loaded = snap.hasData;
            final rows = snap.data ?? const <PatientAllergy>[];
            return _body(context, isDark, loaded, rows);
          },
        ),
      ),
    );
  }

  Widget _body(BuildContext context, bool isDark, bool loaded, List<PatientAllergy> rows) {
    Widget content() {
      final patient = _patient;
      final profile = PatientAllergyProfile(
        status: patient.allergyStatus,
        highRisk: patient.allergyHighRisk,
        reviewedAt: patient.allergyReviewedAt,
        reviewedByName: patient.allergyReviewedByName,
        entries: rows,
      );
      final active = profile.active;
      final removed = rows.where((a) => !a.countsForChecking).toList();
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(patient, profile),
          const Divider(height: 1),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
              children: [
                _statusBar(profile, isDark),
                if (profile.toReconcileCount > 0) ...[
                  const SizedBox(height: 12),
                  _reconcileBanner(profile.toReconcileCount),
                ],
                const SizedBox(height: 16),
                if (!loaded)
                  const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
                else if (active.isEmpty)
                  _emptyState(profile)
                else
                  for (final a in active) _AllergyTile(
                    allergy: a,
                    catalog: _catalog,
                    isDark: isDark,
                    canRecord: _canRecord,
                    canVerify: _canVerify,
                    onAction: (action) => _act(a, action),
                  ),
                if (removed.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      key: const Key('allergy-show-removed'),
                      icon: Icon(_showRemoved ? LucideIcons.eyeOff : LucideIcons.eye, size: 14),
                      label: Text(
                        _showRemoved
                            ? 'Hide removed entries'
                            : 'Show ${removed.length} removed entr${removed.length == 1 ? 'y' : 'ies'}',
                        style: const TextStyle(fontSize: 12),
                      ),
                      onPressed: () => setState(() => _showRemoved = !_showRemoved),
                    ),
                  ),
                  if (_showRemoved)
                    for (final a in removed)
                      _AllergyTile(
                        allergy: a,
                        catalog: _catalog,
                        isDark: isDark,
                        canRecord: false,
                        canVerify: false,
                        onAction: (_) {},
                      ),
                ],
              ],
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
            child: Row(
              children: [
                if (_busy) const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                const Spacer(),
                TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close')),
                const SizedBox(width: 8),
                if (_canRecord)
                  FilledButton.icon(
                    key: const Key('allergy-add'),
                    icon: const Icon(LucideIcons.plus, size: 16),
                    label: const Text('Record allergy'),
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFFDC2626)),
                    onPressed: _busy ? null : _add,
                  ),
              ],
            ),
          ),
        ],
      );
    }

    return Get.isRegistered<PatientController>() ? Obx(content) : content();
  }

  Widget _header(Patient patient, PatientAllergyProfile profile) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFEF4444).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(LucideIcons.shieldAlert, color: Color(0xFFEF4444), size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Allergies and intolerances', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  Text(patient.displayIdentifier, style: const TextStyle(fontSize: 12, color: Colors.grey)),
                ],
              ),
            ),
            if (profile.isHighRisk)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: const Color(0xFFDC2626), borderRadius: BorderRadius.circular(6)),
                child: const Text(
                  'HIGH RISK',
                  style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
          ],
        ),
      );

  Widget _statusBar(PatientAllergyProfile profile, bool isDark) {
    final status = profile.effectiveStatus;
    final reviewed = profile.reviewedAt == null
        ? 'Never reviewed with the patient'
        : 'Reviewed ${_date(profile.reviewedAt!)}${profile.reviewedByName == null ? '' : ' by ${profile.reviewedByName}'}';
    final (Color color, IconData icon) = switch (status) {
      PatientAllergyStatus.unknown => (const Color(0xFFD97706), LucideIcons.circleHelp),
      PatientAllergyStatus.nkda => (const Color(0xFF059669), LucideIcons.shieldCheck),
      PatientAllergyStatus.hasAllergies => (const Color(0xFFDC2626), LucideIcons.shieldAlert),
    };
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.15 : 0.07),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(status.displayName,
                      key: const Key('allergy-status'),
                      style: TextStyle(color: color, fontWeight: FontWeight.bold)),
                  Text(reviewed, style: const TextStyle(fontSize: 11, color: Colors.grey)),
                ],
              ),
            ],
          ),
          if (_canRecord && status == PatientAllergyStatus.unknown)
            TextButton(
              key: const Key('allergy-set-nkda'),
              onPressed: _busy
                  ? null
                  : () => _run(
                        () => _db.setPatientAllergyStatus(widget.patient.id, PatientAllergyStatus.nkda),
                        done: 'No known drug allergies recorded.',
                      ),
              child: const Text('Record NKDA'),
            ),
          if (_canRecord && status == PatientAllergyStatus.nkda)
            TextButton(
              key: const Key('allergy-set-unknown'),
              onPressed: _busy
                  ? null
                  : () => _run(() => _db.setPatientAllergyStatus(widget.patient.id, PatientAllergyStatus.unknown)),
              child: const Text('Undo NKDA'),
            ),
          if (_canRecord && status != PatientAllergyStatus.unknown)
            TextButton.icon(
              key: const Key('allergy-mark-reviewed'),
              icon: const Icon(LucideIcons.userCheck, size: 14),
              label: const Text('Reviewed with patient now'),
              onPressed: _busy
                  ? null
                  : () => _run(() => _db.reviewPatientAllergies(widget.patient.id), done: 'Allergy list marked reviewed.'),
            ),
        ],
      ),
    );
  }

  Widget _reconcileBanner(int count) => Container(
        key: const Key('allergy-reconcile-banner'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFFEF3C7),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFFF59E0B)),
        ),
        child: Row(
          children: [
            const Icon(LucideIcons.listChecks, size: 18, color: Color(0xFFB45309)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '$count entr${count == 1 ? 'y was' : 'ies were'} imported from the old free-text record. '
                'Check each with the patient: confirm it, correct it, or refute it.',
                style: const TextStyle(fontSize: 12, color: Color(0xFF78350F)),
              ),
            ),
          ],
        ),
      );

  Widget _emptyState(PatientAllergyProfile profile) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 20),
        child: Column(
          children: [
            Icon(
              profile.effectiveStatus == PatientAllergyStatus.nkda ? LucideIcons.shieldCheck : LucideIcons.circleHelp,
              size: 32,
              color: Colors.grey,
            ),
            const SizedBox(height: 8),
            Text(
              profile.effectiveStatus == PatientAllergyStatus.nkda
                  ? 'No known drug allergies.'
                  : 'Nothing recorded. Ask the patient, or a relative, before prescribing.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.grey),
            ),
          ],
        ),
      );
}

/// Asks why an allergy is coming off the record. Returns the reason, or
/// null if cancelled; will not return an empty one.
class _ReasonDialog extends StatefulWidget {
  final String title;
  final String hint;

  const _ReasonDialog({required this.title, required this.hint});

  @override
  State<_ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<_ReasonDialog> {
  // Owned by the dialog, so it outlives the closing animation.
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: SizedBox(
          width: 420,
          child: TextField(
            key: const Key('allergy-reason'),
            controller: _ctrl,
            autofocus: true,
            maxLines: 2,
            decoration: InputDecoration(
              labelText: 'Reason *',
              hintText: widget.hint,
              border: const OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(
            key: const Key('allergy-reason-ok'),
            onPressed: () {
              final r = _ctrl.text.trim();
              if (r.isNotEmpty) Navigator.of(context).pop(r);
            },
            child: const Text('Save'),
          ),
        ],
      );
}

String _date(DateTime d) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final l = d.toLocal();
  return '${l.day} ${months[l.month - 1]} ${l.year}';
}

enum _RowAction { edit, confirm, refute, inactivate, resolve, enteredInError }

class _AllergyTile extends StatelessWidget {
  final PatientAllergy allergy;
  final AllergyCatalog catalog;
  final bool isDark;
  final bool canRecord;
  final bool canVerify;
  final void Function(_RowAction) onAction;

  const _AllergyTile({
    required this.allergy,
    required this.catalog,
    required this.isDark,
    required this.canRecord,
    required this.canVerify,
    required this.onAction,
  });

  Widget _badge(String text, Color color, {bool solid = false}) => Container(
        margin: const EdgeInsets.only(left: 6),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: solid ? color : color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(text,
            style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: solid ? Colors.white : color)),
      );

  @override
  Widget build(BuildContext context) {
    final a = allergy;
    final live = a.countsForChecking;
    final severe = a.isSevereHistory;
    final accent = !live
        ? Colors.grey
        : severe
            ? const Color(0xFFDC2626)
            : a.type == AllergyType.intolerance
                ? const Color(0xFF64748B)
                : const Color(0xFFD97706);
    final parent = catalog.byCode(catalog.byCode(a.allergenCode)?.parentCode);
    final details = [
      if (a.reactionNote != null) '"${a.reactionNote}"',
      if (a.onsetNote != null) a.onsetNote!,
      a.source.displayName,
      'recorded ${_date(a.recordedAt)}${a.recordedByName == null ? '' : ' by ${a.recordedByName}'}',
      if (a.verificationStatus == AllergyVerificationStatus.confirmed && a.verifiedByName != null)
        'confirmed by ${a.verifiedByName}',
    ].join(' · ');
    final border = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);

    return Container(
      key: ValueKey('allergy-row-${a.id}'),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 4,
              decoration: BoxDecoration(
                color: accent,
                borderRadius: const BorderRadius.horizontal(left: Radius.circular(10)),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      runSpacing: 4,
                      children: [
                        Text(
                          a.substance,
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                            decoration: live ? null : TextDecoration.lineThrough,
                          ),
                        ),
                        if (parent != null)
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: Text(parent.name, style: const TextStyle(fontSize: 11, color: Colors.grey)),
                          ),
                        if (!a.isCoded) _badge('Not coded', const Color(0xFF64748B)),
                        if (a.type == AllergyType.intolerance) _badge('Intolerance', const Color(0xFF64748B)),
                        if (live && severe) _badge('HIGH RISK', const Color(0xFFDC2626), solid: true),
                        if (a.verificationStatus == AllergyVerificationStatus.unverified)
                          _badge('Unverified', const Color(0xFFD97706)),
                        if (a.verificationStatus == AllergyVerificationStatus.confirmed)
                          _badge('Confirmed', const Color(0xFF059669)),
                        if (!live)
                          _badge(
                            a.verificationStatus == AllergyVerificationStatus.refuted ||
                                    a.verificationStatus == AllergyVerificationStatus.enteredInError
                                ? a.verificationStatus.displayName
                                : a.clinicalStatus.displayName,
                            Colors.grey,
                          ),
                      ],
                    ),
                    if (a.reactions.isNotEmpty || a.severity != null) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          for (final r in a.reactions)
                            Chip(
                              visualDensity: VisualDensity.compact,
                              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              label: Text(r.displayName, style: const TextStyle(fontSize: 11)),
                              backgroundColor: r.isSevere ? const Color(0xFFFEE2E2) : null,
                              side: BorderSide.none,
                            ),
                          if (a.severity != null)
                            Chip(
                              visualDensity: VisualDensity.compact,
                              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              label: Text('${a.severity!.displayName} last time', style: const TextStyle(fontSize: 11)),
                              side: BorderSide.none,
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 4),
                    Text(details, style: const TextStyle(fontSize: 11, color: Colors.grey)),
                    if (a.legacyText != null)
                      Text('Imported from: "${a.legacyText}"',
                          style: const TextStyle(fontSize: 11, color: Colors.grey, fontStyle: FontStyle.italic)),
                    if (!live && a.statusReason != null)
                      Text('Why: ${a.statusReason}', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                  ],
                ),
              ),
            ),
            if (live && (canRecord || canVerify))
              PopupMenuButton<_RowAction>(
                key: Key('allergy-actions-${a.id}'),
                icon: const Icon(LucideIcons.ellipsisVertical, size: 18),
                onSelected: onAction,
                itemBuilder: (_) => [
                  if (canRecord) const PopupMenuItem(value: _RowAction.edit, child: Text('Edit')),
                  if (canVerify && a.verificationStatus != AllergyVerificationStatus.confirmed)
                    const PopupMenuItem(value: _RowAction.confirm, child: Text('Confirm')),
                  if (canVerify) const PopupMenuItem(value: _RowAction.refute, child: Text('Refute…')),
                  if (canRecord) const PopupMenuItem(value: _RowAction.inactivate, child: Text('Mark inactive…')),
                  if (canRecord) const PopupMenuItem(value: _RowAction.resolve, child: Text('Mark resolved…')),
                  if (canVerify)
                    const PopupMenuItem(
                      value: _RowAction.enteredInError,
                      child: Text('Entered in error…', style: TextStyle(color: Color(0xFFDC2626))),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
