import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:posts_repository/posts_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:treepnet/app/app.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:treepnet/map/geo_regions.dart';
import 'package:treepnet/map/globe_view.dart';
import 'package:treepnet/map/location_picker_map.dart';

import '../feed/helpers/globe_harness.dart';

/// The globe a post's place is picked on (the Plus tab's): stars round it,
/// as round Trends' globe.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async => GeoRegions.instance.load());

  testWidgets("the picker's globe has stars round it", (tester) async {
    SharedPreferences.setMockInitialValues({});
    final harness = GlobeHarness();
    final posts = harness.posts;
    when(
      () => posts.visitedRegionCountsOf(
        userId: 'me',
        withStories: any(named: 'withStories'),
      ),
    ).thenAnswer((_) => Stream.value(const {}));
    when(
      () => posts.visitedPointsOf(userId: 'me'),
    ).thenAnswer((_) => Stream.value(const []));
    when(
      () => posts.storyPointsOf(userId: 'me'),
    ).thenAnswer((_) => Stream.value(const []));

    await tester.pumpWidget(
      BlocProvider<AppBloc>.value(
        value: harness.app,
        child: RepositoryProvider<PostsRepository>.value(
          value: posts,
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('en'),
            home: LocationPickerPage(),
          ),
        ),
      ),
    );
    // Its map loaded: the region data (loaded once, outside the test's
    // clock) answers on the real one.
    for (var i = 0; i < 20 && find.byType(GlobeView).evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 50));
    }

    final globe = tester.widget<GlobeView>(find.byType(GlobeView));
    expect(globe.starry, isTrue);
    // The globe's own delayed work (its region labels) runs out.
    await tester.pump(const Duration(seconds: 1));
  });
}
