import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:posts_repository/posts_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:treepnet/app/app.dart';
import 'package:treepnet/app/features/app_features.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:treepnet/map/geo_regions.dart';
import 'package:treepnet/navigation/tab_reselect.dart';
import 'package:treepnet/navigation/view/nav_bar_inset.dart';
import 'package:treepnet/user_profile/user_profile.dart';
import 'package:treepnet/user_profile/widgets/profile_photo_globe.dart';
import 'package:user_repository/user_repository.dart';

import '../feed/helpers/globe_harness.dart';

class _MockUserProfileBloc extends MockBloc<UserProfileEvent, UserProfileState>
    implements UserProfileBloc {}

/// The profile's refresh: a pull down from above the globe (not on it, and
/// only once the profile is back at its top), or the Profile tab tapped
/// again. It asks the server again for the wishlist, the one part of the
/// profile not kept live on the phone.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async => GeoRegions.instance.load());

  late GlobeHarness harness;
  late MockPostsRepository posts;
  late _MockUserProfileBloc profile;

  /// The wishlist's answers, one per asking.
  late List<StreamController<TravelMap>> asked;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    harness = GlobeHarness();
    posts = harness.posts;
    profile = _MockUserProfileBloc();
    when(() => profile.userId).thenReturn('author');
    when(() => profile.isOwner).thenReturn(true);
    whenListen(
      profile,
      const Stream<UserProfileState>.empty(),
      initialState: const UserProfileState.initial().copyWith(
        user: const User(id: 'author', username: 'author'),
        access: ProfileAccess.visible,
      ),
    );
    when(
      () => profile.userPostsRaw(limit: any(named: 'limit')),
    ).thenAnswer((_) => const Stream.empty());
    when(
      () => posts.postPinsOf(userId: 'author'),
    ).thenAnswer((_) => const Stream.empty());
    when(
      () => posts.visitedRegionCountsOf(
        userId: any(named: 'userId'),
        withStories: any(named: 'withStories'),
      ),
    ).thenAnswer((_) => const Stream.empty());
    when(
      () => harness.users.travelTierOf(userId: any(named: 'userId')),
    ).thenAnswer((_) => const Stream.empty());
    asked = [];
    when(() => posts.wishlistGlobeOf(userId: 'author')).thenAnswer((_) {
      final answer = StreamController<TravelMap>();
      asked.add(answer);
      return answer.stream;
    });
    // As on the server now: no stories, no posts grid (the globe alone).
    AppFeatures.off.value = {AppFeature.stories, AppFeature.profileGrid};
  });

  tearDown(() => AppFeatures.off.value = const {});

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<AppBloc>.value(value: harness.app),
          BlocProvider<UserProfileBloc>.value(value: profile),
        ],
        child: MultiRepositoryProvider(
          providers: [
            RepositoryProvider<PostsRepository>.value(value: posts),
            RepositoryProvider<UserRepository>.value(value: harness.users),
          ],
          child: AppFeaturesScope(
            child: const MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: Locale('en'),
              home: NavBarInset(
                height: 90,
                child: UserProfileView(
                  userId: 'author',
                  props: UserProfileProps.build(),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Finder spinner() => find.byType(RefreshProgressIndicator);

  /// Where the globe begins on screen (under the pinned top bar's overlap).
  double globeTop(WidgetTester tester) =>
      tester.getTopLeft(find.byType(ProfilePhotoGlobe)).dy +
      tester
          .widget<ProfilePhotoGlobe>(find.byType(ProfilePhotoGlobe))
          .padding
          .resolve(TextDirection.ltr)
          .top;

  /// A finger down at [from], [by] in small steps, then up.
  Future<void> drag(WidgetTester tester, Offset from, Offset by) async {
    final finger = await tester.startGesture(from);
    for (var i = 0; i < 20; i++) {
      await finger.moveBy(by / 20);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await finger.up();
    await tester.pump();
  }

  /// [ms] of frames, 16ms apart.
  Future<void> frames(WidgetTester tester, int ms) async {
    for (var t = 0; t < ms; t += 16) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  /// The outer (header's) scroll position.
  double headerScrolled(WidgetTester tester) => tester
      .state<NestedScrollViewState>(find.byType(NestedScrollView))
      .outerController
      .offset;

  /// Off the screen, past the spinner's last frames.
  Future<void> end(WidgetTester tester) async {
    for (final answer in asked) {
      unawaited(answer.close());
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('a pull down from above the globe: the spinner, the wishlist '
      'asked again, the spinner gone once it is in', (tester) async {
    await pump(tester);
    expect(asked, hasLength(1));
    final above = Offset(200, globeTop(tester) - 30);

    await drag(tester, above, const Offset(0, 320));
    await frames(tester, 300);
    expect(spinner(), findsOneWidget);
    expect(asked, hasLength(2));
    expect(headerScrolled(tester), 0, reason: 'nothing scrolled');

    // Still waiting for the server: the spinner stays.
    await tester.pump(const Duration(seconds: 1));
    expect(spinner(), findsOneWidget);
    asked.last.add(const TravelMap(regions: {}, pins: []));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(spinner(), findsNothing);
    await end(tester);
  });

  testWidgets('a pull on the globe turns the globe: no refresh', (
    tester,
  ) async {
    await pump(tester);
    final onGlobe = Offset(200, globeTop(tester) + 60);
    await drag(tester, onGlobe, const Offset(0, 320));
    await frames(tester, 300);
    expect(spinner(), findsNothing);
    expect(asked, hasLength(1));
    await end(tester);
  });

  testWidgets('a short pull, or one up or sideways: no refresh', (
    tester,
  ) async {
    await pump(tester);
    final above = Offset(200, globeTop(tester) - 30);
    for (final by in const [Offset(0, 60), Offset(400, 260), Offset(0, -150)]) {
      await drag(tester, above, by);
      await tester.pump(const Duration(milliseconds: 300));
      expect(spinner(), findsNothing, reason: '$by');
    }
    expect(asked, hasLength(1));
    await end(tester);
  });

  testWidgets('pulled, then back up past where it began: the spinner goes '
      'before the finger is lifted', (tester) async {
    await pump(tester);
    final finger = await tester.startGesture(
      Offset(200, globeTop(tester) - 30),
    );
    for (var i = 0; i < 10; i++) {
      await finger.moveBy(const Offset(0, 25));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(spinner(), findsOneWidget, reason: 'pulled');
    for (var i = 0; i < 10; i++) {
      await finger.moveBy(const Offset(0, -30));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await frames(tester, 400);
    expect(spinner(), findsNothing);
    await finger.up();
    await frames(tester, 400);
    expect(spinner(), findsNothing);
    expect(asked, hasLength(1));
    await end(tester);
  });

  testWidgets('scrolled down: a pull brings the profile back to its top '
      'only; a second one refreshes', (tester) async {
    await pump(tester);
    // The header scrolled away, under the pinned top bar.
    await drag(
      tester,
      Offset(200, globeTop(tester) - 30),
      const Offset(0, -300),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(headerScrolled(tester), greaterThan(0));

    final topBar = Offset(200, tester.getTopLeft(find.byType(AppBar)).dy + 20);
    await drag(tester, topBar, const Offset(0, 320));
    await tester.pump(const Duration(seconds: 1));
    expect(headerScrolled(tester), 0, reason: 'back at its top');
    expect(spinner(), findsNothing);
    expect(asked, hasLength(1));

    await drag(tester, topBar, const Offset(0, 320));
    await frames(tester, 300);
    expect(spinner(), findsOneWidget);
    expect(asked, hasLength(2));
    await end(tester);
  });

  testWidgets('the Profile tab tapped again: back to the top, refreshed', (
    tester,
  ) async {
    await pump(tester);
    await drag(
      tester,
      Offset(200, globeTop(tester) - 30),
      const Offset(0, -300),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(headerScrolled(tester), greaterThan(0));

    TabReselect.tapped(4);
    await tester.pump();
    await frames(tester, 400);
    expect(headerScrolled(tester), 0);
    expect(spinner(), findsOneWidget);
    expect(asked, hasLength(2));
    await end(tester);
  });

  testWidgets('with the grid: a pull from its tabs, just above the globe, '
      'refreshes; one on the globe does not', (tester) async {
    AppFeatures.off.value = {AppFeature.stories};
    when(
      () => posts.storyPointsOf(userId: 'author'),
    ).thenAnswer((_) => const Stream.empty());
    await pump(tester);
    final tabs = tester.getRect(find.byType(TabBar));
    expect(globeTop(tester), closeTo(tabs.bottom, 0.5));

    await drag(
      tester,
      Offset(200, globeTop(tester) + 40),
      const Offset(0, 320),
    );
    await frames(tester, 300);
    expect(spinner(), findsNothing);
    expect(asked, hasLength(1));

    await drag(tester, Offset(120, tabs.center.dy), const Offset(0, 320));
    await frames(tester, 300);
    expect(spinner(), findsOneWidget);
    expect(asked, hasLength(2));
    await end(tester);
  });

  testWidgets('the server not reached: the spinner goes, the wishlist shown '
      'stays', (tester) async {
    await pump(tester);
    final pins = [
      (
        postId: 'wish-1',
        lat: 41.31,
        lng: 69.28,
        name: null,
        thumb: null,
        photos: 1,
      ),
    ];
    asked.first.add(TravelMap(regions: const {'UZ-TK': 1}, pins: pins));
    await tester.pump();
    await tester.pump();
    TravelMap shown() {
      final map = tester.widget<ProfilePhotoGlobe>(
        find.byType(ProfilePhotoGlobe),
      );
      return TravelMap(regions: map.wishRegions, pins: map.wishes);
    }

    expect(shown().pins, pins);

    TabReselect.tapped(4);
    await tester.pump();
    await frames(tester, 400);
    asked.last.addError(Exception('offline'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(spinner(), findsNothing);
    expect(shown().pins, pins);
    expect(shown().regions, {'UZ-TK': 1});
    await end(tester);
  });

  testWidgets('the wishlist switched off: refreshed, nothing asked', (
    tester,
  ) async {
    AppFeatures.off.value = {
      AppFeature.stories,
      AppFeature.profileGrid,
      AppFeature.wishlist,
    };
    await pump(tester);
    TabReselect.tapped(4);
    await tester.pump();
    await frames(tester, 1000);
    expect(spinner(), findsNothing, reason: 'nothing to wait for');
    expect(asked, isEmpty);
    await end(tester);
  });
}
