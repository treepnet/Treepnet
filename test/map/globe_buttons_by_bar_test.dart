import 'package:app_ui/app_ui.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:treepnet/app/app.dart';
import 'package:treepnet/home/home.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:treepnet/map/globe_view.dart';
import 'package:treepnet/navigation/navigation.dart';

class _MockAppBloc extends MockBloc<AppEvent, AppState> implements AppBloc {}

/// The globe's +, − and back buttons on Trends and the profile sit down by
/// the floating bottom bar: the last one beside the capsule, on its middle
/// line, wherever the bar is — lifted over Android's three system buttons
/// too, never under them — and the bar leaves their taps to them.
void main() {
  late _MockAppBloc app;

  setUp(() {
    HomeProvider().setPageController(PageController());
    app = _MockAppBloc();
    whenListen(
      app,
      const Stream<AppState>.empty(),
      initialState: const AppState.unauthenticated(),
    );
  });

  /// A tab page with the buttons, as the app's: under the real bar, the page
  /// running on beneath it, NavBarInset its room (as HomePage does).
  Future<void> pump(WidgetTester tester) async {
    final router = GoRouter(
      initialLocation: '/trends',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, shell) => Scaffold(
            extendBody: true,
            body: Builder(
              builder: (context) => NavBarInset(
                height: MediaQuery.paddingOf(context).bottom,
                child: MediaQuery.removePadding(
                  context: context,
                  removeBottom: true,
                  child: shell,
                ),
              ),
            ),
            bottomNavigationBar: BottomNavBar(navigationShell: shell),
          ),
          branches: [
            for (final path in ['/feed', '/trends', '/new', '/chat', '/me'])
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: path,
                    builder: (context, state) => Builder(
                      builder: (context) => Stack(
                        children: [
                          Positioned(
                            right: GlobeButtons.inset,
                            bottom: GlobeButtons.bottomBy(
                              NavBarInset.of(context),
                            ),
                            child: GlobeButtons(controller: GlobeController()),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      BlocProvider<AppBloc>.value(
        value: app,
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
        ),
      ),
    );
    await tester.pump();
  }

  /// A phone [systemBottom] tall at the bottom for its own bar (a home
  /// indicator, a gesture handle or the three buttons).
  void phone(WidgetTester tester, double systemBottom) {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    tester.view.viewPadding = FakeViewPadding(bottom: systemBottom * 3);
    tester.view.padding = FakeViewPadding(bottom: systemBottom * 3);
    addTearDown(tester.view.reset);
  }

  const screenHeight = 2340 / 3;

  Rect lastButton(WidgetTester tester) =>
      tester.getRect(find.byIcon(Icons.my_location));

  /// The middle line of the bar's capsule: its tabs' icons.
  double capsuleMiddle(WidgetTester tester) => tester
      .getCenter(
        find
            .descendant(
              of: find.byType(BottomNavBar),
              matching: find.byType(SvgPicture),
            )
            .first,
      )
      .dy;

  for (final (name, platform, system) in [
    ("iPhone's home indicator", TargetPlatform.iOS, 34.0),
    ("Android's gesture handle", TargetPlatform.android, 24.0),
    ("Android's three buttons (◁ ○ □)", TargetPlatform.android, 48.0),
  ]) {
    testWidgets('$name: the last button beside the capsule, on its middle '
        "line, clear of the phone's own bar; the bar leaves it its taps", (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      phone(tester, system);
      await pump(tester);

      final button = lastButton(tester);
      expect(button.center.dy, closeTo(capsuleMiddle(tester), 0.5));
      expect(button.bottom, lessThanOrEqualTo(screenHeight - system));
      // To the right of the capsule, not over it.
      const width = 1080 / 3;
      expect(button.right, width - GlobeButtons.inset);
      expect(
        button.left,
        greaterThan(width - BottomNavBar.sidePadding(width, tabCount: 3)),
      );
      // The bar takes no tap beside its capsule.
      for (final icon in [Icons.add, Icons.remove, Icons.my_location]) {
        expect(find.byIcon(icon).hitTestable(), findsOneWidget);
      }
      debugDefaultTargetPlatformOverride = null;
    });
  }

  test('no bar over the globe: the margin, as before', () {
    expect(GlobeButtons.bottomBy(0), GlobeButtons.inset);
  });
}
