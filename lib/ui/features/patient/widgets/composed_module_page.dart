import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/routes/app_links.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_authorship.dart';
import '../../../../data/models/clinical_entry.dart';
import '../../../../data/models/clinical_module.dart';
import '../../../../data/models/clinical_note_type.dart';
import '../../../../data/models/clinical_plan_template.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/services/database_service.dart';
import '../../../design_system/design_system.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../workspace/widgets/patient_scope.dart';
import '../controllers/encounter_draft_workspace.dart';
import '../controllers/patient_controller.dart';
import 'checkpoint_forms/encounter_checkpoint_forms_card.dart';
import 'clinical_note_composer.dart';
import 'module_register_card.dart';

/// The page of a module an administrator added. It has no code of its own,
/// so it is assembled from what the catalogue already lets an administrator
/// build, tagged with this module:
///
/// - checkpoint forms, filled in here (and still due when their rules say);
/// - note types, whose notes on this visit are listed, with a button to
///   write one;
/// - order sets, which the plan form also offers first on this chart;
/// - and, when the module keeps a register (20261208200000), the patient's
///   entry on it, first, since it is what outlives the visit.
///
/// A module with nothing tagged yet says so, and says where to tag things.
class ComposedModulePage extends StatelessWidget {
  final ClinicalModule module;
  final Patient patient;
  final ClinicalService encounter;

  const ComposedModulePage({
    super.key,
    required this.module,
    required this.patient,
    required this.encounter,
  });

  @override
  Widget build(BuildContext context) {
    final ctrl = Get.find<PatientController>();
    return LayoutBuilder(
      builder: (context, constraints) => Obx(() {
        ctrl.clinicalModules.length;
        final def = module.definition;
        final forms = [
          for (final f in ctrl.checkpointForms)
            if (f.clinicalModule == module) f,
        ];
        final noteTypes = [
          for (final t in ctrl.noteTypes)
            if (t.active && t.clinicalModule == module) t,
        ]..sort(ClinicalNoteTypeDefinition.compare);

        return ListView(
          key: ValueKey('composed-module-${module.wire}'),
          padding: AppInsets.pageFor(constraints.maxWidth),
          children: [
            _Header(definition: def),
            const SizedBox(height: AppSpacing.section),
            if (def.keepsRegister) ...[
              ModuleRegisterCard(
                module: module,
                patient: patient,
                encounter: encounter,
              ),
              const SizedBox(height: AppSpacing.lg),
            ],
            if (forms.isNotEmpty) ...[
              EncounterCheckpointForms(
                encounter: encounter,
                module: module,
                showWhenEmpty: true,
              ),
              const SizedBox(height: AppSpacing.lg),
            ],
            if (noteTypes.isNotEmpty) ...[
              _ModuleNotes(
                noteTypes: noteTypes,
                patient: patient,
                encounter: encounter,
              ),
              const SizedBox(height: AppSpacing.lg),
            ],
            _ModuleOrderSets(
              module: module,
              encounter: encounter,
              // Only worth an empty state when nothing else is here either.
              othersShown: forms.isNotEmpty ||
                  noteTypes.isNotEmpty ||
                  def.keepsRegister,
            ),
          ],
        );
      }),
    );
  }
}

class _Header extends StatelessWidget {
  final ClinicalModuleDefinition definition;

  const _Header({required this.definition});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppIconTile(
          icon: definition.icon,
          color: definition.accent,
          size: AppIconTileSize.large,
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(definition.displayName, style: context.text.sectionTitle),
              if (definition.description.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.xxs),
                Text(definition.description, style: context.text.bodySmall),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// This visit's notes of the module's note types, newest first, and a way
/// to write one of each type the reader may author.
class _ModuleNotes extends StatelessWidget {
  final List<ClinicalNoteTypeDefinition> noteTypes;
  final Patient patient;
  final ClinicalService encounter;

  const _ModuleNotes({
    required this.noteTypes,
    required this.patient,
    required this.encounter,
  });

  @override
  Widget build(BuildContext context) {
    final session = PatientScope.sessionOrFocused(context);
    final auth = Get.isRegistered<AuthController>()
        ? Get.find<AuthController>()
        : null;
    final canWrite = auth != null &&
        !encounter.isClosed &&
        auth.can(AppPermissions.editEncounter);
    final writable = canWrite
        ? offeredNoteTypes(noteTypes, can: auth.can)
        : const <ClinicalNoteTypeDefinition>[];
    final names = {for (final t in noteTypes) t.code: t.name};

    return AppCard(
      key: const Key('composed-module-notes'),
      child: Obx(() {
        final notes = [
          for (final n in session.selectedEncounterClinicalEntries)
            if (n.encounterId == encounter.id &&
                names.containsKey(n.typeCode) &&
                n.status != ClinicalNoteStatus.enteredInError)
              n,
        ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppSectionHeader(
              title: 'Notes',
              icon: LucideIcons.fileText,
              trailing: Text('${notes.length}', style: context.text.caption),
            ),
            const SizedBox(height: AppSpacing.sm),
            if (notes.isEmpty)
              Text('None written on this visit yet.',
                  style: context.text.caption)
            else
              for (final n in notes)
                _NoteRow(
                  note: n,
                  typeName: names[n.typeCode] ?? n.typeCode,
                  onOpen: () => _open(context, session.draftWorkspace(encounter.id), n),
                ),
            if (writable.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final t in writable)
                    OutlinedButton.icon(
                      key: ValueKey('composed-module-write-${t.code}'),
                      icon: const Icon(LucideIcons.squarePen,
                          size: AppDimensions.iconSm),
                      label: Text('Write ${t.name}'),
                      onPressed: () => _write(
                        context,
                        session.draftWorkspace(encounter.id),
                        auth!,
                        t,
                      ),
                    ),
                ],
              ),
            ],
          ],
        );
      }),
    );
  }

  /// A draft opens in the composer; anything else on the Notes tab, where
  /// a note is read.
  void _open(
    BuildContext context,
    EncounterDraftWorkspace workspace,
    ClinicalEntry note,
  ) {
    if (note.status == ClinicalNoteStatus.draft) {
      workspace.open(note, screenWidth: MediaQuery.sizeOf(context).width);
      return;
    }
    context.go(AppLinks.encounter(encounter.id, tab: EncounterTab.notes));
  }

  /// The same start the Notes tab makes, typed from the catalogue row.
  void _write(
    BuildContext context,
    EncounterDraftWorkspace workspace,
    AuthController auth,
    ClinicalNoteTypeDefinition type,
  ) {
    final author = ClinicalAuthor.of(auth.user.value);
    if (author == null) {
      AppToast.error('Cannot start a note', ClinicalAuthor.refusalMessage);
      return;
    }
    if (workspace.hasDraft) {
      // One draft at a time: bring back the one already open.
      if (workspace.dock.value == DraftDock.hidden) {
        workspace.dockBack();
      } else {
        workspace.focusComposer();
      }
      AppToast.info(
        'A note is already open',
        'Finish or close it to start ${type.name}.',
      );
      return;
    }
    final draft = blankNoteDraft(
      type: ClinicalEntryType.fromString(type.code),
      typeCode: type.code,
      sections: type.sections,
      encounterId: encounter.id,
      patientId: patient.id,
      author: author,
    );
    if (draft == null) {
      AppToast.error('Cannot start a note',
          '${type.name} is not written in the composer.');
      return;
    }
    workspace.open(draft, screenWidth: MediaQuery.sizeOf(context).width);
  }
}

class _NoteRow extends StatelessWidget {
  final ClinicalEntry note;
  final String typeName;
  final VoidCallback onOpen;

  const _NoteRow({
    required this.note,
    required this.typeName,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDraft = note.status == ClinicalNoteStatus.draft;
    return InkWell(
      key: ValueKey('composed-module-note-${note.id}'),
      onTap: onOpen,
      borderRadius: AppRadius.buttonAll,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(typeName, style: context.text.cardTitle),
                  Text(
                    '${note.authorName} · '
                    '${DateFormat('d MMM yyyy, HH:mm').format(note.createdAt)}',
                    style: context.text.caption,
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            AppBadge(
              label: note.status.displayName,
              color: isDraft ? colors.warningStrong : colors.successStrong,
            ),
          ],
        ),
      ),
    );
  }
}

/// The hospital's order sets tagged with the module. They are ordered from
/// the plan form, which offers them first on this chart; this lists them so
/// the page says what the module brings.
class _ModuleOrderSets extends StatefulWidget {
  final ClinicalModule module;
  final ClinicalService encounter;
  final bool othersShown;

  const _ModuleOrderSets({
    required this.module,
    required this.encounter,
    required this.othersShown,
  });

  @override
  State<_ModuleOrderSets> createState() => _ModuleOrderSetsState();
}

class _ModuleOrderSetsState extends State<_ModuleOrderSets> {
  StreamSubscription<List<ClinicalPlanTemplate>>? _sub;
  List<ClinicalPlanTemplate> _templates = const [];

  @override
  void initState() {
    super.initState();
    // Subscribed once, not built in build(): see the stream rules in
    // .agents/AGENTS.md.
    if (Get.isRegistered<DatabaseService>()) {
      _sub = Get.find<DatabaseService>()
          .getClinicalPlanTemplatesStream()
          .listen((all) {
        if (mounted) setState(() => _templates = all);
      }, onError: (_) {});
    }
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final def = widget.module.definition;
    final sets = [
      for (final t in _templates)
        if (t.clinicalModule == widget.module) t,
    ]..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));

    if (sets.isEmpty) {
      if (widget.othersShown) return const SizedBox.shrink();
      return AppEmptyState.card(
        key: const Key('composed-module-empty'),
        icon: def.icon,
        title: 'Nothing is attached to ${def.displayName} yet',
        message:
            'An administrator tags checkpoint forms, note types and order '
            'sets with this module (Settings, Service Lines, Modules & '
            "Pathways), and they appear here on every chart that carries it.",
      );
    }

    return AppCard(
      key: const Key('composed-module-order-sets'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSectionHeader(
            title: 'Order sets',
            icon: LucideIcons.clipboardList,
            subtitle: 'Offered first in the plan form on this chart.',
            trailing: Text('${sets.length}', style: context.text.caption),
          ),
          const SizedBox(height: AppSpacing.sm),
          for (final t in sets)
            Padding(
              key: ValueKey('composed-module-set-${t.id}'),
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t.title, style: context.text.cardTitle),
                  Text(
                    [
                      if ((t.description ?? '').trim().isNotEmpty)
                        t.description!.trim(),
                      '${t.actions.length} '
                          '${t.actions.length == 1 ? 'order' : 'orders'}',
                    ].join(' · '),
                    style: context.text.caption,
                  ),
                ],
              ),
            ),
          const SizedBox(height: AppSpacing.sm),
          if (!widget.encounter.isClosed)
          Wrap(
            children: [
              OutlinedButton.icon(
                key: const Key('composed-module-plan'),
                icon: const Icon(LucideIcons.clipboardPlus,
                    size: AppDimensions.iconSm),
                label: const Text('Order in a plan'),
                onPressed: () => context
                    .go(AppLinks.encounterPlan(widget.encounter.id)),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
