import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/smart_tools/smart_link_token.dart';
import '../../../../data/models/smart_tools/smart_phrase.dart';
import '../../../../data/services/auth_service.dart';
import '../../../../data/services/database_service.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../common/widgets/app_tab_bar.dart';
import '../../common/widgets/app_toast.dart';
import '../../patient/widgets/smart_tools/smart_phrase_library.dart';
import '../../../../app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';

/// Settings panel for managing, customizing, and sharing hospital & personal SmartPhrases.
///
/// Follows the same design system and aesthetic language as ClinicalPlanTemplatesPanel.
class SmartPhrasesPanel extends StatefulWidget {
  final DatabaseService? database;
  final SmartPhraseFilter initialFilter;

  const SmartPhrasesPanel({
    super.key,
    this.database,
    this.initialFilter = SmartPhraseFilter.hospital,
  });

  @override
  State<SmartPhrasesPanel> createState() => _SmartPhrasesPanelState();
}

class _SmartPhrasesPanelState extends State<SmartPhrasesPanel> {
  static const Color _accent = Color(0xFF7C3AED);

  late final DatabaseService? _db;
  late final Stream<List<SmartPhrase>> _phrasesStream;

  final TextEditingController _searchController = TextEditingController();
  late SmartPhraseFilter _filter = widget.initialFilter;
  String _searchQuery = '';
  final Set<String> _expandedPhraseIds = {};
  List<SmartPhrase> _latestPhrases = const [];

  static final RegExp _tokenRegex = RegExp(r'@[A-Z0-9_]+@');
  static final RegExp _picklistRegex = RegExp(r'\{([^{}]+)\}');

  String? get _currentUserId =>
      Get.isRegistered<AuthService>()
          ? Get.find<AuthService>().currentUser?.uid
          : null;

  bool get _canManageHospital =>
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().canAny([
        AppPermissions.configureFacility,
      ]);

  @override
  void initState() {
    super.initState();
    _db = widget.database ??
        (Get.isRegistered<DatabaseService>() ? Get.find<DatabaseService>() : null);
    _phrasesStream =
        LiveFeeds.stream('Smart phrases', () => _db?.getSmartPhrasesStream() ?? Stream.value(SmartPhraseCatalog.defaults));

    _searchController.addListener(() {
      setState(() => _searchQuery = _searchController.text.trim().toLowerCase());
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _openEditor({
    SmartPhrase? editing,
    SmartPhrase? template,
    required bool hospital,
    String? heading,
  }) async {
    final saved = await showDialog<SmartPhrase>(
      context: context,
      barrierDismissible: false,
      builder: (_) => SmartPhraseEditorDialog(
        phrase: editing,
        template: template,
        hospital: hospital,
        heading: heading,
        existing: _latestPhrases,
        currentUserId: _currentUserId,
        database: _db,
      ),
    );
    if (saved != null && mounted) {
      AppToast.success(
        editing != null ? 'Phrase Saved' : 'Phrase Created',
        'SmartPhrase ${saved.trigger} (${saved.title}) is ready to use.',
      );
    }
  }

  void _newPhrase() {
    final createHospital = _canManageHospital && _filter == SmartPhraseFilter.hospital;
    _openEditor(
      hospital: createHospital,
      heading: createHospital ? 'New Hospital Standard' : 'New SmartPhrase',
    );
  }

  void _copyToMine(SmartPhrase phrase) {
    _openEditor(
      template: SmartPhrase(
        id: '',
        code: phrase.code,
        title: phrase.title,
        content: phrase.content,
        category: phrase.category,
        description: phrase.description,
        department: phrase.department,
        isSystem: false,
        shared: false,
      ),
      hospital: false,
      heading: 'Copy to My Phrases',
    );
  }

  void _addToHospital(SmartPhrase phrase) {
    _openEditor(
      template: SmartPhrase(
        id: '',
        code: phrase.code,
        title: phrase.title,
        content: phrase.content,
        category: phrase.category,
        description: phrase.description,
        department: phrase.department,
        isSystem: true,
        shared: false,
      ),
      hospital: true,
      heading: 'Add to Hospital Standards',
    );
  }

  Future<void> _toggleShare(SmartPhrase phrase) async {
    if (_db == null) return;
    try {
      final updated = phrase.copyWith(shared: !phrase.shared);
      await _db!.updateSmartPhrase(updated);
      if (mounted) {
        AppToast.success(
          'Sharing Updated',
          updated.shared
              ? 'SmartPhrase "${phrase.trigger}" is now shared with hospital colleagues'
              : 'SmartPhrase "${phrase.trigger}" is now private to you',
        );
      }
    } catch (e) {
      if (mounted) AppToast.error('Update Failed', 'Failed to update sharing: $e');
    }
  }

  Future<void> _confirmDelete(SmartPhrase phrase) async {
    final hospital = phrase.isSystem;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(hospital ? 'Delete Hospital Standard?' : 'Delete SmartPhrase?'),
        content: Text(
          hospital
              ? 'Delete ${phrase.trigger} ("${phrase.title}") for every clinician? '
                'Clinical notes already written will keep their text.'
              : phrase.shared
                  ? 'Delete ${phrase.trigger} ("${phrase.title}")? Colleagues using it will lose access unless they copied it.'
                  : 'Are you sure you want to delete ${phrase.trigger} ("${phrase.title}")? This action cannot be undone.',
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
        await _db!.deleteSmartPhrase(phrase.id);
        if (mounted) {
          AppToast.success(
            'Phrase Deleted',
            'SmartPhrase "${phrase.trigger}" was removed',
          );
        }
      } catch (e) {
        if (mounted) AppToast.error('Delete Failed', 'Failed to delete phrase: $e');
      }
    }
  }

  List<SmartPhrase> _filterPhrases(List<SmartPhrase> list) {
    final me = _currentUserId;

    final filtered = list.where((p) {
      // 1. Scope filter
      switch (_filter) {
        case SmartPhraseFilter.all:
          break;
        case SmartPhraseFilter.mine:
          if (p.ownerFor(me) != SmartPhraseOwner.mine) return false;
          break;
        case SmartPhraseFilter.shared:
          if (p.isSystem || !p.shared) return false;
          break;
        case SmartPhraseFilter.hospital:
          if (!p.isSystem) return false;
          break;
      }

      // 2. Search query filter
      if (_searchQuery.isNotEmpty) {
        final codeMatch = p.code.toLowerCase().contains(_searchQuery);
        final triggerMatch = p.trigger.toLowerCase().contains(_searchQuery);
        final titleMatch = p.title.toLowerCase().contains(_searchQuery);
        final catMatch = p.category.toLowerCase().contains(_searchQuery);
        final deptMatch = p.department?.toLowerCase().contains(_searchQuery) ?? false;
        final descMatch = p.description?.toLowerCase().contains(_searchQuery) ?? false;
        final contentMatch = p.content.toLowerCase().contains(_searchQuery);
        final authorMatch = p.authorName?.toLowerCase().contains(_searchQuery) ?? false;

        if (!codeMatch &&
            !triggerMatch &&
            !titleMatch &&
            !catMatch &&
            !deptMatch &&
            !descMatch &&
            !contentMatch &&
            !authorMatch) {
          return false;
        }
      }

      return true;
    }).toList();

    // Mine first, then hospital standards, then colleague shared, then alphabetical
    filtered.sort((a, b) {
      final ownerA = a.ownerFor(me).index;
      final ownerB = b.ownerFor(me).index;
      if (ownerA != ownerB) return ownerA.compareTo(ownerB);
      return a.code.toLowerCase().compareTo(b.code.toLowerCase());
    });

    return filtered;
  }

  List<String> _extractTokens(String content) {
    return _tokenRegex.allMatches(content).map((m) => m.group(0)!).toSet().toList();
  }

  List<List<String>> _extractPicklists(String content) {
    return _picklistRegex.allMatches(content).map((m) {
      final inner = m.group(1) ?? '';
      return inner.split('|').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      key: const Key('smart-phrases-panel'),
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
                        const Icon(LucideIcons.sparkles, size: 22, color: _accent),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'SmartPhrases',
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
                      'Dot-phrases every clinician can type in clinical notes (.soap, .trauma, .burn) '
                      'with dynamic patient tokens and interactive picklists. Hospital standards are configured here; '
                      'clinicians keep personal shortcuts and share useful templates across departments.',
                      style: TextStyle(fontSize: 13, color: Colors.grey),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              ElevatedButton.icon(
                key: const Key('smart-phrase-new-btn'),
                icon: const Icon(LucideIcons.plus, size: 16),
                label: const Text('New SmartPhrase'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _accent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                ),
                onPressed: _newPhrase,
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Filters & Search Row
          Row(
            children: [
              Expanded(
                child: AppTabBar<SmartPhraseFilter>(
                  key: const Key('smart-phrase-filter'),
                  isScrollable: true,
                  items: const [
                    AppTabItem(
                      value: SmartPhraseFilter.all,
                      label: 'All Phrases',
                      icon: LucideIcons.layers,
                    ),
                    AppTabItem(
                      value: SmartPhraseFilter.mine,
                      label: 'My Phrases',
                      icon: LucideIcons.user,
                    ),
                    AppTabItem(
                      value: SmartPhraseFilter.shared,
                      label: 'Shared with Hospital',
                      icon: LucideIcons.share2,
                    ),
                    AppTabItem(
                      value: SmartPhraseFilter.hospital,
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
                  key: const Key('smart-phrase-search-input'),
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: 'Search dot-phrases...',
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
          StreamBuilder<List<SmartPhrase>>(
            stream: _phrasesStream,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(40),
                    child: CircularProgressIndicator(),
                  ),
                );
              }

              final allPhrases = snapshot.data ?? SmartPhraseCatalog.defaults;
              _latestPhrases = allPhrases;
              final filtered = _filterPhrases(allPhrases);

              if (filtered.isEmpty) {
                return Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(40),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                    ),
                  ),
                  child: Column(
                    children: [
                      Icon(
                        LucideIcons.sparkles,
                        size: 40,
                        color: Colors.grey.withValues(alpha: 0.5),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _searchQuery.isNotEmpty
                            ? 'No smartphrases match "$_searchQuery"'
                            : 'No phrases found in this view.',
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Click "New SmartPhrase" to create a reusable dot-phrase shortcut.',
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
                  final p = filtered[index];
                  final isExpanded = _expandedPhraseIds.contains(p.id);
                  final isOwner = _currentUserId != null && p.createdBy == _currentUserId;
                  final canEdit = (p.isSystem && _canManageHospital) || (!p.isSystem && isOwner);

                  return _buildSmartPhraseCard(
                    context,
                    theme: theme,
                    isDark: isDark,
                    phrase: p,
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

  Widget _buildSmartPhraseCard(
    BuildContext context, {
    required ThemeData theme,
    required bool isDark,
    required SmartPhrase phrase,
    required bool isExpanded,
    required bool canEdit,
    required bool isOwner,
  }) {
    final tokens = _extractTokens(phrase.content);
    final picklists = _extractPicklists(phrase.content);
    final owner = phrase.ownerFor(_currentUserId);

    // Overriding / Shadowed check
    final isPersonalOverriding = !phrase.isSystem &&
        owner == SmartPhraseOwner.mine &&
        _latestPhrases.any((other) => other.isSystem && other.code.toLowerCase() == phrase.code.toLowerCase());

    return Container(
      key: ValueKey('smart-phrases-panel-card-${phrase.id}'),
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
                // Sparkle Avatar Box
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: _accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(LucideIcons.sparkles, color: _accent, size: 20),
                ),
                const SizedBox(width: 14),

                // Title, Trigger, Badges, Meta
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          // Prominent Trigger Pill
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                            decoration: BoxDecoration(
                              color: _accent.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: _accent.withValues(alpha: 0.25)),
                            ),
                            child: Text(
                              phrase.trigger,
                              style: const TextStyle(
                                fontFamily: 'monospace',
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: _accent,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),

                          // Title Text
                          Flexible(
                            child: Text(
                              phrase.title,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),

                          // Hospital Standard / Shared / Personal Badge
                          if (phrase.isSystem)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: _accent.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(LucideIcons.shieldCheck, size: 11, color: _accent),
                                  SizedBox(width: 3),
                                  Text(
                                    'HOSPITAL STANDARD',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: _accent,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else if (phrase.shared)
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
                                    phrase.authorName != null
                                        ? 'Shared by ${phrase.authorName}'
                                        : 'Shared with Hospital',
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF0D9488),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else if (isOwner)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppTheme.action.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(LucideIcons.user, size: 11, color: AppTheme.action),
                                  SizedBox(width: 3),
                                  Text(
                                    'Personal',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.action,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                      if (phrase.description != null && phrase.description!.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          phrase.description!,
                          style: TextStyle(fontSize: 12.5, color: theme.hintColor),
                        ),
                      ],
                      const SizedBox(height: 8),

                      // Meta Chips Row: Category, Department, Tokens count, Picklists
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
                              phrase.category,
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
                            ),
                          ),

                          // Department tag if any
                          if (phrase.department != null && phrase.department!.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFF475569).withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                phrase.department!,
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500),
                              ),
                            ),

                          // Dynamic tokens chip
                          if (tokens.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppTheme.action.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                '${tokens.length} dynamic ${tokens.length == 1 ? "token" : "tokens"}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: AppTheme.action,
                                ),
                              ),
                            ),

                          // Picklists chip
                          if (picklists.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: const Color(0xFFD97706).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                '${picklists.length} ${picklists.length == 1 ? "picklist" : "picklists"}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFFD97706),
                                ),
                              ),
                            ),

                          // Personal overriding notice
                          if (isPersonalOverriding)
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.amber.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(LucideIcons.info, size: 10, color: Colors.amber),
                                  SizedBox(width: 3),
                                  Text(
                                    'Overrides hospital default',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.amber,
                                    ),
                                  ),
                                ],
                              ),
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
                    // Copy to My Phrases
                    IconButton(
                      icon: const Icon(LucideIcons.copy, size: 18),
                      tooltip: 'Copy to my phrases',
                      onPressed: () => _copyToMine(phrase),
                    ),

                    // Share Toggle (for personal phrase owners)
                    if (isOwner && !phrase.isSystem)
                      IconButton(
                        icon: Icon(
                          phrase.shared ? LucideIcons.share2 : LucideIcons.share,
                          size: 18,
                          color: phrase.shared ? const Color(0xFF0D9488) : null,
                        ),
                        tooltip: phrase.shared ? 'Stop sharing with hospital' : 'Share with hospital',
                        onPressed: () => _toggleShare(phrase),
                      ),

                    // Promote to Hospital Standard (for admins on personal/shared phrases)
                    if (!phrase.isSystem && _canManageHospital)
                      IconButton(
                        icon: const Icon(LucideIcons.shieldPlus, size: 18, color: _accent),
                        tooltip: 'Add to hospital standards',
                        onPressed: () => _addToHospital(phrase),
                      ),

                    // Edit
                    if (canEdit)
                      IconButton(
                        icon: const Icon(LucideIcons.pencil, size: 18),
                        tooltip: 'Edit phrase',
                        onPressed: () => _openEditor(
                          editing: phrase,
                          hospital: phrase.isSystem,
                          heading: phrase.isSystem ? 'Edit Hospital Standard' : 'Edit SmartPhrase',
                        ),
                      ),

                    // Delete
                    if (canEdit)
                      IconButton(
                        icon: const Icon(LucideIcons.trash2, size: 18, color: Colors.redAccent),
                        tooltip: 'Delete phrase',
                        onPressed: () => _confirmDelete(phrase),
                      ),

                    // Expand / Collapse Content
                    IconButton(
                      icon: Icon(
                        isExpanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                        size: 18,
                      ),
                      tooltip: isExpanded ? 'Hide template content' : 'View template content',
                      onPressed: () {
                        setState(() {
                          if (isExpanded) {
                            _expandedPhraseIds.remove(phrase.id);
                          } else {
                            _expandedPhraseIds.add(phrase.id);
                          }
                        });
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),

          // Expanded Content Preview
          if (isExpanded) ...[
            const Divider(height: 1),
            Container(
              padding: const EdgeInsets.all(16),
              color: isDark ? Colors.black.withValues(alpha: 0.25) : Colors.white.withValues(alpha: 0.6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(LucideIcons.fileText, size: 14, color: _accent),
                      const SizedBox(width: 6),
                      Text(
                        'Phrase Template Preview',
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: _accent,
                        ),
                      ),
                      const Spacer(),
                      OutlinedButton.icon(
                        icon: const Icon(LucideIcons.copy, size: 13),
                        label: const Text('Copy Template Text', style: TextStyle(fontSize: 11)),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: phrase.content));
                          AppToast.success('Copied', 'Phrase template copied to clipboard');
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Content Text Box
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF0B132B) : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isDark ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0),
                      ),
                    ),
                    child: SelectableText(
                      phrase.content,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12.5,
                        height: 1.45,
                      ),
                    ),
                  ),

                  // Dynamic tokens breakdown if any
                  if (tokens.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Detected Dynamic Tokens:',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: theme.hintColor,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: tokens.map((tokenStr) {
                        final tokenDef = SmartLinkCatalog.all.firstWhereOrNull(
                          (t) => t.token == tokenStr,
                        );
                        final label = tokenDef != null ? '$tokenStr (${tokenDef.title})' : tokenStr;
                        return Tooltip(
                          message: tokenDef?.description ?? 'Dynamic EHR patient token',
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: AppTheme.action.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: AppTheme.action.withValues(alpha: 0.25),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(LucideIcons.link, size: 10, color: AppTheme.action),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    label,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontFamily: 'monospace',
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.action,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],

                  // Picklists breakdown if any
                  if (picklists.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Detected Picklist Placeholders:',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: theme.hintColor,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: picklists.map((options) {
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFFD97706).withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: const Color(0xFFD97706).withValues(alpha: 0.25),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(LucideIcons.listFilter, size: 10, color: Color(0xFFD97706)),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  '{${options.join(" | ")}}',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontFamily: 'monospace',
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFFD97706),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
