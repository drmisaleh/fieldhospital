import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import '../../app/routes/app_routes.dart';
import '../../data/models/app_permissions.dart';
import '../features/auth/controllers/auth_controller.dart';

/// A declarative authorization gate that renders [child] if the current user
/// has the specified permission(s), or [fallback] if unauthorized.
class Authorized extends StatelessWidget {
  final String? permission;
  final List<String>? anyPermissions;
  final List<String>? allPermissions;
  final Widget child;
  final Widget? fallback;

  /// Renders a full "not authorized" screen instead of collapsing to nothing.
  final bool asPage;

  const Authorized({
    super.key,
    this.permission,
    this.anyPermissions,
    this.allPermissions,
    required this.child,
    this.fallback,
  })  : asPage = false,
        assert(
          permission != null || anyPermissions != null || allPermissions != null,
          'Must provide at least one of permission, anyPermissions, or allPermissions',
        );

  /// Page-level gate for a whole route.
  ///
  /// Route redirects bounce the user to the dashboard with no explanation,
  /// which reads as a broken link rather than a denial. For form and action
  /// routes this renders an explicit message instead, and it still covers any
  /// route the redirect table happens to miss.
  const Authorized.page({
    super.key,
    this.permission,
    this.anyPermissions,
    this.allPermissions,
    required this.child,
  })  : asPage = true,
        fallback = null,
        assert(
          permission != null || anyPermissions != null || allPermissions != null,
          'Must provide at least one of permission, anyPermissions, or allPermissions',
        );

  @override
  Widget build(BuildContext context) {
    final authCtrl = Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;
    if (authCtrl == null) {
      return _denied(context);
    }

    return Obx(() {
      bool isAllowed = false;

      if (permission != null) {
        isAllowed = authCtrl.can(permission!);
      } else if (anyPermissions != null && anyPermissions!.isNotEmpty) {
        isAllowed = authCtrl.canAny(anyPermissions!);
      } else if (allPermissions != null && allPermissions!.isNotEmpty) {
        isAllowed = authCtrl.canAll(allPermissions!);
      }

      if (isAllowed) {
        return child;
      }
      // A page gate waits rather than accusing the user of lacking a permission
      // we simply have not fetched yet.
      if (asPage && !authCtrl.permissionsReady) {
        return const Scaffold(
          body: Center(child: CircularProgressIndicator()),
        );
      }
      return _denied(context);
    });
  }

  Widget _denied(BuildContext context) {
    if (!asPage) return fallback ?? const SizedBox.shrink();

    final labels = <String>[
      if (permission != null) AppPermissions.getLabel(permission!),
      ...?anyPermissions?.map(AppPermissions.getLabel),
      ...?allPermissions?.map(AppPermissions.getLabel),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Not Authorized')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_outline,
                  size: 48, color: Theme.of(context).colorScheme.outline),
              const SizedBox(height: 16),
              Text(
                'You do not have permission to open this screen.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (labels.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'Requires: ${labels.join(', ')}',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: () => context.go(Routes.DASHBOARD),
                icon: const Icon(Icons.arrow_back),
                label: const Text('Back to Dashboard'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
