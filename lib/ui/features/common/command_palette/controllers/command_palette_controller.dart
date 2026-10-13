import 'dart:async';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:fieldhospital/data/services/live_feeds.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:fieldhospital/app/routes/app_router.dart';
import 'package:fieldhospital/app/routes/app_routes.dart';
import 'package:fieldhospital/data/models/app_permissions.dart';
import 'package:fieldhospital/data/models/patient.dart';
import 'package:fieldhospital/data/services/service_provider.dart';
import 'package:fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:fieldhospital/ui/features/patient/widgets/discharge_encounter_dialog.dart';
import 'package:fieldhospital/ui/features/dashboard/widgets/schedule_visit_dialog.dart';
import '../config/command_palette_config.dart';
import '../models/command_item.dart';
import '../services/command_registry_service.dart';
import '../../../../../app/routes/app_links.dart';

class CommandPaletteController extends GetxController {
  final textEditingController = TextEditingController();
  final searchQuery = ''.obs;
  final selectedIndex = 0.obs;
  final isLoading = false.obs;

  // Flattened list of commands currently displayed
  final displayedCommands = <CommandItem>[].obs;

  // Grouped map for UI sections
  final groupedCommands = <CommandCategory, List<CommandItem>>{}.obs;

  // Context summary banner
  final currentContextSummary = ''.obs;

  // Cached patients for ultra-fast matching
  List<Patient> _cachedPatients = [];
  StreamSubscription? _patientsSub;

  @override
  void onInit() {
    super.onInit();
    _listenToPatientsCache();
    debounce(searchQuery, (_) => _filterAndRecompute(), time: const Duration(milliseconds: 100));
  }

  @override
  void onClose() {
    _patientsSub?.cancel();
    textEditingController.dispose();
    super.onClose();
  }

  void _listenToPatientsCache() {
    // The shared register, not a stream of our own: PatientController reopens
    // it for each reader (20261029100000), and a private stream opened under
    // one person would keep serving their patients to the next.
    if (Get.isRegistered<PatientController>()) {
      final register = Get.find<PatientController>().patients;
      _cachedPatients = register.toList();
      _patientsSub = register.listen((list) => _cachedPatients = list);
      return;
    }
    if (!Get.isRegistered<ServiceProvider>()) return;
    try {
      final sp = Get.find<ServiceProvider>();
      _patientsSub = LiveSubscription('Patients', () => sp.db.getPatientsStream(), (list) {
        _cachedPatients = list;
      });
    } catch (_) {}
  }

  /// Opens or resets the palette when invoked.
  void openPalette() {
    textEditingController.clear();
    searchQuery.value = '';
    selectedIndex.value = 0;
    _filterAndRecompute();
  }

  /// Evaluates the active route and gathers contextual + global + search commands.
  void _filterAndRecompute() {
    final query = searchQuery.value.trim();
    final BuildContext? context = AppRouter.rootNavigatorKey.currentContext;

    final List<CommandItem> items = [];

    // 1. Resolve Contextual Commands based on active route
    final contextualItems = _resolveContextualCommands(context);
    items.addAll(contextualItems);

    // 2. Resolve Dynamic Registered Contextual Providers
    if (context != null) {
      final registry = CommandRegistryService.to;
      items.addAll(registry.getRegisteredContextualCommands(context));
    }

    // 3. Resolve Global Navigation & System Commands
    if (context != null) {
      final registry = CommandRegistryService.to;
      final navItems = registry.getGlobalNavigationCommands(
        context,
        navigate: (route) {
          context.go(route);
        },
      );
      items.addAll(navItems);
    }

    // 4. Resolve Patient Search Results (if matching query or "@" mode)
    //
    // Searching every patient is the directory by another door, and choosing
    // a result opens the chart, so it needs both.
    if (_can(AppPermissions.accessPatientDirectory) &&
        _can(AppPermissions.viewPatientChart)) {
      items.addAll(_resolvePatientResults(query));
    }

    // 5. Apply prefix filters & text query
    List<CommandItem> filtered;
    if (query.isEmpty) {
      filtered = items;
    } else if (query.startsWith('>')) {
      // Actions & Navigation only
      final actionQuery = query.substring(1).trim();
      filtered = items.where((c) =>
          c.category != CommandCategory.patient && c.matches(actionQuery)).toList();
    } else if (query.startsWith('@')) {
      // Patients only
      final patientQuery = query.substring(1).trim();
      filtered = items.where((c) =>
          c.category == CommandCategory.patient && c.matches(patientQuery)).toList();
    } else {
      filtered = items.where((c) => c.matches(query)).toList();
    }

    // 6. Sort and group by Category order
    // A total order: List.sort is not stable, so equal keys reshuffled the
    // items inside a category on every keystroke.
    filtered.sort((a, b) {
      if (a.category.order != b.category.order) {
        return a.category.order.compareTo(b.category.order);
      }
      return a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });

    displayedCommands.assignAll(filtered);

    // Build grouped map
    final Map<CommandCategory, List<CommandItem>> grouped = {};
    for (final item in filtered) {
      grouped.putIfAbsent(item.category, () => []).add(item);
    }
    groupedCommands.assignAll(grouped);

    // Keep selectedIndex within bounds
    if (selectedIndex.value >= displayedCommands.length) {
      selectedIndex.value = (displayedCommands.isNotEmpty ? displayedCommands.length - 1 : 0);
    }
  }

  /// Who a context action is for, as a clinician checks it: name and record
  /// number, never the row id. An id names nobody, so acting on "Encounter
  /// #5eed6100-..." left no way to see it was the right patient.
  String? _patientLabel(String patientId) {
    final patient = Get.isRegistered<PatientController>()
        ? Get.find<PatientController>().patients.firstWhereOrNull((p) => p.id == patientId)
        : null;
    return patient == null ? null : '${patient.name} · ${patient.mrnLabel}';
  }

  String _encounterLabel(String encounterId) {
    final encounter = Get.isRegistered<DashboardController>()
        ? Get.find<DashboardController>().allEncounters.firstWhereOrNull((e) => e.id == encounterId)
        : null;
    return (encounter == null ? null : _patientLabel(encounter.patientId)) ?? 'this visit';
  }

  /// Resolves contextual actions based on the current GoRouter path & query parameters.
  List<CommandItem> _resolveContextualCommands(BuildContext? context) {
    if (context == null) return [];

    final List<CommandItem> items = [];
    try {
      final state = GoRouterState.of(context);
      final path = state.uri.path;
      final pathParams = state.pathParameters;
      final queryParams = state.uri.queryParameters;

      final encounterId = pathParams['encounterId'] ??
          pathParams['erEncounterId'] ??
          queryParams['encounterId'];
      final patientId = pathParams['patientId'] ?? queryParams['patientId'];
      final surgeryId = pathParams['id'];

      // --- ENCOUNTER CONTEXT ---
      if (encounterId != null && encounterId.isNotEmpty) {
        final who = _encounterLabel(encounterId);
        currentContextSummary.value = who == 'this visit' ? 'This visit' : who;
        items.addAll([
          CommandItem(
            id: 'ctx_enc_vitals',
            title: 'Record Vital Signs',
            subtitle: 'Add BP, Pulse, SpO2, Temp for $who',
            icon: LucideIcons.heartPulse,
            category: CommandCategory.contextual,
            trailingBadge: 'Active Encounter',
            badgeColor: const Color(0xFF10B981),
            keywords: const ['vital', 'vitals', 'bp', 'heart rate', 'temperature', 'pulse', 'spo2'],
            shortcut: 'V',
            onExecute: () {
              context.push(AppLinks.encounterVitals(encounterId));
            },
          ),
          CommandItem(
            id: 'ctx_enc_note',
            title: 'Write a Clinical Note',
            subtitle: 'Open the notes tab to write a progress note, assessment, or consultation',
            icon: LucideIcons.fileText,
            category: CommandCategory.contextual,
            trailingBadge: 'Active Encounter',
            badgeColor: const Color(0xFF3B82F6),
            keywords: const ['note', 'soap', 'entry', 'doctor', 'nurse', 'progress', 'clinical'],
            shortcut: 'N',
            onExecute: () {
              context.push(AppLinks.clinicalEntry(encounterId: encounterId));
            },
          ),
          CommandItem(
            id: 'ctx_enc_anthropometric',
            title: 'Record Anthropometric Measurements',
            subtitle: 'Add Weight, Height, MUAC, and BMI charts',
            icon: LucideIcons.scale,
            category: CommandCategory.contextual,
            trailingBadge: 'Active Encounter',
            badgeColor: const Color(0xFF8B5CF6),
            keywords: const ['anthropometric', 'weight', 'height', 'muac', 'growth', 'bmi'],
            onExecute: () {
              context.push(AppLinks.encounterAnthropometrics(encounterId));
            },
          ),
          CommandItem(
            id: 'ctx_enc_discharge',
            title: 'Discharge / End Visit',
            subtitle: 'Carry out the disposition order, or order it first',
            icon: LucideIcons.logOut,
            category: CommandCategory.contextual,
            trailingBadge: 'Active Encounter',
            badgeColor: const Color(0xFFEF4444),
            keywords: const ['discharge', 'end visit', 'disposition', 'transfer', 'triage out'],
            onExecute: () {
              // Every visit ends by carrying out a disposition order.
              final encounter = Get.isRegistered<DashboardController>()
                  ? Get.find<DashboardController>()
                      .allEncounters
                      .firstWhereOrNull((e) => e.id == encounterId)
                  : null;
              if (encounter == null) {
                context.push(
                  AppLinks.encounter(encounterId, tab: EncounterTab.disposition),
                );
                return;
              }
              DischargeEncounterDialog.begin(context, encounter: encounter);
            },
          ),
        ]);
      } else if (patientId != null && patientId.isNotEmpty) {
        // --- PATIENT PROFILE CONTEXT ---
        currentContextSummary.value = _patientLabel(patientId) ?? 'This patient';
        items.addAll([
          CommandItem(
            id: 'ctx_patient_new_encounter',
            title: 'Start New Clinical Encounter',
            subtitle: 'Admit or triage patient into ER, OPD, or Inpatient',
            icon: LucideIcons.plusCircle,
            category: CommandCategory.contextual,
            trailingBadge: 'Patient Context',
            badgeColor: const Color(0xFF3B82F6),
            keywords: const ['encounter', 'visit', 'new', 'admit', 'triage'],
            onExecute: () {
              // The encounter form, given no type, files an outpatient visit
              // with no clinic; the booking dialog asks for the clinic and
              // the attending.
              final patient = Get.isRegistered<PatientController>()
                  ? Get.find<PatientController>()
                      .patients
                      .firstWhereOrNull((p) => p.id == patientId)
                  : null;
              if (patient != null) {
                showScheduleOpdVisitDialog(context, patient: patient);
              } else {
                context.push(AppLinks.newEncounter(patientId));
              }
            },
          ),
          CommandItem(
            id: 'ctx_patient_timeline',
            title: 'View Encounter History',
            subtitle: 'Every visit and admission, on the patient page',
            icon: LucideIcons.history,
            category: CommandCategory.contextual,
            trailingBadge: 'Patient Context',
            badgeColor: const Color(0xFF6366F1),
            keywords: const ['timeline', 'history', 'longitudinal', 'record'],
            onExecute: () {
              context.push(AppLinks.patient(patientId));
            },
          ),
          CommandItem(
            id: 'ctx_patient_anthropometrics',
            title: 'View Growth & Anthropometrics History',
            subtitle: 'Weight, Height, and Growth percentiles',
            icon: LucideIcons.scale,
            category: CommandCategory.contextual,
            trailingBadge: 'Patient Context',
            badgeColor: const Color(0xFF8B5CF6),
            keywords: const ['weight', 'height', 'growth', 'muac'],
            onExecute: () {
              context.push(AppLinks.patientAnthropometrics(patientId));
            },
          ),
        ]);
      } else if (path.contains(Routes.OT_PORTAL) || surgeryId != null) {
        // --- SURGERY / OT PORTAL CONTEXT ---
        currentContextSummary.value = 'Operating Theatre (OT)';
        items.addAll([
          CommandItem(
            id: 'ctx_ot_schedule',
            title: 'Schedule New Surgical Operation',
            subtitle: 'Book operating room, surgeon, and anaesthesia team',
            icon: LucideIcons.calendarPlus,
            category: CommandCategory.contextual,
            trailingBadge: 'OT Portal',
            badgeColor: const Color(0xFF0D9488),
            keywords: const ['surgery', 'operation', 'book', 'schedule', 'ot', 'theatre'],
            onExecute: () {
              context.go(Routes.OT_PORTAL);
            },
          ),
        ]);
      } else {
        currentContextSummary.value = '';
      }
    } catch (_) {}

    return items;
  }

  bool _can(String permission) =>
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().can(permission);

  /// Searches cached patients matching the query.
  List<CommandItem> _resolvePatientResults(String query) {
    if (_cachedPatients.isEmpty) return [];

    final cleanQuery = query.startsWith('@') ? query.substring(1).trim() : query.trim();
    if (cleanQuery.isEmpty && !query.startsWith('@')) {
      return [];
    }

    final lower = cleanQuery.toLowerCase();
    final matchingPatients = _cachedPatients.where((p) {
      if (p.createdViaRapidIntake) return false;
      if (cleanQuery.isEmpty) return true;
      return p.matchesSearch(lower) || p.id.toLowerCase().contains(lower);
    }).take(CommandPaletteConfig.maxPatientSearchResults).toList();

    final BuildContext? context = AppRouter.rootNavigatorKey.currentContext;

    return matchingPatients.map((p) {
      final genderAge = '${p.gender.displayName}, ${p.age} yrs';
      final identifiers = [
        p.mrnLabel,
        if (p.nationalId.isNotEmpty) 'ID: ${p.nationalId}',
      ].join(' • ');

      return CommandItem(
        id: 'patient_${p.id}',
        title: p.name,
        subtitle: '$genderAge • $identifiers',
        icon: LucideIcons.userCheck,
        category: CommandCategory.patient,
        trailingBadge: 'Patient',
        badgeColor: const Color(0xFF14B8A6),
        keywords: [p.name, p.nationalId, if (p.mrn != null) p.mrn!, p.id],
        onExecute: () {
          if (context != null) {
            context.push(AppLinks.patient(p.id));
          }
        },
      );
    }).toList();
  }

  /// Keyboard interaction helpers
  void moveSelectionDown() {
    if (displayedCommands.isEmpty) return;
    if (selectedIndex.value < displayedCommands.length - 1) {
      selectedIndex.value++;
    } else {
      selectedIndex.value = 0; // Wrap around
    }
  }

  void moveSelectionUp() {
    if (displayedCommands.isEmpty) return;
    if (selectedIndex.value > 0) {
      selectedIndex.value--;
    } else {
      selectedIndex.value = displayedCommands.length - 1; // Wrap around
    }
  }

  void executeSelected(BuildContext dialogContext) {
    if (displayedCommands.isEmpty) return;
    if (selectedIndex.value >= 0 && selectedIndex.value < displayedCommands.length) {
      final item = displayedCommands[selectedIndex.value];
      Navigator.of(dialogContext).pop();
      item.onExecute();
    }
  }
}
