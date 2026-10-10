import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:icrc_fieldhospital/app/routes/app_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_routes.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/switch_user_controller.dart';
import 'package:icrc_fieldhospital/ui/features/auth/widgets/switch_user_panel.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import '../models/command_item.dart';
import '../../../dashboard/widgets/settings_sections.dart';
import '../../../patient/widgets/profile/find_patient_by_code_dialog.dart';

typedef ContextualCommandsProvider = List<CommandItem> Function(BuildContext context);

/// Central in-memory registry for global commands and view-specific contextual providers.
class CommandRegistryService extends GetxService {
  static CommandRegistryService get to =>
      Get.isRegistered<CommandRegistryService>()
          ? Get.find<CommandRegistryService>()
          : Get.put(CommandRegistryService(), permanent: true);

  final Map<String, ContextualCommandsProvider> _contextualProviders = {};

  /// Register a dynamic command provider for a specific view or controller scope.
  void registerProvider(String key, ContextualCommandsProvider provider) {
    _contextualProviders[key] = provider;
  }

  /// Remove a dynamic command provider when the view/controller is disposed.
  void unregisterProvider(String key) {
    _contextualProviders.remove(key);
  }

  /// Collects all registered contextual commands.
  List<CommandItem> getRegisteredContextualCommands(BuildContext context) {
    final List<CommandItem> items = [];
    for (final provider in _contextualProviders.values) {
      try {
        items.addAll(provider(context));
      } catch (e) {
        debugPrint('[CommandRegistryService] Error resolving contextual provider: $e');
      }
    }
    return items;
  }

  /// Whether the current user may open [location], asked of the router's own
  /// section table so a "Go to" command can never offer a screen the router
  /// would bounce them from. A location the table does not gate is open.
  static bool mayOpen(String location) {
    final path = Uri.parse(location).path;
    if (AppRouter.sectionPermissionFor(path) == null) return true;
    return Get.isRegistered<AuthController>() &&
        AppRouter.mayOpenSection(path, Get.find<AuthController>().can);
  }

  /// "Go to Maternity ER" and the like: one per portal a service line has
  /// active units in. Lines are configuration, so these follow whatever an
  /// admin set up.
  List<CommandItem> _serviceLineCommands(Function(String) navigate) {
    if (!Get.isRegistered<PatientController>()) return const [];
    final ctrl = Get.find<PatientController>();
    final items = <CommandItem>[];
    for (final line in ctrl.serviceLines.where((l) => l.isActive)) {
      String link(String route) =>
          Uri(path: route, queryParameters: {'line': line.id}).toString();
      final names = [line.name.toLowerCase(), line.code.toLowerCase()];
      if (mayOpen(Routes.OPD_PORTAL) &&
          ctrl.outpatientClinics.any((c) => c.isActive && c.serviceLineId == line.id)) {
        items.add(CommandItem(
          id: 'nav_line_${line.id}_opd',
          title: 'Go to ${line.name} OPD',
          subtitle: '${line.name} outpatient clinics',
          icon: LucideIcons.stethoscope,
          category: CommandCategory.navigation,
          keywords: [...names, 'opd', 'clinic', 'outpatient'],
          onExecute: () => navigate(link(Routes.OPD_PORTAL)),
        ));
      }
      if (mayOpen(Routes.ER_PORTAL) &&
          ctrl.erRooms.any((r) => r.isActive && r.serviceLineId == line.id)) {
        items.add(CommandItem(
          id: 'nav_line_${line.id}_er',
          title: 'Go to ${line.name} ER',
          subtitle: '${line.name} emergency rooms and their patients',
          icon: LucideIcons.activity,
          category: CommandCategory.navigation,
          keywords: [...names, 'er', 'emergency', 'triage'],
          onExecute: () => navigate(link(Routes.ER_PORTAL)),
        ));
      }
      if (mayOpen(Routes.INPATIENT_PORTAL) &&
          ctrl.wards.any((w) => w.isActive && w.serviceLineId == line.id)) {
        items.add(CommandItem(
          id: 'nav_line_${line.id}_ward',
          title: 'Go to ${line.name} Ward',
          subtitle: '${line.name} wards, beds and outliers',
          icon: LucideIcons.bed,
          category: CommandCategory.navigation,
          keywords: [...names, 'ward', 'inpatient', 'beds'],
          onExecute: () => navigate(link(Routes.INPATIENT_PORTAL)),
        ));
      }
    }
    return items;
  }

  /// Base global navigation commands available throughout the system.
  List<CommandItem> getGlobalNavigationCommands(BuildContext context, {required Function(String) navigate}) {
    return [
      if (mayOpen(Routes.DASHBOARD))
        CommandItem(
          id: 'nav_dashboard',
          title: 'Go to Clinical Overview',
          subtitle: 'Key hospital metrics, active census, and census charts',
          icon: LucideIcons.layoutDashboard,
          category: CommandCategory.navigation,
          keywords: const ['overview', 'dashboard', 'home', 'census', 'stats'],
          shortcut: 'G O',
          onExecute: () => navigate(Routes.DASHBOARD),
        ),
      if (mayOpen(Routes.PATIENTS))
        CommandItem(
          id: 'nav_patients',
          title: 'Go to Patient Registry',
          subtitle: 'Search, register, and view all patient medical records',
          icon: LucideIcons.users,
          category: CommandCategory.navigation,
          keywords: const ['patients', 'list', 'registry', 'directory', 'chart'],
          shortcut: 'G P',
          onExecute: () => navigate(Routes.PATIENTS),
        ),
      if (mayOpen(Routes.UNIDENTIFIED))
        CommandItem(
          id: 'nav_unidentified',
          title: 'Go to Unidentified Patients',
          subtitle: 'Every patient not yet identified, from the ER, an MCI or a ward',
          icon: LucideIcons.userX,
          category: CommandCategory.navigation,
          keywords: const ['unidentified', 'unknown', 'alias', 'identify', 'casualty', 'mci'],
          onExecute: () => navigate(Routes.UNIDENTIFIED),
        ),
      if (mayOpen(Routes.PATIENTS))
        CommandItem(
          id: 'nav_find_by_code',
          title: 'Scan a Wristband or Tag',
          subtitle: 'Find whose band, MCI tag, MRN or alias this is, before opening the chart',
          icon: LucideIcons.scanLine,
          category: CommandCategory.navigation,
          keywords: const ['scan', 'wristband', 'band', 'barcode', 'qr', 'tag', 'mrn', 'alias', 'unknown'],
          onExecute: () => showFindPatientByCodeDialog(context),
        ),
      if (mayOpen(Routes.ER_PORTAL))
        CommandItem(
          id: 'nav_er',
          title: 'Go to Emergency Department (ER)',
          subtitle: 'ER triage queue, resus bays, and rapid admissions',
          icon: LucideIcons.activity,
          category: CommandCategory.navigation,
          keywords: const ['emergency', 'triage', 'er', 'trauma', 'resus', 'queue'],
          shortcut: 'G E',
          onExecute: () => navigate(Routes.ER_PORTAL),
        ),
      if (mayOpen(Routes.OPD_PORTAL))
        CommandItem(
          id: 'nav_opd',
          title: 'Go to Outpatient Department (OPD)',
          subtitle: 'General and specialized outpatient clinic queues',
          icon: LucideIcons.stethoscope,
          category: CommandCategory.navigation,
          keywords: const ['opd', 'clinic', 'consultation', 'outpatient'],
          shortcut: 'G C',
          onExecute: () => navigate(Routes.OPD_PORTAL),
        ),
      if (mayOpen(Routes.ROSTER))
        CommandItem(
          id: 'nav_roster',
          title: 'Go to Duty Roster',
          subtitle: 'Who is on duty now, upcoming shifts, and your own assignments',
          icon: LucideIcons.calendarClock,
          category: CommandCategory.navigation,
          keywords: const [
            'roster', 'duty', 'shift', 'rota', 'on call', 'schedule', 'staffing',
          ],
          shortcut: 'G D',
          onExecute: () => navigate(Routes.ROSTER),
        ),
      if (mayOpen(Routes.OT_PORTAL))
        CommandItem(
          id: 'nav_ot',
          title: 'Go to Operating Theatre (OT)',
          subtitle: 'Live surgical pipeline, booking calendar, and PACU',
          icon: LucideIcons.scissors,
          category: CommandCategory.navigation,
          keywords: const ['surgery', 'operation', 'ot', 'theatre', 'or', 'pacu'],
          shortcut: 'G S',
          onExecute: () => navigate(Routes.OT_PORTAL),
        ),
      if (mayOpen(Routes.INPATIENT_PORTAL))
        CommandItem(
          id: 'nav_inpatient',
          title: 'Go to Inpatient Wards',
          subtitle: 'Bed occupancy, ward transfers, and round management',
          icon: LucideIcons.bed,
          category: CommandCategory.navigation,
          keywords: const ['inpatient', 'wards', 'beds', 'admission', 'rounds'],
          shortcut: 'G W',
          onExecute: () => navigate(Routes.INPATIENT_PORTAL),
        ),
      if (mayOpen(Routes.PATHWAYS_PORTAL))
        CommandItem(
          id: 'nav_pathways',
          title: 'Go to Pathways',
          subtitle: 'Stoma takedown and prosthetic fitting waiting lists',
          icon: LucideIcons.milestone,
          category: CommandCategory.navigation,
          keywords: const [
            'pathways',
            'takedown',
            'stoma',
            'reversal',
            'stump',
            'amputation',
            'prosthetic',
            'waiting list',
          ],
          onExecute: () => navigate(Routes.PATHWAYS_PORTAL),
        ),
      if (mayOpen(Routes.PHYSIO_PORTAL))
        CommandItem(
          id: 'nav_physio',
          title: 'Go to Physiotherapy Portal',
          subtitle: 'Referrals waiting, the caseload, and what was done today',
          icon: LucideIcons.activity,
          category: CommandCategory.navigation,
          keywords: const [
            'physio',
            'physiotherapy',
            'rehab',
            'rehabilitation',
            'mobility',
            'walking',
            'caseload',
          ],
          onExecute: () => navigate(Routes.PHYSIO_PORTAL),
        ),
      if (mayOpen(Routes.MHPSS_PORTAL))
        CommandItem(
          id: 'nav_mhpss',
          title: 'Go to MHPSS Portal',
          subtitle: 'Psychosocial caseload, risk and referrals',
          icon: LucideIcons.heartHandshake,
          category: CommandCategory.navigation,
          keywords: const [
            'mhpss',
            'mental health',
            'psychosocial',
            'counselling',
            'counseling',
            'distress',
            'bereavement',
            'risk',
          ],
          onExecute: () => navigate(Routes.MHPSS_PORTAL),
        ),
      if (mayOpen(Routes.RESULTS_INBOX))
        CommandItem(
          id: 'nav_results_inbox',
          title: 'Go to Inbox: results, open visits, cosign',
          subtitle: 'Lab and imaging results waiting for sign-off, across patients',
          icon: LucideIcons.inbox,
          category: CommandCategory.navigation,
          keywords: const [
            'results',
            'inbox',
            'sign off',
            'review',
            'critical',
            'lab results',
          ],
          onExecute: () => navigate(Routes.RESULTS_INBOX),
        ),
      ..._serviceLineCommands(navigate),
      if (mayOpen(Routes.LAB_PORTAL))
        CommandItem(
          id: 'nav_lab',
          title: 'Go to Laboratory Portal',
          subtitle: 'Lab action orders, blood tests, and diagnostic results',
          icon: LucideIcons.flaskConical,
          category: CommandCategory.navigation,
          keywords: const ['lab', 'blood', 'chemistry', 'urinalysis', 'results'],
          shortcut: 'G L',
          onExecute: () => navigate(Routes.LAB_PORTAL),
        ),
      if (mayOpen(Routes.RADIOLOGY_PORTAL))
        CommandItem(
          id: 'nav_radiology',
          title: 'Go to Radiology Portal',
          subtitle: 'X-Ray, Ultrasound, CT diagnostics, and image orders',
          icon: LucideIcons.scan,
          category: CommandCategory.navigation,
          keywords: const ['radiology', 'xray', 'ultrasound', 'ct', 'imaging'],
          shortcut: 'G R',
          onExecute: () => navigate(Routes.RADIOLOGY_PORTAL),
        ),
      if (mayOpen(Routes.PHARMACY_PORTAL))
        CommandItem(
          id: 'nav_pharmacy',
          title: 'Go to Pharmacy Portal',
          subtitle: 'Active prescriptions across the hospital',
          icon: LucideIcons.pill,
          category: CommandCategory.navigation,
          keywords: const ['pharmacy', 'prescriptions', 'medication', 'drugs', 'dispensing'],
          onExecute: () => navigate(Routes.PHARMACY_PORTAL),
        ),
      if (mayOpen(Routes.SETTINGS))
        CommandItem(
          id: 'nav_settings',
          title: 'Go to Settings',
          subtitle: 'Clinics, wards, service lines, documentation and clinical rules',
          icon: LucideIcons.settings,
          category: CommandCategory.system,
          keywords: const ['settings', 'config', 'wards', 'clinics', 'admin'],
          onExecute: () => navigate(Routes.SETTINGS),
        ),
      // Each section opens on its own, so it can be gone to by name.
      if (mayOpen(Routes.SETTINGS))
        for (final section in SettingsSection.values)
          CommandItem(
            id: 'nav_settings_${section.slug}',
            title: 'Settings: ${section.label}',
            subtitle: section.group.label,
            icon: section.icon,
            category: CommandCategory.system,
            keywords: ['settings', 'config', ...section.label.toLowerCase().split(' ')],
            onExecute: () => navigate(section.location),
          ),
      CommandItem(
        id: 'nav_profile',
        title: 'View My User Profile',
        subtitle: 'Account details, credentials, and clinician role',
        icon: LucideIcons.user,
        category: CommandCategory.system,
        keywords: const ['profile', 'user', 'account', 'me'],
        onExecute: () => navigate('/profile'),
      ),
      CommandItem(
        id: 'sys_toggle_theme',
        title: 'Toggle Dark / Light Theme',
        subtitle: 'Switch application appearance mode',
        icon: LucideIcons.moon,
        category: CommandCategory.system,
        keywords: const ['theme', 'dark', 'light', 'mode', 'appearance', 'night'],
        onExecute: () {
          Get.changeThemeMode(
            Get.isDarkMode ? ThemeMode.light : ThemeMode.dark,
          );
        },
      ),
      if (Get.isRegistered<SwitchUserController>()) ...[
        CommandItem(
          id: 'sys_switch_user',
          title: 'Switch User',
          subtitle: 'Hand this device to a colleague: they scan their badge, everything stays open',
          icon: LucideIcons.repeat2,
          category: CommandCategory.system,
          keywords: const [
            'switch', 'user', 'badge', 'handover', 'hand over', 'change user', 'pin', 'scan',
          ],
          shortcut: '⇧⌘U',
          onExecute: () => showSwitchUserSheet(context),
        ),
        CommandItem(
          id: 'sys_lock_device',
          title: 'Lock This Device',
          subtitle: 'Cover the screen until a staff badge and PIN are presented',
          icon: LucideIcons.lockKeyhole,
          category: CommandCategory.system,
          keywords: const ['lock', 'away', 'secure', 'screen', 'badge'],
          onExecute: () => SwitchUserController.to.lockNow(),
        ),
      ],
      if (Get.isRegistered<AuthController>())
        CommandItem(
          id: 'sys_logout',
          title: 'Sign Out / Logout',
          subtitle: 'End your current session safely',
          icon: LucideIcons.logOut,
          category: CommandCategory.system,
          keywords: const ['logout', 'signout', 'exit', 'leave'],
          // The shared-device sign-out, not the bare auth logout: it clears
          // form drafts and flushes pending layout writes before the session
          // ends, the same as the Sign out button does.
          onExecute: () => Get.isRegistered<SwitchUserController>()
              ? SwitchUserController.to.signOut()
              : Get.find<AuthController>().logout(),
        ),
    ];
  }
}
