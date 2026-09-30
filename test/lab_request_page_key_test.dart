// Two of a patient's lab requests, opened in two tabs, showed the same one.
// go_router keys a page by its route pattern, so every `/lab-portal/:id`
// shared a page, and the form reads its request once, when first built.
// The page is now keyed by the request; the radiology detail likewise.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_routes.dart';

Map<String, GoRoute> _allRoutes() {
  final out = <String, GoRoute>{};
  void walk(List<RouteBase> routes) {
    for (final r in routes) {
      if (r is GoRoute) out[r.path] = r;
      walk(r.routes);
    }
  }

  walk(AppRouter.router.configuration.routes);
  return out;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Page<dynamic>> pageFor(WidgetTester tester, String path, String id) async {
    final route = _allRoutes()[path]!;
    final config = AppRouter.router.configuration;
    final location = path.replaceFirst(':requestId', id);
    final state = GoRouterState(
      config,
      uri: Uri.parse(location),
      matchedLocation: location,
      fullPath: path,
      pathParameters: {'requestId': id},
      pageKey: ValueKey(path),
    );
    late BuildContext context;
    await tester.pumpWidget(Builder(builder: (c) {
      context = c;
      return const SizedBox();
    }));
    return route.pageBuilder!(context, state);
  }

  testWidgets('each lab request is its own page', (tester) async {
    const path = '${Routes.LAB_PORTAL}/:requestId';
    final a = await pageFor(tester, path, 'req-a');
    final b = await pageFor(tester, path, 'req-b');
    expect(a.key, AppRouter.labRequestPageKey('req-a'));
    expect(b.key, AppRouter.labRequestPageKey('req-b'));
    expect(a.key, isNot(equals(b.key)));
    expect(a.key, isNot(equals(const ValueKey(path))),
        reason: 'the route pattern is what every request used to share');
  });

  testWidgets('each radiology request is its own page', (tester) async {
    const path = '${Routes.RADIOLOGY_PORTAL}/:requestId';
    final a = await pageFor(tester, path, 'req-a');
    final b = await pageFor(tester, path, 'req-b');
    expect(a.key, AppRouter.radiologyRequestPageKey('req-a'));
    expect(a.key, isNot(equals(b.key)));
  });
}
