import 'dart:convert';
import 'clinical_service.dart';
import 'master_data_audit_event.dart';
import 'opd_quick_order.dart';
import '../../app/utils/app_datetime_utils.dart';

class OutpatientClinic {
  final String id;
  final String name;
  final String code;
  final List<int> availableDays; // 1 = Monday, 7 = Sunday (matching DateTime.weekday)
  final String startTime; // e.g. "08:00"
  final String endTime; // e.g. "14:00"
  final String? attendingDoctor;
  final String? location;
  final bool isActive;
  final DateTime createdAt;
  final List<MasterDataAuditEvent> history;

  /// The service line that runs this clinic (e.g. Maternity); null for a
  /// general clinic.
  final String? serviceLineId;

  /// The one-tap orders its consultation screen offers (quick_orders), in
  /// the order they are shown.
  final List<OpdQuickOrder> quickOrders;

  /// How many visits the clinic takes in a day (daily_capacity); null for
  /// no limit. Booking past it is warned about, not refused.
  final int? dailyCapacity;

  OutpatientClinic({
    required this.id,
    required this.name,
    required this.code,
    required this.availableDays,
    required this.startTime,
    required this.endTime,
    this.attendingDoctor,
    this.location,
    this.isActive = true,
    required this.createdAt,
    this.history = const [],
    this.serviceLineId,
    this.quickOrders = const [],
    this.dailyCapacity,
  });

  static const List<String> dayNames = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday'
  ];

  static const List<String> shortDayNames = [
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun'
  ];

  String get formattedDays {
    if (availableDays.isEmpty) return 'No days assigned';
    final sorted = List<int>.from(availableDays)..sort();
    return sorted.map((d) => shortDayNames[(d - 1) % 7]).join(', ');
  }

  String get formattedHours {
    return '$startTime - $endTime';
  }

  bool operatesOn(DateTime date) {
    if (availableDays.isEmpty) return true; // If none set, treat as available
    return availableDays.contains(date.weekday);
  }

  /// Finds the next date starting from [fromDate] that aligns with one of [availableDays].
  /// Preserves the hours/minutes of [fromDate] if possible.
  DateTime getNextAvailableDate(DateTime fromDate) {
    if (availableDays.isEmpty) return fromDate;
    
    DateTime candidate = fromDate;
    for (int i = 0; i < 7; i++) {
      if (availableDays.contains(candidate.weekday)) {
        return candidate;
      }
      candidate = candidate.add(const Duration(days: 1));
    }
    return fromDate;
  }

  /// [day] at the clinic's opening time, or at [day]'s own time when
  /// [startTime] is not "HH:mm".
  DateTime openingOn(DateTime day) {
    final parts = startTime.trim().split(':');
    final h = parts.length == 2 ? int.tryParse(parts[0]) : null;
    final m = parts.length == 2 ? int.tryParse(parts[1]) : null;
    if (h == null || m == null || h > 23 || m > 59) return day;
    return DateTime(day.year, day.month, day.day, h, m);
  }

  /// The first day on or after [from] the clinic runs, at its opening time:
  /// when a return visit is booked for.
  DateTime nextSessionFrom(DateTime from) => openingOn(getNextAvailableDate(from));

  /// The clinic's visits on [day] among [encounters]: booked or arrived, by
  /// the day they were booked for (or happened, for a walk-in). A cancelled
  /// visit frees its place; a no-show had it.
  int visitsOn(DateTime day, Iterable<ClinicalService> encounters) {
    bool sameDay(DateTime d) => d.year == day.year && d.month == day.month && d.day == day.day;
    return encounters
        .where((e) =>
            e.type == ServiceType.opd &&
            e.clinicId == id &&
            e.cancelledAt == null &&
            sameDay(e.bookedFor ?? e.timestamp))
        .length;
  }

  /// Whether [day] already has as many visits as the clinic takes.
  bool isFullOn(DateTime day, Iterable<ClinicalService> encounters) {
    final cap = dailyCapacity;
    return cap != null && visitsOn(day, encounters) >= cap;
  }

  /// The first day from [from] that the clinic runs and is not full, at its
  /// opening time, looking [horizon] days ahead; null when none is.
  DateTime? nextDayWithSpace(
    DateTime from,
    Iterable<ClinicalService> encounters, {
    int horizon = 60,
  }) {
    final visits = encounters.toList();
    var day = DateTime(from.year, from.month, from.day);
    for (var i = 0; i < horizon; i++) {
      if (operatesOn(day) && !isFullOn(day, visits)) return openingOn(day);
      day = DateTime(day.year, day.month, day.day + 1);
    }
    return null;
  }

  OutpatientClinic copyWith({
    String? id,
    String? name,
    String? code,
    List<int>? availableDays,
    String? startTime,
    String? endTime,
    String? attendingDoctor,
    String? location,
    bool? isActive,
    DateTime? createdAt,
    List<MasterDataAuditEvent>? history,
    String? serviceLineId,
    bool clearServiceLineId = false,
    List<OpdQuickOrder>? quickOrders,
    int? dailyCapacity,
    bool clearDailyCapacity = false,
  }) {
    return OutpatientClinic(
      id: id ?? this.id,
      name: name ?? this.name,
      code: code ?? this.code,
      availableDays: availableDays ?? this.availableDays,
      startTime: startTime ?? this.startTime,
      endTime: endTime ?? this.endTime,
      attendingDoctor: attendingDoctor ?? this.attendingDoctor,
      location: location ?? this.location,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
      history: history ?? this.history,
      serviceLineId: clearServiceLineId ? null : (serviceLineId ?? this.serviceLineId),
      quickOrders: quickOrders ?? this.quickOrders,
      dailyCapacity: clearDailyCapacity ? null : (dailyCapacity ?? this.dailyCapacity),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'code': code,
      'availableDays': availableDays,
      'startTime': startTime,
      'endTime': endTime,
      'attendingDoctor': attendingDoctor,
      'location': location,
      'isActive': isActive,
      'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      'history': history.map((e) => e.toMap()).toList(),
      'serviceLineId': serviceLineId,
      'quickOrders': quickOrders.map((q) => q.toMap()).toList(),
      'dailyCapacity': dailyCapacity,
    };
  }

  factory OutpatientClinic.fromMap(Map<String, dynamic> map, {String? docId}) {
    final rawDays = map['availableDays'] ?? map['available_days'];
    List<int> parsedDays = [];
    if (rawDays is List) {
      parsedDays = rawDays.map((e) => (e as num).toInt()).toList();
    }

    final rawHistory = map['history'];
    List<MasterDataAuditEvent> parsedHistory = [];
    if (rawHistory is List) {
      parsedHistory = rawHistory
          .whereType<Map>()
          .map((e) => MasterDataAuditEvent.fromMap(Map<String, dynamic>.from(e)))
          .toList();
    }

    return OutpatientClinic(
      id: docId ?? map['id'] ?? '',
      name: map['name'] ?? '',
      code: map['code'] ?? '',
      availableDays: parsedDays,
      startTime: map['startTime'] ?? map['start_time'] ?? '08:00',
      endTime: map['endTime'] ?? map['end_time'] ?? '16:00',
      attendingDoctor: map['attendingDoctor'] ?? map['attending_doctor'],
      location: map['location'],
      isActive: map['isActive'] ?? map['is_active'] ?? true,
      createdAt: AppDateTimeUtils.parseToLocalRequired(map['createdAt'] ?? map['created_at']),
      history: parsedHistory,
      serviceLineId: map['serviceLineId'] ?? map['service_line_id'],
      quickOrders: OpdQuickOrder.listFrom(map['quickOrders'] ?? map['quick_orders']),
      dailyCapacity: (map['dailyCapacity'] ?? map['daily_capacity'] as Object?) is num
          ? ((map['dailyCapacity'] ?? map['daily_capacity']) as num).toInt()
          : null,
    );
  }

  String toJson() => json.encode(toMap());

  factory OutpatientClinic.fromJson(String source) =>
      OutpatientClinic.fromMap(json.decode(source));
}
