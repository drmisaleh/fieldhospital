part of '../clinical_plan_form.dart';

/// The surgery section's pickers: the day and session, and the surgeons.
extension _SurgeryPickers on _ClinicalPlanFormState {
  Future<void> _showSurgeryDateDistributionSheet(BuildContext context) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surgeryCtrl = Get.isRegistered<SurgeryController>()
        ? Get.find<SurgeryController>()
        : null;

    // The sheet opens on the chosen day, or today's list, but chooses only
    // what the clinician picks in it.
    final today = DateTime.now();
    DateTime tempDate = _surgeryScheduledDate ?? DateTime(today.year, today.month, today.day);
    TimeOfDay? tempTime = _surgeryTime;

    final selectedDateResult = await showModalBottomSheet<(DateTime, TimeOfDay?)>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (modalContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final allSurgeries = surgeryCtrl?.surgeries.toList() ?? [];

            final baseDay = DateTime.now();
            final days = List.generate(30, (i) {
              return DateTime(baseDay.year, baseDay.month, baseDay.day + i);
            });

            final dayCases = allSurgeries.where((s) {
              final sDate = s.preferredDate ?? s.scheduledDateTime;
              return sDate.year == tempDate.year &&
                  sDate.month == tempDate.month &&
                  sDate.day == tempDate.day;
            }).toList();

            return Container(
              height: MediaQuery.of(context).size.height * 0.85,
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0F172A) : Colors.white,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.2),
                    blurRadius: 20,
                    offset: const Offset(0, -4),
                  ),
                ],
              ),
              child: Column(
                children: [
                  // Top Drag Handle & Header
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                    child: Column(
                      children: [
                        Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: isDark ? Colors.grey[700] : Colors.grey[300],
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: const Color(
                                  0xFF7C3AED,
                                ).withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(
                                LucideIcons.calendarDays,
                                color: Color(0xFF7C3AED),
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Surgical Schedule & Workload Distribution',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  Text(
                                    'Review existing scheduled cases to balance daily theater utilization',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: isDark
                                          ? Colors.grey[400]
                                          : Colors.grey[600],
                                    ),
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
                      ],
                    ),
                  ),
                  const Divider(height: 1),

                  // Quick Shortcut Date Buttons & Horizontal Day Strip
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    color: isDark
                        ? const Color(0xFF1E293B)
                        : const Color(0xFFF8FAFC),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Quick Date Offset Buttons
                        Padding(
                          padding: const EdgeInsets.only(
                            left: 16,
                            right: 16,
                            bottom: 10,
                          ),
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: Row(
                              children: [
                                const Text(
                                  'Quick Select:',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                ...[
                                  {'label': 'Today', 'days': 0},
                                  {'label': '+24h', 'days': 1},
                                  {'label': '+48h', 'days': 2},
                                  {'label': '+3 Days', 'days': 3},
                                  {'label': '+4 Days', 'days': 4},
                                  {'label': '+5 Days', 'days': 5},
                                ].map((preset) {
                                  final offset = preset['days'] as int;
                                  final target = DateTime(
                                    baseDay.year,
                                    baseDay.month,
                                    baseDay.day + offset,
                                  );
                                  final isMatch =
                                      target.year == tempDate.year &&
                                      target.month == tempDate.month &&
                                      target.day == tempDate.day;

                                  return Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: ActionChip(
                                      avatar: isMatch
                                          ? const Icon(
                                              LucideIcons.check,
                                              size: 12,
                                              color: Color(0xFF7C3AED),
                                            )
                                          : null,
                                      label: Text(
                                        preset['label'] as String,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: isMatch
                                              ? FontWeight.bold
                                              : FontWeight.normal,
                                          color: isMatch
                                              ? const Color(0xFF7C3AED)
                                              : (isDark
                                                    ? Colors.grey[300]
                                                    : Colors.black87),
                                        ),
                                      ),
                                      backgroundColor: isMatch
                                          ? const Color(
                                              0xFF7C3AED,
                                            ).withValues(alpha: 0.15)
                                          : (isDark
                                                ? const Color(0xFF0F172A)
                                                : Colors.white),
                                      side: BorderSide(
                                        color: isMatch
                                            ? const Color(0xFF7C3AED)
                                            : (isDark
                                                  ? const Color(0xFF334155)
                                                  : Colors.grey.shade300),
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 0,
                                      ),
                                      materialTapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                      onPressed: () {
                                        setSheetState(() {
                                          tempDate = DateTime(
                                            target.year,
                                            target.month,
                                            target.day,
                                          );
                                        });
                                      },
                                    ),
                                  );
                                }),
                              ],
                            ),
                          ),
                        ),

                        // Horizontal Day Selector Strip with Workload Badges
                        SizedBox(
                          height: 98,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            itemCount: days.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 8),
                            itemBuilder: (context, idx) {
                              final day = days[idx];
                              final isSelected =
                                  day.year == tempDate.year &&
                                  day.month == tempDate.month &&
                                  day.day == tempDate.day;
                              final isToday =
                                  day.year == baseDay.year &&
                                  day.month == baseDay.month &&
                                  day.day == baseDay.day;

                              // Count surgeries on this day
                              final count = allSurgeries.where((s) {
                                final sDate =
                                    s.preferredDate ?? s.scheduledDateTime;
                                return sDate.year == day.year &&
                                    sDate.month == day.month &&
                                    sDate.day == day.day;
                              }).length;

                              final Color loadColor;
                              final String loadLabel;
                              if (count == 0) {
                                loadColor = const Color(0xFF10B981);
                                loadLabel = 'Free';
                              } else if (count <= 2) {
                                loadColor = const Color(0xFF0EA5E9);
                                loadLabel = '$count cases';
                              } else if (count <= 4) {
                                loadColor = const Color(0xFFF59E0B);
                                loadLabel = '$count cases';
                              } else {
                                loadColor = const Color(0xFFEF4444);
                                loadLabel = '$count cases';
                              }

                              return InkWell(
                                onTap: () {
                                  setSheetState(() {
                                    tempDate = DateTime(
                                      day.year,
                                      day.month,
                                      day.day,
                                    );
                                  });
                                },
                                borderRadius: BorderRadius.circular(14),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  width: 74,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                    horizontal: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? const Color(
                                            0xFF7C3AED,
                                          ).withValues(alpha: 0.15)
                                        : (isDark
                                              ? const Color(0xFF0F172A)
                                              : Colors.white),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: isSelected
                                          ? const Color(0xFF7C3AED)
                                          : (isToday
                                                ? const Color(
                                                    0xFF7C3AED,
                                                  ).withValues(alpha: 0.5)
                                                : (isDark
                                                      ? const Color(0xFF334155)
                                                      : const Color(
                                                          0xFFE2E8F0,
                                                        ))),
                                      width: isSelected ? 2 : 1,
                                    ),
                                    boxShadow: isSelected
                                        ? [
                                            BoxShadow(
                                              color: const Color(
                                                0xFF7C3AED,
                                              ).withValues(alpha: 0.25),
                                              blurRadius: 8,
                                              offset: const Offset(0, 2),
                                            ),
                                          ]
                                        : null,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        DateFormat(
                                          'EEE',
                                        ).format(day).toUpperCase(),
                                        style: TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                          color: isSelected
                                              ? const Color(0xFF7C3AED)
                                              : (isDark
                                                    ? Colors.grey[400]
                                                    : Colors.grey[600]),
                                        ),
                                      ),
                                      const SizedBox(height: 1),
                                      Text(
                                        '${day.day}',
                                        style: TextStyle(
                                          fontSize: 17,
                                          fontWeight: FontWeight.bold,
                                          color: isSelected
                                              ? const Color(0xFF7C3AED)
                                              : (isDark
                                                    ? Colors.white
                                                    : const Color(0xFF0F172A)),
                                        ),
                                      ),
                                      Text(
                                        DateFormat('MMM').format(day),
                                        style: TextStyle(
                                          fontSize: 9,
                                          color: isDark
                                              ? Colors.grey[400]
                                              : Colors.grey[600],
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                          vertical: 1.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: loadColor.withValues(
                                            alpha: 0.15,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            4,
                                          ),
                                        ),
                                        child: Text(
                                          loadLabel,
                                          style: TextStyle(
                                            fontSize: 8.5,
                                            fontWeight: FontWeight.w700,
                                            color: loadColor,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Selected Day Summary & Cases Section
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 14,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    DateFormat(
                                      'EEEE, MMMM d, yyyy',
                                    ).format(tempDate),
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  Text(
                                    '${dayCases.length} surgical ${dayCases.length == 1 ? "case" : "cases"} scheduled',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: dayCases.isEmpty
                                          ? const Color(0xFF10B981)
                                          : (isDark
                                                ? Colors.grey[400]
                                                : Colors.grey[600]),
                                      fontWeight: dayCases.isEmpty
                                          ? FontWeight.bold
                                          : FontWeight.normal,
                                    ),
                                  ),
                                ],
                              ),
                              if (!_surgeryIsTimeTBD) ...[
                                OutlinedButton.icon(
                                  onPressed: () async {
                                    final pickedTime = await showTimePicker(
                                      context: context,
                                      initialTime: tempTime ?? TimeOfDay.now(),
                                    );
                                    if (pickedTime != null) {
                                      setSheetState(() => tempTime = pickedTime);
                                    }
                                  },
                                  icon: const Icon(LucideIcons.clock, size: 14),
                                  label: Text(
                                    tempTime == null
                                        ? 'Time: not set'
                                        : 'Time: ${tempTime!.format(context)}',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: const Color(0xFF7C3AED),
                                    side: const BorderSide(
                                      color: Color(0xFF7C3AED),
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 12),

                          // Cases list or Empty State
                          Expanded(
                            child: dayCases.isEmpty
                                ? Center(
                                    child: Container(
                                      padding: const EdgeInsets.all(24),
                                      decoration: BoxDecoration(
                                        color: const Color(
                                          0xFF10B981,
                                        ).withValues(alpha: 0.06),
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(
                                          color: const Color(
                                            0xFF10B981,
                                          ).withValues(alpha: 0.2),
                                        ),
                                      ),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.all(12),
                                            decoration: BoxDecoration(
                                              color: const Color(
                                                0xFF10B981,
                                              ).withValues(alpha: 0.15),
                                              shape: BoxShape.circle,
                                            ),
                                            child: const Icon(
                                              LucideIcons.calendarCheck,
                                              color: Color(0xFF10B981),
                                              size: 28,
                                            ),
                                          ),
                                          const SizedBox(height: 12),
                                          const Text(
                                            'No Surgeries Scheduled on this Day',
                                            style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFF047857),
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            'This date has optimal OT and staff availability. Excellent choice for scheduling.',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: isDark
                                                  ? Colors.grey[400]
                                                  : Colors.grey[600],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  )
                                : ListView.separated(
                                    itemCount: dayCases.length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(height: 8),
                                    itemBuilder: (context, cIdx) {
                                      final sc = dayCases[cIdx];
                                      final roomDisplay =
                                          (sc.operatingRoom != null &&
                                              sc.operatingRoom!.isNotEmpty)
                                          ? sc.operatingRoom!
                                          : 'TBD Room';
                                      final surgeonDisplay = sc.surgeonName;
                                      final timeDisplay = sc.isTimeTBD
                                          ? 'Queue (Time TBD)'
                                          : DateFormat(
                                              'HH:mm',
                                            ).format(sc.scheduledDateTime);

                                      return Container(
                                        padding: const EdgeInsets.all(12),
                                        decoration: BoxDecoration(
                                          color: isDark
                                              ? const Color(0xFF1E293B)
                                              : Colors.white,
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          border: Border.all(
                                            color: isDark
                                                ? const Color(0xFF334155)
                                                : const Color(0xFFE2E8F0),
                                          ),
                                        ),
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 6,
                                                    vertical: 3,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: sc.priority.color
                                                    .withValues(alpha: 0.12),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                                border: Border.all(
                                                  color: sc.priority.color
                                                      .withValues(alpha: 0.4),
                                                ),
                                              ),
                                              child: Text(
                                                sc.priority.displayName
                                                    .toUpperCase(),
                                                style: TextStyle(
                                                  color: sc.priority.color,
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    sc.procedureName,
                                                    style: const TextStyle(
                                                      fontWeight:
                                                          FontWeight.bold,
                                                      fontSize: 13,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 4),
                                                  Wrap(
                                                    spacing: 12,
                                                    runSpacing: 4,
                                                    children: [
                                                      Row(
                                                        mainAxisSize:
                                                            MainAxisSize.min,
                                                        children: [
                                                          const Icon(
                                                            LucideIcons.clock,
                                                            size: 12,
                                                            color: Colors.grey,
                                                          ),
                                                          const SizedBox(
                                                            width: 4,
                                                          ),
                                                          Text(
                                                            timeDisplay,
                                                            style:
                                                                const TextStyle(
                                                                  fontSize: 11,
                                                                  color: Colors
                                                                      .grey,
                                                                ),
                                                          ),
                                                        ],
                                                      ),
                                                      Row(
                                                        mainAxisSize:
                                                            MainAxisSize.min,
                                                        children: [
                                                          const Icon(
                                                            LucideIcons
                                                                .doorOpen,
                                                            size: 12,
                                                            color: Colors.grey,
                                                          ),
                                                          const SizedBox(
                                                            width: 4,
                                                          ),
                                                          Text(
                                                            roomDisplay,
                                                            style:
                                                                const TextStyle(
                                                                  fontSize: 11,
                                                                  color: Colors
                                                                      .grey,
                                                                ),
                                                          ),
                                                        ],
                                                      ),
                                                      Row(
                                                        mainAxisSize:
                                                            MainAxisSize.min,
                                                        children: [
                                                          const Icon(
                                                            LucideIcons
                                                                .userCheck,
                                                            size: 12,
                                                            color: Colors.grey,
                                                          ),
                                                          const SizedBox(
                                                            width: 4,
                                                          ),
                                                          Text(
                                                            surgeonDisplay,
                                                            style:
                                                                const TextStyle(
                                                                  fontSize: 11,
                                                                  color: Colors
                                                                      .grey,
                                                                ),
                                                          ),
                                                        ],
                                                      ),
                                                    ],
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Bottom Action Bar
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF0F172A) : Colors.white,
                      border: Border(
                        top: BorderSide(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0),
                        ),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.of(context).pop(),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                            child: const Text('Cancel'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 2,
                          child: ElevatedButton.icon(
                            onPressed: () {
                              Navigator.of(context).pop((tempDate, tempTime));
                            },
                            icon: const Icon(LucideIcons.check, size: 16),
                            label: Text(
                              'Select ${DateFormat("MMM d").format(tempDate)} (${dayCases.length} cases)',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF7C3AED),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    if (selectedDateResult != null) {
      final (day, time) = selectedDateResult;
      setState(() {
        _surgeryScheduledDate = day;
        if (time != null) {
          _surgeryTime = time;
          _surgeryIsTimeTBD = false;
        }
      });
    }
  }

  Future<void> _showSurgeonSelectionSheet(
    BuildContext context, {
    bool isAssistant = false,
  }) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final authCtrl = Get.find<AuthController>();
    List<UserProfile> users = authCtrl.userCache.values.toList();
    if (users.isEmpty) {
      try {
        final fetched = await Get.find<AuthRepository>().getAllUsers();
        users = fetched;
      } catch (_) {}
    }
    if (!context.mounted) return;

    final selectedUser = await showModalBottomSheet<UserProfile>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        String searchQuery = '';
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final filtered = users.where((u) {
              if (searchQuery.trim().isEmpty) return true;
              final q = searchQuery.toLowerCase().trim();
              return u.displayName.toLowerCase().contains(q) ||
                  u.email.toLowerCase().contains(q) ||
                  u.role.displayName.toLowerCase().contains(q);
            }).toList();

            return Container(
              height: MediaQuery.of(context).size.height * 0.7,
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0F172A) : Colors.white,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(20),
                ),
              ),
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                    child: Column(
                      children: [
                        Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: isDark ? Colors.grey[700] : Colors.grey[300],
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Text(
                              isAssistant
                                  ? 'Select Assistant / Co-Surgeon'
                                  : 'Select Primary Operating Surgeon',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const Spacer(),
                            IconButton(
                              icon: const Icon(LucideIcons.x, size: 20),
                              onPressed: () => Navigator.of(context).pop(),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          decoration: InputDecoration(
                            hintText: 'Search staff by name or role...',
                            prefixIcon: const Icon(
                              LucideIcons.search,
                              size: 18,
                            ),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          onChanged: (val) {
                            setSheetState(() => searchQuery = val);
                          },
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: filtered.isEmpty
                        ? const Center(child: Text('No staff members found'))
                        : ListView.separated(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            itemCount: filtered.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 1),
                            itemBuilder: (context, idx) {
                              final u = filtered[idx];
                              return ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: const Color(
                                    0xFF7C3AED,
                                  ).withValues(alpha: 0.15),
                                  child: Text(
                                    u.displayName.isNotEmpty
                                        ? u.displayName[0].toUpperCase()
                                        : '?',
                                    style: const TextStyle(
                                      color: Color(0xFF7C3AED),
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                title: Text(
                                  u.displayName,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                  ),
                                ),
                                subtitle: Text(
                                  '${u.role.displayName} • ${u.email}',
                                  style: const TextStyle(fontSize: 11),
                                ),
                                onTap: () => Navigator.of(context).pop(u),
                              );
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

    if (selectedUser != null) {
      setState(() {
        if (isAssistant) {
          _surgeryAssistantSurgeonController.text = selectedUser.displayName;
          _assistantSurgeonId = selectedUser.uid;
          _showAssistantSurgeonField = true;
        } else {
          _surgerySurgeonController.text = selectedUser.displayName;
          _leadSurgeonId = selectedUser.uid;
        }
      });
    }
  }
}
