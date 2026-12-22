import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:instagram_blocks_ui/instagram_blocks_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:posts_repository/posts_repository.dart';
import 'package:shared/shared.dart';
import 'package:stories_repository/stories_repository.dart';
import 'package:treepnet/app/app.dart';
import 'package:treepnet/comments/comments.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:user_repository/user_repository.dart';

import '../feed/helpers/globe_harness.dart';

class _MockCommentsBloc extends MockBloc<CommentsEvent, CommentsState>
    implements CommentsBloc {}

class _MockStoriesRepository extends Mock implements StoriesRepository {}

Comment _comment(String id, String author) => Comment(
  id: id,
  postId: 'post',
  author: PostAuthor(id: author, avatarUrl: '', username: author),
  content: 'comment $id',
  createdAt: DateTime(2026),
);

/// A post's comments after one above another goes (deleted, a block): each
/// row stays its own comment's — its likes, its replies, and what its like
/// and delete act on. Kept by position, the rows below went on acting on the
/// comment that used to be there: a post owner could delete someone else's.
void main() {
  late MockPostsRepository posts;
  late MockUserRepository users;
  late _MockStoriesRepository stories;
  late MockAppBloc app;
  late _MockCommentsBloc comments;
  late StreamController<CommentsState> states;

  final first = _comment('c1', 'one');
  final second = _comment('c2', 'two');
  final third = _comment('c3', 'three');

  setUp(() {
    posts = MockPostsRepository();
    users = MockUserRepository();
    stories = _MockStoriesRepository();
    app = MockAppBloc();
    comments = _MockCommentsBloc();
    states = StreamController<CommentsState>();
    addTearDown(states.close);
    // Signed in as the post's owner, who may delete any comment on it.
    whenListen(
      app,
      const Stream<AppState>.empty(),
      initialState: const AppState.authenticated(User(id: 'owner')),
    );
    whenListen(
      comments,
      states.stream,
      initialState: CommentsState(
        status: CommentsStatus.populated,
        comments: [first, second, third],
      ),
    );
    // Each comment's likes: 1, 2 and 3.
    when(
      () => posts.commentStatsOfComment(commentId: any(named: 'commentId')),
    ).thenAnswer((call) {
      final id = call.namedArguments[#commentId] as String;
      return Stream.value(
        CommentStats(
          likes: int.parse(id.substring(1)),
          isLiked: false,
          isLikedByPostAuthor: false,
        ),
      );
    });
    when(
      () => posts.repliedCommentsOf(commentId: any(named: 'commentId')),
    ).thenAnswer((_) => Stream.value(const <Comment>[]));
    when(
      () => posts.like(
        id: any(named: 'id'),
        post: any(named: 'post'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => posts.deleteComment(id: any(named: 'id')),
    ).thenAnswer((_) async {});
    when(
      () => users.travelTierOf(userId: any(named: 'userId')),
    ).thenAnswer((_) => Stream.value(0));
    when(
      () => stories.mergedStories(
        authorId: any(named: 'authorId'),
        userId: any(named: 'userId'),
      ),
    ).thenAnswer((_) => Stream.value(const <Story>[]));
  });

  Future<void> pump(WidgetTester tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) {
            // The app's block texts (a comment row's "Delete" and likes),
            // set as the app sets them.
            initUtilities(context, const Locale('en'));
            return Scaffold(
              body: CommentInheritedWidget(
                commentInputController: CommentInputController(),
                child: CommentsListView(
                  post: PostLargeBlock(
                    id: 'post',
                    author: const PostAuthor(
                      id: 'owner',
                      avatarUrl: '',
                      username: 'owner',
                    ),
                    createdAt: DateTime(2026),
                    media: const [],
                    caption: '',
                  ),
                  scrollController: scroll,
                ),
              ),
            );
          },
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider<PostsRepository>.value(value: posts),
          RepositoryProvider<UserRepository>.value(value: users),
          RepositoryProvider<StoriesRepository>.value(value: stories),
        ],
        child: MultiBlocProvider(
          providers: [
            BlocProvider<AppBloc>.value(value: app),
            BlocProvider<CommentsBloc>.value(value: comments),
          ],
          // On a router, as in the app (the delete's confirm closes
          // through it).
          child: MaterialApp.router(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            routerConfig: router,
          ),
        ),
      ),
    );
    await tester.pump();
  }

  /// The first comment goes; the second is now the first row.
  Future<void> removeFirst(WidgetTester tester) async {
    states.add(
      CommentsState(
        status: CommentsStatus.populated,
        comments: [second, third],
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  /// The likes the row of [comment] shows.
  int likesShownFor(WidgetTester tester, Comment comment) => tester
      .widget<UserComment>(
        find.byWidgetPredicate(
          (w) => w is UserComment && w.comment.id == comment.id,
        ),
      )
      .likesCount;

  testWidgets('a like goes to the comment in the row', (tester) async {
    await pump(tester);
    expect(likesShownFor(tester, second), 2);
    await removeFirst(tester);
    // Its own likes, not those of the one that used to be above it.
    expect(likesShownFor(tester, second), 2);
    expect(likesShownFor(tester, third), 3);
    // The first row's heart (LikeButton: the package doesn't export it).
    await tester.tap(
      find
          .byWidgetPredicate((w) => w.runtimeType.toString() == 'LikeButton')
          .first,
    );
    await tester.pump();
    verify(() => posts.like(id: 'c2', post: false)).called(1);
    verifyNever(
      () => posts.like(
        id: 'c1',
        post: any(named: 'post'),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a delete deletes the comment in the row', (tester) async {
    await pump(tester);
    await removeFirst(tester);
    // The first row's ⋮ (now the second comment's).
    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    // Confirmed in the dialog.
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    await tester.tap(find.text(l10n.deleteText).last);
    await tester.pumpAndSettle();
    verify(() => posts.deleteComment(id: 'c2')).called(1);
    verifyNever(() => posts.deleteComment(id: 'c1'));
  });
}
