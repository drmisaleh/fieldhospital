import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/clinical_action_models.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/consent.dart';
import '../../../../../data/models/patient.dart';
import '../../../../../data/services/service_provider.dart';
import '../../../../../data/services/storage_service.dart';
import '../../../../design_system/design_system.dart';
import '../../controllers/patient_controller.dart';
import 'consent_print.dart';

/// A photographed page of the signed paper form, not yet uploaded.
class _Page {
  final Uint8List bytes;
  final String contentType;
  const _Page(this.bytes, this.contentType);
}

/// Takes one consent: the form explained and its language, what it is for,
/// who decided, and how it was signed - on a printed form photographed into
/// the record, or on the screen.
///
/// With [withdraws], records the withdrawal of that consent instead: only
/// who asked and how it was witnessed.
///
/// Nothing is uploaded until the clinician saves, and nothing is saved
/// until every signature and photograph is in the private bucket
/// (record_consent checks they are).
class ConsentSheetDialog extends StatefulWidget {
  final Patient patient;
  final ClinicalService encounter;

  /// The consent forms on offer: active ones only.
  final List<ConsentTemplate> templates;

  /// The encounter's open operations and procedures, to link the consent to.
  final List<ClinicalAction> orders;

  /// An order to start linked to, when opened from one.
  final String? initialActionId;

  /// The consent being withdrawn.
  final ConsentRecord? withdraws;

  /// Opens on an emergency override: nobody can consent and the operation
  /// cannot wait. A second doctor confirms it afterwards.
  final bool emergency;

  /// Where the evidence goes. The app's storage, unless a test gives one.
  final StorageService? storage;

  const ConsentSheetDialog({
    super.key,
    required this.patient,
    required this.encounter,
    this.templates = const [],
    this.orders = const [],
    this.initialActionId,
    this.withdraws,
    this.emergency = false,
    this.storage,
  });

  /// Opens the sheet; true when a consent was recorded.
  static Future<bool> show(
    BuildContext context, {
    required Patient patient,
    required ClinicalService encounter,
    List<ConsentTemplate> templates = const [],
    List<ClinicalAction> orders = const [],
    String? initialActionId,
    ConsentRecord? withdraws,
    bool emergency = false,
  }) async =>
      await showAppDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => ConsentSheetDialog(
          patient: patient,
          encounter: encounter,
          templates: templates,
          orders: orders,
          initialActionId: initialActionId,
          withdraws: withdraws,
          emergency: emergency,
        ),
      ) ??
      false;

  @override
  State<ConsentSheetDialog> createState() => _ConsentSheetDialogState();
}

class _ConsentSheetDialogState extends State<ConsentSheetDialog> {
  final String _reference = ConsentDraft.newReference();

  ConsentOutcome _outcome = ConsentOutcome.given;
  ConsentTemplate? _template;
  String? _language;
  final Set<String> _actionIds = {};
  final Set<String> _risks = {};
  ConsentDecisionMaker _decisionMaker = ConsentDecisionMaker.patient;
  ConsentMethod? _method;
  ConsentMark? _mark;

  final _procedure = TextEditingController();
  final _otherRisks = TextEditingController();
  final _proxyName = TextEditingController();
  final _relationship = TextEditingController();
  final _capacity = TextEditingController();
  final _interpreter = TextEditingController();
  final _witness = TextEditingController();
  final _reason = TextEditingController();

  /// What an emergency override is for, when no form was explained.
  ConsentKind? _kind;

  final List<_Page> _pages = [];
  final _deciderPad = AppSignaturePadController();
  final _witnessPad = AppSignaturePadController();

  String? _error;
  bool _saving = false;

  bool get _withdrawal => widget.withdraws != null;
  bool get _emergency =>
      !_withdrawal && _outcome == ConsentOutcome.emergencyNoConsent;

  List<ConsentTemplate> get _offered => [
    for (final t in widget.templates)
      if (t.active) t,
  ]..sort(ConsentTemplate.compare);

  StorageService get _storage {
    final given = widget.storage;
    if (given != null) return given;
    try {
      return Get.find<ServiceProvider>().storage;
    } catch (_) {
      return MockStorageService();
    }
  }

  @override
  void initState() {
    super.initState();
    final initial = widget.initialActionId;
    if (initial != null) {
      final order = widget.orders.firstWhereOrNull((o) => o.id == initial);
      if (order != null) {
        _actionIds.add(order.id);
        _procedure.text = order.title;
        _kind = order.actionCategory == ActionCategory.procedure
            ? ConsentKind.procedure
            : ConsentKind.surgery;
      }
    }
    if (widget.emergency && !_withdrawal) {
      _outcome = ConsentOutcome.emergencyNoConsent;
      _kind ??= ConsentKind.surgery;
    }
  }

  @override
  void dispose() {
    for (final c in [
      _procedure,
      _otherRisks,
      _proxyName,
      _relationship,
      _capacity,
      _interpreter,
      _witness,
      _reason,
    ]) {
      c.dispose();
    }
    _deciderPad.dispose();
    _witnessPad.dispose();
    super.dispose();
  }

  void _pickTemplate(ConsentTemplate t) {
    setState(() {
      _template = t;
      // Keep the language if the new form has it; its first one otherwise.
      if (_language == null || !t.title.containsKey(_language)) {
        _language = t.languages.first;
      }
      _risks.clear();
      _error = null;
    });
  }

  void _pickLanguage(String lang) {
    final t = _template;
    if (t == null) return;
    setState(() {
      // A ticked risk keeps its tick in the new language: every language
      // lists the same risks in the same order.
      final from = _language == null ? const <String>[] : t.risksIn(_language!);
      final to = t.risksIn(lang);
      final ticked = {
        for (var i = 0; i < from.length && i < to.length; i++)
          if (_risks.contains(from[i])) to[i],
      };
      _risks
        ..clear()
        ..addAll(ticked);
      _language = lang;
    });
  }

  ConsentDraft _draft([List<ConsentEvidence> evidence = const []]) {
    final withdraws = widget.withdraws;
    if (_emergency) {
      // Nobody decided and nothing was signed: only what, and why it
      // could not wait.
      return ConsentDraft(
        reference: _reference,
        encounterId: widget.encounter.id,
        outcome: ConsentOutcome.emergencyNoConsent,
        kind: _kind,
        procedureDescription: _procedure.text,
        actionIds: _actionIds.toList(),
        decisionMaker: ConsentDecisionMaker.none,
        emergencyReason: _reason.text,
      );
    }
    final listed = _template?.risksIn(_language ?? '') ?? const <String>[];
    return ConsentDraft(
      reference: _reference,
      encounterId: widget.encounter.id,
      outcome: withdraws != null ? ConsentOutcome.withdrawn : _outcome,
      templateId: withdraws != null ? null : _template?.id,
      language: withdraws != null ? null : _language,
      withdrawsId: withdraws?.id,
      procedureDescription: withdraws?.procedureDescription ?? _procedure.text,
      actionIds: withdraws != null ? const [] : _actionIds.toList(),
      // In the form's order, so the record reads as the form does.
      risksDiscussed: withdraws != null
          ? const []
          : [
              for (final r in listed)
                if (_risks.contains(r)) r,
            ],
      otherRisks: withdraws != null ? null : _otherRisks.text,
      decisionMaker: _decisionMaker,
      decisionMakerName: _decisionMaker.isProxy ? _proxyName.text : null,
      relationship: _decisionMaker.isProxy ? _relationship.text : null,
      capacityNote: _decisionMaker.isProxy ? _capacity.text : null,
      interpreterName: _interpreter.text,
      method: _method,
      mark: _mark,
      witnessName: _witness.text,
      evidence: evidence,
    );
  }

  /// The person deciding signs on the screen: a signature or a drawn mark.
  bool get _deciderSigns =>
      _method == ConsentMethod.onScreen &&
      _mark != null &&
      !_mark!.witnessSigns;

  /// The witness signs on the screen: for a spoken consent or a refusal to
  /// sign, in place of the person deciding.
  bool get _witnessSignsHere =>
      _method == ConsentMethod.onScreen && (_mark?.witnessSigns ?? false);

  Future<void> _print() async {
    final t = _template;
    final lang = _language;
    if (t == null || lang == null) {
      setState(() => _error = 'Choose the form and its language to print it.');
      return;
    }
    if (_procedure.text.trim().isEmpty) {
      setState(() => _error = 'Say what is proposed before printing the form.');
      return;
    }
    try {
      final interpreter = _interpreter.text.trim();
      await printConsentForm(
        ConsentFormSheet(
          reference: _reference,
          language: lang,
          title: t.titleIn(lang),
          body: t.bodyIn(lang),
          risks: t.risksIn(lang),
          patientName: widget.patient.name,
          patientVisitId: widget.encounter.visitId,
          dateOfBirth: widget.patient.dateOfBirth,
          procedureDescription: _procedure.text.trim(),
          interpreterName: interpreter.isEmpty ? null : interpreter,
          printedAt: DateTime.now(),
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not print: $e');
    }
  }

  Future<void> _addPhoto(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final files = source == ImageSource.camera
          ? [
              ?await picker.pickImage(
                source: source,
                imageQuality: 85,
                maxWidth: 2400,
              ),
            ]
          : await picker.pickMultiImage(imageQuality: 85, maxWidth: 2400);
      final pages = [
        for (final f in files)
          _Page(await f.readAsBytes(), f.mimeType ?? 'image/jpeg'),
      ];
      if (!mounted || pages.isEmpty) return;
      setState(() {
        _pages.addAll(pages);
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not add the photograph: $e');
    }
  }

  static String _extension(String contentType) => switch (contentType) {
    'image/png' => 'png',
    'image/webp' => 'webp',
    'application/pdf' => 'pdf',
    _ => 'jpg',
  };

  Future<ConsentEvidence> _upload(
    ConsentEvidenceRole role,
    int n,
    Uint8List bytes,
    String contentType,
  ) async {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final path =
        '${widget.patient.id}/$_reference-${role.wire}-$n-$stamp.'
        '${_extension(contentType)}';
    await _storage.uploadPrivate('consents', path, bytes, contentType);
    return ConsentEvidence(
      role: role,
      path: path,
      sha256: crypto.sha256.convert(bytes).toString(),
      contentType: contentType,
    );
  }

  Future<void> _save() async {
    // What the server would refuse, said before anything is uploaded.
    final early = _draft().error(withEvidence: false);
    final missing =
        early ??
        (_method == ConsentMethod.paper && _pages.isEmpty
            ? 'Photograph the signed form before saving.'
            : _deciderSigns && _deciderPad.isEmpty
            ? 'The patient or the person deciding for them signs on the '
                  'screen.'
            : _witnessSignsHere && _witnessPad.isEmpty
            ? 'The witness signs on the screen.'
            : null);
    if (missing != null) {
      setState(() => _error = missing);
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final evidence = <ConsentEvidence>[];
      if (_method == ConsentMethod.paper) {
        for (var i = 0; i < _pages.length; i++) {
          evidence.add(
            await _upload(
              ConsentEvidenceRole.page,
              i + 1,
              _pages[i].bytes,
              _pages[i].contentType,
            ),
          );
        }
      }
      if (_deciderSigns) {
        final png = await _deciderPad.toPng();
        if (png != null) {
          evidence.add(
            await _upload(
              ConsentEvidenceRole.decisionMaker,
              1,
              png,
              'image/png',
            ),
          );
        }
      }
      if (_witnessSignsHere) {
        final png = await _witnessPad.toPng();
        if (png != null) {
          evidence.add(
            await _upload(ConsentEvidenceRole.witness, 1, png, 'image/png'),
          );
        }
      }
      final draft = _draft(evidence);
      final refused = draft.error();
      if (refused != null) throw StateError(refused);
      await Get.find<PatientController>().patientRepo.recordConsent(draft);
      if (!mounted) return;
      Navigator.of(context).pop(true);
      AppToast.success(switch (draft.outcome) {
        ConsentOutcome.given => 'Consent recorded',
        ConsentOutcome.refused => 'Refusal recorded',
        ConsentOutcome.withdrawn => 'Withdrawal recorded',
        ConsentOutcome.emergencyNoConsent =>
          'Override recorded; a second doctor confirms it',
      }, '${draft.reference} · ${draft.procedureDescription.trim()}');
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '$e'.replaceFirst('Bad state: ', '');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final withdraws = widget.withdraws;
    final declining = _withdrawal || _outcome == ConsentOutcome.refused;
    final saveLabel = _withdrawal
        ? 'Record withdrawal'
        : _emergency
        ? 'Record override'
        : _outcome == ConsentOutcome.refused
        ? 'Record refusal'
        : 'Record consent';
    return AppDialog(
      key: const Key('consent-sheet'),
      title: _withdrawal
          ? 'Withdraw consent'
          : _emergency
          ? 'Emergency override'
          : 'Take consent',
      subtitle: '${widget.patient.name} · Reference $_reference',
      icon: _withdrawal
          ? LucideIcons.fileX2
          : _emergency
          ? LucideIcons.siren
          : LucideIcons.fileSignature,
      color: _withdrawal
          ? context.colors.danger
          : _emergency
          ? context.colors.warningStrong
          : null,
      maxWidth: AppDimensions.dialogLarge,
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('consent-save'),
          style: declining ? AppButtonStyles.destructive(context) : null,
          onPressed: _saving ? null : _save,
          child: Text(_saving ? 'Saving…' : saveLabel),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (withdraws != null)
            AppInset(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(withdraws.heading, style: context.text.cardTitle),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    withdraws.procedureDescription,
                    style: context.text.clinicalValue,
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    'Given by ${withdraws.decidedBy} · ${withdraws.reference}. '
                    'Once withdrawn it no longer covers anything not yet '
                    'started: the patient is asked again before any further '
                    'operation.',
                    style: context.text.bodySmall,
                  ),
                ],
              ),
            )
          else
            ..._whatSection(context),
          if (!_emergency) ...[
            const SizedBox(height: AppSpacing.section),
            ..._whoSection(context),
            const SizedBox(height: AppSpacing.section),
            ..._signingSection(context),
          ],
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              _error!,
              key: const Key('consent-error'),
              style: context.text.error,
            ),
          ],
        ],
      ),
    );
  }

  Widget _choices<T>({
    required Key key,
    required List<T> values,
    required String Function(T) label,
    required T? selected,
    required void Function(T) onSelected,
    required String Function(T) keyOf,
  }) => Wrap(
    key: key,
    spacing: AppSpacing.xs,
    runSpacing: AppSpacing.xs,
    children: [
      for (final v in values)
        ChoiceChip(
          key: Key(keyOf(v)),
          label: Text(label(v)),
          selected: selected == v,
          onSelected: _saving ? null : (_) => onSelected(v),
        ),
    ],
  );

  List<Widget> _whatSection(BuildContext context) {
    final t = _template;
    final lang = _language;
    final offered = _offered;
    final direction = lang == 'ar' ? TextDirection.rtl : TextDirection.ltr;
    return [
      const AppSectionHeader(
        title: 'What is explained',
        icon: LucideIcons.fileText,
      ),
      const SizedBox(height: AppSpacing.md),
      _choices<ConsentOutcome>(
        key: const Key('consent-outcome'),
        values: const [
          ConsentOutcome.given,
          ConsentOutcome.refused,
          ConsentOutcome.emergencyNoConsent,
        ],
        label: (o) => switch (o) {
          ConsentOutcome.given => 'Consents',
          ConsentOutcome.refused => 'Refuses',
          _ => 'Cannot consent, and it cannot wait',
        },
        keyOf: (o) => 'consent-outcome-${o.wire}',
        selected: _outcome,
        onSelected: (o) => setState(() {
          _outcome = o;
          if (o == ConsentOutcome.emergencyNoConsent) {
            _kind ??= ConsentKind.surgery;
          }
          _error = null;
        }),
      ),
      if (_emergency) ...[
        const SizedBox(height: AppSpacing.md),
        AppInset(
          child: Text(
            'The operation goes ahead on your record. A second doctor '
            'confirms it afterwards, and the patient or family are told '
            'as soon as they can be.',
            style: context.text.bodySmall,
          ),
        ),
        const SizedBox(height: AppSpacing.field),
        Text('What kind', style: context.text.label),
        const SizedBox(height: AppSpacing.xs),
        _choices<ConsentKind>(
          key: const Key('consent-kind'),
          values: const [
            ConsentKind.surgery,
            ConsentKind.amputation,
            ConsentKind.anaesthesia,
            ConsentKind.procedure,
            ConsentKind.transfusion,
          ],
          label: (k) => k.label,
          keyOf: (k) => 'consent-kind-${k.wire}',
          selected: _kind,
          onSelected: (k) => setState(() => _kind = k),
        ),
        const SizedBox(height: AppSpacing.field),
        TextField(
          key: const Key('consent-emergency-reason'),
          controller: _reason,
          enabled: !_saving,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(
            labelText: 'Why it cannot wait, and why nobody can consent *',
            helperText:
                'e.g. Unconscious, GCS 6, haemorrhagic shock; no family '
                'present',
            helperMaxLines: 3,
          ),
        ),
      ],
      if (!_emergency) ...[
        const SizedBox(height: AppSpacing.field),
        Text('Consent form', style: context.text.label),
        const SizedBox(height: AppSpacing.xs),
        if (offered.isEmpty)
          Text(
            'No consent forms are set up yet. An administrator adds them.',
            style: context.text.helper,
          )
        else
          _choices<ConsentTemplate>(
            key: const Key('consent-template'),
            values: offered,
            label: (t) => t.name,
            keyOf: (t) => 'consent-template-${t.code}',
            selected: t,
            onSelected: _pickTemplate,
          ),
        if (t != null) ...[
          const SizedBox(height: AppSpacing.field),
          Text('Language it was explained in', style: context.text.label),
          const SizedBox(height: AppSpacing.xs),
          _choices<String>(
            key: const Key('consent-language'),
            values: t.languages,
            label: consentLanguageName,
            keyOf: (l) => 'consent-language-$l',
            selected: lang,
            onSelected: _pickLanguage,
          ),
        ],
      ],
      const SizedBox(height: AppSpacing.field),
      TextField(
        key: const Key('consent-procedure'),
        controller: _procedure,
        enabled: !_saving,
        minLines: 1,
        maxLines: 3,
        decoration: const InputDecoration(
          labelText: 'What is proposed *',
          helperText:
              'Exactly what the patient agrees to, e.g. "Right below-knee '
              'amputation"',
          helperMaxLines: 3,
        ),
      ),
      if (widget.orders.isNotEmpty) ...[
        const SizedBox(height: AppSpacing.field),
        Text('For these orders', style: context.text.label),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            for (final o in widget.orders)
              FilterChip(
                key: Key('consent-order-${o.id}'),
                label: Text(o.title),
                selected: _actionIds.contains(o.id),
                onSelected: _saving
                    ? null
                    : (on) => setState(() {
                        on ? _actionIds.add(o.id) : _actionIds.remove(o.id);
                        if (on && _procedure.text.trim().isEmpty) {
                          _procedure.text = o.title;
                        }
                      }),
              ),
          ],
        ),
      ],
      if (!_emergency && t != null && lang != null) ...[
        const SizedBox(height: AppSpacing.field),
        AppInset(
          key: const Key('consent-text'),
          child: Directionality(
            textDirection: direction,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(t.titleIn(lang), style: context.text.cardTitle),
                const SizedBox(height: AppSpacing.sm),
                Text(t.bodyIn(lang), style: context.text.body),
              ],
            ),
          ),
        ),
        if (t.risksIn(lang).isNotEmpty) ...[
          const SizedBox(height: AppSpacing.field),
          Text('Risks discussed', style: context.text.label),
          const SizedBox(height: AppSpacing.xs),
          Directionality(
            textDirection: direction,
            child: Wrap(
              key: const Key('consent-risks'),
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final r in t.risksIn(lang))
                  FilterChip(
                    label: Text(r),
                    selected: _risks.contains(r),
                    onSelected: _saving
                        ? null
                        : (on) => setState(
                            () => on ? _risks.add(r) : _risks.remove(r),
                          ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.field),
        TextField(
          key: const Key('consent-other-risks'),
          controller: _otherRisks,
          enabled: !_saving,
          minLines: 1,
          maxLines: 3,
          decoration: const InputDecoration(labelText: 'Other risks discussed'),
        ),
      ],
    ];
  }

  List<Widget> _whoSection(BuildContext context) => [
    const AppSectionHeader(title: 'Who decides', icon: LucideIcons.userCheck),
    const SizedBox(height: AppSpacing.md),
    _choices<ConsentDecisionMaker>(
      key: const Key('consent-decision-maker'),
      values: const [
        ConsentDecisionMaker.patient,
        ConsentDecisionMaker.guardian,
        ConsentDecisionMaker.nextOfKin,
      ],
      label: (d) => d.label,
      keyOf: (d) => 'consent-decision-maker-${d.wire}',
      selected: _decisionMaker,
      onSelected: (d) => setState(() => _decisionMaker = d),
    ),
    if (_decisionMaker.isProxy) ...[
      const SizedBox(height: AppSpacing.field),
      TextField(
        key: const Key('consent-proxy-name'),
        controller: _proxyName,
        enabled: !_saving,
        decoration: const InputDecoration(labelText: 'Their name *'),
      ),
      const SizedBox(height: AppSpacing.field),
      TextField(
        key: const Key('consent-relationship'),
        controller: _relationship,
        enabled: !_saving,
        decoration: const InputDecoration(
          labelText: 'Relationship to the patient *',
          helperText: 'e.g. father, wife, legal guardian',
        ),
      ),
      const SizedBox(height: AppSpacing.field),
      TextField(
        key: const Key('consent-capacity'),
        controller: _capacity,
        enabled: !_saving,
        minLines: 1,
        maxLines: 3,
        decoration: const InputDecoration(
          labelText: 'Why the patient cannot decide *',
          helperText: 'e.g. 9 years old; unconscious, GCS 7',
          helperMaxLines: 2,
        ),
      ),
    ],
    const SizedBox(height: AppSpacing.field),
    TextField(
      key: const Key('consent-interpreter'),
      controller: _interpreter,
      enabled: !_saving,
      decoration: const InputDecoration(
        labelText: 'Interpreter',
        helperText: 'Their name, if one was used',
      ),
    ),
  ];

  List<Widget> _signingSection(BuildContext context) {
    final method = _method;
    final marks = [
      for (final m in ConsentMark.values)
        if (method == null || m.allowedOn(method)) m,
    ];
    final needsWitness =
        (_mark?.needsWitness ?? false) || _outcome == ConsentOutcome.refused;
    return [
      const AppSectionHeader(
        title: 'How it is signed',
        icon: LucideIcons.penLine,
      ),
      const SizedBox(height: AppSpacing.md),
      _choices<ConsentMethod>(
        key: const Key('consent-method'),
        values: ConsentMethod.values,
        label: (m) => m.label,
        keyOf: (m) => 'consent-method-${m.wire}',
        selected: method,
        onSelected: (m) => setState(() {
          _method = m;
          if (_mark != null && !_mark!.allowedOn(m)) _mark = null;
          _error = null;
        }),
      ),
      if (method != null) ...[
        const SizedBox(height: AppSpacing.field),
        Text('Marked by', style: context.text.label),
        const SizedBox(height: AppSpacing.xs),
        _choices<ConsentMark>(
          key: const Key('consent-mark'),
          values: marks,
          label: (m) => m.label,
          keyOf: (m) => 'consent-mark-${m.wire}',
          selected: _mark,
          onSelected: (m) => setState(() => _mark = m),
        ),
      ],
      const SizedBox(height: AppSpacing.field),
      TextField(
        key: const Key('consent-witness'),
        controller: _witness,
        enabled: !_saving,
        decoration: InputDecoration(
          labelText: needsWitness ? 'Witness *' : 'Witness',
          helperText: needsWitness
              ? 'A thumbprint, a mark, a spoken consent and a refusal are '
                    'witnessed'
              : 'Their name, if someone witnessed it',
          helperMaxLines: 3,
        ),
      ),
      if (method == ConsentMethod.paper) ...[
        const SizedBox(height: AppSpacing.field),
        Text(
          _withdrawal
              ? 'Photograph the signed withdrawal.'
              : 'Print the form in the patient\'s language, have it signed '
                    'or thumbprinted, then photograph every page.',
          style: context.text.bodySmall,
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            if (!_withdrawal)
              OutlinedButton.icon(
                key: const Key('consent-print'),
                onPressed: _saving ? null : _print,
                icon: const Icon(
                  LucideIcons.printer,
                  size: AppDimensions.iconSm,
                ),
                label: const Text('Print form'),
              ),
            OutlinedButton.icon(
              key: const Key('consent-camera'),
              onPressed: _saving ? null : () => _addPhoto(ImageSource.camera),
              icon: const Icon(LucideIcons.camera, size: AppDimensions.iconSm),
              label: const Text('Photograph a page'),
            ),
            TextButton.icon(
              key: const Key('consent-gallery'),
              onPressed: _saving ? null : () => _addPhoto(ImageSource.gallery),
              icon: const Icon(LucideIcons.image, size: AppDimensions.iconSm),
              label: const Text('Choose photographs'),
            ),
          ],
        ),
        if (_pages.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            key: const Key('consent-pages'),
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (var i = 0; i < _pages.length; i++)
                _PageThumb(
                  page: i + 1,
                  bytes: _pages[i].bytes,
                  onRemove: _saving
                      ? null
                      : () => setState(() => _pages.removeAt(i)),
                ),
            ],
          ),
        ],
      ],
      if (_deciderSigns) ...[
        const SizedBox(height: AppSpacing.field),
        AppSignaturePad(
          key: const Key('consent-pad-decider'),
          controller: _deciderPad,
          enabled: !_saving,
          label: _decisionMaker.isProxy
              ? 'Signature of the person deciding'
              : 'Patient\'s signature',
          helper: _mark == ConsentMark.drawnMark
              ? 'A mark is enough; the witness confirms it'
              : null,
        ),
      ],
      if (_witnessSignsHere) ...[
        const SizedBox(height: AppSpacing.field),
        AppSignaturePad(
          key: const Key('consent-pad-witness'),
          controller: _witnessPad,
          enabled: !_saving,
          label: 'Witness\'s signature',
          helper: _mark == ConsentMark.declinedToSign
              ? 'The witness confirms the patient would not sign'
              : 'The witness confirms what the patient said',
        ),
      ],
    ];
  }
}

/// A photographed page, with a way to take it back before saving.
class _PageThumb extends StatelessWidget {
  final int page;
  final Uint8List bytes;
  final VoidCallback? onRemove;

  const _PageThumb({required this.page, required this.bytes, this.onRemove});

  @override
  Widget build(BuildContext context) {
    return AppInset(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: AppRadius.insetAll,
            child: Image.memory(
              bytes,
              height: AppDimensions.signaturePadHeight,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => Icon(
                LucideIcons.fileImage,
                size: AppDimensions.iconHero,
                color: context.colors.iconFaint,
              ),
            ),
          ),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Page $page', style: context.text.caption),
              TextButton(
                style: AppButtonStyles.dense(),
                onPressed: onRemove,
                child: const Text('Remove'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
