import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:instagram_blocks_ui/instagram_blocks_ui.dart'
    show BlurHashImageThumbnail;
import 'package:mocktail/mocktail.dart';
import 'package:posts_repository/posts_repository.dart';
import 'package:shared/shared.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:treepnet/app/app.dart';
import 'package:treepnet/feed/bloc/feed_bloc.dart';
import 'package:treepnet/feed/new_feed/post_pin_card.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:treepnet/map/geo_regions.dart';
import 'package:treepnet/map/globe_view.dart';
import 'package:treepnet/user_profile/widgets/profile_photo_globe.dart';
import 'package:user_repository/user_repository.dart';

import '../feed/helpers/globe_harness.dart';

class _MockFeedBloc extends MockBloc<FeedEvent, FeedState>
    implements FeedBloc {}

TravelPin _wish(
  String id,
  double lat,
  double lng, {
  String? thumb,
  int photos = 1,
}) =>
    (postId: id, lat: lat, lng: lng, name: null, thumb: thumb, photos: photos);

/// Someone's post of [photos] photos.
Post _post(String id, {int photos = 1}) => Post(
  id: id,
  createdAt: DateTime(2026),
  author: User(id: 'author-of-$id', username: 'author_$id'),
  caption: '',
  location: 'Moscow, Russia',
  media: [
    for (var i = 0; i < photos; i++)
      ImageMedia(id: '$id-$i', url: 'https://p/$id-$i.jpg', thumbUrl: 'x'),
  ],
);

/// The grown card (the only PostPinCard: the pins' photos are small ones).
PostPinCard _grown(WidgetTester tester) =>
    tester.widget<PostPinCard>(find.byType(PostPinCard));

/// The wishlist on the profile's globe (ProfilePhotoGlobe): its pins go to
/// the globe, and a tap on one opens a post on the wishlist there — the
/// newest, when several share the spot.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async => GeoRegions.instance.load());

  // Newest first, as the server sends them: two on one spot in Moscow.
  final wishes = [
    _wish('wish-new', 55.75, 37.62),
    _wish('wish-old', 55.75, 37.62),
    _wish('wish-far', -33.87, 151.21),
  ];
  final wishPoints = [
    for (final w in wishes) (lat: w.lat, lng: w.lng, name: w.name),
  ];

  late GlobeHarness harness;
  late GlobeController controller;

  /// Each post as the server sends it, when asked.
  late Map<String, Completer<Post?>> served;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    harness = GlobeHarness();
    controller = GlobeController();
    addTearDown(controller.dispose);
    served = {};
    when(() => harness.posts.getPostBy(id: any(named: 'id'))).thenAnswer(
      (call) =>
          (served[call.namedArguments[#id] as String] ??= Completer()).future,
    );
  });

  Future<void> pump(
    WidgetTester tester, {
    List<TravelPin>? given,
    FeedBloc? feed,
  }) async {
    final shownWishes = given ?? wishes;
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 400,
                height: 400,
                child: ProfilePhotoGlobe(
                  userId: 'author',
                  controller: controller,
                  visitedCounts: const {},
                  points: const [],
                  pins: const [],
                  wishes: shownWishes,
                  wishPoints: [
                    for (final w in shownWishes)
                      (lat: w.lat, lng: w.lng, name: w.name),
                  ],
                  wishRegions: const {'RU-MOS': 2, 'AU-NSW': 1},
                  padding: EdgeInsets.zero,
                  viewerId: 'me',
                  onTargetTap: (_) {},
                ),
              ),
            ),
          ),
          routes: [
            GoRoute(
              name: AppRoutes.post.name,
              path: 'p/:id',
              builder: (context, state) =>
                  Scaffold(body: Text('post ${state.pathParameters['id']}')),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<AppBloc>.value(value: harness.app),
          if (feed != null) BlocProvider<FeedBloc>.value(value: feed),
        ],
        child: MultiRepositoryProvider(
          providers: [
            RepositoryProvider<PostsRepository>.value(value: harness.posts),
            RepositoryProvider<UserRepository>.value(value: harness.users),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('the globe gets the wishlist', (tester) async {
    await pump(tester);
    final globe = tester.widget<GlobeView>(find.byType(GlobeView));
    expect(globe.wishPoints, wishPoints);
    expect(find.byType(OtherPinPhoto), findsNothing, reason: 'no pictures');
    expect(globe.wishRegions, {'RU-MOS': 2, 'AU-NSW': 1});
    expect(globe.onWishTap, isNotNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a tap on a wishlist pin opens the newest post there', (
    tester,
  ) async {
    await pump(tester);
    controller.moveTo(55.75, 37.62);
    await tester.pump();
    await tester.tapAt(tester.getCenter(find.byType(GlobeView)));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('post wish-new'), findsOneWidget);
  });

  group('the photos', () {
    // Two posts on one spot in Moscow, the newer with two photos; another
    // spot with no picture; one round the back.
    final pictured = [
      // The pin's own count: one photo (the post's come in when grown).
      _wish('wish-new', 55.75, 37.62, thumb: 'https://p/new.jpg'),
      _wish('wish-old', 55.75, 37.62, thumb: 'https://p/old.jpg'),
      _wish('wish-bare', 59.94, 30.31),
      _wish('wish-far', -33.87, 151.21, thumb: 'https://p/far.jpg'),
    ];

    Finder photoOf(String url) =>
        find.byWidgetPredicate((w) => w is OtherPinPhoto && w.url == url);

    Future<void> facing(WidgetTester tester) async {
      await pump(tester, given: pictured);
      controller.moveTo(56, 34);
      await tester.pump();
      await tester.pump();
    }

    Future<void> grow(WidgetTester tester) async {
      await tester.tapAt(tester.getCenter(photoOf('https://p/new.jpg')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    Future<void> swipe(WidgetTester tester) async {
      await tester.drag(
        find.byKey(const ValueKey('pinCardPosts')),
        const Offset(-300, 0),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    Future<void> end(WidgetTester tester) async {
      for (final post in served.values) {
        if (!post.isCompleted) post.complete(null);
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('a spot’s newest one with a picture, on its pin; several '
        'posts there: the layers mark', (tester) async {
      await facing(tester);
      expect(photoOf('https://p/new.jpg'), findsOneWidget);
      expect(
        tester.widget<OtherPinPhoto>(photoOf('https://p/new.jpg')).photos,
        greaterThan(1),
      );
      expect(
        find.descendant(
          of: photoOf('https://p/new.jpg'),
          matching: find.byKey(const ValueKey('pinPhotoSeveral')),
        ),
        findsOneWidget,
      );
      // One per spot; none without a picture, nor round the back.
      expect(find.byType(OtherPinPhoto), findsOneWidget);
      await end(tester);
    });

    testWidgets('a tap grows its posts: whose each is, every photo a swipe '
        'apart, the buttons the shown one’s', (tester) async {
      await facing(tester);
      await grow(tester);
      // Whose each is isn't known until it is in: nor are its counts asked.
      verifyNever(() => harness.posts.statsOf(postId: 'wish-new'));
      served['wish-new']!.complete(_post('wish-new', photos: 2));
      served['wish-old']!.complete(_post('wish-old'));
      await tester.pump();
      await tester.pump();
      verify(() => harness.posts.statsOf(postId: 'wish-new')).called(1);
      verify(() => harness.posts.statsOf(postId: 'wish-old')).called(1);
      expect(_grown(tester).block.id, 'wish-new');
      expect(_grown(tester).big, isTrue);
      expect(_grown(tester).showAuthor, isTrue);
      expect(find.text('author_wish-new'), findsOneWidget);
      expect(_grown(tester).wishlist, isNotNull);
      // Its two photos and the other post's one.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('pinCardDots')),
          matching: find.byType(Container),
        ),
        findsNWidgets(3),
      );

      await swipe(tester);
      expect(_grown(tester).block.id, 'wish-new', reason: 'its 2nd photo');
      await swipe(tester);
      expect(_grown(tester).block.id, 'wish-old');
      expect(find.text('author_wish-old'), findsOneWidget);
      await end(tester);
    });

    testWidgets('a post coming in after a swipe keeps the one shown', (
      tester,
    ) async {
      await facing(tester);
      await grow(tester);
      // Only the older one in: one photo each so far, a swipe to it.
      served['wish-old']!.complete(_post('wish-old'));
      await tester.pump();
      await swipe(tester);
      expect(_grown(tester).block.id, 'wish-old');

      // The newer one comes in with two photos, before it: still shown.
      served['wish-new']!.complete(_post('wish-new', photos: 2));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(_grown(tester).block.id, 'wish-old');
      final active = tester.widget<Container>(
        find.byKey(const ValueKey('pinCardDotActive')),
      );
      final dots = tester
          .widgetList<Container>(
            find.descendant(
              of: find.byKey(const ValueKey('pinCardDots')),
              matching: find.byType(Container),
            ),
          )
          .toList();
      expect(dots.indexOf(active), 2);
      // And on the card: its photo, not the newer one's second.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('pinCardPosts')),
          matching: find.byWidgetPredicate(
            (w) => w is BlurHashImageThumbnail && w.id == 'wish-old',
          ),
        ),
        findsOneWidget,
      );
      await end(tester);
    });

    testWidgets('shrunk back, it is the one on the pin again', (tester) async {
      await facing(tester);
      await grow(tester);
      served['wish-new']!.complete(_post('wish-new', photos: 2));
      served['wish-old']!.complete(_post('wish-old'));
      await tester.pump();
      await swipe(tester);
      await swipe(tester);
      expect(_grown(tester).block.id, 'wish-old');
      // A tap off the card.
      await tester.tapAt(const Offset(5, 395));
      await tester.pump();
      expect(_grown(tester).block.id, 'wish-new');
      await tester.pump(const Duration(seconds: 1));
      await end(tester);
    });
  });

  // A wish of the viewer's own (Plus's Wishlist) on their globe: theirs to
  // delete, from the "…" of its card grown.
  group("a wish of the viewer's own", () {
    final mine = [_wish('mine', 55.75, 37.62, thumb: 'https://p/mine.jpg')];
    late _MockFeedBloc feed;

    Post own({bool wish = true}) => Post(
      id: 'mine',
      createdAt: DateTime(2026),
      author: const User(id: 'me', username: 'me'),
      caption: '',
      location: 'Moscow, Russia',
      media: const [
        ImageMedia(id: 'm', url: 'https://p/mine.jpg', thumbUrl: 'x'),
      ],
      isWish: wish,
    );

    final more = find.byKey(const ValueKey('pinCardMore'));

    setUpAll(() => registerFallbackValue(const FeedPageRequested()));

    setUp(() {
      feed = _MockFeedBloc();
      when(
        () => harness.posts.deletePost(id: any(named: 'id')),
      ).thenAnswer((call) async => call.namedArguments[#id] as String);
    });

    Future<void> grown(WidgetTester tester, Post post) async {
      await pump(
        tester,
        given: [_wish(post.id, 55.75, 37.62, thumb: 'https://p/mine.jpg')],
        feed: feed,
      );
      controller.moveTo(56, 34);
      await tester.pump();
      await tester.pump();
      await tester.tapAt(
        tester.getCenter(
          find.byWidgetPredicate(
            (w) => w is OtherPinPhoto && w.url == 'https://p/mine.jpg',
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      // None until it is in (whose it is, and that it is a wish).
      expect(more, findsNothing);
      served[post.id]!.complete(post);
      await tester.pump();
      await tester.pump();
    }

    /// A sheet or a dialog in (or out): the globe never settles (its
    /// stars).
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> end(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('its "…": delete, asked first; then gone from the globe and '
        'from Home', (tester) async {
      await grown(tester, own());
      expect(_grown(tester).big, isTrue);
      expect(more, findsOneWidget);
      // In the top right corner of its photo.
      final card = tester.getRect(find.byType(PostPinCard));
      expect(tester.getRect(more).topRight, card.topRight);

      await tester.tap(more);
      await settle(tester);
      await tester.tap(find.text('Delete'));
      await settle(tester);
      expect(find.text('Delete post'), findsOneWidget);
      verifyNever(() => harness.posts.deletePost(id: any(named: 'id')));
      // The menu's taps were no taps off it: still grown behind.
      expect(_grown(tester).big, isTrue);
      await tester.tap(find.text('Delete').last);
      await settle(tester);

      verify(() => harness.posts.deletePost(id: 'mine')).called(1);
      final sent = verify(() => feed.add(captureAny())).captured;
      final update = (sent.single as FeedUpdateRequested).update;
      expect(update.newPost.id, 'mine');
      expect(update.isDelete, isTrue);
      expect(find.byType(PostPinCard), findsNothing, reason: 'shrunk away');
      await end(tester);
    });

    testWidgets('cancelled: kept, and still grown', (tester) async {
      await grown(tester, own());
      await tester.tap(more);
      await settle(tester);
      await tester.tap(find.text('Delete'));
      await settle(tester);
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      verifyNever(() => harness.posts.deletePost(id: any(named: 'id')));
      expect(_grown(tester).big, isTrue);
      await end(tester);
    });

    testWidgets("someone else's post on the wishlist: no \"…\"", (
      tester,
    ) async {
      await grown(tester, _post('theirs'));
      expect(_grown(tester).big, isTrue);
      expect(more, findsNothing);
      await end(tester);
    });

    testWidgets('a wish of someone else on the wishlist: no "…"', (
      tester,
    ) async {
      final theirs = _post('theirs');
      await grown(
        tester,
        Post(
          id: theirs.id,
          createdAt: theirs.createdAt,
          author: theirs.author,
          caption: '',
          location: theirs.location,
          media: theirs.media,
          isWish: true,
        ),
      );
      expect(_grown(tester).big, isTrue);
      expect(more, findsNothing);
      await end(tester);
    });

    testWidgets('not a wish (a post of theirs, never on it): no "…"', (
      tester,
    ) async {
      await grown(tester, own(wish: false));
      expect(more, findsNothing);
      await end(tester);
    });

    test('the given spot', () => expect(mine.single.postId, 'mine'));
  });
}
