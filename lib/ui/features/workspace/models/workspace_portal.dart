import 'package:flutter/widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/routes/app_routes.dart';
import '../../../../data/models/app_permissions.dart';

/// A department's portal: a worklist screen that opens as a tab in the strip.
///
/// One table for the sidebar entry and the tab, so the two cannot drift apart
/// in name, icon or the permission that opens them.
@immutable
class WorkspacePortal {
  /// Root path. Locations under it that name a record or a chart
  /// (`/lab-portal/:id`, `/er-portal/:encounterId`) are not the portal.
  final String path;

  /// Sidebar entry.
  final String label;

  /// Tab title. Shorter than [label]: every tab in the strip is a portal or a
  /// patient, so "Portal" says nothing there.
  final String tabLabel;

  /// Suffix of a service line's entry for this portal ("Maternity OPD"), for
  /// the portals a service line scopes. Null for the others.
  final String? lineLabel;

  final IconData icon;
  final String permission;

  /// Other permissions that open it too: the radiology portal's Ultrasound
  /// view is the doctors who perform ultrasound's (20261224300001).
  final List<String> alsoOpenedBy;

  const WorkspacePortal({
    required this.path,
    required this.label,
    required this.tabLabel,
    required this.icon,
    required this.permission,
    this.lineLabel,
    this.alsoOpenedBy = const [],
  });

  /// Whether someone holding the permissions [can] answers for may open it.
  bool openableBy(bool Function(String permission) can) =>
      can(permission) || alsoOpenedBy.any(can);

  static const opd = WorkspacePortal(
    path: Routes.OPD_PORTAL,
    label: 'OPD Portal',
    tabLabel: 'OPD',
    lineLabel: 'OPD',
    icon: LucideIcons.clipboardList,
    permission: AppPermissions.accessOpdPortal,
  );
  static const er = WorkspacePortal(
    path: Routes.ER_PORTAL,
    label: 'ER Portal',
    tabLabel: 'ER',
    lineLabel: 'ER',
    icon: LucideIcons.stethoscope,
    permission: AppPermissions.accessErPortal,
  );
  static const mci = WorkspacePortal(
    path: Routes.MCI_PORTAL,
    label: 'Mass Casualty (MCI)',
    tabLabel: 'MCI',
    icon: LucideIcons.shieldAlert,
    permission: AppPermissions.accessErPortal,
  );
  static const ot = WorkspacePortal(
    path: Routes.OT_PORTAL,
    label: 'OT Portal',
    tabLabel: 'OT',
    icon: LucideIcons.scissors,
    permission: AppPermissions.accessOtPortal,
  );
  static const inpatient = WorkspacePortal(
    path: Routes.INPATIENT_PORTAL,
    label: 'Inpatient Portal',
    tabLabel: 'Inpatient',
    lineLabel: 'Ward',
    icon: LucideIcons.hotel,
    permission: AppPermissions.accessInpatientPortal,
  );
  static const pathways = WorkspacePortal(
    path: Routes.PATHWAYS_PORTAL,
    label: 'Pathways',
    tabLabel: 'Pathways',
    icon: LucideIcons.milestone,
    permission: AppPermissions.accessInpatientPortal,
  );
  static const physio = WorkspacePortal(
    path: Routes.PHYSIO_PORTAL,
    label: 'Physiotherapy',
    tabLabel: 'Physiotherapy',
    icon: LucideIcons.activity,
    permission: AppPermissions.accessPhysioPortal,
  );
  static const mhpss = WorkspacePortal(
    path: Routes.MHPSS_PORTAL,
    label: 'MHPSS',
    tabLabel: 'MHPSS',
    icon: LucideIcons.heartHandshake,
    permission: AppPermissions.accessMhpssPortal,
  );
  static const lab = WorkspacePortal(
    path: Routes.LAB_PORTAL,
    label: 'Laboratory Portal',
    tabLabel: 'Laboratory',
    icon: LucideIcons.beaker,
    permission: AppPermissions.accessLabPortal,
  );
  static const radiology = WorkspacePortal(
    path: Routes.RADIOLOGY_PORTAL,
    label: 'Radiology Portal',
    tabLabel: 'Radiology',
    icon: LucideIcons.eye,
    permission: AppPermissions.accessRadiologyPortal,
    alsoOpenedBy: [AppPermissions.performUltrasound],
  );
  static const pharmacy = WorkspacePortal(
    path: Routes.PHARMACY_PORTAL,
    label: 'Pharmacy Portal',
    tabLabel: 'Pharmacy',
    icon: LucideIcons.pill,
    permission: AppPermissions.accessPharmacyPortal,
  );
  static const bloodBank = WorkspacePortal(
    path: Routes.BLOOD_BANK,
    label: 'Blood Bank',
    tabLabel: 'Blood Bank',
    icon: LucideIcons.droplet,
    permission: AppPermissions.accessBloodBank,
  );

  static const all = [
    opd,
    er,
    mci,
    ot,
    inpatient,
    pathways,
    physio,
    mhpss,
    lab,
    radiology,
    pharmacy,
    bloodBank,
  ];

  /// The portal whose root is [path], e.g. `/lab-portal`.
  static WorkspacePortal? forPath(String path) {
    for (final portal in all) {
      if (portal.path == path) return portal;
    }
    return null;
  }

  /// The portal a tab key from [keyFor] names.
  static WorkspacePortal? forKey(String key) => forPath(Uri.parse(key).path);

  /// Service line a tab key is scoped to, or null for the general portal.
  static String? lineOf(String key) {
    final line = Uri.parse(key).queryParameters['line'];
    return line == null || line.isEmpty ? null : line;
  }

  /// Identity of the tab [location] belongs to, or null when it is not under
  /// a portal. A service line's entry ("Maternity OPD") is a tab of its own,
  /// because the portal reads its line filter once, on opening; every other
  /// query parameter is the tab's own state.
  ///
  /// Callers rule out record and chart locations first: `/lab-portal/r1` is
  /// under the Laboratory portal's root but is a lab request's tab.
  static String? keyFor(String location) {
    final uri = Uri.parse(location);
    final segments = uri.pathSegments;
    if (segments.isEmpty) return null;
    final portal = forPath('/${segments.first}');
    if (portal == null) return null;
    final line = uri.queryParameters['line'];
    return line == null || line.isEmpty
        ? portal.path
        : Uri(path: portal.path, queryParameters: {'line': line}).toString();
  }
}
