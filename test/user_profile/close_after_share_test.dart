import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:treepnet/app/app.dart';
import 'package:treepnet/user_profile/widgets/user_profile_create_post.dart';

/// The app's shape: tabs in a shell (Home, and Profile never opened yet) and
/// the publish page over them on the root navigator.
({GoRouter router, StatefulNavigationShell Function() shell}) _app() {
  final root = GlobalKey<NavigatorState>();
  StatefulNavigationShell? shell;
  final router = GoRouter(
    navigatorKey: root,
    initialLocation: AppRoutes.feed.route,
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          shell = navigationShell;
          return Scaffold(body: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.feed.route,
                name: AppRoutes.feed.name,
                builder: (context, state) => const Text('home'),
                routes: [
                  GoRoute(
                    path: 'publish',
                    parentNavigatorKey: root,
                    builder: (context, state) => Builder(
                      builder: (context) => Scaffold(
                        body: TextButton(
                          // As Share does: off to the tab, then closed.
                          onPressed: () {
                            shell!.goBranch(1, initialLocation: true);
                            closeAfterShare(context);
                          },
                          child: const Text('share'),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/profile',
                builder: (context, state) => const Text('profile'),
              ),
            ],
          ),
        ],
      ),
    ],
  );
  return (router: router, shell: () => shell!);
}

void main() {
  testWidgets('Share closes the page on its way to a tab never opened yet', (
    tester,
  ) async {
    final app = _app();
    addTearDown(app.router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: app.router));
    unawaited(app.router.push('${AppRoutes.feed.route}/publish'));
    await tester.pumpAndSettle();
    expect(find.text('share'), findsOneWidget);

    await tester.tap(find.text('share'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('share'), findsNothing);
    expect(find.text('profile'), findsOneWidget);
    expect(app.shell().currentIndex, 1);
  });

  testWidgets('and to one opened before', (tester) async {
    final app = _app();
    addTearDown(app.router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: app.router));
    app.shell().goBranch(1);
    await tester.pumpAndSettle();
    app.shell().goBranch(0);
    await tester.pumpAndSettle();
    unawaited(app.router.push('${AppRoutes.feed.route}/publish'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('share'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('share'), findsNothing);
    expect(find.text('profile'), findsOneWidget);
  });
}
