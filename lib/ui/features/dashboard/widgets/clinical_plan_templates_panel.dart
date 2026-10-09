import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_plan_model.dart';
import '../../../../data/models/clinical_plan_template.dart';
import '../../../../data/services/auth_service.dart';
import '../../../../data/services/database_service.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../common/widgets/app_tab_bar.dart';
import '../../common/widgets/app_toast.dart';
import 'template_editor_dialog.dart';
import '../../../../app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';

/// Settings panel for managing, customizing, and sharing Clinical Plan Templates & Order Sets.
class ClinicalPlanTemplatesPanel extends StatefulWidget {
  final DatabaseService? database;

  const ClinicalPlanTemplatesPanel({super.key, this.database});

  @override
  State<ClinicalPlanTemplatesPanel> createState() => _ClinicalPlanTemplatesPanelState();
}

class _ClinicalPlanTemplatesPanelState extends State<ClinicalPlanTemplatesPanel> {
  static const Color _accent = Color(0xFF0D9488);

  late final DatabaseService? _db;
  late final Stream<List<ClinicalPlanTemplate>> _templatesStream;

  final TextEditingController _searchController = TextEditingController();
  ClinicalPlanTemplateFilter _filter = ClinicalPlanTemplateFilter.all;
  String _searchQuery = '';
  final Set<String> _expandedTemplateIds = {};

  String? get _currentUserId =>
      Get.isRegistered<AuthService>()
          ? Get.find<AuthService>().currentUser?.uid
          : null;

  bool get _canConfigureFacility =>
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().can(AppPermissions.configureFacility);

  @override
  void initState() {
    super.initState();
    _db = widget.database ??
        (Get.isRegistered<DatabaseService>() ? Get.find<DatabaseService>() : null);
    _templatesStream = LiveFeeds.stream('Clinical plan templates', () => _db?.getClinicalPlanTemplatesStream() ?? const Stream.empty());
    _searchController.addListener(() {
      setState(() => _searchQuery = _searchController.text.trim().toLowerCase());
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openEditor([ClinicalPlanTemplate? template, bool isClone = false]) async {
    await TemplateEditorDialog.show(
      context,
      template: template,
      isClone: isClone,
    );
  }

  Future<void> _toggleShare(ClinicalPlanTemplate template) async {
    if (_db == null) return;
    try {
      final updated = template.copyWith(shared: !template.shared);
      await _db!.updateClinicalPlanTemplate(updated);
      if (mounted) {
        AppToast.success(
          'Sharing Updated',
          updated.shared
              ? 'Template "${template.title}" is now shared with colleagues'
              : 'Template "${template.title}" is now private',
        );
      }
    } catch (e) {
      if (mounted) AppToast.error('Update Failed', 'Failed to update sharing: $e');
    }
  }

  Future<void> _confirmDelete(ClinicalPlanTemplate template) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Plan Template?'),
        content: Text(
          'Are you sure you want to delete "${template.title}"? '
          'This will not affect active clinical plans already created from it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true && _db != null) {
      try {
        await _db!.deleteClinicalPlanTemplate(template.id);
        if (mounted) AppToast.success('Template Deleted', 'Template "${template.title}" was deleted');
      } catch (e) {
        if (mounted) AppToast.error('Delete Failed', 'Failed to delete template: $e');
      }
    }
  }

  List<ClinicalPlanTemplate> _filterTemplates(List<ClinicalPlanTemplate> list) {
    final me = _currentUserId;

    return list.where((t) {
      // 1. Scope filter
      switch (_filter) {
        case ClinicalPlanTemplateFilter.all:
          break;
        case ClinicalPlanTemplateFilter.mine:
          if (t.isSystem || (me != null && t.createdBy != me)) return false;
          break;
        case ClinicalPlanTemplateFilter.shared:
          if (!t.shared || t.isSystem) return false;
          break;
        case ClinicalPlanTemplateFilter.hospital:
          if (!t.isSystem) return false;
          break;
      }

      // 2. Search query filter
      if (_searchQuery.isNotEmpty) {
        final titleMatch = t.title.toLowerCase().contains(_searchQuery);
        final descMatch = t.description?.toLowerCase().contains(_searchQuery) ?? false;
        final catMatch = t.category.toLowerCase().contains(_searchQuery);
        final diagMatch = t.matchingDiagnoses.any((d) => d.toLowerCase().contains(_searchQuery));
        if (!titleMatch && !descMatch && !catMatch && !diagMatch) return false;
      }

      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      key: const Key('clinical-plan-templates-panel'),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(LucideIcons.clipboardList, size: 22, color: _accent),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Clinical Plan Templates & Order Sets',
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Standardize rapid admissions, resuscitation bundles, and clinical pathways. '
                      'Clinicians can create, modify, clone, and share custom order sets across the hospital.',
                      style: TextStyle(fontSize: 13, color: Colors.grey),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              ElevatedButton.icon(
                key: const Key('new-order-set-template-btn'),
                icon: const Icon(LucideIcons.plus, size: 16),
                label: const Text('New Order Set'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _accent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: () => _openEditor(),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Filters & Search Row
          Row(
            children: [
              Expanded(
                child: AppTabBar<ClinicalPlanTemplateFilter>(
                  isScrollable: true,
                  items: const [
                    AppTabItem(
                      value: ClinicalPlanTemplateFilter.all,
                      label: 'All Templates',
                      icon: LucideIcons.layers,
                    ),
                    AppTabItem(
                      value: ClinicalPlanTemplateFilter.mine,
                      label: 'My Templates',
                      icon: LucideIcons.user,
                    ),
                    AppTabItem(
                      value: ClinicalPlanTemplateFilter.shared,
                      label: 'Shared with Hospital',
                      icon: LucideIcons.share2,
                    ),
                    AppTabItem(
                      value: ClinicalPlanTemplateFilter.hospital,
                      label: 'Hospital Standards',
                      icon: LucideIcons.shieldCheck,
                    ),
                  ],
                  selectedValue: _filter,
                  onSelected: (v) => setState(() => _filter = v),
                ),
              ),
              const SizedBox(width: 16),
              SizedBox(
                width: 260,
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: 'Search order sets...',
                    prefixIcon: const Icon(LucideIcons.search, size: 16),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(LucideIcons.x, size: 14),
                            onPressed: () => _searchController.clear(),
                          )
                        : null,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Stream Content
          StreamBuilder<List<ClinicalPlanTemplate>>(
            stream: _templatesStream,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(40),
                    child: CircularProgressIndicator(),
                  ),
                );
              }

              final allTemplates = snapshot.data ?? [];
              final filtered = _filterTemplates(allTemplates);

              if (filtered.isEmpty) {
                return Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(40),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    children: [
                      Icon(LucideIcons.clipboardList, size: 40, color: Colors.grey.withValues(alpha: 0.5)),
                      const SizedBox(height: 12),
                      Text(
                        _searchQuery.isNotEmpty
                            ? 'No templates match "$_searchQuery"'
                            : 'No templates found in this view.',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Click "New Order Set" to create a reusable clinical plan template.',
                        style: TextStyle(fontSize: 12, color: theme.hintColor),
                      ),
                    ],
                  ),
                );
              }

              return ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: filtered.length,
                separatorBuilder: (_, __) => const SizedBox(height: 12),
                itemBuilder: (context, index) {
                  final t = filtered[index];
                  final isExpanded = _expandedTemplateIds.contains(t.id);
                  final isOwner = _currentUserId != null && t.createdBy == _currentUserId;
                  final canEdit = (t.isSystem && _canConfigureFacility) || (!t.isSystem && isOwner);

                  return _buildTemplateCard(
                    context,
                    theme: theme,
                    isDark: isDark,
                    template: t,
                    isExpanded: isExpanded,
                    canEdit: canEdit,
                    isOwner: isOwner,
                  );
                },
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildTemplateCard(
    BuildContext context, {
    required ThemeData theme,
    required bool isDark,
    required ClinicalPlanTemplate template,
    required bool isExpanded,
    required bool canEdit,
    required bool isOwner,
  }) {
    final planType = template.planType;
    final orderCount = template.actions.length;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header / Summary Row
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Plan Type Icon Avatar
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: planType.color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(planType.icon, color: planType.color, size: 20),
                ),
                const SizedBox(width: 14),

                // Title, Tags, Description
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              template.title,
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                            ),
                          ),
                          const SizedBox(width: 8),

                          // Plan Type Pill
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: planType.color.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              planType.displayName,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: planType.color,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),

                          // System / Shared / Private Badge
                          if (template.isSystem)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFF7C3AED).withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(LucideIcons.shieldCheck, size: 11, color: Color(0xFF7C3AED)),
                                  SizedBox(width: 3),
                                  Text(
                                    'HOSPITAL STANDARD',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF7C3AED),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else if (template.shared)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(LucideIcons.share2, size: 11, color: Color(0xFF0D9488)),
                                  const SizedBox(width: 3),
                                  Text(
                                    template.authorName != null ? 'Shared by ${template.authorName}' : 'Shared',
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF0D9488),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                      if (template.description != null && template.description!.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          template.description!,
                          style: TextStyle(fontSize: 12.5, color: theme.hintColor),
                        ),
                      ],
                      const SizedBox(height: 8),

                      // Meta Chips Row: Category, Diagnoses, Orders Count
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          // Category tag
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              template.category,
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
                            ),
                          ),

                          // Order count chip
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppTheme.action.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              '$orderCount ${orderCount == 1 ? "order" : "orders"}',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: AppTheme.action,
                              ),
                            ),
                          ),

                          // Matching Diagnoses
                          for (final d in template.matchingDiagnoses.take(3))
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFFD97706).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                d,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFFD97706),
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          if (template.matchingDiagnoses.length > 3)
                            Text(
                              '+${template.matchingDiagnoses.length - 3} more',
                              style: TextStyle(fontSize: 11, color: theme.hintColor),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),

                // Card Action Buttons
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Clone / Fork
                    IconButton(
                      icon: const Icon(LucideIcons.copy, size: 17),
                      tooltip: 'Clone to My Templates',
                      onPressed: () => _openEditor(template, true),
                    ),

                    // Share Toggle (if owner and not system)
                    if (isOwner && !template.isSystem)
                      IconButton(
                        icon: Icon(
                          template.shared ? LucideIcons.share2 : LucideIcons.lock,
                          size: 17,
                          color: template.shared ? const Color(0xFF0D9488) : null,
                        ),
                        tooltip: template.shared ? 'Unshare template' : 'Share with hospital',
                        onPressed: () => _toggleShare(template),
                      ),

                    // Edit
                    if (canEdit)
                      IconButton(
                        icon: const Icon(LucideIcons.pencil, size: 17),
                        tooltip: 'Edit template',
                        onPressed: () => _openEditor(template),
                      ),

                    // Delete
                    if (canEdit)
                      IconButton(
                        icon: const Icon(LucideIcons.trash2, size: 17, color: Colors.redAccent),
                        tooltip: 'Delete template',
                        onPressed: () => _confirmDelete(template),
                      ),

                    // Expand / Collapse
                    IconButton(
                      icon: Icon(
                        isExpanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                        size: 18,
                      ),
                      tooltip: isExpanded ? 'Hide orders' : 'View orders',
                      onPressed: () {
                        setState(() {
                          if (isExpanded) {
                            _expandedTemplateIds.remove(template.id);
                          } else {
                            _expandedTemplateIds.add(template.id);
                          }
                        });
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Expanded Orders Detail View
          if (isExpanded) ...[
            const Divider(height: 1),
            Container(
              padding: const EdgeInsets.all(16),
              color: isDark ? const Color(0xFF020617) : const Color(0xFFFFFFFF),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Template Orders Preview',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  const SizedBox(height: 10),
                  if (template.actions.isEmpty)
                    const Text('No orders defined in this template.', style: TextStyle(fontSize: 12, color: Colors.grey))
                  else
                    ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: template.actions.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                      itemBuilder: (context, i) {
                        final action = template.actions[i];
                        final cat = ActionCategory.fromString(action['actionCategory']);
                        final title = action['title'] ?? action['medication'] ?? action['parameter'] ?? 'Order';

                        return Row(
                          children: [
                            Icon(cat.icon, size: 14, color: cat.color),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                              decoration: BoxDecoration(
                                color: cat.color.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                cat.displayName,
                                style: TextStyle(fontSize: 10, color: cat.color, fontWeight: FontWeight.w600),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                title.toString(),
                                style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
                              ),
                            ),
                            if (action['priority'] != null)
                              Text(
                                action['priority'].toString().toUpperCase(),
                                style: TextStyle(fontSize: 10, color: theme.hintColor, fontWeight: FontWeight.w600),
                              ),
                          ],
                        );
                      },
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
