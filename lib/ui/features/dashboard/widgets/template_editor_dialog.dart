import 'package:flutter/material.dart';

import '../../../../data/models/clinical_module.dart';
import 'clinical_module_field.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_plan_model.dart';
import '../../../../data/models/clinical_plan_template.dart';
import '../../../../data/services/auth_service.dart';
import '../../../../data/services/database_service.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../common/widgets/app_toast.dart';

/// Modal dialog for creating, modifying, and sharing a [ClinicalPlanTemplate].
class TemplateEditorDialog extends StatefulWidget {
  final ClinicalPlanTemplate? initialTemplate;
  final bool isClone;

  const TemplateEditorDialog({
    super.key,
    this.initialTemplate,
    this.isClone = false,
  });

  /// Opens the dialog and returns the saved [ClinicalPlanTemplate] if saved.
  static Future<ClinicalPlanTemplate?> show(
    BuildContext context, {
    ClinicalPlanTemplate? template,
    bool isClone = false,
  }) {
    return showDialog<ClinicalPlanTemplate>(
      context: context,
      barrierDismissible: false,
      builder: (_) => TemplateEditorDialog(
        initialTemplate: template,
        isClone: isClone,
      ),
    );
  }

  @override
  State<TemplateEditorDialog> createState() => _TemplateEditorDialogState();
}

class _TemplateEditorDialogState extends State<TemplateEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _descController;
  late final TextEditingController _categoryController;
  late final TextEditingController _diagnosisInputController;

  late PlanType _selectedPlanType;
  late List<String> _matchingDiagnoses;
  late List<Map<String, dynamic>> _actions;
  late bool _shared;
  late bool _isSystem;

  /// The module whose charts are offered this set first. Kept through an
  /// edit: the save below builds a fresh template, which used to drop it.
  ClinicalModule? _module;
  bool _isSaving = false;

  bool get _canConfigureFacility =>
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().can(AppPermissions.configureFacility);

  String? get _currentUserId =>
      Get.isRegistered<AuthService>()
          ? Get.find<AuthService>().currentUser?.uid
          : null;

  @override
  void initState() {
    super.initState();
    final t = widget.initialTemplate;
    final isClone = widget.isClone;

    _titleController = TextEditingController(
      text: t != null ? (isClone ? '${t.title} (Copy)' : t.title) : '',
    );
    _descController = TextEditingController(text: t?.description ?? '');
    _categoryController = TextEditingController(text: t?.category ?? 'General');
    _diagnosisInputController = TextEditingController();

    _selectedPlanType = t?.planType ?? PlanType.initialManagement;
    _matchingDiagnoses = List<String>.from(t?.matchingDiagnoses ?? []);
    _actions = (t?.actions ?? [])
        .map((a) => Map<String, dynamic>.from(a))
        .toList();
    _shared = isClone ? false : (t?.shared ?? false);
    _isSystem = isClone ? false : (t?.isSystem ?? false);
    _module = t?.clinicalModule;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descController.dispose();
    _categoryController.dispose();
    _diagnosisInputController.dispose();
    super.dispose();
  }

  void _addDiagnosisTag() {
    final text = _diagnosisInputController.text.trim();
    if (text.isNotEmpty && !_matchingDiagnoses.contains(text.toLowerCase())) {
      setState(() {
        _matchingDiagnoses.add(text.toLowerCase());
        _diagnosisInputController.clear();
      });
    }
  }

  void _removeDiagnosisTag(String tag) {
    setState(() {
      _matchingDiagnoses.remove(tag);
    });
  }

  void _removeAction(int index) {
    setState(() {
      _actions.removeAt(index);
    });
  }

  void _openAddOrderSheet() {
    ActionCategory selectedCat = ActionCategory.laboratory;
    final titleCtrl = TextEditingController();
    final detailCtrl = TextEditingController();
    ActionPriority priority = ActionPriority.routine;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final theme = Theme.of(context);
            final isDark = theme.brightness == Brightness.dark;

            return Container(
              padding: EdgeInsets.only(
                left: 24,
                right: 24,
                top: 24,
                bottom: MediaQuery.of(context).viewInsets.bottom + 24,
              ),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(LucideIcons.plusCircle, size: 20, color: Color(0xFF0D9488)),
                      const SizedBox(width: 8),
                      Text(
                        'Add Order to Template',
                        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(LucideIcons.x, size: 18),
                        onPressed: () => Navigator.pop(sheetContext),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<ActionCategory>(
                    value: selectedCat,
                    decoration: const InputDecoration(
                      labelText: 'Order Category',
                      border: OutlineInputBorder(),
                      contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                    ),
                    items: [
                      for (final c in [
                        ActionCategory.laboratory,
                        ActionCategory.radiology,
                        ActionCategory.medication,
                        ActionCategory.monitoring,
                        ActionCategory.nursingInstruction,
                        ActionCategory.procedure,
                        ActionCategory.consultation,
                      ])
                        DropdownMenuItem(
                          value: c,
                          child: Row(
                            children: [
                              Icon(c.icon, size: 16, color: c.color),
                              const SizedBox(width: 8),
                              Text(c.displayName),
                            ],
                          ),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setSheetState(() => selectedCat = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: titleCtrl,
                    decoration: InputDecoration(
                      labelText: selectedCat == ActionCategory.medication
                          ? 'Medication Name (e.g. Ceftriaxone)'
                          : selectedCat == ActionCategory.laboratory
                              ? 'Lab Tests (e.g. CBC, RFT, Electrolytes)'
                              : 'Order Title',
                      border: const OutlineInputBorder(),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: detailCtrl,
                    decoration: InputDecoration(
                      labelText: selectedCat == ActionCategory.medication
                          ? 'Dose, Route & Frequency (e.g. 1g IV q24h)'
                          : selectedCat == ActionCategory.monitoring
                              ? 'Frequency & Instructions (e.g. q1h, notify if BP < 90)'
                              : 'Instructions / Clinical Indication',
                      border: const OutlineInputBorder(),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<ActionPriority>(
                    value: priority,
                    decoration: const InputDecoration(
                      labelText: 'Priority',
                      border: OutlineInputBorder(),
                      contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                    ),
                    items: [
                      for (final p in ActionPriority.values)
                        DropdownMenuItem(
                          value: p,
                          child: Text(p.displayName),
                        ),
                    ],
                    onChanged: (v) {
                      if (v != null) setSheetState(() => priority = v);
                    },
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 44,
                    child: ElevatedButton.icon(
                      icon: const Icon(LucideIcons.check, size: 16),
                      label: const Text('Add Order'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0D9488),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      onPressed: () {
                        final title = titleCtrl.text.trim();
                        if (title.isEmpty) return;
                        final detail = detailCtrl.text.trim();

                        final map = <String, dynamic>{
                          'actionCategory': selectedCat.name,
                          'title': title,
                          'priority': priority.name,
                        };

                        switch (selectedCat) {
                          case ActionCategory.laboratory:
                            map['tests'] = title.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
                            if (detail.isNotEmpty) map['notes'] = detail;
                            break;
                          case ActionCategory.radiology:
                            map['modality'] = 'Imaging';
                            map['bodySite'] = title;
                            if (detail.isNotEmpty) map['clinicalIndication'] = detail;
                            break;
                          case ActionCategory.medication:
                            map['orderType'] = 'start';
                            map['medication'] = title;
                            final parts = detail.split(' ');
                            map['dose'] = parts.isNotEmpty ? parts[0] : '';
                            map['route'] = parts.length > 1 ? parts[1] : 'PO';
                            map['frequency'] = parts.length > 2 ? parts.sublist(2).join(' ') : 'Daily';
                            break;
                          case ActionCategory.monitoring:
                            map['parameter'] = title;
                            map['frequency'] = detail.isNotEmpty ? detail : 'q4h';
                            break;
                          case ActionCategory.nursingInstruction:
                            map['instruction'] = '$title ${detail.isNotEmpty ? "($detail)" : ""}'.trim();
                            break;
                          case ActionCategory.procedure:
                            map['procedureName'] = title;
                            if (detail.isNotEmpty) map['notes'] = detail;
                            break;
                          case ActionCategory.consultation:
                            map['specialty'] = title.toLowerCase().replaceAll(' ', '_');
                            if (detail.isNotEmpty) map['reason'] = detail;
                            map['urgency'] = priority == ActionPriority.stat ? 'immediate' : 'routine';
                            break;
                          default:
                            if (detail.isNotEmpty) map['description'] = detail;
                        }

                        setState(() {
                          _actions.add(map);
                        });
                        Navigator.pop(sheetContext);
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);
    try {
      final db = Get.find<DatabaseService>();
      final isNew = widget.initialTemplate == null || widget.isClone;
      final templateId = isNew ? '' : widget.initialTemplate!.id;
      final now = DateTime.now();

      final template = ClinicalPlanTemplate(
        id: templateId,
        title: _titleController.text.trim(),
        description: _descController.text.trim().isEmpty ? null : _descController.text.trim(),
        planType: _selectedPlanType,
        category: _categoryController.text.trim().isEmpty ? 'General' : _categoryController.text.trim(),
        clinicalModule: _module,
        matchingDiagnoses: _matchingDiagnoses,
        actions: _actions,
        isSystem: _canConfigureFacility ? _isSystem : false,
        shared: _isSystem ? false : _shared,
        createdBy: isNew ? _currentUserId : widget.initialTemplate!.createdBy,
        authorName: isNew ? null : widget.initialTemplate!.authorName,
        createdAt: isNew ? now : widget.initialTemplate!.createdAt,
        updatedAt: now,
      );

      if (isNew) {
        final newId = await db.addClinicalPlanTemplate(template);
        final created = template.copyWith(id: newId);
        if (mounted) {
          AppToast.success('Template Created', 'Template "${created.title}" created successfully');
          Navigator.of(context).pop(created);
        }
      } else {
        await db.updateClinicalPlanTemplate(template);
        if (mounted) {
          AppToast.success('Template Updated', 'Template "${template.title}" updated successfully');
          Navigator.of(context).pop(template);
        }
      }
    } catch (e) {
      if (mounted) {
        AppToast.error('Save Failed', 'Failed to save template: $e');
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final isNew = widget.initialTemplate == null || widget.isClone;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680, maxHeight: 800),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(LucideIcons.clipboardList, color: Color(0xFF0D9488), size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isNew ? 'Create Plan Template' : 'Edit Plan Template',
                            style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Define bundled order sets for admission, emergency, or protocol care.',
                            style: TextStyle(fontSize: 12, color: theme.hintColor),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(LucideIcons.x, size: 20),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Divider(height: 1),
                const SizedBox(height: 16),

                // Form content
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Title
                        TextFormField(
                          controller: _titleController,
                          decoration: const InputDecoration(
                            labelText: 'Template Title *',
                            hintText: 'e.g. Sepsis Resuscitation Bundle',
                            border: OutlineInputBorder(),
                            contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          ),
                          validator: (v) =>
                              (v == null || v.trim().isEmpty) ? 'Template title is required' : null,
                        ),
                        const SizedBox(height: 14),

                        // Plan Type & Category
                        Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: DropdownButtonFormField<PlanType>(
                                value: _selectedPlanType,
                                decoration: const InputDecoration(
                                  labelText: 'Plan Type',
                                  border: OutlineInputBorder(),
                                  contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                                ),
                                items: [
                                  for (final type in PlanType.values)
                                    DropdownMenuItem(
                                      value: type,
                                      child: Row(
                                        children: [
                                          Icon(type.icon, size: 16, color: type.color),
                                          const SizedBox(width: 8),
                                          Text(type.displayName, style: const TextStyle(fontSize: 13)),
                                        ],
                                      ),
                                    ),
                                ],
                                onChanged: (v) {
                                  if (v != null) setState(() => _selectedPlanType = v);
                                },
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 2,
                              child: TextFormField(
                                controller: _categoryController,
                                decoration: const InputDecoration(
                                  labelText: 'Category',
                                  hintText: 'e.g. Trauma / ER',
                                  border: OutlineInputBorder(),
                                  contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),

                        ClinicalModuleField(
                          key: const Key('template-clinical-module'),
                          value: _module,
                          helperText:
                              'Offered first on charts that carry it, and '
                              "listed on the module's page",
                          onChanged: (m) => setState(() => _module = m),
                        ),
                        const SizedBox(height: 14),

                        // Description
                        TextFormField(
                          controller: _descController,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'Description / Clinical Objective',
                            hintText: 'Summary of clinical indications and goals for this bundle.',
                            border: OutlineInputBorder(),
                            contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Matching Diagnoses
                        Text(
                          'Matching Diagnoses (Auto-suggests this template when diagnosed)',
                          style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _diagnosisInputController,
                                decoration: const InputDecoration(
                                  hintText: 'Type diagnosis keyword and press Add',
                                  border: OutlineInputBorder(),
                                  contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                ),
                                onFieldSubmitted: (_) => _addDiagnosisTag(),
                              ),
                            ),
                            const SizedBox(width: 8),
                            ElevatedButton.icon(
                              icon: const Icon(LucideIcons.plus, size: 15),
                              label: const Text('Add'),
                              style: ElevatedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              ),
                              onPressed: _addDiagnosisTag,
                            ),
                          ],
                        ),
                        if (_matchingDiagnoses.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final tag in _matchingDiagnoses)
                                Chip(
                                  label: Text(tag, style: const TextStyle(fontSize: 12)),
                                  deleteIcon: const Icon(LucideIcons.x, size: 14),
                                  onDeleted: () => _removeDiagnosisTag(tag),
                                  visualDensity: VisualDensity.compact,
                                  backgroundColor: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                                ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 20),

                        // Bundled Orders Section
                        Row(
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Bundled Orders (${_actions.length})',
                                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Orders staged automatically when this template is applied.',
                                  style: TextStyle(fontSize: 12, color: theme.hintColor),
                                ),
                              ],
                            ),
                            const Spacer(),
                            OutlinedButton.icon(
                              icon: const Icon(LucideIcons.plus, size: 15),
                              label: const Text('Add Order'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFF0D9488),
                                side: const BorderSide(color: Color(0xFF0D9488)),
                              ),
                              onPressed: _openAddOrderSheet,
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),

                        if (_actions.isEmpty)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                            ),
                            child: const Center(
                              child: Text(
                                'No orders added yet. Click "+ Add Order" to bundle labs, meds, imaging, or instructions.',
                                style: TextStyle(fontSize: 12.5, color: Colors.grey),
                              ),
                            ),
                          )
                        else
                          ListView.separated(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: _actions.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 6),
                            itemBuilder: (context, i) {
                              final action = _actions[i];
                              final cat = ActionCategory.fromString(action['actionCategory']);
                              final title = action['title'] ?? action['medication'] ?? action['parameter'] ?? 'Order';

                              return Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: cat.color.withValues(alpha: 0.25),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(cat.icon, size: 16, color: cat.color),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            title.toString(),
                                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                                          ),
                                          Text(
                                            cat.displayName,
                                            style: TextStyle(fontSize: 11, color: theme.hintColor),
                                          ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      icon: const Icon(LucideIcons.trash2, size: 16, color: Colors.redAccent),
                                      tooltip: 'Remove from template',
                                      onPressed: () => _removeAction(i),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),

                        const SizedBox(height: 20),
                        const Divider(height: 1),
                        const SizedBox(height: 14),

                        // Sharing Settings
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Share with Hospital Colleagues', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                          subtitle: const Text(
                            'Allow other clinicians to view, use, and clone this order set.',
                            style: TextStyle(fontSize: 12, color: Colors.grey),
                          ),
                          value: _shared,
                          activeColor: const Color(0xFF0D9488),
                          onChanged: _isSystem ? null : (v) => setState(() => _shared = v),
                        ),

                        if (_canConfigureFacility)
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Hospital Standard Template (System)', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                            subtitle: const Text(
                              'Global facility standard available to all departments. Managed by facility administrators.',
                              style: TextStyle(fontSize: 12, color: Colors.grey),
                            ),
                            value: _isSystem,
                            activeColor: const Color(0xFF7C3AED),
                            onChanged: (v) => setState(() {
                              _isSystem = v;
                              if (v) _shared = false;
                            }),
                          ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 16),
                const Divider(height: 1),
                const SizedBox(height: 16),

                // Footer Actions
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
                      child: const Text('Cancel'),
                    ),
                    const SizedBox(width: 12),
                    ElevatedButton.icon(
                      icon: _isSaving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(LucideIcons.save, size: 16),
                      label: Text(isNew ? 'Create Template' : 'Save Changes'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0D9488),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      onPressed: _isSaving ? null : _save,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
