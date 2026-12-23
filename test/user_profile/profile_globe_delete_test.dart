import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:posts_repository/posts_repository.dart';
import 'package:shared/shared.dart' hide NumDurationExtension;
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

const _pins = <TravelPin>[
  (
    postId: 'post-2',
    lat: 41.01,
    lng: 28.97,
    name: null,
    thumb: 'https://p/2.jpg',
    photos: 1,
  ),
];

final _delete = find.byKey(const ValueKey('pinCardDelete'));

/// A post grown on a profile's globe: the user's own has a Delete, asked
/// first, the card staying grown under the question; once deleted, back on
/// the globe at once and out of Home. Someone else's has none.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await GeoRegions.instance.load();
    registerFallbackValue(const FeedPageRequested());
  });

  late GlobeHarness harness;
  late _MockFeedBloc feed;
  late GlobeController controller;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    harness = GlobeHarness();
    feed = _MockFeedBloc();
    whenListen(
      feed,
      const Stream<FeedState>.empty(),
      initialState: const FeedState.initial(),
    );
    controller = GlobeController();
    addTearDown(controller.dispose);
    when(
      () => harness.posts.deletePost(id: any(named: 'id')),
    ).thenAnswer((_) async => null);
  });

  /// [owner]'s globe, Istanbul's photo (post-2) on it, theirs.
  Future<void> pump(WidgetTester tester, {required String owner}) async {
    when(() => harness.posts.getPostBy(id: 'post-2')).thenAnswer(
      (_) async => Post(
        id: 'post-2',
        createdAt: DateTime(2026),
        author: User(id: owner, username: owner),
        caption: '',
        media: const [ImageMedia(id: 'm', url: 'https://p/2.jpg')],
      ),
    );
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 440,
                height: 600,
                child: ProfilePhotoGlobe(
                  userId: owner,
                  controller: controller,
                  visitedCounts: const {},
                  points: [
                    for (final pin in _pins)
                      (lat: pin.lat, lng: pin.lng, name: pin.name),
                  ],
                  pins: _pins,
                  padding: EdgeInsets.zero,
                  viewerId: 'me',
                  onTargetTap: (_) {},
                ),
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
    controller.moveTo(35, 50);
    await tester.pump();
    await tester.tapAt(
      tester.getCenter(
        find.byWidgetPredicate(
          (w) => w is OtherPinPhoto && w.url == 'https://p/2.jpg',
        ),
      ),
    );
    await settle(tester);
    expect(find.byType(PostPinCard), findsOneWidget);
  }

  bool grown(WidgetTester tester) =>
      tester.widget<PostPinCard>(find.byType(PostPinCard)).big;

  Future<void> end(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets("someone else's: no Delete", (tester) async {
    await pump(tester, owner: 'author');
    expect(grown(tester), isTrue);
    expect(_delete, findsNothing);
    await end(tester);
  });

  testWidgets('their own: Delete; no: kept, still grown', (tester) async {
    await pump(tester, owner: 'me');
    expect(_delete, findsOneWidget);
    await tester.tap(_delete);
    await settle(tester);
    expect(find.text('Delete post'), findsOneWidget);
    // The question's taps are no taps off it: grown behind.
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    verifyNever(() => harness.posts.deletePost(id: any(named: 'id')));
    expect(grown(tester), isTrue);
    await end(tester);
  });

  testWidgets("yes: deleted, the card gone back, out of Home's list", (
    tester,
  ) async {
    await pump(tester, owner: 'me');
    await tester.tap(_delete);
    await settle(tester);
    await tester.tap(find.text('Delete'));
    await settle(tester);
    verify(() => harness.posts.deletePost(id: 'post-2')).called(1);
    final update =
        verify(() => feed.add(captureAny())).captured.single
            as FeedUpdateRequested;
    expect(update.update.newPost.id, 'post-2');
    expect(update.update.type, PageUpdateType.delete);
    expect(
      find.byWidgetPredicate((w) => w is PostPinCard && w.big),
      findsNothing,
    );
    await end(tester);
  });
}

/// A grow, a sheet or a dialog in (or out): the globe never settles (its
/// stars).
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}
