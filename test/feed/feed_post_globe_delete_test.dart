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
import 'package:shared/shared.dart' hide NumDurationExtension;
import 'package:treepnet/app/app.dart';
import 'package:treepnet/feed/bloc/feed_bloc.dart';
import 'package:treepnet/feed/new_feed/feed_post_globe.dart';
import 'package:treepnet/feed/new_feed/post_pin_card.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:treepnet/map/globe_view.dart';
import 'package:user_repository/user_repository.dart';

import 'helpers/globe_harness.dart';

class _MockFeedBloc extends MockBloc<FeedEvent, FeedState>
    implements FeedBloc {}

/// The post 'mine' by the user ('me') in Tashkent; Istanbul's 'mine-2' is
/// theirs too.
final _mine = PostLargeBlock(
  id: 'mine',
  author: const PostAuthor(id: 'me', avatarUrl: '', username: 'me'),
  createdAt: DateTime(2026),
  media: const [ImageMedia(id: 'm1', url: '')],
  caption: '',
);

const _myMap = TravelMap(
  regions: {},
  pins: [
    (
      postId: 'mine',
      lat: 41.36,
      lng: 69.23,
      name: null,
      thumb: null,
      photos: 1,
    ),
    (
      postId: 'mine-2',
      lat: 41.01,
      lng: 28.97,
      name: null,
      thumb: 'https://p/2.jpg',
      photos: 1,
    ),
  ],
);

final _delete = find.byKey(const ValueKey('pinCardDelete'));

/// Home's globe card: the user's own post has a Delete (Like | Wishlist |
/// Comment | Share | Delete), its card staying grown under the question;
/// another of theirs grown on the globe has its own, which deletes it and
/// takes its photo and pin off the globe at once.
void main() {
  late GlobeHarness harness;
  late MockPostsRepository posts;
  late _MockFeedBloc feed;

  setUpAll(() async {
    await initializeDateFormatting();
    registerFallbackValue(const FeedPageRequested());
  });

  setUp(() {
    harness = GlobeHarness();
    posts = harness.posts;
    feed = _MockFeedBloc();
    whenListen(
      feed,
      const Stream<FeedState>.empty(),
      initialState: const FeedState.initial(),
    );
    when(() => posts.travelMapOf(userId: 'me')).thenAnswer((_) async => _myMap);
    when(() => posts.getPostBy(id: 'mine-2')).thenAnswer(
      (_) async => Post(
        id: 'mine-2',
        createdAt: DateTime(2026),
        author: const User(id: 'me', username: 'me'),
        caption: 'Istanbul',
        media: const [ImageMedia(id: 'm2', url: 'https://p/2.jpg')],
      ),
    );
    when(
      () => posts.deletePost(id: any(named: 'id')),
    ).thenAnswer((_) async => null);
  });

  /// [globe] as Home shows it, in the app's router (the question's buttons
  /// close it as the app does).
  Future<void> pump(WidgetTester tester, Widget globe) async {
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: FeedGlobeMode(
              home: true,
              child: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(width: 440, child: globe),
              ),
            ),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<AppBloc>.value(value: harness.app),
          BlocProvider<FeedBloc>.value(value: feed),
        ],
        child: MultiRepositoryProvider(
          providers: [
            RepositoryProvider<PostsRepository>.value(value: posts),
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

  /// Past a card's growing or shrinking (its photo loads for ever here).
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> end(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets("someone else's post: no Delete", (tester) async {
    await pump(tester, FeedPostGlobe(block: globePost));
    expect(find.byKey(const ValueKey('pinCardShare')), findsOneWidget);
    expect(_delete, findsNothing);
    await end(tester);
  });

  testWidgets('their own: Delete after Share; grown, it stays grown while '
      'asked', (tester) async {
    final asked = Completer<void>();
    var asks = 0;
    // No other photos on the globe: the one photo is the post's.
    when(() => posts.travelMapOf(userId: 'me')).thenAnswer(
      (_) async => TravelMap(regions: const {}, pins: [_myMap.pins.first]),
    );
    await pump(
      tester,
      FeedPostGlobe(
        block: _mine,
        onDeleteTap: () {
          asks++;
          return asked.future;
        },
      ),
    );
    expect(
      tester.getCenter(_delete).dx,
      greaterThan(
        tester.getCenter(find.byKey(const ValueKey('pinCardShare'))).dx,
      ),
    );
    // Grown, then Delete: a tap off it (the question's) leaves it grown.
    await tester.tap(find.byType(BlurHashImageThumbnail));
    await settle(tester);
    final grown = tester.getRect(find.byType(PostPinCard)).width;
    expect(grown, greaterThan(300));
    await tester.tap(_delete);
    await tester.pump();
    expect(asks, 1);
    await tester.tapAt(const Offset(2, 2));
    await settle(tester);
    expect(tester.getRect(find.byType(PostPinCard)).width, grown);
    // Answered (no): a tap off it shrinks it again.
    asked.complete();
    await tester.pump();
    await tester.tapAt(const Offset(2, 2));
    await settle(tester);
    expect(tester.getRect(find.byType(PostPinCard)).width, lessThan(grown));
    await end(tester);
  });

  group('another of their own grown on the globe', () {
    Finder istanbul() => find.byWidgetPredicate(
      (w) => w is OtherPinPhoto && w.url == 'https://p/2.jpg',
    );

    Future<void> growIstanbul(WidgetTester tester) async {
      await pump(tester, FeedPostGlobe(block: _mine));
      expect(istanbul(), findsOneWidget);
      await tester.tapAt(tester.getCenter(istanbul()));
      await settle(tester);
      expect(find.byType(PostPinCard), findsNWidgets(2));
    }

    testWidgets('its Delete, asked first; no: nothing', (tester) async {
      await growIstanbul(tester);
      await tester.tap(_delete.last);
      await settle(tester);
      expect(find.text('Delete post'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      verifyNever(() => posts.deletePost(id: any(named: 'id')));
      // Still grown.
      expect(find.byType(PostPinCard), findsNWidgets(2));
      await end(tester);
    });

    testWidgets('yes: deleted, back at once, its photo and pin off the '
        'globe', (tester) async {
      await growIstanbul(tester);
      final pinsBefore = tester.widget<GlobeView>(find.byType(GlobeView));
      expect(pinsBefore.points, hasLength(2));
      await tester.tap(_delete.last);
      await settle(tester);
      await tester.tap(find.text('Delete'));
      await settle(tester);
      verify(() => posts.deletePost(id: 'mine-2')).called(1);
      final update =
          verify(() => feed.add(captureAny())).captured.single
              as FeedUpdateRequested;
      expect(update.update.newPost.id, 'mine-2');
      expect(update.update.type, PageUpdateType.delete);
      // The post's own card alone; Istanbul gone, its pin too.
      expect(find.byType(PostPinCard), findsOneWidget);
      expect(istanbul(), findsNothing);
      final globe = tester.widget<GlobeView>(find.byType(GlobeView));
      expect(globe.points, hasLength(1));
      expect(globe.points.single.lat, 41.36);
      await end(tester);
    });
  });
}
