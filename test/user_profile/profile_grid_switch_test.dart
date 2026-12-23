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
import 'package:treepnet/navigation/view/nav_bar_inset.dart';
import 'package:treepnet/user_profile/user_profile.dart';
import 'package:treepnet/user_profile/widgets/profile_photo_globe.dart';
import 'package:user_repository/user_repository.dart';

import '../feed/helpers/globe_harness.dart';

class _MockUserProfileBloc extends MockBloc<UserProfileEvent, UserProfileState>
    implements UserProfileBloc {}

/// The profile with its posts grid switched off (AppFeatures.profileGrid):
/// the globe alone — no globe/grid tabs, the grid never built nor its posts
/// read — and with it on, as before.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async => GeoRegions.instance.load());

  late GlobeHarness harness;
  late MockPostsRepository posts;
  late _MockUserProfileBloc profile;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    harness = GlobeHarness();
    posts = harness.posts;
    profile = _MockUserProfileBloc();
    when(() => profile.userId).thenReturn('author');
    // Their own profile: no follow button (it reads the follow status).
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
      () => posts.storyPointsOf(userId: 'author'),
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
    // Stories off too: the avatar is a plain one (no stories to read).
    AppFeatures.off.value = {AppFeature.stories};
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
  }

  /// Where the globe's own area begins: under what overlaps the top of the
  /// map (the pinned tabs), which it is padded clear of.
  double globeTop(WidgetTester tester) =>
      tester.getTopLeft(find.byType(ProfilePhotoGlobe)).dy +
      tester
          .widget<ProfilePhotoGlobe>(find.byType(ProfilePhotoGlobe))
          .padding
          .resolve(TextDirection.ltr)
          .top;

  testWidgets("the user's own: + and edit on the left, chat and settings "
      'on the right', (tester) async {
    await pump(tester);
    final create = tester.getCenter(
      find.byKey(const ValueKey('topBarCreatePost')),
    );
    final edit = tester.getCenter(find.byIcon(Icons.edit_outlined));
    final chat = tester.getCenter(find.byKey(const ValueKey('topBarChat')));
    final settings = tester.getCenter(find.byType(UserProfileSettingsButton));
    expect(create.dx, lessThan(edit.dx));
    expect(edit.dx, lessThan(chat.dx));
    expect(chat.dx, lessThan(settings.dx));
    // The name still in the middle, between them.
    final name = tester.getCenter(find.text('author').first);
    expect(name.dx, greaterThan(edit.dx));
    expect(name.dx, lessThan(chat.dx));
    for (final at in [create, edit, chat, settings]) {
      expect(at.dy, closeTo(name.dy, 2));
    }
  });

  testWidgets('grid off: the globe alone, no tabs, no grid', (tester) async {
    AppFeatures.off.value = {AppFeature.stories, AppFeature.profileGrid};
    await pump(tester);
    await tester.pump();

    expect(find.byType(UserProfileTravelMap), findsOneWidget);
    expect(find.byType(TabBar), findsNothing);
    expect(find.byType(TabBarView), findsNothing);
    expect(find.byType(PostsPage), findsNothing);
    verifyNever(() => profile.userPostsRaw(limit: any(named: 'limit')));
    // Nothing over it: the globe begins at the top of the map.
    expect(
      globeTop(tester),
      closeTo(tester.getTopLeft(find.byType(ProfilePhotoGlobe)).dy, 0.5),
    );
  });

  testWidgets('grid on: the globe and grid tabs, as before; switched off, '
      "the globe takes the tabs' room", (tester) async {
    await pump(tester);
    await tester.pump();

    expect(find.byType(TabBar), findsOneWidget);
    expect(find.byType(Tab), findsNWidgets(2));
    expect(find.byType(TabBarView), findsOneWidget);
    final tabs = tester.getRect(find.byType(TabBar));
    // Under the tabs.
    expect(globeTop(tester), closeTo(tabs.bottom, 0.5));
    final bottom = tester.getBottomLeft(find.byType(ProfilePhotoGlobe)).dy;

    AppFeatures.off.value = {AppFeature.stories, AppFeature.profileGrid};
    await tester.pump();
    await tester.pump();

    expect(find.byType(TabBar), findsNothing);
    expect(find.byType(PostsPage), findsNothing);
    // Up to where the tabs began (less the map's 5 of breathing room), down
    // to the same bottom.
    expect(globeTop(tester), closeTo(tabs.top + 5, 0.5));
    expect(
      tester.getBottomLeft(find.byType(ProfilePhotoGlobe)).dy,
      closeTo(bottom, 0.5),
    );
  });
}
