import 'package:app_ui/app_ui.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
// The footer is the card's own part.
// ignore: implementation_imports
import 'package:instagram_blocks_ui/src/like_button.dart';
// ignore: implementation_imports
import 'package:instagram_blocks_ui/src/post_large/post_footer.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mocktail/mocktail.dart';
import 'package:posts_repository/posts_repository.dart';
import 'package:shared/shared.dart';
import 'package:treepnet/app/features/app_features.dart';
import 'package:treepnet/feed/new_feed/post_pin_card.dart';
import 'package:treepnet/feed/post/bloc/post_bloc.dart';
import 'package:treepnet/feed/post/view/post_likers_page.dart';
import 'package:treepnet/feed/post/widgets/post_popup_dialog.dart';
import 'package:treepnet/feed/post/widgets/post_wishlist.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:user_repository/user_repository.dart';

class _MockPosts extends Mock implements PostsRepository {}

class _MockUsers extends Mock implements UserRepository {}

class _MockPostBloc extends MockBloc<PostEvent, PostState>
    implements PostBloc {}

PostLargeBlock _post({String? location = 'Moscow'}) => PostLargeBlock(
  id: 'post',
  author: const PostAuthor(id: 'author', avatarUrl: '', username: 'author'),
  createdAt: DateTime(2026),
  caption: '',
  media: const [ImageMedia(id: 'm', url: '')],
  location: location,
);

final _iconOff = find.byKey(const ValueKey('wishlistIconOff'));
final _iconOn = find.byKey(const ValueKey('wishlistIconOn'));

/// The colour an icon (an SvgPicture) is drawn in.
ColorFilter? _tint(WidgetTester tester, Finder icon) =>
    (tester.widget(icon) as dynamic).colorFilter as ColorFilter?;

/// [finders] left to right, as on screen.
void _inOrder(WidgetTester tester, List<Finder> finders) {
  final xs = [for (final f in finders) tester.getCenter(f).dx];
  for (var i = 1; i < xs.length; i++) {
    expect(xs[i], greaterThan(xs[i - 1]), reason: 'button $i out of order');
  }
}

/// The wishlist button under others' posts with a place: like, wishlist,
/// comment, share (then save); filled and red once on, as a liked heart
/// (red now, not pink); its count opens who added it; on the user's own
/// post only the count and the list; gone where it can't be, and doing
/// nothing when the server switches it off.
void main() {
  setUpAll(initializeDateFormatting);
  setUp(() => AppFeatures.off.value = const {});
  tearDown(() => AppFeatures.off.value = const {});

  group('the globe card', () {
    final like = find.byKey(const ValueKey('pinCardLike'));
    final wishlist = find.byKey(const ValueKey('pinCardWishlist'));
    final comment = find.byKey(const ValueKey('pinCardComment'));
    final share = find.byKey(const ValueKey('pinCardShare'));
    final count = find.byKey(const ValueKey('pinCardWishlistCount'));

    Future<void> pump(
      WidgetTester tester, {
      WishlistButton? button,
      bool isLiked = false,
      VoidCallback? onLikeTap,
    }) => tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 320,
            child: PostPinCard(
              block: _post(),
              isLiked: isLiked,
              isBookmarked: false,
              likesCount: 7,
              commentsCount: 2,
              onLikeTap: onLikeTap,
              wishlist: button,
            ),
          ),
        ),
      ),
    );

    testWidgets('like, wishlist, comment, share', (tester) async {
      await pump(
        tester,
        button: (on: false, count: 3, onTap: () {}, onCountTap: () {}),
      );
      _inOrder(tester, [like, wishlist, comment, share]);
      expect(find.descendant(of: wishlist, matching: _iconOff), findsOne);
      expect(find.descendant(of: wishlist, matching: find.text('3')), findsOne);
    });

    testWidgets('none: like, comment, share', (tester) async {
      await pump(tester);
      expect(wishlist, findsNothing);
      _inOrder(tester, [like, comment, share]);
    });

    testWidgets('a tap on it puts it on or off; on its count, the list', (
      tester,
    ) async {
      var taps = 0;
      var countTaps = 0;
      await pump(
        tester,
        button: (
          on: false,
          count: 3,
          onTap: () => taps++,
          onCountTap: () => countTaps++,
        ),
      );
      await tester.tap(_iconOff);
      expect((taps, countTaps), (1, 0));
      await tester.tap(count);
      expect((taps, countTaps), (1, 1));
    });

    // Its count opens who liked it (pin_card_likes_delete_test.dart).
    testWidgets("a like's heart is still the like's", (tester) async {
      var likes = 0;
      await pump(tester, onLikeTap: () => likes++);
      await tester.tap(
        find.descendant(
          of: like,
          matching: find.byWidgetPredicate(
            (w) => w.runtimeType.toString() == 'SvgPicture',
          ),
        ),
      );
      expect(likes, 1);
    });

    testWidgets('on: filled and red; a like red too', (tester) async {
      await pump(
        tester,
        isLiked: true,
        button: (on: true, count: 1, onTap: () {}, onCountTap: () {}),
      );
      const red = ColorFilter.mode(AppColors.red, BlendMode.srcIn);
      expect(_tint(tester, _iconOn), red);
      final heart = find.descendant(
        of: like,
        matching: find.byWidgetPredicate(
          (w) => w.runtimeType.toString() == 'SvgPicture',
        ),
      );
      expect(_tint(tester, heart), red);
    });
  });

  group('wishlistButtonOf', () {
    late _MockPosts posts;
    late _MockPostBloc bloc;

    setUpAll(() => registerFallbackValue(const PostWishlistRequested()));

    setUp(() {
      posts = _MockPosts();
      when(
        () => posts.getPostWishlisters(
          postId: any(named: 'postId'),
          offset: any(named: 'offset'),
          limit: any(named: 'limit'),
        ),
      ).thenAnswer((_) async => const []);
      bloc = _MockPostBloc();
    });

    /// The card's state: [wishlists] have it, the user's own if [on]; the
    /// user's post if [owner].
    void state({int wishlists = 0, bool on = false, bool owner = false}) =>
        whenListen(
          bloc,
          const Stream<PostState>.empty(),
          initialState: const PostState.initial().copyWith(
            wishlists: wishlists,
            isWishlisted: on,
            isOwner: owner,
          ),
        );

    /// What the taps asked the bloc for: on (true) or off (false).
    List<bool?> asked() => [
      for (final event in verify(() => bloc.add(captureAny())).captured)
        (event as PostWishlistRequested).wished,
    ];

    /// The button on a screen, as the cards build it.
    Future<void> pump(WidgetTester tester, PostBlock block) =>
        tester.pumpWidget(
          RepositoryProvider<PostsRepository>.value(
            value: posts,
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: Scaffold(
                body: Builder(
                  builder: (context) {
                    final button = wishlistButtonOf(
                      context,
                      block: block,
                      bloc: bloc,
                      state: bloc.state,
                    );
                    if (button == null) return const Text('none');
                    return Column(
                      children: [
                        TextButton(
                          onPressed: button.onTap,
                          child: Text('tap ${button.on} ${button.count}'),
                        ),
                        TextButton(
                          onPressed: button.onCountTap,
                          child: const Text('count'),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        );

    testWidgets("someone else's post: on, then off, as it showed", (
      tester,
    ) async {
      state(wishlists: 2);
      await pump(tester, _post());
      await tester.tap(find.text('tap false 2'));
      expect(asked(), [true]);

      state(wishlists: 3, on: true);
      await pump(tester, _post());
      await tester.tap(find.text('tap true 3'));
      expect(asked(), [false]);
    });

    testWidgets('the count: who added it', (tester) async {
      state(wishlists: 2);
      await pump(tester, _post());
      await tester.tap(find.text('count'));
      await tester.pumpAndSettle();
      expect(find.byType(PostLikersPage), findsOne);
      expect(find.text('Wishlist'), findsOne);
      expect(find.text('No one has added it yet'), findsOne);
      verify(
        () => posts.getPostWishlisters(postId: 'post', offset: 0, limit: 30),
      ).called(1);
      verifyNever(
        () => posts.getPostLikers(
          postId: any(named: 'postId'),
          offset: any(named: 'offset'),
          limit: any(named: 'limit'),
        ),
      );
    });

    testWidgets("the user's own post: the list, never on", (tester) async {
      state(wishlists: 2, owner: true);
      await pump(tester, _post());
      await tester.tap(find.text('tap false 2'));
      await tester.pumpAndSettle();
      expect(find.byType(PostLikersPage), findsOne);
      verifyNever(() => bloc.add(any()));
    });

    testWidgets('none on a post without a place', (tester) async {
      state();
      await pump(tester, _post(location: null));
      expect(find.text('none'), findsOne);
      await pump(tester, _post(location: '  '));
      expect(find.text('none'), findsOne);
    });

    testWidgets('none once switched off', (tester) async {
      state();
      await pump(tester, _post());
      expect(find.text('none'), findsNothing);
      AppFeatures.off.value = {AppFeature.wishlist};
      await pump(tester, _post());
      expect(find.text('none'), findsOne);
    });
  });

  group('PostBloc', () {
    late _MockPosts posts;

    setUp(() {
      posts = _MockPosts();
      when(
        () => posts.wishlist(
          id: any(named: 'id'),
          wished: any(named: 'wished'),
        ),
      ).thenAnswer((_) async {});
    });

    blocTest<PostBloc, PostState>(
      'asks for the outcome the button showed',
      build: () => PostBloc(
        postId: 'post',
        postsRepository: posts,
        userRepository: _MockUsers(),
      ),
      act: (bloc) => bloc.add(const PostWishlistRequested(wished: true)),
      verify: (_) =>
          verify(() => posts.wishlist(id: 'post', wished: true)).called(1),
    );

    blocTest<PostBloc, PostState>(
      'switched off: nothing is added, whatever asks',
      setUp: () => AppFeatures.off.value = {AppFeature.wishlist},
      build: () => PostBloc(
        postId: 'post',
        postsRepository: posts,
        userRepository: _MockUsers(),
      ),
      act: (bloc) => bloc.add(const PostWishlistRequested(wished: true)),
      expect: () => const <PostState>[],
      verify: (_) => verifyNever(
        () => posts.wishlist(
          id: any(named: 'id'),
          wished: any(named: 'wished'),
        ),
      ),
    );
  });

  testWidgets('the post page: like, wishlist, comment, share', (tester) async {
    bool asset(Widget w, String name) =>
        w.runtimeType.toString() == 'SvgPicture' &&
        '${(w as dynamic).bytesLoader.assetName}'.contains(name);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PostFooter(
            block: _post(),
            indicatorValue: ValueNotifier(0),
            mediasUrl: const [],
            isLiked: false,
            likePost: () {},
            isBookmarked: false,
            bookmarkPost: null,
            commentsCount: 0,
            onAvatarTap: (_) {},
            onUserTap: (_) {},
            onCommentsTap: (_) {},
            onPostShareTap: (_, _) {},
            wishlist: const SizedBox(key: ValueKey('wish'), width: 24),
          ),
        ),
      ),
    );
    _inOrder(tester, [
      find.byType(LikeButton),
      find.byKey(const ValueKey('wish')),
      find.byWidgetPredicate((w) => asset(w, 'comment_lined')),
      find.byWidgetPredicate((w) => asset(w, 'share_lined')),
    ]);
  });

  group('the long-press card', () {
    final likeKey = GlobalKey();
    final commentKey = GlobalKey();
    final shareKey = GlobalKey();
    final saveKey = GlobalKey();
    final wishlistKey = GlobalKey();

    Future<void> pump(WidgetTester tester, {VoidCallback? onWishlistTap}) {
      final posts = _MockPosts();
      when(
        () => posts.statsOf(postId: 'post'),
      ).thenAnswer((_) => const Stream.empty());
      return tester.pumpWidget(
        BlocProvider(
          create: (_) => PostBloc(
            postId: 'post',
            postsRepository: posts,
            userRepository: _MockUsers(),
          ),
          child: MaterialApp(
            home: Scaffold(
              body: PopupDialogFooter(
                likeButtonKey: likeKey,
                commentOrViewProfileButtonKey: commentKey,
                showComments: true,
                sharePostKey: shareKey,
                saveKey: saveKey,
                wishlistKey: wishlistKey,
                onLikeTap: () {},
                onCommentOrViewProfileTap: () {},
                onShareTap: () {},
                onSaveTap: () {},
                onWishlistTap: onWishlistTap,
              ),
            ),
          ),
        ),
      );
    }

    testWidgets('like, wishlist, comment, share; a tap on it', (tester) async {
      var taps = 0;
      await pump(tester, onWishlistTap: () => taps++);
      _inOrder(tester, [
        find.byKey(likeKey),
        find.byKey(wishlistKey),
        find.byKey(commentKey),
        find.byKey(shareKey),
      ]);
      await tester.tap(_iconOff);
      expect(taps, 1);
    });

    testWidgets('none where it can be none', (tester) async {
      await pump(tester);
      expect(_iconOff, findsNothing);
      _inOrder(tester, [
        find.byKey(likeKey),
        find.byKey(commentKey),
        find.byKey(shareKey),
      ]);
    });
  });
}
