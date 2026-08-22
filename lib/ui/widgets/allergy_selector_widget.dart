import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class PrebuiltAllergyCategory {
  final String categoryName;
  final IconData icon;
  final Color color;
  final List<String> allergies;

  const PrebuiltAllergyCategory({
    required this.categoryName,
    required this.icon,
    required this.color,
    required this.allergies,
  });
}

const List<PrebuiltAllergyCategory> kPrebuiltAllergiesCategories = [
  PrebuiltAllergyCategory(
    categoryName: 'No Known Allergies',
    icon: LucideIcons.shieldCheck,
    color: Color(0xFF10B981),
    allergies: [
      'NKDA (No Known Drug Allergies)',
      'No Known Food Allergies',
      'No Known Environmental Allergies',
    ],
  ),
  PrebuiltAllergyCategory(
    categoryName: 'Antibiotics & Antimicrobials',
    icon: LucideIcons.pill,
    color: Color(0xFF8B5CF6),
    allergies: [
      'Penicillin',
      'Amoxicillin',
      'Ampicillin',
      'Sulfa / Sulfonamides',
      'Cephalosporins',
      'Fluoroquinolones (Ciprofloxacin)',
      'Tetracyclines (Doxycycline)',
      'Vancomycin',
      'Erythromycin / Macrolides',
    ],
  ),
  PrebuiltAllergyCategory(
    categoryName: 'Analgesics & Anti-inflammatories',
    icon: LucideIcons.activity,
    color: Color(0xFFEF4444),
    allergies: [
      'NSAIDs',
      'Aspirin',
      'Codeine',
      'Morphine / Opioids',
      'Fentanyl',
      'Tramadol',
      'Acetaminophen / Paracetamol',
    ],
  ),
  PrebuiltAllergyCategory(
    categoryName: 'Anesthetics & Contrast Media',
    icon: LucideIcons.syringe,
    color: Color(0xFF0284C7),
    allergies: [
      'IV Contrast Media',
      'Local Anesthetics (Lidocaine)',
      'General Anesthetics',
      'Neuromuscular Blockers',
    ],
  ),
  PrebuiltAllergyCategory(
    categoryName: 'Medical Materials & Chemicals',
    icon: LucideIcons.shield,
    color: Color(0xFFF59E0B),
    allergies: [
      'Latex',
      'Adhesive Tape / Acrylics',
      'Iodine / Betadine',
      'Chlorhexidine',
      'Nickel',
    ],
  ),
  PrebuiltAllergyCategory(
    categoryName: 'Foods',
    icon: LucideIcons.utensils,
    color: Color(0xFFEC4899),
    allergies: [
      'Peanuts',
      'Tree Nuts',
      'Shellfish',
      'Fish',
      'Eggs',
      'Milk / Dairy',
      'Soy',
      'Wheat / Gluten',
      'Sesame',
    ],
  ),
  PrebuiltAllergyCategory(
    categoryName: 'Environmental & Others',
    icon: LucideIcons.treePine,
    color: Color(0xFF0D9488),
    allergies: [
      'Pollen',
      'Dust Mites',
      'Bee / Wasp Stings',
      'Egg-based Vaccines',
      'Tetanus Toxoid',
    ],
  ),
];

const List<String> kQuickAllergyChips = [
  'NKDA (No Known Drug Allergies)',
  'Penicillin',
  'Amoxicillin',
  'Sulfa / Sulfonamides',
  'NSAIDs',
  'Morphine / Opioids',
  'Latex',
  'IV Contrast Media',
  'Shellfish',
  'Peanuts',
];

List<String> parseAllergiesList(String text) {
  if (text.trim().isEmpty) return [];
  final rawItems = text
      .split(',')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty);

  final List<String> uniqueItems = [];
  final Set<String> lowerSeen = {};

  for (final item in rawItems) {
    final lower = item.toLowerCase();
    if (!lowerSeen.contains(lower)) {
      lowerSeen.add(lower);
      uniqueItems.add(item);
    }
  }
  return uniqueItems;
}

void toggleAllergyInController(TextEditingController controller, String allergy) {
  final current = parseAllergiesList(controller.text);

  if (allergy.startsWith('NKDA') || allergy.contains('No Known')) {
    controller.text = allergy;
    return;
  }

  // Remove NKDA entries when a specific allergy is added
  current.removeWhere((a) => a.startsWith('NKDA') || a.contains('No Known'));

  // Check if already in list (case-insensitive match)
  final existingIndex = current.indexWhere((a) => a.toLowerCase() == allergy.toLowerCase());
  if (existingIndex >= 0) {
    current.removeAt(existingIndex);
  } else {
    current.add(allergy);
  }

  // Deduplicate and format cleanly
  final List<String> deduplicated = [];
  final Set<String> lowerSeen = {};
  for (final item in current) {
    final lower = item.toLowerCase();
    if (!lowerSeen.contains(lower)) {
      lowerSeen.add(lower);
      deduplicated.add(item);
    }
  }

  controller.text = deduplicated.join(', ');
}

class AllergySelectorWidget extends StatefulWidget {
  final TextEditingController controller;
  final bool isDark;
  final String labelText;
  final String hintText;

  const AllergySelectorWidget({
    super.key,
    required this.controller,
    required this.isDark,
    this.labelText = 'Allergies',
    this.hintText = 'e.g. Penicillin, Latex, NKDA',
  });

  @override
  State<AllergySelectorWidget> createState() => _AllergySelectorWidgetState();
}

class _AllergySelectorWidgetState extends State<AllergySelectorWidget> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    super.dispose();
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  bool _isAllergySelected(String allergy) {
    final currentList = parseAllergiesList(widget.controller.text);
    return currentList.any((a) => a.toLowerCase() == allergy.toLowerCase());
  }

  void _openFullAllergyBrowser(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => _PrebuiltAllergiesBrowserModal(
        controller: widget.controller,
        isDark: widget.isDark,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentAllergies = parseAllergiesList(widget.controller.text);
    final hasNKDA = currentAllergies.any((a) => a.startsWith('NKDA') || a.contains('No Known'));
    final hasKnownAllergies = currentAllergies.isNotEmpty && !hasNKDA;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // TEXT FIELD FOR ALLERGIES
        TextFormField(
          controller: widget.controller,
          decoration: InputDecoration(
            labelText: widget.labelText,
            hintText: widget.hintText,
            prefixIcon: Icon(
              hasKnownAllergies
                  ? LucideIcons.shieldAlert
                  : (hasNKDA ? LucideIcons.shieldCheck : LucideIcons.shield),
              size: 18,
              color: hasKnownAllergies
                  ? const Color(0xFFEF4444)
                  : (hasNKDA ? const Color(0xFF10B981) : Colors.grey),
            ),
            suffixIcon: IconButton(
              icon: const Icon(LucideIcons.listPlus, size: 18),
              tooltip: 'Browse Prebuilt Allergies Catalog',
              onPressed: () => _openFullAllergyBrowser(context),
            ),
            filled: true,
            fillColor: widget.isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(
                color: widget.isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
              ),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(
                color: hasKnownAllergies
                    ? const Color(0xFFEF4444).withValues(alpha: 0.5)
                    : (widget.isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(
                color: hasKnownAllergies ? const Color(0xFFEF4444) : const Color(0xFF6366F1),
                width: 2,
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),

        // QUICK PREBUILT CHIPS ROW
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              Text(
                'Quick Select: ',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: widget.isDark ? Colors.grey[400] : const Color(0xFF64748B),
                ),
              ),
              const SizedBox(width: 4),
              ...kQuickAllergyChips.map((chipLabel) {
                final isSelected = _isAllergySelected(chipLabel);
                final isNKDA = chipLabel.startsWith('NKDA');

                Color activeBg = isNKDA ? const Color(0xFF10B981) : const Color(0xFF6366F1);
                Color activeBorder = isNKDA ? const Color(0xFF059669) : const Color(0xFF4F46E5);

                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: FilterChip(
                    label: Text(
                      isNKDA ? 'NKDA' : chipLabel,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                        color: isSelected
                            ? Colors.white
                            : (widget.isDark ? Colors.grey[300] : const Color(0xFF334155)),
                      ),
                    ),
                    selected: isSelected,
                    selectedColor: activeBg,
                    backgroundColor: widget.isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                    side: BorderSide(
                      color: isSelected
                          ? activeBorder
                          : (widget.isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
                    ),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) {
                      toggleAllergyInController(widget.controller, chipLabel);
                    },
                  ),
                );
              }),
              const SizedBox(width: 4),

              // BROWSE ALL BUTTON
              ActionChip(
                avatar: const Icon(LucideIcons.grid, size: 12, color: Color(0xFF0D9488)),
                label: const Text(
                  'Browse All',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0D9488),
                  ),
                ),
                backgroundColor: const Color(0xFF0D9488).withValues(alpha: 0.12),
                side: const BorderSide(color: Color(0xFF0D9488)),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                visualDensity: VisualDensity.compact,
                onPressed: () => _openFullAllergyBrowser(context),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PrebuiltAllergiesBrowserModal extends StatefulWidget {
  final TextEditingController controller;
  final bool isDark;

  const _PrebuiltAllergiesBrowserModal({
    required this.controller,
    required this.isDark,
  });

  @override
  State<_PrebuiltAllergiesBrowserModal> createState() => _PrebuiltAllergiesBrowserModalState();
}

class _PrebuiltAllergiesBrowserModalState extends State<_PrebuiltAllergiesBrowserModal> {
  final _searchCtrl = TextEditingController();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(_onSearchChanged);
    widget.controller.addListener(_onControllerChanged);
  }

  @override
  void dispose() {
    _searchCtrl.removeListener(_onSearchChanged);
    widget.controller.removeListener(_onControllerChanged);
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    setState(() {
      _searchQuery = _searchCtrl.text.trim().toLowerCase();
    });
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }

  bool _isAllergySelected(String allergy) {
    final currentList = parseAllergiesList(widget.controller.text);
    return currentList.any((a) => a.toLowerCase() == allergy.toLowerCase());
  }

  @override
  Widget build(BuildContext context) {
    final isDark = widget.isDark;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        width: 580,
        height: 600,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // HEADER ROW
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF6366F1).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(LucideIcons.shieldAlert, color: Color(0xFF6366F1), size: 20),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Prebuilt Clinical Allergies Catalog',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      Text(
                        'Tap items to toggle patient allergy records',
                        style: TextStyle(fontSize: 12, color: Colors.grey),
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
            const SizedBox(height: 14),

            // SEARCH BAR
            TextField(
              controller: _searchCtrl,
              decoration: InputDecoration(
                hintText: 'Search prebuilt allergies (e.g. Penicillin, Latex, Peanuts)...',
                prefixIcon: const Icon(LucideIcons.search, size: 18),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(LucideIcons.x, size: 16),
                        onPressed: () => _searchCtrl.clear(),
                      )
                    : null,
                filled: true,
                fillColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(
                    color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),

            // CATEGORIZED ALLERGIES LIST
            Expanded(
              child: ListView.builder(
                itemCount: kPrebuiltAllergiesCategories.length,
                itemBuilder: (context, catIdx) {
                  final category = kPrebuiltAllergiesCategories[catIdx];
                  final filteredAllergies = category.allergies.where((a) {
                    if (_searchQuery.isEmpty) return true;
                    return a.toLowerCase().contains(_searchQuery);
                  }).toList();

                  if (filteredAllergies.isEmpty) return const SizedBox.shrink();

                  return Container(
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.all(14),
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
                        Row(
                          children: [
                            Icon(category.icon, size: 16, color: category.color),
                            const SizedBox(width: 8),
                            Text(
                              category.categoryName,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: category.color,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: filteredAllergies.map((allergyText) {
                            final isSelected = _isAllergySelected(allergyText);
                            final isNKDA = allergyText.startsWith('NKDA') || allergyText.contains('No Known');

                            return FilterChip(
                              avatar: isSelected
                                  ? const Icon(LucideIcons.check, size: 14, color: Colors.white)
                                  : null,
                              label: Text(
                                allergyText,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                                  color: isSelected
                                      ? Colors.white
                                      : (isDark ? Colors.grey[200] : const Color(0xFF334155)),
                                ),
                              ),
                              selected: isSelected,
                              selectedColor: isNKDA ? const Color(0xFF10B981) : category.color,
                              backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
                              side: BorderSide(
                                color: isSelected
                                    ? category.color
                                    : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
                              ),
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              onSelected: (_) {
                                toggleAllergyInController(widget.controller, allergyText);
                                setState(() {});
                              },
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),

            // FOOTER DONE BUTTON
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Selected: ${widget.controller.text.isEmpty ? "None" : widget.controller.text}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontStyle: FontStyle.italic,
                      color: isDark ? Colors.grey[400] : Colors.grey[600],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF6366F1),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  icon: const Icon(LucideIcons.check, size: 16),
                  label: const Text('Done'),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
