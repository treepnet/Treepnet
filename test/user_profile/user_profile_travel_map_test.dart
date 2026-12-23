import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:posts_repository/posts_repository.dart';
import 'package:shared/shared.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:treepnet/app/app.dart';
import 'package:treepnet/app/features/app_features.dart';
import 'package:treepnet/feed/new_feed/post_pin_card.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:treepnet/map/geo_regions.dart';
import 'package:treepnet/map/globe_view.dart';
import 'package:treepnet/navigation/view/nav_bar_inset.dart';
import 'package:treepnet/user_profile/widgets/profile_globe_focus.dart';
import 'package:treepnet/user_profile/widgets/profile_photo_globe.dart';
import 'package:treepnet/user_profile/widgets/user_profile_travel_map.dart';
import 'package:user_repository/user_repository.dart';

import '../feed/helpers/globe_harness.dart';

typedef _Point = ({double lat, double lng, String? name});

const _istanbul = (lat: 41.01, lng: 28.97);

TravelPin _pin(String id, double lat, double lng, {String? thumb}) =>
    (postId: id, lat: lat, lng: lng, name: null, thumb: thumb, photos: 1);

final _pins = [
  _pin('post-2', 41.01, 28.97, thumb: 'https://p/2.jpg'),
  _pin('post-3', 19.07, 72.88, thumb: 'https://p/3.jpg'),
];

const _stories = <_Point>[(lat: 40.1, lng: 65.4, name: 'Bukhara')];

Finder _photoOf(String url) =>
    find.byWidgetPredicate((w) => w is OtherPinPhoto && w.url == url);

final _like = find.byKey(const ValueKey('pinCardLike'), skipOffstage: false);

/// The profile's Map tab (UserProfileTravelMap), on a page as the profile
/// has it — a header that collapses over it, the Map and Posts tabs, the
/// floating bottom bar over its bottom: the posts' photos on their pins
/// from the phone's own database, without asking the server, and no work
/// for an answer that changed nothing.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async => GeoRegions.instance.load());

  late GlobeHarness harness;
  late MockPostsRepository posts;
  late StreamController<List<TravelPin>> pins;
  late StreamController<List<_Point>> stories;
  late StreamController<Map<String, int>> regions;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    harness = GlobeHarness();
    posts = harness.posts;
    pins = StreamController.broadcast();
    stories = StreamController.broadcast();
    regions = StreamController.broadcast();
    addTearDown(pins.close);
    addTearDown(stories.close);
    addTearDown(regions.close);
    when(
      () => posts.postPinsOf(userId: 'author'),
    ).thenAnswer((_) => pins.stream);
    when(
      () => posts.storyPointsOf(userId: 'author'),
    ).thenAnswer((_) => stories.stream);
    when(
      () => posts.visitedRegionCountsOf(userId: 'author'),
    ).thenAnswer((_) => regions.stream);
    when(() => posts.getPostBy(id: any(named: 'id'))).thenAnswer(
      (call) async => Post(
        id: call.namedArguments[#id] as String,
        createdAt: DateTime(2026),
        author: const User(id: 'author', username: 'author'),
        caption: '',
        media: const [ImageMedia(id: 'm', url: 'https://p/full.jpg')],
      ),
    );
  });

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [BlocProvider<AppBloc>.value(value: harness.app)],
        child: MultiRepositoryProvider(
          providers: [
            RepositoryProvider<PostsRepository>.value(value: posts),
            RepositoryProvider<UserRepository>.value(value: harness.users),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: Scaffold(
              body: NavBarInset(
                height: 90,
                child: DefaultTabController(
                  length: 2,
                  child: NestedScrollView(
                    headerSliverBuilder: (context, _) => [
                      SliverOverlapAbsorber(
                        handle: NestedScrollView.sliverOverlapAbsorberHandleFor(
                          context,
                        ),
                        sliver: const SliverAppBar(
                          pinned: true,
                          expandedHeight: 160,
                          title: Text('author'),
                          bottom: TabBar(
                            tabs: [
                              Tab(text: 'Map'),
                              Tab(text: 'Posts'),
                            ],
                          ),
                        ),
                      ),
                    ],
                    body: const TabBarView(
                      // As on the profile: the map's own drags turn it.
                      physics: NeverScrollableScrollPhysics(),
                      children: [
                        UserProfileTravelMap(userId: 'author'),
                        SizedBox.expand(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  /// The data, as the phone's database answers.
  Future<void> answer(
    WidgetTester tester, {
    List<TravelPin>? posted,
    List<_Point>? storied,
    Map<String, int>? visited,
  }) async {
    if (posted != null) pins.add(posted);
    if (storied != null) stories.add(storied);
    if (visited != null) regions.add(visited);
    await tester.pump();
    await tester.pump();
  }

  GlobeView view(WidgetTester tester) =>
      tester.widget<GlobeView>(find.byType(GlobeView));

  testWidgets('the posts’ pins with their photos, from the phone alone', (
    tester,
  ) async {
    await pump(tester);
    await answer(
      tester,
      posted: _pins,
      storied: _stories,
      visited: const {'TR-34': 1, 'IN-MH': 1},
    );
    // The posts' pins, newest first, then the stories'.
    expect(view(tester).points, [
      (lat: 41.01, lng: 28.97, name: null),
      (lat: 19.07, lng: 72.88, name: null),
      ..._stories,
    ]);
    expect(view(tester).visitedCounts, {'TR-34': 1, 'IN-MH': 1});
    final globe = tester.widget<ProfilePhotoGlobe>(
      find.byType(ProfilePhotoGlobe),
    );
    expect(globe.pins, _pins);
    expect(globe.userId, 'author');
    // What the globe was given before: the same parts covered.
    expect(view(tester).padding, globe.padding);
    expect(globe.padding.bottom, 90 - 5);
    expect(view(tester).faceTravels, isTrue);
    // The two photos on the globe, and the count over it.
    view(tester).controller!.moveTo(35, 50);
    await tester.pump();
    expect(_photoOf('https://p/2.jpg'), findsOneWidget);
    expect(_photoOf('https://p/3.jpg'), findsOneWidget);
    expect(find.byType(TravelCountBadge), findsOneWidget);
    verifyNever(() => posts.visitedPointsOf(userId: any(named: 'userId')));
    verifyNever(() => posts.travelMapOf(userId: any(named: 'userId')));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the same answer again changes nothing; a new one does', (
    tester,
  ) async {
    await pump(tester);
    await answer(
      tester,
      posted: _pins,
      storied: _stories,
      visited: const {'TR-34': 1},
    );
    final points = view(tester).points;
    final visited = view(tester).visitedCounts;
    final globe = view(tester);
    // The database ran its queries again (anyone's post, anywhere): the
    // same rows.
    await answer(
      tester,
      posted: [..._pins],
      storied: [..._stories],
      visited: const {'TR-34': 1},
    );
    expect(identical(view(tester), globe), isTrue);
    expect(identical(view(tester).points, points), isTrue);
    expect(identical(view(tester).visitedCounts, visited), isTrue);

    // An upload finished: a new picture, the same pins — the globe keeps
    // what it worked out from them.
    view(tester).controller!.moveTo(35, 50);
    await tester.pump();
    await answer(
      tester,
      posted: [
        _pin('post-2', 41.01, 28.97, thumb: 'https://p/2-new.jpg'),
        _pins[1],
      ],
    );
    expect(identical(view(tester).points, points), isTrue);
    expect(_photoOf('https://p/2-new.jpg'), findsOneWidget);
    expect(_photoOf('https://p/2.jpg'), findsNothing);

    // A new post: its pin first, its photo on it.
    await answer(
      tester,
      posted: [
        _pin('post-9', 39.65, 66.96, thumb: 'https://p/9.jpg'),
        _pin('post-2', 41.01, 28.97, thumb: 'https://p/2-new.jpg'),
        _pins[1],
      ],
    );
    expect(view(tester).points.first, (lat: 39.65, lng: 66.96, name: null));
    expect(view(tester).points, hasLength(4));
    expect(_photoOf('https://p/9.jpg'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  group('a grown photo shrinks back', () {
    Future<void> grow(WidgetTester tester) async {
      await pump(tester);
      await answer(tester, posted: _pins, storied: _stories);
      view(tester).controller!.moveTo(35, 50);
      await tester.pump();
      await tester.tapAt(tester.getCenter(_photoOf('https://p/2.jpg')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(_like, findsOneWidget);
    }

    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('with a tap on the Posts tab: none grown back on the map', (
      tester,
    ) async {
      await grow(tester);
      await tester.tap(find.text('Posts'));
      await settle(tester);
      await tester.tap(find.text('Map'));
      await settle(tester);
      expect(find.byKey(const ValueKey('pinCardLike')), findsNothing);
      expect(_photoOf('https://p/2.jpg'), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('as the header is dragged', (tester) async {
      await grow(tester);
      await tester.drag(find.text('author'), const Offset(0, -60));
      await settle(tester);
      expect(_like, findsNothing);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('as the page is dragged from the card (it is not the globe)', (
      tester,
    ) async {
      await grow(tester);
      final card = tester.getRect(
        find.ancestor(
          of: find.byKey(const ValueKey('pinCardLike')),
          matching: find.byType(PostPinCard),
        ),
      );
      await tester.dragFrom(card.center, const Offset(0, -60));
      await settle(tester);
      expect(_like, findsNothing);
      await tester.pump(const Duration(seconds: 1));
    });
  });

  testWidgets('in the page, each photo stands just over its pin', (
    tester,
  ) async {
    await pump(tester);
    await answer(tester, posted: _pins, storied: _stories);
    final controller = view(tester).controller!..moveTo(35, 50);
    await tester.pump();
    final box = tester.getRect(find.byType(GlobeView));
    // Just over the pin's icon, which still opens the posts there.
    final at = box.topLeft + controller.pinAt(_istanbul)!;
    final photo = tester.getRect(_photoOf('https://p/2.jpg'));
    expect(photo.center.dx, closeTo(at.dx, 0.5));
    expect(photo.bottom, closeTo(at.dy - GlobeView.pinIconTop - 2, 0.5));
    expect(view(tester).onTargetTap, isNotNull);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('stories switched off: the posts’ pins and regions alone; the '
      'stories’ never asked', (tester) async {
    AppFeatures.off.value = {AppFeature.stories};
    addTearDown(() => AppFeatures.off.value = const {});
    when(
      () => posts.visitedRegionCountsOf(userId: 'author', withStories: false),
    ).thenAnswer((_) => regions.stream);
    await pump(tester);
    await answer(tester, posted: _pins, visited: const {'TR-34': 1});
    expect(view(tester).points, [
      (lat: 41.01, lng: 28.97, name: null),
      (lat: 19.07, lng: 72.88, name: null),
    ]);
    verify(
      () => posts.visitedRegionCountsOf(userId: 'author', withStories: false),
    ).called(1);
    verifyNever(() => posts.storyPointsOf(userId: any(named: 'userId')));
    await tester.pump(const Duration(seconds: 1));
  });

  group('the wishlist', () {
    late StreamController<TravelMap> wishes;

    setUp(() {
      wishes = StreamController.broadcast();
      addTearDown(wishes.close);
      when(
        () => posts.wishlistGlobeOf(userId: 'author'),
      ).thenAnswer((_) => wishes.stream);
    });

    final wishlist = TravelMap(
      regions: const {'RU-MOS': 2},
      pins: [_pin('wish-1', 55.75, 37.62), _pin('wish-2', 55.45, 37.25)],
    );

    testWidgets('from the server, onto the globe; not counted as travels', (
      tester,
    ) async {
      await pump(tester);
      await answer(tester, posted: _pins, visited: const {'TR-34': 1});
      wishes.add(wishlist);
      await tester.pump();
      await tester.pump();
      expect(view(tester).wishPoints, [
        (lat: 55.75, lng: 37.62, name: null),
        (lat: 55.45, lng: 37.25, name: null),
      ]);
      expect(view(tester).wishRegions, {'RU-MOS': 2});
      expect(
        tester.widget<ProfilePhotoGlobe>(find.byType(ProfilePhotoGlobe)).wishes,
        wishlist.pins,
      );
      // The travels are the person's own alone.
      expect(view(tester).visitedCounts, {'TR-34': 1});
      expect(
        tester.widget<TravelCountBadge>(find.byType(TravelCountBadge)).visited,
        {'TR-34': 1},
      );

      // The same places again, only a picture new: the globe keeps what it
      // had (and what it worked out from it).
      final before = view(tester);
      final pictured = [
        _pin('wish-1', 55.75, 37.62, thumb: 'https://p/w1.jpg'),
        wishlist.pins.last,
      ];
      wishes.add(TravelMap(regions: const {'RU-MOS': 2}, pins: pictured));
      await tester.pump();
      await tester.pump();
      expect(
        tester.widget<ProfilePhotoGlobe>(find.byType(ProfilePhotoGlobe)).wishes,
        pictured,
      );
      expect(identical(view(tester).wishPoints, before.wishPoints), isTrue);
      expect(identical(view(tester).wishRegions, before.wishRegions), isTrue);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('switched off: none, and never asked for', (tester) async {
      AppFeatures.off.value = {AppFeature.wishlist};
      addTearDown(() => AppFeatures.off.value = const {});
      await pump(tester);
      await answer(tester, posted: _pins, visited: const {'TR-34': 1});
      expect(view(tester).wishPoints, isEmpty);
      expect(view(tester).wishRegions, isEmpty);
      verifyNever(() => posts.wishlistGlobeOf(userId: any(named: 'userId')));
      await tester.pump(const Duration(seconds: 1));
    });
  });

  // Plus's Wishlist made a wish: the Profile tab's own globe turns to it,
  // its globe tab brought forward, where the wish's pin is about to show.
  group('a wish just made', () {
    const tokyo = (lat: 35.66, lng: 139.7);

    setUp(() {
      // The profile on screen is the user's own.
      whenListen(
        harness.app,
        const Stream<AppState>.empty(),
        initialState: const AppState.authenticated(User(id: 'author')),
      );
      addTearDown(ProfileGlobeFocus.take);
    });

    Future<void> fly(WidgetTester tester) async {
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    void expectAt(WidgetTester tester, ({double lat, double lng}) spot) {
      final center = view(tester).controller!.center;
      expect(center.lat, closeTo(spot.lat, 0.01));
      expect(center.lng, closeTo(spot.lng, 0.01));
    }

    testWidgets('on the Posts tab: the globe tab, turned to it, near enough '
        'for its pin', (tester) async {
      await pump(tester);
      await answer(tester, posted: _pins, visited: const {'TR-34': 1});
      final tabs = DefaultTabController.of(
        tester.element(find.byType(TabBarView)),
      )..index = 1;
      await tester.pump(const Duration(seconds: 1));
      final zoom = view(tester).controller!.zoom;

      ProfileGlobeFocus.show(tokyo.lat, tokyo.lng);
      await fly(tester);
      expect(tabs.index, 0);
      expectAt(tester, tokyo);
      expect(view(tester).controller!.zoom, greaterThan(zoom));
      expect(ProfileGlobeFocus.request.value, isNull, reason: 'taken');
    });

    testWidgets('asked for before the profile was built: taken once it is', (
      tester,
    ) async {
      ProfileGlobeFocus.show(tokyo.lat, tokyo.lng);
      await pump(tester);
      await answer(tester, posted: _pins, visited: const {'TR-34': 1});
      await fly(tester);
      expectAt(tester, tokyo);
      expect(ProfileGlobeFocus.request.value, isNull);
    });

    testWidgets(
      "someone else's profile: left waiting, the globe where it was",
      (tester) async {
        whenListen(
          harness.app,
          const Stream<AppState>.empty(),
          initialState: const AppState.authenticated(User(id: 'me')),
        );
        await pump(tester);
        await answer(tester, posted: _pins, visited: const {'TR-34': 1});
        await fly(tester);
        final before = view(tester).controller!.center;

        ProfileGlobeFocus.show(tokyo.lat, tokyo.lng);
        await fly(tester);
        expect(view(tester).controller!.center, before);
        expect(ProfileGlobeFocus.request.value, tokyo);
      },
    );
  });
}
