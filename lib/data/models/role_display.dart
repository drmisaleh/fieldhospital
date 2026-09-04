/// Resolves a dynamic role id to its human-readable name.
///
/// Role names live in the `roles` table, which only the auth layer fetches, but
/// role ids are rendered all over the widget tree (`user.role.displayName`).
/// Rather than give every call site an [AuthController] — or keep a second,
/// hardcoded copy of the role list in the model layer, which is what this
/// replaced — the auth layer registers a [resolver] here once and the extension
/// below reads through it.
///
/// With no resolver registered (unit tests, or before the first roles fetch)
/// this degrades to capitalising the id rather than inventing a name.
class RoleDisplay {
  RoleDisplay._();

  /// Set by AuthController once the roles cache is populated.
  static String? Function(String roleId)? resolver;

  static String nameFor(String roleId) {
    if (roleId.isEmpty) return '';
    final resolved = resolver?.call(roleId);
    if (resolved != null && resolved.isNotEmpty) return resolved;
    return roleId[0].toUpperCase() + roleId.substring(1);
  }
}

extension RoleStringExtension on String? {
  /// Display name for a role id, from the live roles table when available.
  String get displayName {
    final value = this;
    if (value == null || value.isEmpty) return '';
    return RoleDisplay.nameFor(value);
  }
}
