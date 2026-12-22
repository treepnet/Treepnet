import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:treepnet/app/app.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:treepnet/map/geo_regions.dart';
import 'package:treepnet/map/region_search.dart';
import 'package:treepnet/onboarding/view/visited_regions_page.dart';
import 'package:user_repository/user_repository.dart';

class _MockAppBloc extends MockBloc<AppEvent, AppState> implements AppBloc {}

class _MockUsers extends Mock implements UserRepository {}

/// The intro's region search: its results, tapped, mark a region. Each sits
/// on its own Material over the list's grey: on the grey alone, a tap's
/// ripple was hidden, and Flutter (3.50 on) reports that as an error in
/// debug builds ("ListTile background color or ink splashes may be
/// invisible").
void main() {
  testWidgets('results show, with no error about their ripple', (tester) async {
    final app = _MockAppBloc();
    whenListen(
      app,
      const Stream<AppState>.empty(),
      initialState: const AppState.authenticated(User(id: 'me')),
    );
    await tester.runAsync(() async {
      await GeoRegions.instance.load();
      await prepareRegionSearch();
    });
    await tester.pumpWidget(
      BlocProvider<AppBloc>.value(
        value: app,
        child: RepositoryProvider<UserRepository>.value(
          value: _MockUsers(),
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('en'),
            home: Scaffold(body: VisitedRegionsPage()),
          ),
        ),
      ),
    );
    // The regions' outlines (loaded above) reach the page.
    for (var i = 0; i < 5 && find.byType(TextField).evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
    }
    await tester.enterText(find.byType(TextField), 'Tashkent');
    await tester.pump();
    expect(find.byType(ListTile), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 2));
  });
}
