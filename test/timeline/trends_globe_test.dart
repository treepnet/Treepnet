import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:instagram_blocks_ui/instagram_blocks_ui.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mocktail/mocktail.dart';
import 'package:posts_repository/posts_repository.dart';
import 'package:powersync_repository/powersync_repository.dart';
import 'package:shared/shared.dart';
import 'package:treepnet/app/app.dart';
import 'package:treepnet/app/features/app_features.dart';
import 'package:treepnet/feed/bloc/feed_bloc.dart';
import 'package:treepnet/feed/new_feed/post_pin_card.dart';
import 'package:treepnet/feed/widgets/feed_top_bar.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:treepnet/map/geo_regions.dart';
import 'package:treepnet/map/globe_view.dart';
import 'package:treepnet/navigation/tab_reselect.dart';
import 'package:treepnet/navigation/view/nav_bar_inset.dart';
import 'package:treepnet/navigation/view/top_bar_buttons.dart';
import 'package:treepnet/search/search.dart';
import 'package:treepnet/timeline/timeline.dart';
import 'package:user_repository/user_repository.dart';

import '../helpers/powersync_test_db.dart';

class _MockAppBloc extends MockBloc<AppEvent, AppState> implements AppBloc {}

class _MockPostsRepository extends Mock implements PostsRepository {}

class _MockUserRepository extends Mock implements UserRepository {}

class _MockPowerSync extends Mock implements PowerSyncRepository {}

class _MockFeedBloc extends MockBloc<FeedEvent, FeedState>
    implements FeedBloc {}

/// The posts' photos on their pins, in the order drawn (the topmost last).
final _photos = find.byWidgetPredicate((w) => w is OtherPinPhoto);

TrendsPin _pin(
  String id,
  double lat,
  double lng, {
  bool photo = true,
  int photos = 1,
}) => (
  postId: id,
  userId: 'user-$id',
  lat: lat,
  lng: lng,
  name: null,
  thumb: photo ? 'https://p/$id.jpg' : null,
  photos: photos,
);

/// The photo of post [id] on its pin.
Finder _photoOf(String id) => find.byWidgetPredicate(
  (w) => w is OtherPinPhoto && w.url == 'https://p/$id.jpg',
);

/// The stars round the globe (GlobeView.starry).
final _sky = find.byWidgetPredicate(
  (w) => w is CustomPaint && '${w.painter.runtimeType}' == '_NightSky',
);

/// The photos' urls, in the order drawn.
List<String> _drawn(WidgetTester tester) => tester
    .widgetList<OtherPinPhoto>(_photos)
    .map((photo) => photo.url)
    .toList();

/// Trends as one globe: every post the user may see, each as its photo on
/// its pin, the most popular where they crowd; a tap grows one.
void main() {
  late _MockAppBloc app;
  late _MockPostsRepository posts;
  late _MockUserRepository users;
  late _MockFeedBloc feed;

  setUpAll(() async {
    await initializeDateFormatting();
    // A tap on a pin finds its region: loaded as the app has them at start
    // (not left to a globe, whose load would wait on a test's fake clock).
    await GeoRegions.instance.load();
    registerFallbackValue(PostOrder.trending);
  });

  setUp(() {
    app = _MockAppBloc();
    posts = _MockPostsRepository();
    users = _MockUserRepository();
    feed = _MockFeedBloc();
    whenListen(
      feed,
      const Stream<FeedState>.empty(),
      initialState: const FeedState.initial(),
    );
    whenListen(
      app,
      const Stream<AppState>.empty(),
      initialState: const AppState.authenticated(User(id: 'me')),
    );
    when(
      () => posts.statsOf(postId: any(named: 'postId')),
    ).thenAnswer((_) => const Stream<PostStats>.empty());
  });

  tearDown(() => AppFeatures.off.value = const {});

  Widget providers(Widget child) => MultiBlocProvider(
    providers: [
      BlocProvider<AppBloc>.value(value: app),
      BlocProvider<FeedBloc>.value(value: feed),
    ],
    child: MultiRepositoryProvider(
      providers: [
        RepositoryProvider<PostsRepository>.value(value: posts),
        RepositoryProvider<UserRepository>.value(value: users),
      ],
      child: child,
    ),
  );

  /// The globe in a 440 x 560 box, a profile page beside it; the bottom
  /// [bar] of it under the floating bottom bar (none by default).
  Future<void> pump(WidgetTester tester, {double bar = 0}) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 440,
                height: 560,
                child: NavBarInset(height: bar, child: const TrendsGlobeView()),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/users/:user_id',
          name: AppRoutes.userProfile.name,
          builder: (context, state) =>
              Text('profile of ${state.pathParameters['user_id']}'),
        ),
        GoRoute(
          path: AppRoutes.locationPosts.route,
          name: AppRoutes.locationPosts.name,
          builder: (context, state) {
            final q = state.uri.queryParameters;
            return Text(
              'place of ${q['userId']}: ${q['scope']} ${q['lat']},${q['lng']} '
              '${q['iso']} ${q['place']}',
            );
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      providers(
        MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  /// Past the globe's own timers (its labels' warm-up).
  Future<void> end(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  group("the server's answer", () {
    test('the pins in its order, each with whose it is; the regions', () {
      final globe = TrendsGlobe.fromRow({
        'regions': {'UZ-TK': 3, 'TR-34': 1},
        'points': [
          {
            'post_id': 'a',
            'user_id': 'u1',
            'lat': 41.3,
            'lng': 69.2,
            'name': 'Tashkent',
            'thumb': 'https://p/a.jpg',
            'photos': 3,
          },
          // No photo (yet): its pin, without one. No count (before 047): 1.
          {'post_id': 'b', 'user_id': 'u2', 'lat': 41, 'lng': 29, 'thumb': ''},
          // Rows that won't read: none.
          {'post_id': 'c', 'lat': 1, 'lng': 2},
          {'post_id': 'd', 'user_id': 'u3', 'lat': null, 'lng': 2},
        ],
      });
      expect(globe.regions, {'UZ-TK': 3, 'TR-34': 1});
      expect(globe.pins, [
        (
          postId: 'a',
          userId: 'u1',
          lat: 41.3,
          lng: 69.2,
          name: 'Tashkent',
          thumb: 'https://p/a.jpg',
          photos: 3,
        ),
        (
          postId: 'b',
          userId: 'u2',
          lat: 41.0,
          lng: 29.0,
          name: null,
          thumb: null,
          photos: 1,
        ),
      ]);
      expect(globe.points, hasLength(2));
      expect(identical(globe.points, globe.points), isTrue);
    });
  });

  testWidgets('every post on its pin; where they crowd, the most popular, '
      'drawn on top', (tester) async {
    when(() => posts.trendsGlobe()).thenAnswer(
      (_) async => TrendsGlobe(
        regions: const {'UZ-TK': 2, 'UZ-SA': 1},
        // The most popular first.
        pins: [
          // Samarkand: over Tashkent's on the whole globe.
          _pin('samarkand', 39.65, 66.96),
          _pin('tashkent', 41.31, 69.24),
          // Tashkent's own spot again: one photo a spot.
          _pin('tashkent2', 41.31, 69.24),
          // Istanbul and Mumbai: far enough to show on the whole globe.
          // A post of several photos.
          _pin('istanbul', 41.01, 28.97, photos: 3),
          _pin('mumbai', 19.07, 72.88),
          // No photo: none.
          _pin('bukhara', 39.77, 64.42, photo: false),
          // Round the back of the globe: none.
          _pin('back', -20, -110),
        ],
      ),
    );
    await pump(tester);
    final globe = tester.widget<GlobeView>(find.byType(GlobeView));
    expect(globe.visitedCounts, {'UZ-TK': 2, 'UZ-SA': 1});
    // Stars round it, on its grey ground.
    expect(globe.starry, isTrue);
    expect(_sky, findsOneWidget);
    // Every pin, photo or not.
    expect(globe.points, hasLength(7));
    expect(_drawn(tester), [
      'https://p/mumbai.jpg',
      'https://p/istanbul.jpg',
      'https://p/samarkand.jpg',
    ]);
    // Each on its own pin.
    final controller = globe.controller!;
    final at = controller.pinAt((lat: 41.01, lng: 28.97))!;
    final photo = tester.getRect(
      find.byWidgetPredicate(
        (w) => w is OtherPinPhoto && w.url == 'https://p/istanbul.jpg',
      ),
    );
    expect(photo.center.dx, closeTo(at.dx, 0.5));
    expect(photo.bottom, closeTo(at.dy - GlobeView.pinIconTop - 2, 0.5));
    // The several photos' mark on Istanbul's, none on Mumbai's.
    expect(tester.widget<OtherPinPhoto>(_photoOf('istanbul')).photos, 3);
    expect(tester.widget<OtherPinPhoto>(_photoOf('mumbai')).photos, 1);

    // Zoomed in over Uzbekistan: Tashkent comes out from under Samarkand,
    // the less popular drawn under.
    controller.moveTo(40.5, 68, zoom: 6);
    await tester.pump();
    expect(
      _drawn(tester),
      containsAllInOrder(['https://p/tashkent.jpg', 'https://p/samarkand.jpg']),
    );
    expect(_drawn(tester), isNot(contains('https://p/tashkent2.jpg')));
    await end(tester);
  });

  testWidgets('a tap on a photo grows its post: whose it is, its buttons; a '
      'tap off it puts it back', (tester) async {
    when(() => posts.trendsGlobe()).thenAnswer(
      (_) async => TrendsGlobe(
        regions: const {},
        pins: [_pin('istanbul', 41.01, 28.97), _pin('mumbai', 19.07, 72.88)],
      ),
    );
    when(() => posts.getPostBy(id: 'istanbul')).thenAnswer(
      (_) async => Post(
        id: 'istanbul',
        createdAt: DateTime(2026),
        author: const User(id: 'user-istanbul', username: 'traveller'),
        caption: 'Istanbul',
        media: const [
          ImageMedia(
            id: 'm',
            url: 'https://p/istanbul-full.jpg',
            thumbUrl: 'https://p/istanbul.jpg',
          ),
        ],
      ),
    );
    when(
      () => posts.like(
        id: any(named: 'id'),
        liked: any(named: 'liked'),
      ),
    ).thenAnswer((_) async {});
    await pump(tester);
    // The photos take no touches: a listener over them tells their taps.
    await tester.tapAt(tester.getCenter(_photoOf('istanbul')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    // Grown across the globe, its full photo, whose it is.
    final card = tester.getRect(find.byType(PostPinCard));
    expect(card.width, closeTo(440 - 24, 0.5));
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is BlurHashImageThumbnail &&
            w.url == 'https://p/istanbul-full.jpg',
      ),
      findsOneWidget,
    );
    expect(find.text('traveller'), findsOneWidget);
    // Its own like.
    await tester.tap(find.byKey(const ValueKey('pinCardLike')));
    await tester.pump();
    verify(() => posts.like(id: 'istanbul')).called(1);
    // A tap off it: back on its pin.
    await tester.tapAt(const Offset(6, 6));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(PostPinCard), findsNothing);
    expect(_drawn(tester), contains('https://p/istanbul.jpg'));

    // Whose it is opens their profile.
    // The photos take no touches: a listener over them tells their taps.
    await tester.tapAt(tester.getCenter(_photoOf('istanbul')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byKey(const ValueKey('pinCardAuthor')));
    await tester.pumpAndSettle();
    expect(find.text('profile of user-istanbul'), findsOneWidget);
    await end(tester);
  });

  testWidgets('no Post pill over the globe (the + is at the top, as on '
      'Home)', (tester) async {
    await pump(tester);
    expect(find.byKey(const ValueKey('trendsPostPill')), findsNothing);
    expect(find.byType(WhitePillButton), findsNothing);
    await end(tester);
  });

  testWidgets('+, − and back down by the bottom bar: the last one on the '
      "capsule's middle line, at the right", (tester) async {
    await pump(tester, bar: 104);
    final last = tester.getRect(find.byIcon(Icons.my_location));
    expect(last.center.dy, 560 - 104 + NavBarInset.capsuleMiddle);
    expect(last.right, 440 - GlobeButtons.inset);
    await end(tester);
  });

  group("a post of the user's own grown", () {
    // Theirs (whose: 'me') and someone else's.
    final mine = (
      postId: 'mine',
      userId: 'me',
      lat: 41.01,
      lng: 28.97,
      name: null,
      thumb: 'https://p/mine.jpg',
      photos: 1,
    );

    Post post(String id, String author) => Post(
      id: id,
      createdAt: DateTime(2026),
      author: User(id: author, username: author),
      caption: id,
      media: [ImageMedia(id: 'm', url: 'https://p/$id.jpg')],
    );

    setUp(() {
      when(() => posts.trendsGlobe()).thenAnswer(
        (_) async => TrendsGlobe(
          regions: const {},
          pins: [mine, _pin('mumbai', 19.07, 72.88)],
        ),
      );
      when(
        () => posts.getPostBy(id: 'mine'),
      ).thenAnswer((_) async => post('mine', 'me'));
      when(
        () => posts.getPostBy(id: 'mumbai'),
      ).thenAnswer((_) async => post('mumbai', 'user-mumbai'));
      when(
        () => posts.deletePost(id: any(named: 'id')),
      ).thenAnswer((_) async => null);
    });

    Future<void> grow(WidgetTester tester, String id) async {
      await tester.tapAt(tester.getCenter(_photoOf(id)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    final delete = find.byKey(const ValueKey('pinCardDelete'));

    testWidgets("someone else's: no Delete", (tester) async {
      await pump(tester);
      await grow(tester, 'mumbai');
      expect(find.byType(PostPinCard), findsOneWidget);
      expect(delete, findsNothing);
      await end(tester);
    });

    testWidgets('Delete, asked first; yes: deleted, its photo off the globe, '
        'the card back', (tester) async {
      registerFallbackValue(const FeedPageRequested());
      await pump(tester);
      await grow(tester, 'mine');
      expect(delete, findsOneWidget);
      await tester.tap(delete);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Delete post'), findsOneWidget);
      verifyNever(() => posts.deletePost(id: any(named: 'id')));

      await tester.tap(find.text('Delete'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      verify(() => posts.deletePost(id: 'mine')).called(1);
      verify(() => feed.add(any(that: isA<FeedUpdateRequested>()))).called(1);
      expect(find.byType(PostPinCard), findsNothing);
      expect(_drawn(tester), isNot(contains('https://p/mine.jpg')));
      expect(_drawn(tester), contains('https://p/mumbai.jpg'));
      await end(tester);
    });
  });

  testWidgets("a tap on a pin opens the place, as on Home's globe: the posts "
      'there of whose it is', (tester) async {
    when(() => posts.trendsGlobe()).thenAnswer(
      (_) async => TrendsGlobe(
        regions: const {},
        pins: [
          // Two people's posts on one spot: the most popular's author.
          (
            postId: 'top',
            userId: 'user-top',
            lat: 41.31,
            lng: 69.24,
            name: 'Tashkent',
            thumb: 'https://p/top.jpg',
            photos: 1,
          ),
          _pin('second', 41.31, 69.24),
          // No photo over it: its pin opens all the same.
          _pin('bukhara', 39.77, 64.42, photo: false),
        ],
      ),
    );
    await pump(tester);
    final globe = tester.widget<GlobeView>(find.byType(GlobeView));
    Future<void> tapPin(double lat, double lng) async {
      final at = globe.controller!.pinAt((lat: lat, lng: lng))!;
      await tester.tapAt(tester.getTopLeft(find.byType(GlobeView)) + at);
      // The globe keeps drawing: a fixed time, not settled.
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await tapPin(41.31, 69.24);
    expect(
      find.text('place of user-top: point 41.31,69.24 UZ-TK Tashkent'),
      findsOneWidget,
    );
    // Its photo is not grown.
    expect(find.byType(PostPinCard), findsNothing);

    // Back on the globe.
    Navigator.of(tester.element(find.textContaining('place of'))).pop();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tapPin(39.77, 64.42);
    expect(
      find.textContaining('place of user-bukhara: point 39.77,64.42'),
      findsOneWidget,
    );
    await end(tester);
  });

  testWidgets('other globes keep their plain ground: no stars', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: GlobeView(visitedCounts: {})),
    );
    expect(find.byType(GlobeView), findsOneWidget);
    expect(_sky, findsNothing);
    await end(tester);
  });

  testWidgets('the server not reached: the globe bare, asked again a '
      'little later', (tester) async {
    var asked = 0;
    when(() => posts.trendsGlobe()).thenAnswer((_) async {
      asked++;
      if (asked == 1) throw Exception('offline');
      return TrendsGlobe(
        regions: const {},
        pins: [_pin('istanbul', 41.01, 28.97)],
      );
    });
    await pump(tester);
    expect(_photos, findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
    expect(asked, 2);
    expect(_drawn(tester), ['https://p/istanbul.jpg']);
    await end(tester);
  });

  testWidgets('the Trends tab tapped again: the spinner up while the posts '
      'are asked again, the new ones on the globe once in', (tester) async {
    var asked = 0;
    final again = Completer<TrendsGlobe>();
    when(() => posts.trendsGlobe()).thenAnswer((_) {
      asked++;
      return asked == 1
          ? Future.value(
              TrendsGlobe(
                regions: const {},
                pins: [_pin('istanbul', 41.01, 28.97)],
              ),
            )
          : again.future;
    });
    await pump(tester);
    expect(_drawn(tester), ['https://p/istanbul.jpg']);
    expect(find.byType(RefreshProgressIndicator), findsNothing);

    TabReselect.tapped(TrendsGlobeView.tab);
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(asked, 2);
    expect(find.byType(RefreshProgressIndicator), findsOneWidget);

    again.complete(
      TrendsGlobe(
        regions: const {},
        pins: [_pin('tashkent', 41.31, 69.24), _pin('istanbul', 41.01, 28.97)],
      ),
    );
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.byType(RefreshProgressIndicator), findsNothing);
    expect(_drawn(tester), contains('https://p/tashkent.jpg'));
    await end(tester);
  });

  testWidgets('another tab tapped again: nothing asked', (tester) async {
    var asked = 0;
    when(() => posts.trendsGlobe()).thenAnswer((_) async {
      asked++;
      return TrendsGlobe.empty;
    });
    await pump(tester);
    TabReselect.tapped(4);
    await tester.pump(const Duration(milliseconds: 300));
    expect(asked, 1);
    expect(find.byType(RefreshProgressIndicator), findsNothing);
    await end(tester);
  });

  group('the switch (newTrends)', () {
    late _MockPowerSync powerSync;

    setUp(() async {
      powerSync = _MockPowerSync();
      // Offline and not synced yet: a real, empty, never-connected database.
      final db = await openTestPowerSyncDb();
      when(() => powerSync.db()).thenReturn(db);
      when(
        () => posts.trendsGlobe(),
      ).thenAnswer((_) async => TrendsGlobe.empty);
      when(
        () => posts.postRemovals,
      ).thenAnswer((_) => const Stream<PostRemoval>.empty());
      // The old Trends' first page, still on its way.
      when(
        () => posts.getPage(
          offset: any(named: 'offset'),
          limit: any(named: 'limit'),
          order: any(named: 'order'),
        ),
      ).thenAnswer((_) => Completer<List<Post>>().future);
      // Home's bar on top: its bell's count.
      when(
        () => users.unreadNotificationsCount(userId: any(named: 'userId')),
      ).thenAnswer((_) => Stream.value(0));
    });

    Future<void> pumpPage(WidgetTester tester) async {
      await tester.pumpWidget(
        AppFeaturesScope(
          child: providers(
            RepositoryProvider<PowerSyncRepository>.value(
              value: powerSync,
              child: const MaterialApp(
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                locale: Locale('en'),
                home: TimelinePage(),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('on: Trends is the globe, under the search field; '
        "the old Trends' posts never asked for", (tester) async {
      await pumpPage(tester);
      expect(find.byType(TrendsGlobeView), findsOneWidget);
      // Home's bar on top, as it is there: the +, the app's name, the bell
      // and chat; no tabs and no feed switch.
      final bar = tester.widget<FeedTopBar>(find.byType(FeedTopBar));
      expect(bar.showStories, isFalse);
      expect(bar.onFeedModeChanged, isNull);
      expect(find.text('Treepnet'), findsOneWidget);
      expect(find.byType(CreatePostButton), findsOneWidget);
      expect(find.byType(ChatButton), findsOneWidget);
      expect(find.byType(FeedModeSwitch), findsNothing);
      // The search field under it, over the globe.
      final field = tester.widget<SearchInputField>(
        find.byType(SearchInputField),
      );
      expect(field.readOnly, isTrue);
      final barBox = tester.getRect(find.byType(FeedTopBar));
      final fieldBox = tester.getRect(find.byType(SearchInputField));
      final globeBox = tester.getRect(find.byType(TrendsGlobeView));
      expect(fieldBox.top, greaterThanOrEqualTo(barBox.bottom));
      expect(globeBox.top, greaterThanOrEqualTo(fieldBox.bottom));
      expect(find.byType(TimelineSearchButton), findsNothing);
      expect(find.byType(TrendsTopBar), findsNothing);
      verify(() => posts.trendsGlobe()).called(1);
      verifyNever(
        () => posts.getPage(
          offset: any(named: 'offset'),
          limit: any(named: 'limit'),
          order: any(named: 'order'),
        ),
      );
      await end(tester);
    });

    testWidgets('off: Trends as it was, its Maps and Posts; the globe never '
        'built; back on, the globe', (tester) async {
      AppFeatures.off.value = {AppFeature.newTrends};
      await pumpPage(tester);
      expect(find.byType(TrendsTopBar), findsOneWidget);
      expect(find.byType(TrendsGlobeView), findsNothing);
      verifyNever(() => posts.trendsGlobe());

      AppFeatures.off.value = const {};
      await tester.pump();
      expect(find.byType(TrendsGlobeView), findsOneWidget);
      expect(find.byType(TrendsTopBar), findsNothing);
      await end(tester);
    });
  });
}
