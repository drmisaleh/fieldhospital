import '../models/medication_models.dart';
import '../models/fluid_mar.dart';
import '../models/transfusion.dart';

/// Result object for PRN medication availability calculations.
class PrnAvailabilityResult {
  final bool isAvailable;
  /// Doses remaining under the dose-count ceiling, or -1 if this order has
  /// no dose-count ceiling (it may still be governed by [remainingAmount24h]).
  final int remainingDoses24h;
  /// Cumulative amount remaining under the amount ceiling, in [amountUnit],
  /// or null if this order has no amount ceiling.
  final num? remainingAmount24h;
  final String? amountUnit;
  final DateTime? nextAvailableTime;
  final String? reason;

  PrnAvailabilityResult({
    required this.isAvailable,
    required this.remainingDoses24h,
    this.remainingAmount24h,
    this.amountUnit,
    this.nextAvailableTime,
    this.reason,
  });
}

/// Clinical engine for generating structured Medication Dose Occurrences, evaluating PRN rules,
/// handling auto-completion of courses, and projecting dynamic eMAR matrices.
class MedicationSchedulerService {
  /// Generate a deterministic identity key for a dose occurrence.
  static String generateOccurrenceId(String orderId, DateTime scheduledDateTime) {
    return '${orderId}_${scheduledDateTime.toUtc().millisecondsSinceEpoch}';
  }

  /// Calculate structured Dose Occurrences for a medication order within a specified window or full course.
  static List<DoseOccurrence> calculateDoseOccurrences(
    MedicationOrder order, {
    DateTime? startWindow,
    DateTime? endWindow,
  }) {
    if (order.status == MedicationOrderStatus.cancelled ||
        order.status == MedicationOrderStatus.draft) {
      return [];
    }
    // A prescription is taken at home: nobody charts its doses, so it has none.
    if (order.isPrescription) return [];

    final start = startWindow ?? order.startAt;
    // Default search horizon of 14 days if no endWindow provided
    final horizonEnd = endWindow ?? order.startAt.add(const Duration(days: 14));

    // Determine Course End Boundary
    DateTime? courseEnd;
    int? maxDoses;

    switch (order.course.kind) {
      case CourseKind.singleDose:
        maxDoses = 1;
        break;
      case CourseKind.doseCount:
        maxDoses = order.course.maxDoseCount ?? 1;
        break;
      case CourseKind.duration:
        final days = order.course.durationDays ?? 0;
        final hours = order.course.durationHours ?? 0;
        courseEnd = order.startAt.add(Duration(days: days, hours: hours));
        break;
      case CourseKind.endDate:
        courseEnd = order.course.endDateTime ?? order.stopAt;
        break;
      case CourseKind.untilDiscontinued:
        courseEnd = order.stopAt;
        break;
    }

    if (order.stopAt != null && (courseEnd == null || order.stopAt!.isBefore(courseEnd))) {
      courseEnd = order.stopAt;
    }

    // STAT, PRN & Continuous orders do not pre-generate discrete fixed schedule occurrences
    if (order.isStat ||
        order.scheduleType == MedicationScheduleType.stat ||
        order.schedule.kind == ScheduleKind.oneTime ||
        order.scheduleType == MedicationScheduleType.prn ||
        order.schedule.kind == ScheduleKind.prn ||
        order.scheduleType == MedicationScheduleType.continuous ||
        order.schedule.kind == ScheduleKind.continuous) {
      return [];
    }

    // Generate Timestamps based on ScheduleKind
    final List<DateTime> scheduledTimes = [];
    final kind = order.schedule.kind;

    if (kind == ScheduleKind.fixedInterval) {
      final intervalHours = order.schedule.intervalHours ?? 24;
      DateTime current = order.startAt;
      while (scheduledTimes.length < (maxDoses ?? 1000)) {
        if (courseEnd != null && !current.isBefore(courseEnd)) break;
        if (!current.isBefore(horizonEnd)) break;

        if (!current.isBefore(start.subtract(const Duration(minutes: 5)))) {
          scheduledTimes.add(current);
        }
        current = current.add(Duration(hours: intervalHours));
      }
    } else if (kind == ScheduleKind.fixedTimes || kind == ScheduleKind.daily) {
      final clockTimes = order.schedule.clockTimes ?? ['08:00'];
      final parsedTimes = clockTimes.map((t) {
        final parts = t.split(':');
        final h = int.tryParse(parts.first) ?? 8;
        final m = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
        return {'h': h, 'm': m};
      }).toList();

      parsedTimes.sort((a, b) => (a['h']! * 60 + a['m']!).compareTo(b['h']! * 60 + b['m']!));

      DateTime cursorDay = DateTime(start.year, start.month, start.day);
      final maxDay = courseEnd ?? horizonEnd;

      while (!cursorDay.isAfter(maxDay)) {
        for (final time in parsedTimes) {
          final slotTime = DateTime(cursorDay.year, cursorDay.month, cursorDay.day, time['h']!, time['m']!);
          if (slotTime.isBefore(order.startAt.subtract(const Duration(minutes: 5)))) continue;
          if (courseEnd != null && !slotTime.isBefore(courseEnd)) break;
          if (!slotTime.isBefore(horizonEnd)) break;

          scheduledTimes.add(slotTime);
          if (maxDoses != null && scheduledTimes.length >= maxDoses) break;
        }
        if (maxDoses != null && scheduledTimes.length >= maxDoses) break;
        cursorDay = cursorDay.add(const Duration(days: 1));
      }
    } else if (kind == ScheduleKind.weekly) {
      final daysOfWeek = order.schedule.daysOfWeek ?? [1]; // 1 = Mon ... 7 = Sun
      final clockTimes = order.schedule.clockTimes ?? ['08:00'];

      DateTime cursorDay = DateTime(start.year, start.month, start.day);
      final maxDay = courseEnd ?? horizonEnd;

      while (!cursorDay.isAfter(maxDay)) {
        if (daysOfWeek.contains(cursorDay.weekday)) {
          for (final t in clockTimes) {
            final parts = t.split(':');
            final h = int.tryParse(parts.first) ?? 8;
            final m = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;
            final slotTime = DateTime(cursorDay.year, cursorDay.month, cursorDay.day, h, m);

            if (slotTime.isBefore(order.startAt.subtract(const Duration(minutes: 5)))) continue;
            if (courseEnd != null && slotTime.isAfter(courseEnd)) break;
            if (slotTime.isAfter(horizonEnd)) break;

            scheduledTimes.add(slotTime);
            if (maxDoses != null && scheduledTimes.length >= maxDoses) break;
          }
        }
        if (maxDoses != null && scheduledTimes.length >= maxDoses) break;
        cursorDay = cursorDay.add(const Duration(days: 1));
      }
    }

    // Convert Timestamps to DoseOccurrences
    return scheduledTimes.map((slotTime) {
      final initialStatus = _determineOccurrenceInitialStatus(order, slotTime);
      return DoseOccurrence(
        id: generateOccurrenceId(order.id, slotTime),
        medicationOrderId: order.id,
        patientId: order.patientId,
        encounterId: order.encounterId,
        scheduledDateTime: slotTime,
        status: initialStatus,
        dose: order.dose,
        doseUnit: order.unit,
        route: order.route,
        createdAt: order.createdAt,
      );
    }).toList();
  }

  /// How close to the end of an order's already-generated occurrence
  /// horizon triggers extending it further, and how far to extend it by.
  /// [calculateDoseOccurrences] only ever runs once, at order start/adjust
  /// time, with a 14-day default horizon — nothing else in this app
  /// regenerates occurrences afterward, so an untilDiscontinued/long-duration
  /// order silently stops showing due doses once that initial window is
  /// exhausted unless something calls this to extend it.
  static const Duration occurrenceTopUpThreshold = Duration(days: 3);
  static const Duration occurrenceHorizonExtension = Duration(days: 14);

  /// Computes any newly-due occurrences needed to keep [order]'s generated
  /// horizon at least [occurrenceTopUpThreshold] ahead of [now]. Returns an
  /// empty list when nothing needs topping up: non-scheduled orders (PRN,
  /// STAT, continuous, or not currently active), orders that were never
  /// generated in the first place (start/adjust already cover that — this
  /// only extends an existing horizon, never creates the first one), orders
  /// with plenty of runway left, or orders whose course has already ended
  /// (the underlying generator naturally returns nothing past courseEnd).
  ///
  /// Resumes from the latest existing occurrence and drops every slot that
  /// already has a row. Every generator anchors on the order's own start
  /// time, so resuming mid-day keeps the phase; and because
  /// [saveDoseOccurrences] upserts on (medicationOrderId, scheduledDateTime),
  /// a slot that already exists must never be re-emitted, or a dose given,
  /// held or missed earlier that day would be reset to "scheduled". The old
  /// rule resumed from the next calendar day for that reason, and lost the
  /// rest of the last generated day for good: a q6h order whose horizon
  /// ended at 04:00 never got that day's 10:00, 16:00 and 22:00 doses.
  static List<DoseOccurrence> topUpDoseOccurrences(
    MedicationOrder order,
    List<DoseOccurrence> existingOccurrences, {
    DateTime? now,
  }) {
    if (order.status != MedicationOrderStatus.active) return const [];
    if (order.scheduleType != MedicationScheduleType.scheduled) return const [];

    final orderOccurrences =
        existingOccurrences.where((o) => o.medicationOrderId == order.id);
    if (orderOccurrences.isEmpty) return const [];

    final effectiveNow = now ?? DateTime.now();
    final lastScheduled = orderOccurrences
        .map((o) => o.scheduledDateTime)
        .reduce((a, b) => a.isAfter(b) ? a : b);
    if (lastScheduled.difference(effectiveNow) > occurrenceTopUpThreshold) {
      return const [];
    }

    final existingSlots = orderOccurrences
        .map((o) => generateOccurrenceId(order.id, o.scheduledDateTime))
        .toSet();

    return calculateDoseOccurrences(
      order,
      startWindow: lastScheduled,
      endWindow: effectiveNow.add(occurrenceHorizonExtension),
    ).where((o) => !existingSlots.contains(o.id)).toList();
  }

  static DoseOccurrenceStatus _determineOccurrenceInitialStatus(MedicationOrder order, DateTime slotTime) {
    if (order.status == MedicationOrderStatus.cancelled) {
      return DoseOccurrenceStatus.cancelled;
    }
    if (order.status == MedicationOrderStatus.discontinued) {
      if (order.discontinuedAt != null && !slotTime.isBefore(order.discontinuedAt!)) {
        return DoseOccurrenceStatus.cancelled;
      }
    }
    if (order.status == MedicationOrderStatus.onHold) {
      return DoseOccurrenceStatus.held;
    }
    return DoseOccurrenceStatus.scheduled;
  }

  /// Legacy helper method for daily time slots.
  static List<DateTime> generateDailyTimeSlots(MedicationOrder order, DateTime targetDate) {
    final dayStart = DateTime(targetDate.year, targetDate.month, targetDate.day);
    final dayEnd = dayStart.add(const Duration(hours: 23, minutes: 59, seconds: 59));

    final occurrences = calculateDoseOccurrences(
      order,
      startWindow: dayStart,
      endWindow: dayEnd,
    );

    return occurrences.map((o) => o.scheduledDateTime).toList();
  }

  // Mass-unit conversion table for reconciling PRN amount ceilings against
  // administered-dose units. Only unambiguous, well-known mass units are
  // convertible — every other unit (mL, units, tablets, puffs, drops, ...)
  // must match the ceiling's unit exactly, or the check fails closed.
  static const Map<String, double> _massUnitToMg = {
    'mcg': 0.001,
    'mg': 1.0,
    'g': 1000.0,
  };

  /// Converts [amount] from [fromUnit] to [toUnit]. Returns null if the
  /// units differ and aren't both known mass units — callers must treat
  /// null as "cannot verify" and fail closed rather than guessing.
  static num? _convertAmount(num amount, String fromUnit, String toUnit) {
    final from = fromUnit.trim().toLowerCase();
    final to = toUnit.trim().toLowerCase();
    if (from == to) return amount;
    final fromFactor = _massUnitToMg[from];
    final toFactor = _massUnitToMg[to];
    if (fromFactor == null || toFactor == null) return null;
    return (amount * fromFactor) / toFactor;
  }

  /// Parses the numeric amount + unit of an administered dose from a MAR
  /// record. Prefers the structured [MedicationAdministrationRecord.administeredDoseUnit]
  /// field; falls back to splitting a legacy combined "500 mg" [doseGiven]
  /// string when no structured unit was recorded. Returns null if the
  /// amount/unit can't be determined with confidence — callers MUST treat a
  /// null result as "unverifiable" and fail closed, never silently skip it.
  static ({num amount, String unit})? _parseAdministeredAmount(MedicationAdministrationRecord r) {
    final doseText = r.doseGiven?.trim();
    if (doseText == null || doseText.isEmpty) return null;

    final structuredUnit = r.administeredDoseUnit?.trim();
    if (structuredUnit != null && structuredUnit.isNotEmpty) {
      final numMatch = RegExp(r'^([\d.]+)').firstMatch(doseText);
      if (numMatch == null) return null;
      final amount = num.tryParse(numMatch.group(1)!);
      if (amount == null) return null;
      return (amount: amount, unit: structuredUnit);
    }

    // Legacy record with no structured unit: doseGiven may be a combined
    // "500 mg" string. Require both a number AND a trailing unit token —
    // a bare number with no unit is unverifiable, not "assume order unit".
    final match = RegExp(r'^([\d.]+)\s*(\S+)$').firstMatch(doseText);
    if (match == null) return null;
    final amount = num.tryParse(match.group(1)!);
    if (amount == null) return null;
    return (amount: amount, unit: match.group(2)!);
  }

  /// The ids of every version of [order]'s regimen: its ancestors through
  /// parentOrderId and every descendant of the root, found in [orders].
  /// Always contains [order]'s own id, so an order whose history is not
  /// loaded is still checked against itself.
  static Set<String> lineageOrderIds(MedicationOrder order, List<MedicationOrder> orders) {
    final byId = {for (final o in orders) o.id: o};
    var root = byId[order.id] ?? order;
    final seen = <String>{root.id};
    while (root.parentOrderId != null && root.parentOrderId!.isNotEmpty) {
      final parent = byId[root.parentOrderId];
      if (parent == null || !seen.add(parent.id)) break;
      root = parent;
    }
    final family = <String>{root.id, order.id};
    var added = true;
    while (added) {
      added = false;
      for (final o in orders) {
        final parentId = o.parentOrderId;
        if (parentId != null && family.contains(parentId) && family.add(o.id)) {
          added = true;
        }
      }
    }
    return family;
  }

  /// Evaluates PRN medication availability based on minimum interval,
  /// dose-count ceiling, and cumulative-amount ceiling rules. Fails closed:
  /// if the last 24h of administration history can't be verified against a
  /// configured amount ceiling, the dose is blocked rather than allowed.
  static PrnAvailabilityResult isPrnAvailable(
    MedicationOrder order,
    List<MedicationAdministrationRecord> marRecords, {
    DateTime? referenceTime,
    List<MedicationOrder>? orders,
  }) {
    final now = referenceTime ?? DateTime.now();
    // Doses given under an earlier version of this regimen still count: an
    // adjustment creates a new order row, and a ceiling that started again
    // from zero at each adjustment would let a dose change reset the
    // interval and the 24-hour totals.
    final countedOrderIds = lineageOrderIds(order, orders ?? const []);
    final minIntervalMinutes = order.schedule.minIntervalMinutes ?? order.minimumIntervalMinutes ?? 240;
    final maxDoseAmountPer24h = order.schedule.maxDoseAmountPer24h ?? order.maxDoseAmountPer24h;
    final maxDoseUnit = order.schedule.maxDoseUnit ?? order.maxDoseUnit;
    final explicitMaxDosesPer24h = order.schedule.maxDosesPer24h;
    // Only fall back to the legacy default of 4 doses/24h when this order has
    // NO configured PRN safety limit at all. An order with an explicit amount
    // ceiling and no dose-count ceiling is governed by the amount alone.
    final hasAnyStructuredCap = explicitMaxDosesPer24h != null || maxDoseAmountPer24h != null;
    final maxDosesPer24h = explicitMaxDosesPer24h ?? (hasAnyStructuredCap ? null : 4);

    // Every administration event that means the drug entered the patient —
    // a dose charted "Delayed" still counts, it was late, not skipped.
    final orderAdmins = marRecords
        .where((r) => countedOrderIds.contains(r.medicationOrderId) && r.status.countsAsAdministered)
        .toList();

    orderAdmins.sort((a, b) {
      final tA = a.administeredTime ?? a.createdAt;
      final tB = b.administeredTime ?? b.createdAt;
      return tB.compareTo(tA);
    });

    final window24hStart = now.subtract(const Duration(hours: 24));
    final adminsInWindow = orderAdmins.where((r) {
      final t = r.administeredTime ?? r.createdAt;
      return t.isAfter(window24hStart);
    }).toList();

    // --- Cumulative amount ceiling (checked first: unverifiable history
    // must block regardless of what the dose-count/interval checks say) ---
    if (maxDoseAmountPer24h != null && maxDoseUnit != null) {
      num cumulativeAmount = 0;
      for (final r in adminsInWindow) {
        final parsed = _parseAdministeredAmount(r);
        if (parsed == null) {
          return PrnAvailabilityResult(
            isAvailable: false,
            remainingDoses24h: -1,
            reason: 'Cannot verify 24h cumulative dose — an administration record in the last '
                '24h has an unrecorded amount/unit. Blocked until administration history is verifiable.',
          );
        }
        final converted = _convertAmount(parsed.amount, parsed.unit, maxDoseUnit);
        if (converted == null) {
          return PrnAvailabilityResult(
            isAvailable: false,
            remainingDoses24h: -1,
            reason: 'Cannot verify 24h cumulative dose — an administration record is in an '
                'incompatible unit (${parsed.unit} vs $maxDoseUnit). Blocked until reconciled.',
          );
        }
        cumulativeAmount += converted;
      }
      final remainingAmount = maxDoseAmountPer24h - cumulativeAmount;
      if (remainingAmount <= 0) {
        return PrnAvailabilityResult(
          isAvailable: false,
          remainingDoses24h: -1,
          remainingAmount24h: 0,
          amountUnit: maxDoseUnit,
          reason: 'Max 24-hour cumulative dose reached ($cumulativeAmount of $maxDoseAmountPer24h $maxDoseUnit given).',
        );
      }
    }

    // --- Dose-count ceiling ---
    int remainingDoses = -1;
    if (maxDosesPer24h != null) {
      final dosesInPast24h = adminsInWindow.length;
      remainingDoses = maxDosesPer24h - dosesInPast24h;
      if (remainingDoses <= 0) {
        return PrnAvailabilityResult(
          isAvailable: false,
          remainingDoses24h: 0,
          reason: 'Max 24-hour dose limit ($maxDosesPer24h doses) reached.',
        );
      }
    }

    // --- Minimum interval cooldown ---
    if (orderAdmins.isNotEmpty) {
      final lastAdmin = orderAdmins.first;
      final lastTime = lastAdmin.administeredTime ?? lastAdmin.createdAt;
      final nextAvailable = lastTime.add(Duration(minutes: minIntervalMinutes));

      if (now.isBefore(nextAvailable)) {
        final remainingMins = nextAvailable.difference(now).inMinutes;
        return PrnAvailabilityResult(
          isAvailable: false,
          remainingDoses24h: remainingDoses,
          nextAvailableTime: nextAvailable,
          reason: 'Minimum interval cooldown active ($remainingMins min remaining).',
        );
      }
    }

    return PrnAvailabilityResult(
      isAvailable: true,
      remainingDoses24h: remainingDoses,
    );
  }

  /// Determines if a medication course is finished and should be auto-completed.
  static bool checkAndCompleteOrderCourse(
    MedicationOrder order,
    List<DoseOccurrence> occurrences,
    List<MedicationAdministrationRecord> marRecords, {
    DateTime? referenceTime,
  }) {
    if (order.status != MedicationOrderStatus.active) return false;

    final now = referenceTime ?? DateTime.now();

    // A prescription has no doses here to count: it ends when its course
    // runs out, or never, for one that runs until stopped.
    if (order.isPrescription) {
      final end = order.prescriptionEndsAt;
      return end != null && !now.isBefore(end);
    }

    // A fluid bolus is started, then completed; only a completion is a dose,
    // and the order ends once the first bolus and any repeats are given.
    if (BolusProgress.isBolusOrder(order)) {
      return BolusProgress.of(order, marRecords).isFinished;
    }

    // A blood order is given unit by unit; it ends once every unit ordered
    // is completed or stopped.
    if (TransfusionProgress.isTransfusionOrder(order)) {
      return TransfusionProgress.of(order, marRecords).isFinished;
    }

    // Single Dose Course
    if (order.course.kind == CourseKind.singleDose || order.isStat) {
      // Only complete once the dose was actually administered. Do NOT auto-complete
      // on elapsed time alone — an unadministered STAT/single-dose order must stay
      // visible as outstanding rather than silently disappearing as "completed".
      final isGiven = marRecords.any((r) => r.medicationOrderId == order.id && r.status.countsAsAdministered);
      if (isGiven) return true;
    }

    // Dose Count Course
    if (order.course.kind == CourseKind.doseCount) {
      final maxDoses = order.course.maxDoseCount ?? 1;
      final orderOccurrences = occurrences.where((o) => o.medicationOrderId == order.id).toList()
        ..sort((a, b) => a.scheduledDateTime.compareTo(b.scheduledDateTime));

      if (orderOccurrences.length >= maxDoses) {
        final lastOccurrence = orderOccurrences.last;
        final hasAdminForLast = marRecords.any((r) =>
            r.medicationOrderId == order.id &&
            (r.doseOccurrenceId == lastOccurrence.id ||
                r.doseOccurrenceId ==
                    generateOccurrenceId(
                      order.id,
                      lastOccurrence.scheduledDateTime,
                    ) ||
                (r.scheduledTime != null &&
                    r.scheduledTime!
                            .difference(lastOccurrence.scheduledDateTime)
                            .abs()
                            .inMinutes <
                        60)));

        if (hasAdminForLast || now.isAfter(lastOccurrence.scheduledDateTime.add(const Duration(hours: 4)))) {
          return true;
        }
      }
    }

    // Duration or End Date Course
    if (order.course.kind == CourseKind.duration || order.course.kind == CourseKind.endDate) {
      DateTime? end;
      if (order.course.kind == CourseKind.duration) {
        final days = order.course.durationDays ?? 0;
        final hours = order.course.durationHours ?? 0;
        end = order.startAt.add(Duration(days: days, hours: hours));
      } else {
        end = order.course.endDateTime ?? order.stopAt;
      }

      if (end != null && !now.isBefore(end)) {
        return true;
      }
    }

    return false;
  }

  /// Classify time into shift name.
  /// How far a record's scheduled time may sit from a slot and still be that
  /// slot's dose: an hour, or half the dosing interval when that is shorter,
  /// so neighbouring doses on a q1h or q2h order cannot claim each other.
  static Duration slotMatchWindow(MedicationOrder order) {
    const anHour = Duration(hours: 1);
    if (order.schedule.kind == ScheduleKind.fixedInterval) {
      final hours = order.schedule.intervalHours;
      if (hours != null && hours > 0) {
        final half = Duration(minutes: (hours * 60 / 2).round());
        return half < anHour ? half : anHour;
      }
    }
    return anHour;
  }

  static String getShiftName(DateTime time) {
    final hour = time.hour;
    if (hour >= 6 && hour < 12) {
      return 'Morning';
    } else if (hour >= 12 && hour < 18) {
      return 'Afternoon';
    } else {
      return 'Evening / Night';
    }
  }

  /// Projects the dynamic eMAR workspace from orders, occurrences, and administration records.
  static MedicationChartProjection projectChart({
    required List<MedicationOrder> orders,
    required List<MedicationAdministrationRecord> marRecords,
    List<DoseOccurrence>? existingOccurrences,
    DateTime? referenceTime,
  }) {
    final now = referenceTime ?? DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final todayEnd = todayStart.add(const Duration(hours: 23, minutes: 59, seconds: 59));

    final List<MedicationOrder> activeOrders = [];
    final List<MedicationOrder> prnOrders = [];
    final List<MedicationOrder> statOrders = [];
    // A MAR record answers for one slot. Without this, a dose given at 08:05
    // on a q1h order satisfied the 09:00 slot too, whichever came first.
    final claimedMarIds = <String>{};
    final List<MedicationOrder> continuousOrders = [];

    final List<DoseOccurrence> allOccurrences = [];
    final List<MedicationChartSlot> morningSlots = [];
    final List<MedicationChartSlot> afternoonSlots = [];
    final List<MedicationChartSlot> eveningSlots = [];
    final List<MedicationChartSlot> dueNowSlots = [];
    final List<MedicationChartSlot> upcomingSlots = [];

    final existingMap = <String, DoseOccurrence>{};
    if (existingOccurrences != null) {
      for (final occ in existingOccurrences) {
        existingMap[occ.id] = occ;
        existingMap[generateOccurrenceId(occ.medicationOrderId, occ.scheduledDateTime)] = occ;
      }
    }

    for (final order in orders) {
      // Prescriptions are taken at home, and listed apart from the MAR.
      if (order.isPrescription) continue;
      if (order.status == MedicationOrderStatus.cancelled ||
          order.status == MedicationOrderStatus.draft ||
          order.status == MedicationOrderStatus.completed ||
          order.status == MedicationOrderStatus.discontinued) {
        continue;
      }

      if (order.status == MedicationOrderStatus.active ||
          order.status == MedicationOrderStatus.onHold) {
        activeOrders.add(order);
      }

      if (order.scheduleType == MedicationScheduleType.prn || order.schedule.kind == ScheduleKind.prn) {
        prnOrders.add(order);
        continue;
      }

      if (order.scheduleType == MedicationScheduleType.continuous || order.schedule.kind == ScheduleKind.continuous) {
        if (order.currentInfusionStatus != 'stopped') {
          continuousOrders.add(order);
        }
        continue;
      }

      if (order.isStat || order.scheduleType == MedicationScheduleType.stat || order.schedule.kind == ScheduleKind.oneTime) {
        // A fluid bolus and a blood unit are given from the fluid MAR, which
        // posts their volume once. Listing them here as well offered a
        // second, generic "administer" that posted it again.
        if (!BolusProgress.isBolusOrder(order) && !TransfusionProgress.isTransfusionOrder(order)) {
          statOrders.add(order);
        }
        continue;
      }

      // Calculate occurrences for today's projection
      final dayOccurrences = calculateDoseOccurrences(
        order,
        startWindow: todayStart,
        endWindow: todayEnd,
      );

      for (final rawOcc in dayOccurrences) {
        final occKey = generateOccurrenceId(rawOcc.medicationOrderId, rawOcc.scheduledDateTime);
        final occ = existingMap[occKey] ?? existingMap[rawOcc.id] ?? rawOcc;
        allOccurrences.add(occ);

        final shift = getShiftName(occ.scheduledDateTime);

        // The MAR record for this slot: by occurrence id first, then the
        // nearest by time inside the slot window, each record claimed once.
        MedicationAdministrationRecord? matchingMar;
        final occKeys = {occ.id, occKey};
        for (final mar in marRecords) {
          if (mar.medicationOrderId != order.id || claimedMarIds.contains(mar.id)) continue;
          final marDoseOccId = mar.doseOccurrenceId;
          if (marDoseOccId != null && occKeys.contains(marDoseOccId)) {
            matchingMar = mar;
            break;
          }
        }
        if (matchingMar == null) {
          final window = slotMatchWindow(order);
          Duration? nearestGap;
          for (final mar in marRecords) {
            if (mar.medicationOrderId != order.id || claimedMarIds.contains(mar.id)) continue;
            if (mar.doseOccurrenceId != null && mar.doseOccurrenceId!.isNotEmpty) continue;
            final t = mar.scheduledTime;
            if (t == null) continue;
            final gap = t.difference(occ.scheduledDateTime).abs();
            if (gap < window && (nearestGap == null || gap < nearestGap)) {
              matchingMar = mar;
              nearestGap = gap;
            }
          }
        }
        if (matchingMar != null) claimedMarIds.add(matchingMar.id);

        // Determine status
        AdministrationStatus displayStatus;
        if (matchingMar != null) {
          displayStatus = matchingMar.status;
        } else if (order.isOnHold || occ.status == DoseOccurrenceStatus.held) {
          displayStatus = AdministrationStatus.held;
        } else if (occ.status == DoseOccurrenceStatus.refused) {
          displayStatus = AdministrationStatus.refused;
        } else if (now.isAfter(occ.scheduledDateTime.add(const Duration(hours: 2)))) {
          displayStatus = AdministrationStatus.missed;
        } else {
          displayStatus = AdministrationStatus.scheduled;
        }

        final isOverdue = matchingMar == null &&
            !order.isOnHold &&
            now.isAfter(occ.scheduledDateTime.add(const Duration(minutes: 30)));

        final isDueNow = matchingMar == null &&
            !order.isOnHold &&
            now.difference(occ.scheduledDateTime).abs().inHours <= 2;

        final isUpcoming = matchingMar == null &&
            !order.isOnHold &&
            occ.scheduledDateTime.isAfter(now) &&
            occ.scheduledDateTime.isBefore(now.add(const Duration(hours: 6)));

        final slot = MedicationChartSlot(
          order: order,
          occurrence: occ,
          scheduledTime: occ.scheduledDateTime,
          shiftName: shift,
          administrationRecord: matchingMar,
          displayStatus: displayStatus,
          isDueNow: isDueNow,
          isOverdue: isOverdue,
        );

        if (shift == 'Morning') {
          morningSlots.add(slot);
        } else if (shift == 'Afternoon') {
          afternoonSlots.add(slot);
        } else {
          eveningSlots.add(slot);
        }

        if (isDueNow || isOverdue) {
          dueNowSlots.add(slot);
        }
        if (isUpcoming) {
          upcomingSlots.add(slot);
        }
      }
    }

    morningSlots.sort((a, b) => a.scheduledTime.compareTo(b.scheduledTime));
    afternoonSlots.sort((a, b) => a.scheduledTime.compareTo(b.scheduledTime));
    eveningSlots.sort((a, b) => a.scheduledTime.compareTo(b.scheduledTime));
    dueNowSlots.sort((a, b) => a.scheduledTime.compareTo(b.scheduledTime));
    upcomingSlots.sort((a, b) => a.scheduledTime.compareTo(b.scheduledTime));
    return MedicationChartProjection(
      activeOrders: activeOrders,
      allOccurrences: allOccurrences,
      morningSlots: morningSlots,
      afternoonSlots: afternoonSlots,
      eveningSlots: eveningSlots,
      dueNowSlots: dueNowSlots,
      upcomingSlots: upcomingSlots,
      prnOrders: prnOrders,
      statOrders: statOrders,
      continuousOrders: continuousOrders,
      marHistory: marRecords,
    );
  }

  /// Calculates the clinically recommended next-dose transition time when adjusting an active order.
  /// Uses the order's frequency and the timestamp of the last administered dose to prevent interval violations.
  static ({DateTime recommendedTime, String explanation, bool isOverlapWarning}) calculateRecommendedNextDoseTime({
    required MedicationOrder order,
    DateTime? lastAdministeredTime,
    DateTime? now,
  }) {
    final referenceNow = now ?? DateTime.now();

    // 1. Determine nominal interval in minutes
    int intervalMinutes = 480; // 8 hours default
    final kind = order.schedule.kind;

    if (kind == ScheduleKind.fixedInterval && order.schedule.intervalHours != null) {
      intervalMinutes = order.schedule.intervalHours! * 60;
    } else if (kind == ScheduleKind.daily && order.schedule.timesPerDay != null && order.schedule.timesPerDay! > 0) {
      intervalMinutes = (1440 / order.schedule.timesPerDay!).round();
    } else if (kind == ScheduleKind.prn && order.schedule.minIntervalMinutes != null) {
      intervalMinutes = order.schedule.minIntervalMinutes!;
    } else {
      final freq = order.frequency.toUpperCase();
      if (freq.contains('BID') || freq.contains('Q12H')) {
        intervalMinutes = 720;
      } else if (freq.contains('TID') || freq.contains('Q8H')) {
        intervalMinutes = 480;
      } else if (freq.contains('QID') || freq.contains('Q6H')) {
        intervalMinutes = 360;
      } else if (freq.contains('QD') || freq.contains('Q24H') || freq.contains('DAILY')) {
        intervalMinutes = 1440;
      }
    }

    if (lastAdministeredTime == null) {
      // No doses administered yet today: default to top of current or next hour
      final roundedNow = DateTime(referenceNow.year, referenceNow.month, referenceNow.day, referenceNow.hour + 1);
      return (
        recommendedTime: roundedNow,
        explanation: 'No prior doses logged. Start from next hour.',
        isOverlapWarning: false,
      );
    }

    final idealNext = lastAdministeredTime.add(Duration(minutes: intervalMinutes));
    final hours = (intervalMinutes / 60).toStringAsFixed(intervalMinutes % 60 == 0 ? 0 : 1);
    final lastTimeStr = '${lastAdministeredTime.hour.toString().padLeft(2, "0")}:${lastAdministeredTime.minute.toString().padLeft(2, "0")}';

    if (idealNext.isAfter(referenceNow)) {
      final nextTimeStr = '${idealNext.hour.toString().padLeft(2, "0")}:${idealNext.minute.toString().padLeft(2, "0")}';
      return (
        recommendedTime: idealNext,
        explanation: '${hours}h interval from last dose ($lastTimeStr) → $nextTimeStr',
        isOverlapWarning: false,
      );
    } else {
      // The ideal time has already passed; recommend the nearest upcoming safe boundary
      final roundedNow = DateTime(referenceNow.year, referenceNow.month, referenceNow.day, referenceNow.hour, (referenceNow.minute >= 30 ? 30 : 0));
      return (
        recommendedTime: roundedNow,
        explanation: 'Due now (${hours}h elapsed since $lastTimeStr)',
        isOverlapWarning: false,
      );
    }
  }
}

