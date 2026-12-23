import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:treepnet/app/app.dart';
import 'package:user_repository/user_repository.dart';

class _MockAppBloc extends MockBloc<AppEvent, AppState> implements AppBloc {}

/// The app opens on Trends, and signing in, finishing the intro and a link
/// from outside the app land there too.
void main() {
  late _MockAppBloc app;
  late GoRouter router;

  void signedIn(User user) => whenListen(
    app,
    const Stream<AppState>.empty(),
    initialState: AppState.authenticated(user),
  );

  setUp(() {
    app = _MockAppBloc();
    // Signed in, done with the intro.
    signedIn(
      const User(id: 'me', username: 'me', onboardedAt: '2026-01-01T00:00:00Z'),
    );
    router = AppRouter(app).router;
    addTearDown(router.dispose);
  });

  /// Where the router sends [location] (null: it stays).
  Future<String?> redirectOf(WidgetTester tester, String location) async {
    await tester.pumpWidget(const SizedBox());
    final uri = Uri.parse(location);
    return router.configuration.topRedirect(
      tester.element(find.byType(SizedBox)),
      GoRouterState(
        router.configuration,
        uri: uri,
        matchedLocation: uri.path,
        fullPath: uri.path,
        pathParameters: const {},
        pageKey: const ValueKey('state'),
      ),
    );
  }

  test('Trends is the start', () {
    expect(AppRouter.startRoute, AppRoutes.timeline.route);
    expect(
      router.routeInformationProvider.value.uri.path,
      AppRoutes.timeline.route,
    );
  });

  testWidgets('signed in on the sign-in page: to Trends', (tester) async {
    expect(await redirectOf(tester, AppRoutes.auth.route), '/timeline');
  });

  testWidgets('done with the intro: to Trends', (tester) async {
    expect(await redirectOf(tester, AppRoutes.onboarding.route), '/timeline');
  });

  testWidgets('a link from outside, or a bare "/": to Trends', (tester) async {
    expect(await redirectOf(tester, '/'), '/timeline');
    expect(await redirectOf(tester, '/invite/someone'), '/timeline');
  });

  testWidgets('Home and the other pages stay where they are', (tester) async {
    expect(await redirectOf(tester, AppRoutes.feed.route), isNull);
    expect(await redirectOf(tester, AppRoutes.timeline.route), isNull);
  });

  testWidgets('signed out: the sign-in page, as ever', (tester) async {
    whenListen(
      app,
      const Stream<AppState>.empty(),
      initialState: const AppState.unauthenticated(),
    );
    expect(await redirectOf(tester, AppRoutes.timeline.route), '/auth');
  });
}
