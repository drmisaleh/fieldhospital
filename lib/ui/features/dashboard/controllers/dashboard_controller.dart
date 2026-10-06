import 'dart:async';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/routes/app_routes.dart';
import '../../../../app/routes/app_router.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/services/auth_service.dart';
import '../../../../data/services/database_service.dart';
import '../../../../data/services/device_settings.dart';
import '../../auth/controllers/auth_controller.dart';

class DashboardController extends GetxController {
  final DatabaseService _db = Get.find<DatabaseService>();
  bool _streamsBound = false;

  final RxList<ClinicalService> allEncounters = <ClinicalService>[].obs;
  final RxList<LabActionOrder> allLabRequests = <LabActionOrder>[].obs;
  final RxList<RadiologyActionOrder> allRadiologyRequests =
      <RadiologyActionOrder>[].obs;
  final RxInt currentTabIndex = 0.obs;
  final RxBool isSidebarCollapsed = false.obs;

  /// Adopts the saved sidebar state once the settings have loaded.
  Worker? _sidebarLoadWorker;
  Worker? _readerWorker;

  StreamSubscription<List<ClinicalService>>? _encountersSub;
  StreamSubscription<List<LabActionOrder>>? _labSub;
  StreamSubscription<List<RadiologyActionOrder>>? _radiologySub;
  StreamSubscription<dynamic>? _authSub;

  // Preserved portal state across navigation
  DateTime erSelectedDate = DateTime.now();
  ErTriageLevel? erSelectedTriageFilter;
  String erSearchQuery = '';
  double erScrollOffset = 0.0;

  DateTime? otSelectedDay = DateTime.now();
  double otScrollOffset = 0.0;

  DateTime opdSelectedDate = DateTime.now();
  String? opdSelectedClinicId;
  String opdSearchQuery = '';
  double opdScrollOffset = 0.0;

  String? inpatientSelectedWardId;
  String inpatientSearchQuery = '';
  double inpatientScrollOffset = 0.0;

  // Memoized reactive stats counts
  final RxInt _activeAdmissionsCount = 0.obs;
  final RxInt _opdVisitsTodayCount = 0.obs;
  final RxInt _erVisitsTodayCount = 0.obs;
  final RxInt _scheduledDaycareTodayCount = 0.obs;
  final RxInt _daycareAdmissionsTodayCount = 0.obs;
  final RxInt _newAdmissionsTodayCount = 0.obs;
  final RxInt _newAdmissionsYesterdayCount = 0.obs;
  final RxInt _dischargesTodayCount = 0.obs;
  final RxInt _dischargesYesterdayCount = 0.obs;
  final RxInt _opdVisitsMonthCount = 0.obs;
  final RxInt _erVisitsMonthCount = 0.obs;
  final RxInt _admissionsMonthCount = 0.obs;

  @override
  void onInit() {
    super.onInit();
    _rememberSidebar();

    // Streams query Supabase tables gated by `auth.uid() is not null` RLS
    // policies. This controller is registered permanent at app boot (see
    // InitialBinding), which runs before Supabase's session restore/login
    // completes, so binding unconditionally here would seed every stream
    // from an unauthenticated (RLS-empty) select that never gets re-run —
    // wait for a real session before subscribing.
    final authService = Get.find<AuthService>();
    if (authService.currentUser != null) {
      _bindDataStreams();
    }
    // Encounters and orders are read per department (20261026100000,
    // 20261029100000): what the last person was allowed to see is not what
    // the next one is.
    if (Get.isRegistered<AuthController>()) {
      _readerWorker = Get.find<AuthController>().everReader((_) {
        if (!_streamsBound) return;
        allEncounters.clear();
        allLabRequests.clear();
        allRadiologyRequests.clear();
        _recalculateStats();
        _bindDataStreams();
      });
    }
    _authSub = authService.onAuthStateChanged.listen((user) {
      if (user != null) {
        if (!_streamsBound) _bindDataStreams();
      } else {
        _unbindDataStreams();
        allEncounters.clear();
        allLabRequests.clear();
        allRadiologyRequests.clear();
        // The encounters listener recalculates on every emission, but a logout
        // clears the list without one; without this the signed-out dashboard
        // keeps the last user's counts.
        _recalculateStats();
      }
    });
  }

  void _bindDataStreams() {
    _unbindDataStreams();
    _streamsBound = true;

    _encountersSub = _db.getAllEncountersStream().listen(
      (encs) {
        allEncounters.assignAll(encs);
        _recalculateStats();
      },
      onError: (Object e, StackTrace s) {
        debugPrint('DashboardController: encounters stream error: $e');
      },
    );

    _labSub = _db.getAllLabRequestsStream().listen(
      allLabRequests.assignAll,
      onError: (Object e, StackTrace s) {
        debugPrint('DashboardController: lab requests stream error: $e');
      },
    );

    _radiologySub = _db.getAllRadiologyRequestsStream().listen(
      allRadiologyRequests.assignAll,
      onError: (Object e, StackTrace s) {
        debugPrint('DashboardController: radiology requests stream error: $e');
      },
    );
  }

  void _unbindDataStreams() {
    _encountersSub?.cancel();
    _labSub?.cancel();
    _radiologySub?.cancel();
    _encountersSub = null;
    _labSub = null;
    _radiologySub = null;
    _streamsBound = false;
  }

  @override
  void onClose() {
    _sidebarLoadWorker?.dispose();
    _readerWorker?.dispose();
    _unbindDataStreams();
    _authSub?.cancel();
    super.onClose();
  }

  void _recalculateStats() {
    final todayRange = getCurrentHospitalDayRange();
    final yesterdayRange = getYesterdayHospitalDayRange();
    final monthRange = getCurrentHospitalMonthRange();

    int activeAdm = 0;
    int opdToday = 0;
    int erToday = 0;
    int daycareSchToday = 0;
    int daycareAdmToday = 0;
    int newAdmToday = 0;
    int newAdmYesterday = 0;
    int dischToday = 0;
    int dischYesterday = 0;
    int opdMonth = 0;
    int erMonth = 0;
    int admMonth = 0;

    for (final e in allEncounters) {
      if (e.type == ServiceType.admission && e.dischargeDateTime == null) {
        activeAdm++;
      }

      if (e.type == ServiceType.opd) {
        // Visits that happened: a booking is not a visit until the patient
        // arrives, and a no-show or a cancellation never is one.
        final attended = switch (e.opdState) {
          OpdVisitState.waiting ||
          OpdVisitState.inConsultation ||
          OpdVisitState.done => true,
          _ => false,
        };
        if (attended && _isWithinRange(e.timestamp, todayRange)) opdToday++;
        if (attended && _isWithinRange(e.timestamp, monthRange)) opdMonth++;
      } else if (e.type == ServiceType.er) {
        if (_isWithinRange(e.timestamp, todayRange)) erToday++;
        if (_isWithinRange(e.timestamp, monthRange)) erMonth++;
      } else if (e.type == ServiceType.admission) {
        if (_isWithinRange(e.timestamp, monthRange)) admMonth++;

        if (e.isDaycare == true) {
          if (e.isAdmissionScheduled == true &&
              _isWithinRange(e.admissionDateTime, todayRange)) {
            daycareSchToday++;
          } else if (e.isAdmissionScheduled != true &&
              _isWithinRange(e.timestamp, todayRange)) {
            daycareAdmToday++;
          }
        } else {
          if (_isWithinRange(e.admissionDateTime, todayRange)) newAdmToday++;
          if (_isWithinRange(e.admissionDateTime, yesterdayRange)) {
            newAdmYesterday++;
          }
        }

        if (_isWithinRange(e.dischargeDateTime, todayRange)) dischToday++;
        if (_isWithinRange(e.dischargeDateTime, yesterdayRange)) {
          dischYesterday++;
        }
      }
    }

    _activeAdmissionsCount.value = activeAdm;
    _opdVisitsTodayCount.value = opdToday;
    _erVisitsTodayCount.value = erToday;
    _scheduledDaycareTodayCount.value = daycareSchToday;
    _daycareAdmissionsTodayCount.value = daycareAdmToday;
    _newAdmissionsTodayCount.value = newAdmToday;
    _newAdmissionsYesterdayCount.value = newAdmYesterday;
    _dischargesTodayCount.value = dischToday;
    _dischargesYesterdayCount.value = dischYesterday;
    _opdVisitsMonthCount.value = opdMonth;
    _erVisitsMonthCount.value = erMonth;
    _admissionsMonthCount.value = admMonth;
  }

  void changeTab(int index, [BuildContext? context]) {
    currentTabIndex.value = index;
    String route = Routes.DASHBOARD;
    switch (index) {
      case 0:
        route = Routes.DASHBOARD;
        break;
      case 1:
        route = Routes.PATIENTS;
        break;
      case 2:
        route = Routes.OPD_PORTAL;
        break;
      case 3:
        route = Routes.ER_PORTAL;
        break;
      case 4:
        route = Routes.OT_PORTAL;
        break;
      case 5:
        route = Routes.INPATIENT_PORTAL;
        break;
      case 6:
        route = Routes.SETTINGS;
        break;
      case 7:
        route = Routes.LAB_PORTAL;
        break;
      case 8:
        route = Routes.RADIOLOGY_PORTAL;
        break;
      case 9:
        route = Routes.USER_MANAGEMENT;
        break;
      case 10:
        route = Routes.ROSTER;
        break;
      case 11:
        route = Routes.ROSTER_CONFIG;
        break;
      case 12:
        route = Routes.PHARMACY_PORTAL;
        break;
      case 13:
        route = Routes.PATHWAYS_PORTAL;
        break;
      case 16:
        route = Routes.PHYSIO_PORTAL;
        break;
      case 17:
        route = Routes.MHPSS_PORTAL;
        break;
      case 18:
        route = Routes.RESULTS_INBOX;
        break;
      case 14:
        route = Routes.BLOOD_BANK;
        break;
      case 15:
        route = Routes.MCI_PORTAL;
        break;
    }

    if (context != null) {
      context.go(route);
    } else {
      AppRouter.router.go(route);
    }
  }

  /// The sidebar button. This is the one change that is remembered: a
  /// clinician who put the sidebar away wants it away next time, whereas
  /// the collapse that opening a chart does (see [collapseSidebar]) says
  /// nothing about what they want at the next launch.
  void toggleSidebar() {
    isSidebarCollapsed.toggle();
    if (Get.isRegistered<DeviceSettings>()) {
      Get.find<DeviceSettings>().setSidebarCollapsed(isSidebarCollapsed.value);
    }
  }

  /// Start the sidebar the way this device's clinician last set it.
  ///
  /// The settings load from disk after this controller is registered, so the
  /// saved state is adopted when they arrive rather than read now. Nothing
  /// saved keeps the default.
  void _rememberSidebar() {
    if (!Get.isRegistered<DeviceSettings>()) return;
    final settings = Get.find<DeviceSettings>();

    void adopt() {
      final saved = settings.sidebarCollapsed.value;
      if (saved != null && saved != isSidebarCollapsed.value) {
        isSidebarCollapsed.value = saved;
      }
    }

    if (settings.loaded.value) {
      adopt();
    } else {
      _sidebarLoadWorker = ever(settings.loaded, (bool loaded) {
        if (!loaded) return;
        adopt();
        _sidebarLoadWorker?.dispose();
        _sidebarLoadWorker = null;
      });
    }
  }

  void collapseSidebar() {
    if (!isSidebarCollapsed.value) {
      isSidebarCollapsed.value = true;
    }
  }

  void expandSidebar() {
    if (isSidebarCollapsed.value) {
      isSidebarCollapsed.value = false;
    }
  }

  // --- Hospital Day & Month Boundary Helpers ---

  DateTimeRange getHospitalDayRange(DateTime date) {
    // Hospital day starts at 8:00 AM on 'date' and ends at 8:00 AM the next day
    final start = DateTime(date.year, date.month, date.day, 8, 0);
    // Field arithmetic, as the surgery controller does: adding a Duration
    // is elapsed time, which lands an hour off 08:00 on a clock-change day.
    final end = DateTime(date.year, date.month, date.day + 1, 8, 0);
    return DateTimeRange(start: start, end: end);
  }

  DateTimeRange getCurrentHospitalDayRange() {
    final now = DateTime.now();
    if (now.hour < 8) {
      return getHospitalDayRange(now.subtract(const Duration(days: 1)));
    } else {
      return getHospitalDayRange(now);
    }
  }

  DateTimeRange getYesterdayHospitalDayRange() {
    final current = getCurrentHospitalDayRange();
    return DateTimeRange(
      start: current.start.subtract(const Duration(days: 1)),
      end: current.start,
    );
  }

  DateTimeRange getCurrentHospitalMonthRange() {
    final now = DateTime.now();
    DateTime startMonth = DateTime(now.year, now.month, 1, 8, 0);
    if (now.day == 1 && now.hour < 8) {
      startMonth = DateTime(now.year, now.month - 1, 1, 8, 0);
    }
    DateTime endMonth = DateTime(
      startMonth.year,
      startMonth.month + 1,
      1,
      8,
      0,
    );
    return DateTimeRange(start: startMonth, end: endMonth);
  }

  bool _isWithinRange(DateTime? time, DateTimeRange range) {
    if (time == null) return false;
    return time.isAtSameMomentAs(range.start) ||
        (time.isAfter(range.start) && time.isBefore(range.end));
  }

  // --- Getters for dashboard stats ---

  int get activeAdmissionsCount => _activeAdmissionsCount.value;
  int get opdVisitsTodayCount => _opdVisitsTodayCount.value;
  int get erVisitsTodayCount => _erVisitsTodayCount.value;
  int get scheduledDaycareTodayCount => _scheduledDaycareTodayCount.value;
  int get daycareAdmissionsTodayCount => _daycareAdmissionsTodayCount.value;
  int get newAdmissionsTodayCount => _newAdmissionsTodayCount.value;
  int get newAdmissionsYesterdayCount => _newAdmissionsYesterdayCount.value;
  int get dischargesTodayCount => _dischargesTodayCount.value;
  int get dischargesYesterdayCount => _dischargesYesterdayCount.value;
  int get opdVisitsMonthCount => _opdVisitsMonthCount.value;
  int get erVisitsMonthCount => _erVisitsMonthCount.value;
  int get admissionsMonthCount => _admissionsMonthCount.value;
}
