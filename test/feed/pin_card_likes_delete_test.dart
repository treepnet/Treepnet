import 'package:app_ui/app_ui.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:posts_repository/posts_repository.dart';
import 'package:shared/shared.dart' hide NumDurationExtension;
import 'package:treepnet/app/features/app_features.dart';
import 'package:treepnet/feed/bloc/feed_bloc.dart';
import 'package:treepnet/feed/new_feed/pin_card_delete.dart';
import 'package:treepnet/feed/new_feed/post_pin_card.dart';
import 'package:treepnet/feed/post/view/post_likers_page.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:user_repository/user_repository.dart';

class _MockPosts extends Mock implements PostsRepository {}

class _MockUsers extends Mock implements UserRepository {}

class _MockFeedBloc extends MockBloc<FeedEvent, FeedState>
    implements FeedBloc {}

PostLargeBlock _post() => PostLargeBlock(
  id: 'post',
  author: const PostAuthor(id: 'me', avatarUrl: '', username: 'me'),
  createdAt: DateTime(2026),
  caption: '',
  media: const [ImageMedia(id: 'm', url: '')],
  location: 'Moscow',
);

/// [finders] left to right, as on screen.
void _inOrder(WidgetTester tester, List<Finder> finders) {
  final xs = [for (final f in finders) tester.getCenter(f).dx];
  for (var i = 1; i < xs.length; i++) {
    expect(xs[i], greaterThan(xs[i - 1]), reason: 'button $i out of order');
  }
}

/// The card's likes count opens who liked it, as the feed's does; the
/// user's own post has a Delete last (Like | Wishlist | Comment | Share |
/// Delete), asked first as the post's menu asks, then deleted as the menu
/// deletes it.
void main() {
  late _MockPosts posts;
  late _MockUsers users;
  late _MockFeedBloc feed;

  /// Past the page's slide (the card's placeholder shimmers for ever, so
  /// never settled).
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  final like = find.byKey(const ValueKey('pinCardLike'));
  final wishlist = find.byKey(const ValueKey('pinCardWishlist'));
  final comment = find.byKey(const ValueKey('pinCardComment'));
  final share = find.byKey(const ValueKey('pinCardShare'));
  final delete = find.byKey(const ValueKey('pinCardDelete'));

  setUpAll(() => registerFallbackValue(const FeedPageRequested()));

  setUp(() {
    // Saving off, as on the server.
    AppFeatures.off.value = {AppFeature.savedPosts};
    posts = _MockPosts();
    users = _MockUsers();
    when(
      () => users.travelTierOf(userId: any(named: 'userId')),
    ).thenAnswer((_) => Stream.value(0));
    feed = _MockFeedBloc();
    whenListen(
      feed,
      const Stream<FeedState>.empty(),
      initialState: const FeedState.initial(),
    );
    when(
      () => posts.getPostLikers(
        postId: any(named: 'postId'),
        offset: any(named: 'offset'),
        limit: any(named: 'limit'),
      ),
    ).thenAnswer((_) async => const [User(id: 'liker', username: 'liker')]);
    when(
      () => posts.deletePost(id: any(named: 'id')),
    ).thenAnswer((_) async => null);
  });
  tearDown(() => AppFeatures.off.value = const {});

  Future<void> pump(WidgetTester tester, {VoidCallback? onDeleteTap}) =>
      tester.pumpWidget(
        MultiRepositoryProvider(
          providers: [
            RepositoryProvider<PostsRepository>.value(value: posts),
            RepositoryProvider<UserRepository>.value(value: users),
          ],
          child: BlocProvider<FeedBloc>.value(
            value: feed,
            // The question's buttons close it as the app does (go_router).
            child: MaterialApp.router(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('en'),
              routerConfig: GoRouter(
                routes: [
                  GoRoute(
                    path: '/',
                    builder: (context, state) => Scaffold(
                      body: Center(
                        child: SizedBox(
                          width: 320,
                          child: Builder(
                            builder: (context) => PostPinCard(
                              block: _post(),
                              isLiked: false,
                              isBookmarked: false,
                              likesCount: 7,
                              commentsCount: 2,
                              onLikeTap: () {},
                              wishlist: (
                                on: false,
                                count: 3,
                                onTap: () {},
                                onCountTap: () {},
                              ),
                              onDeleteTap: onDeleteTap,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

  testWidgets('a tap on the likes count: who liked it', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('pinCardLikeCount')));
    await settle(tester);
    final page = tester.widget<PostLikersPage>(find.byType(PostLikersPage));
    expect(page.postId, 'post');
    expect(page.wishlist, isFalse);
    verify(
      () => posts.getPostLikers(
        postId: 'post',
        offset: any(named: 'offset'),
        limit: any(named: 'limit'),
      ),
    ).called(1);
  });

  testWidgets('a tap on the heart still likes it, the list not opened', (
    tester,
  ) async {
    var likes = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 320,
            child: PostPinCard(
              block: _post(),
              isLiked: false,
              isBookmarked: false,
              likesCount: 7,
              commentsCount: 2,
              onLikeTap: () => likes++,
            ),
          ),
        ),
      ),
    );
    await tester.tap(
      find.descendant(of: like, matching: find.byType(SvgPicture)),
    );
    await settle(tester);
    expect(likes, 1);
    expect(find.byType(PostLikersPage), findsNothing);
  });

  testWidgets("another's post: no Delete", (tester) async {
    await pump(tester);
    expect(delete, findsNothing);
    _inOrder(tester, [like, wishlist, comment, share]);
  });

  testWidgets('the own post: Like | Wishlist | Comment | Share | Delete', (
    tester,
  ) async {
    var taps = 0;
    await pump(tester, onDeleteTap: () => taps++);
    _inOrder(tester, [like, wishlist, comment, share, delete]);
    await tester.tap(delete);
    expect(taps, 1);
  });

  group('deletePostAsked', () {
    Future<void> ask(WidgetTester tester, VoidCallback onDeleted) async {
      await pump(
        tester,
        onDeleteTap: () {
          final context = tester.element(find.byType(PostPinCard));
          deletePostAsked(context, block: _post(), onDeleted: onDeleted);
        },
      );
      await tester.tap(delete);
      await settle(tester);
    }

    testWidgets("asked first, in the post's menu's words; no: nothing", (
      tester,
    ) async {
      var deleted = 0;
      await ask(tester, () => deleted++);
      expect(find.text('Delete post'), findsOneWidget);
      expect(
        find.text('Are you sure you want to delete this post?'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(find.text('Delete post'), findsNothing);
      expect(deleted, 0);
      verifyNever(() => posts.deletePost(id: any(named: 'id')));
      verifyNever(() => feed.add(any()));
    });

    testWidgets("yes: deleted, out of Home's list, the card told", (
      tester,
    ) async {
      var deleted = 0;
      await ask(tester, () => deleted++);
      await tester.tap(find.text('Delete'));
      await settle(tester);
      verify(() => posts.deletePost(id: 'post')).called(1);
      final update =
          verify(() => feed.add(captureAny())).captured.single
              as FeedUpdateRequested;
      expect(update.update.type, PageUpdateType.delete);
      expect(update.update.newPost.id, 'post');
      expect(deleted, 1);
    });
  });
}
