import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:posts_repository/posts_repository.dart';
import 'package:shared/shared.dart';
import 'package:stories_repository/stories_repository.dart';
import 'package:treepnet/app/app.dart';
import 'package:treepnet/app/features/app_features.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:treepnet/map/view/location_posts_page.dart';
import 'package:user_repository/user_repository.dart';

class _MockAppBloc extends MockBloc<AppEvent, AppState> implements AppBloc {}

class _MockPosts extends Mock implements PostsRepository {}

class _MockStories extends Mock implements StoriesRepository {}

class _MockUsers extends Mock implements UserRepository {}

class _MockScope extends Mock implements SyncScope {}

/// A place on the globe of someone the user doesn't follow: nothing of
/// theirs is on the phone until their profile syncs (ProfileSyncScope), so
/// until then neither tab says there is nothing here.
void main() {
  late _MockAppBloc app;
  late _MockPosts posts;
  late _MockStories stories;
  late _MockUsers users;
  late _MockScope scope;
  late Completer<void> synced;
  late StreamController<List<Post>> postsHere;

  setUp(() {
    app = _MockAppBloc();
    posts = _MockPosts();
    stories = _MockStories();
    users = _MockUsers();
    scope = _MockScope();
    postsHere = StreamController<List<Post>>();
    whenListen(
      app,
      const Stream<AppState>.empty(),
      initialState: const AppState.authenticated(User(id: 'me')),
    );
    when(() => scope.synced).thenAnswer((_) => synced.future);
    when(() => users.profileScope('author')).thenReturn(scope);
    when(
      () => posts.postsInRegion(userId: 'author', iso: 'UZ-TK'),
    ).thenAnswer((_) => postsHere.stream);
    when(
      () => stories.locationStoriesOf(userId: 'author', regionIso: 'UZ-TK'),
    ).thenAnswer((_) => Stream.value(const <Story>[]));
  });

  tearDown(() => postsHere.close());

  /// The page open. (Its completer made here, in the test's fake time: one
  /// made in setUp would answer only after the test.)
  Future<void> pump(WidgetTester tester) {
    synced = Completer<void>();
    return tester.pumpWidget(
      MultiBlocProvider(
        providers: [BlocProvider<AppBloc>.value(value: app)],
        child: MultiRepositoryProvider(
          providers: [
            RepositoryProvider<PostsRepository>.value(value: posts),
            RepositoryProvider<StoriesRepository>.value(value: stories),
            RepositoryProvider<UserRepository>.value(value: users),
          ],
          child: AppFeaturesScope(
            child: const MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: Locale('en'),
              home: LocationPostsPage(
                userId: 'author',
                regionIso: 'UZ-TK',
                regionName: 'Tashkent',
                scope: LocationPostsScope.region,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Finder empty(WidgetTester tester) => find.text(
    tester.element(find.byType(LocationPostsPage)).l10n.noPostsHereText,
  );

  final spinner = find.byType(CircularProgressIndicator);

  testWidgets("none on the phone yet: it waits for theirs, not 'none here'", (
    tester,
  ) async {
    await pump(tester);
    postsHere.add(const []);
    await tester.pump();
    expect(spinner, findsOneWidget);
    expect(empty(tester), findsNothing);
    // Their profile came, and with it nothing here: now it says so.
    synced.complete();
    await tester.pump();
    await tester.pump();
    expect(spinner, findsNothing);
    expect(empty(tester), findsOneWidget);
  });

  testWidgets('offline (it never comes): after 10 s it says none here', (
    tester,
  ) async {
    await pump(tester);
    postsHere.add(const []);
    await tester.pump(const Duration(seconds: 9));
    expect(empty(tester), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(empty(tester), findsOneWidget);
  });

  testWidgets('stories waiting too: none yet is not none', (tester) async {
    await pump(tester);
    postsHere.add(const []);
    await tester.pump();
    final l10n = tester.element(find.byType(LocationPostsPage)).l10n;
    await tester.tap(find.text(l10n.locationTabStories));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(l10n.noStoriesHereText), findsNothing);
    synced.complete();
    await tester.pump();
    await tester.pump();
    expect(find.text(l10n.noStoriesHereText), findsOneWidget);
  });

  testWidgets('stories switched off: the posts here alone, no tabs', (
    tester,
  ) async {
    AppFeatures.off.value = {AppFeature.stories};
    addTearDown(() => AppFeatures.off.value = const {});
    await pump(tester);
    postsHere.add(const []);
    synced.complete();
    await tester.pump();
    await tester.pump();
    final l10n = tester.element(find.byType(LocationPostsPage)).l10n;
    expect(find.byType(TabBar), findsNothing);
    expect(find.text(l10n.locationTabStories), findsNothing);
    expect(empty(tester), findsOneWidget);
  });

  testWidgets('stories on: Posts and Stories tabs', (tester) async {
    await pump(tester);
    final l10n = tester.element(find.byType(LocationPostsPage)).l10n;
    expect(find.byType(TabBar), findsOneWidget);
    expect(find.text(l10n.locationTabStories), findsOneWidget);
    synced.complete();
    await tester.pump(const Duration(seconds: 11));
  });
}
