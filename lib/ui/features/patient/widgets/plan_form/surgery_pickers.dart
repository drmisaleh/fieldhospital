part of '../clinical_plan_form.dart';

/// The surgery section's pickers: the day and session, and the surgeons.
extension _SurgeryPickers on _ClinicalPlanFormState {
  Future<void> _showSurgeryDateDistributionSheet(BuildContext context) async {
    final surgeryCtrl = Get.isRegistered<SurgeryController>()
        ? Get.find<SurgeryController>()
        : null;

    // The sheet opens on the chosen day, or today's list, but chooses only
    // what the clinician picks in it.
    final today = DateTime.now();
    DateTime tempDate =
        _surgeryScheduledDate ?? DateTime(today.year, today.month, today.day);
    TimeOfDay? tempTime = _surgeryTime;

    final selectedDateResult = await showModalBottomSheet<(DateTime, TimeOfDay?)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (modalContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final colors = context.colors;
            final accent = colors.accent;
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

            // One day of the strip, with how busy theatre already is.
            Widget dayTile(DateTime day) {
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
                final sDate = s.preferredDate ?? s.scheduledDateTime;
                return sDate.year == day.year &&
                    sDate.month == day.month &&
                    sDate.day == day.day;
              }).length;

              // How full the day is: free, light, busy, full.
              final Color loadColor;
              final String loadLabel;
              if (count == 0) {
                loadColor = colors.success;
                loadLabel = 'Free';
              } else if (count <= 2) {
                loadColor = AppPalette.sky600;
                loadLabel = '$count cases';
              } else if (count <= 4) {
                loadColor = colors.warning;
                loadLabel = '$count cases';
              } else {
                loadColor = colors.danger;
                loadLabel = '$count cases';
              }

              // As wide as its text needs at the user's text size; the
              // count wraps rather than being cut off.
              return SizedBox(
                width: AppDimensions.scaled(context, 74),
                child: InkWell(
                  onTap: () {
                    setSheetState(() {
                      tempDate = DateTime(day.year, day.month, day.day);
                    });
                  },
                  borderRadius: AppRadius.insetAll,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.xsPlus,
                      horizontal: AppSpacing.xs,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? AppColors.tint(accent, alpha: AppOpacity.tintStrong)
                          : colors.card,
                      borderRadius: AppRadius.insetAll,
                      border: Border.all(
                        color: isSelected
                            ? accent
                            : (isToday
                                  ? AppColors.tintBorder(accent)
                                  : colors.border),
                        width: isSelected ? 2 : 1,
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          DateFormat('EEE').format(day).toUpperCase(),
                          style: context.text.overline.copyWith(
                            color: isSelected ? accent : null,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xxs),
                        Text(
                          '${day.day}',
                          style: context.text.sectionTitle.copyWith(
                            color: isSelected ? accent : null,
                          ),
                        ),
                        Text(
                          DateFormat('MMM').format(day),
                          style: context.text.caption,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        AppBadge(label: loadLabel, color: loadColor),
                      ],
                    ),
                  ),
                ),
              );
            }

            // Who, where and when, under a case's name.
            Widget caseMeta(IconData icon, String text) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: AppDimensions.iconXs, color: colors.textMuted),
                const SizedBox(width: AppSpacing.xs),
                Flexible(child: Text(text, style: context.text.caption)),
              ],
            );

            Widget caseCard(SurgeryActionOrder sc) {
              final roomDisplay =
                  (sc.operatingRoom != null && sc.operatingRoom!.isNotEmpty)
                  ? sc.operatingRoom!
                  : 'TBD Room';
              final surgeonDisplay = sc.surgeonName;
              final timeDisplay = sc.isTimeTBD
                  ? 'Queue (Time TBD)'
                  : DateFormat('HH:mm').format(sc.scheduledDateTime);

              return AppCard(
                padding: AppInsets.cardDense,
                radius: AppRadius.inset,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppBadge(
                      label: sc.priority.displayName,
                      color: sc.priority.color,
                      uppercase: true,
                      outlined: true,
                    ),
                    const SizedBox(width: AppSpacing.smPlus),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(sc.procedureName, style: context.text.cardTitle),
                          const SizedBox(height: AppSpacing.xs),
                          Wrap(
                            spacing: AppSpacing.md,
                            runSpacing: AppSpacing.xs,
                            children: [
                              caseMeta(LucideIcons.clock, timeDisplay),
                              caseMeta(LucideIcons.doorOpen, roomDisplay),
                              caseMeta(LucideIcons.userCheck, surgeonDisplay),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }

            // A sheet of most of the screen; everything above its buttons
            // scrolls, so it holds at any text size.
            return SizedBox(
              height: MediaQuery.of(context).size.height * 0.85,
              child: Column(
                children: [
                  Expanded(
                    child: ListView(
                      padding: EdgeInsets.zero,
                      children: [
                        // Header: it scrolls with the rest, so the
                        // buttons below keep their room at any text size.
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            AppSpacing.lgPlus,
                            0,
                            AppSpacing.lgPlus,
                            AppSpacing.md,
                          ),
                          child: AppSectionHeader(
                            icon: LucideIcons.calendarDays,
                            title: 'Surgical Schedule & Workload Distribution',
                            subtitle:
                                'Review existing scheduled cases to balance daily theater utilization',
                            tintTitle: false,
                            trailing: IconButton(
                              icon: const Icon(
                                LucideIcons.x,
                                size: AppDimensions.iconLg,
                              ),
                              onPressed: () => Navigator.of(context).pop(),
                            ),
                          ),
                        ),
                        const Divider(height: 1),

                        // Quick Shortcut Date Buttons & Horizontal Day Strip
                        ColoredBox(
                          color: colors.inset,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: AppSpacing.smPlus,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                // Quick Date Offset Buttons
                                Padding(
                                  padding: const EdgeInsets.only(
                                    left: AppSpacing.lg,
                                    right: AppSpacing.lg,
                                    bottom: AppSpacing.smPlus,
                                  ),
                                  child: Wrap(
                                    spacing: AppSpacing.xsPlus,
                                    runSpacing: AppSpacing.xsPlus,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        'Quick Select:',
                                        style: context.text.label,
                                      ),
                                      for (final (label, offset) in const [
                                        ('Today', 0),
                                        ('+24h', 1),
                                        ('+48h', 2),
                                        ('+3 Days', 3),
                                        ('+4 Days', 4),
                                        ('+5 Days', 5),
                                      ])
                                        Builder(
                                          builder: (context) {
                                            final target = DateTime(
                                              baseDay.year,
                                              baseDay.month,
                                              baseDay.day + offset,
                                            );
                                            final isMatch =
                                                target.year == tempDate.year &&
                                                target.month ==
                                                    tempDate.month &&
                                                target.day == tempDate.day;
                                            return ChoiceChip(
                                              label: Text(label),
                                              selected: isMatch,
                                              color: AppChip.fill(
                                                context,
                                                selected: AppColors.tint(
                                                  accent,
                                                  alpha: AppOpacity.tintStrong,
                                                ),
                                              ),
                                              side: BorderSide(
                                                color: isMatch
                                                    ? accent
                                                    : colors.borderStrong,
                                              ),
                                              labelStyle: isMatch
                                                  ? TextStyle(
                                                      color: accent,
                                                      fontWeight:
                                                          FontWeight.bold,
                                                    )
                                                  : null,
                                              materialTapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
                                              onSelected: (_) {
                                                setSheetState(() {
                                                  tempDate = DateTime(
                                                    target.year,
                                                    target.month,
                                                    target.day,
                                                  );
                                                });
                                              },
                                            );
                                          },
                                        ),
                                    ],
                                  ),
                                ),

                                // Horizontal Day Selector Strip with Workload
                                // Badges: as tall as its days' text.
                                SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.lg,
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      for (final (idx, day)
                                          in days.indexed) ...[
                                        if (idx > 0)
                                          const SizedBox(width: AppSpacing.sm),
                                        dayTile(day),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),

                        // Selected Day Summary & Cases Section
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.lgPlus,
                            vertical: AppSpacing.mdPlus,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: AppSpacing.md,
                                runSpacing: AppSpacing.sm,
                                children: [
                                  Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        DateFormat(
                                          'EEEE, MMMM d, yyyy',
                                        ).format(tempDate),
                                        style: context.text.sectionTitle,
                                      ),
                                      Text(
                                        '${dayCases.length} surgical ${dayCases.length == 1 ? "case" : "cases"} scheduled',
                                        style: context.text.bodySmall.copyWith(
                                          color: dayCases.isEmpty
                                              ? colors.success
                                              : null,
                                          fontWeight: dayCases.isEmpty
                                              ? FontWeight.bold
                                              : FontWeight.normal,
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (!_surgeryIsTimeTBD)
                                    OutlinedButton.icon(
                                      onPressed: () async {
                                        final pickedTime = await showTimePicker(
                                          context: context,
                                          initialTime:
                                              tempTime ?? TimeOfDay.now(),
                                        );
                                        if (pickedTime != null) {
                                          setSheetState(
                                            () => tempTime = pickedTime,
                                          );
                                        }
                                      },
                                      icon: const Icon(
                                        LucideIcons.clock,
                                        size: AppDimensions.iconXs,
                                      ),
                                      label: Text(
                                        tempTime == null
                                            ? 'Time: not set'
                                            : 'Time: ${tempTime!.format(context)}',
                                      ),
                                      style: AppButtonStyles.dense().merge(
                                        OutlinedButton.styleFrom(
                                          foregroundColor: accent,
                                          side: BorderSide(color: accent),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              const SizedBox(height: AppSpacing.md),

                              // Cases list or Empty State
                              if (dayCases.isEmpty)
                                AppCard(
                                  color: AppColors.tint(
                                    colors.success,
                                    alpha: AppOpacity.tint,
                                  ),
                                  borderColor: AppColors.tintBorder(
                                    colors.success,
                                  ),
                                  padding: AppInsets.dialog,
                                  child: Column(
                                    children: [
                                      AppIconTile(
                                        icon: LucideIcons.calendarCheck,
                                        color: colors.success,
                                        size: AppIconTileSize.large,
                                        circle: true,
                                      ),
                                      const SizedBox(height: AppSpacing.md),
                                      Text(
                                        'No Surgeries Scheduled on this Day',
                                        textAlign: TextAlign.center,
                                        style: context.text.sectionTitle
                                            .copyWith(
                                              color: colors.successStrong,
                                            ),
                                      ),
                                      const SizedBox(height: AppSpacing.xs),
                                      Text(
                                        'This date has optimal OT and staff availability. Excellent choice for scheduling.',
                                        textAlign: TextAlign.center,
                                        style: context.text.bodySmall,
                                      ),
                                    ],
                                  ),
                                )
                              else
                                for (final (cIdx, sc) in dayCases.indexed) ...[
                                  if (cIdx > 0)
                                    const SizedBox(height: AppSpacing.sm),
                                  caseCard(sc),
                                ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Bottom Action Bar
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.card,
                      border: Border(top: BorderSide(color: colors.border)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.lgPlus,
                        vertical: AppSpacing.md,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.of(context).pop(),
                              child: const Text('Cancel'),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.md),
                          Expanded(
                            flex: 2,
                            child: FilledButton.icon(
                              onPressed: () {
                                Navigator.of(context).pop((tempDate, tempTime));
                              },
                              icon: const Icon(
                                LucideIcons.check,
                                size: AppDimensions.iconSm,
                              ),
                              label: Text(
                                'Select ${DateFormat("MMM d").format(tempDate)} (${dayCases.length} cases)',
                              ),
                            ),
                          ),
                        ],
                      ),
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
      showDragHandle: true,
      builder: (sheetContext) {
        String searchQuery = '';
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final colors = context.colors;
            final filtered = users.where((u) {
              if (searchQuery.trim().isEmpty) return true;
              final q = searchQuery.toLowerCase().trim();
              return u.displayName.toLowerCase().contains(q) ||
                  u.email.toLowerCase().contains(q) ||
                  u.role.displayName.toLowerCase().contains(q);
            }).toList();

            return SizedBox(
              height: MediaQuery.of(context).size.height * 0.7,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.lgPlus,
                      0,
                      AppSpacing.lgPlus,
                      AppSpacing.md,
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                isAssistant
                                    ? 'Select Assistant / Co-Surgeon'
                                    : 'Select Primary Operating Surgeon',
                                style: context.text.sectionTitle,
                              ),
                            ),
                            IconButton(
                              icon: const Icon(
                                LucideIcons.x,
                                size: AppDimensions.iconLg,
                              ),
                              onPressed: () => Navigator.of(context).pop(),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        AppSearchField(
                          hintText: 'Search staff by name or role...',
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
                        ? Center(
                            child: Text(
                              'No staff members found',
                              style: context.text.body.copyWith(
                                color: colors.textMuted,
                              ),
                            ),
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.symmetric(
                              vertical: AppSpacing.sm,
                            ),
                            itemCount: filtered.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 1),
                            itemBuilder: (context, idx) {
                              final u = filtered[idx];
                              return ListTile(
                                leading: CircleAvatar(
                                  backgroundColor: AppColors.tint(
                                    colors.accent,
                                    alpha: AppOpacity.tintStrong,
                                  ),
                                  child: Text(
                                    u.displayName.isNotEmpty
                                        ? u.displayName[0].toUpperCase()
                                        : '?',
                                    style: context.text.cardTitle.copyWith(
                                      color: colors.accent,
                                    ),
                                  ),
                                ),
                                title: Text(
                                  u.displayName,
                                  style: context.text.cardTitle,
                                ),
                                subtitle: Text(
                                  '${u.role.displayName} • ${u.email}',
                                  style: context.text.caption,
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
