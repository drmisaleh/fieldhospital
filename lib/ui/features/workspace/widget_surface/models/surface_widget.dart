import 'package:flutter/widgets.dart';

import '../../../../../data/models/surface_layout.dart';

/// Everything about a surface widget except its body.
///
/// Split out from [SurfaceWidget] so that the layout controller, the store and
/// the packing algorithm can work with widget metadata without knowing what
/// arguments the surface hands its bodies — see
/// docs/customisable-widget-surfaces-design.md §3.1. Without this split, the
/// type parameter would spread all the way into the persistence layer, which
/// has no business holding it.
abstract class SurfaceWidgetMeta {
  /// Stable key, persisted in every saved layout that places this widget.
  ///
  /// Never rename one: a rename orphans every layout naming the old id.
  /// Retiring an id is safe — reconciliation drops placements it cannot
  /// resolve.
  String get id;

  /// Name in the gallery and on the edit-mode frame.
  ///
  /// Read mode does not render it. The bodies draw their own headers, and a
  /// second title above each card would be noise.
  String get title;

  /// One line in the gallery saying what is inside.
  String get subtitle;

  IconData get icon;

  int get defaultColSpan;
  int get minColSpan;
  int get maxColSpan;

  int get defaultRowSpan;
  int get minRowSpan;
  int get maxRowSpan;

  /// Single permission code required to see this widget, or null if ungated.
  String? get permission;

  /// Any one of these permissions is enough. Empty means no such requirement.
  List<String> get anyPermission;

  /// Roles this widget is meant for. **Advisory only** — it orders the gallery
  /// and helps author defaults. Permissions do the gating; this does not.
  Set<String>? get suitsRoles;

  /// False for a widget a clinician must not be able to take off the surface.
  /// See §3.10 of the design doc, which records the reason per widget.
  bool get removable;

  /// Held at position 0 at full width, with no drag handle. At most one widget
  /// per surface sets this.
  bool get pinnedFirst;

  /// May be placed more than once, each placement carrying its own instance id.
  bool get repeatable;

  /// Held to exactly `rowSpan` units tall, rather than treating that as a
  /// minimum.
  ///
  /// Set it when the body needs a bounded height to lay itself out — anything
  /// using `Expanded` or `MainAxisAlignment.spaceBetween` does, and throws
  /// without one. The body is responsible for its own scrolling if its content
  /// can exceed that height: the grid cannot know whether scrolling a given card
  /// is sensible.
  bool get clampToRowSpan;

  /// Whether this widget has any permission requirement at all.
  bool get isGated => permission != null || anyPermission.isNotEmpty;

  /// The placement this widget gets when it is added from the gallery, or when
  /// a default names it without a size.
  SurfacePlacement defaultPlacement({String? instanceId}) => SurfacePlacement(
        widgetId: id,
        instanceId: instanceId,
        colSpan: pinnedFirst ? kSurfaceColumns : defaultColSpan,
        rowSpan: defaultRowSpan,
      );

  /// Brings [span] inside this widget's own limits, then inside the surface's.
  int clampColSpan(int span) =>
      span.clamp(minColSpan, maxColSpan).clamp(1, kSurfaceColumns);

  int clampRowSpan(int span) => span.clamp(minRowSpan, maxRowSpan);
}

/// One widget a surface can show, with the body that draws it.
///
/// Modelled on `ChartSection` (lib/ui/features/patient/widgets/charts/
/// chart_sections.dart): a descriptor rather than an enum, so a surface can
/// gain a widget without anyone editing a switch that lists them all.
class SurfaceWidget<A> implements SurfaceWidgetMeta {
  @override
  final String id;
  @override
  final String title;
  @override
  final String subtitle;
  @override
  final IconData icon;

  @override
  final int defaultColSpan;
  @override
  final int minColSpan;
  @override
  final int maxColSpan;

  @override
  final int defaultRowSpan;
  @override
  final int minRowSpan;
  @override
  final int maxRowSpan;

  @override
  final String? permission;
  @override
  final List<String> anyPermission;
  @override
  final Set<String>? suitsRoles;

  @override
  final bool removable;
  @override
  final bool pinnedFirst;
  @override
  final bool repeatable;
  @override
  final bool clampToRowSpan;

  /// Whether there is anything to show right now. A widget answering false is
  /// left out of the grid entirely rather than rendering an empty card — which
  /// is where the sections' own `SizedBox.shrink()` early returns moved to.
  final bool Function(A args)? visibleWhen;

  /// Draws the widget.
  ///
  /// [context] is inside the surface's own widget tree, which matters: the
  /// encounter bodies read `PatientScope.of(context)` and call `Get.find`
  /// during build. It must never be built off-tree — not for measurement, not
  /// for a drag preview. See §5.4 of the design doc.
  ///
  /// The returned widget must render correctly at any width its span can buy it,
  /// and on a row it shares with another card — which widgets sit side by side
  /// is the clinician's choice, not the author's. It does not need a computable
  /// intrinsic height: the grid deliberately never measures a body. See the
  /// correction under §3.5 of the design doc for why.
  final Widget Function(BuildContext context, A args) build;

  const SurfaceWidget({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.build,
    this.defaultColSpan = kSurfaceColumns,
    this.minColSpan = 1,
    this.maxColSpan = kSurfaceColumns,
    this.defaultRowSpan = 1,
    this.minRowSpan = 1,
    this.maxRowSpan = 24,
    this.permission,
    this.anyPermission = const [],
    this.suitsRoles,
    this.removable = true,
    this.pinnedFirst = false,
    this.repeatable = false,
    this.clampToRowSpan = false,
    this.visibleWhen,
  });

  @override
  bool get isGated => permission != null || anyPermission.isNotEmpty;

  @override
  SurfacePlacement defaultPlacement({String? instanceId}) => SurfacePlacement(
        widgetId: id,
        instanceId: instanceId,
        colSpan: pinnedFirst ? kSurfaceColumns : defaultColSpan,
        rowSpan: defaultRowSpan,
      );

  @override
  int clampColSpan(int span) =>
      span.clamp(minColSpan, maxColSpan).clamp(1, kSurfaceColumns);

  @override
  int clampRowSpan(int span) => span.clamp(minRowSpan, maxRowSpan);
}

/// A surface's widget set and defaults, without its argument type.
///
/// This is the view the layout controller and the sign-in priming code hold, so
/// that neither needs to know what a given surface hands its bodies.
abstract class SurfaceRegistryMeta {
  /// Persisted identifier for this surface, e.g. `encounter_overview`.
  String get surfaceKey;

  /// Human name, used in edit-mode copy ("Customising Overview").
  String get displayName;

  List<SurfaceWidgetMeta> get metas;

  /// Starting arrangement per role id. Keyed by `String` rather than an enum
  /// because roles are rows in `public.roles`: an admin can create one at
  /// runtime, and it must fall through to [universalDefault] rather than fail.
  Map<String, List<SurfacePlacement>> get roleDefaults;

  /// The arrangement for a role with no entry in [roleDefaults]. Required, not
  /// optional, precisely because of the runtime-created role above.
  List<SurfacePlacement> get universalDefault;

  SurfaceWidgetMeta? metaById(String id);

  /// The widget pinned to the top, if this surface has one.
  SurfaceWidgetMeta? get pinnedMeta;

  /// Widgets that must never be absent from a layout.
  Iterable<SurfaceWidgetMeta> get nonRemovableMetas;

  /// The arrangement [roleId] starts with.
  ///
  /// Falls through role default -> universal default -> every widget in
  /// declaration order. That last step is what lets a new surface work with no
  /// default authored at all.
  List<SurfacePlacement> defaultFor(String? roleId) {
    final byRole = roleId == null ? null : roleDefaults[roleId];
    if (byRole != null && byRole.isNotEmpty) return byRole;
    if (universalDefault.isNotEmpty) return universalDefault;
    return metas.map((m) => m.defaultPlacement()).toList();
  }
}

/// A surface's widget set, with bodies.
abstract class SurfaceRegistry<A> extends SurfaceRegistryMeta {
  List<SurfaceWidget<A>> get widgets;

  SurfaceWidget<A>? byId(String id);

  @override
  List<SurfaceWidgetMeta> get metas => widgets;

  @override
  SurfaceWidgetMeta? metaById(String id) => byId(id);

  @override
  SurfaceWidgetMeta? get pinnedMeta {
    for (final w in widgets) {
      if (w.pinnedFirst) return w;
    }
    return null;
  }

  @override
  Iterable<SurfaceWidgetMeta> get nonRemovableMetas =>
      widgets.where((w) => !w.removable);
}

/// Every registered surface, by key.
///
/// The one place a new surface has to be announced. Sign-in priming walks this
/// list, so a surface added here has its saved layout fetched before anyone
/// opens it.
abstract class SurfaceRegistries {
  static final List<SurfaceRegistryMeta> _all = <SurfaceRegistryMeta>[];

  static List<SurfaceRegistryMeta> get all => List.unmodifiable(_all);

  /// Registering the same key twice replaces the earlier entry, so a hot
  /// reload or a test re-registering a surface does not accumulate duplicates.
  static void register(SurfaceRegistryMeta registry) {
    _all.removeWhere((r) => r.surfaceKey == registry.surfaceKey);
    _all.add(registry);
  }

  static SurfaceRegistryMeta? byKey(String surfaceKey) {
    for (final r in _all) {
      if (r.surfaceKey == surfaceKey) return r;
    }
    return null;
  }

  /// For tests that need a known-empty index.
  static void clear() => _all.clear();
}
