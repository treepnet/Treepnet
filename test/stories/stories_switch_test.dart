import 'package:bloc_test/bloc_test.dart';
import 'package:database_client/database_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:instagram_blocks_ui/instagram_blocks_ui.dart';
import 'package:mocktail/mocktail.dart';
// The app reaches PowerSync through powersync_repository; the type is needed
// here to write rows.
// ignore: depend_on_referenced_packages
import 'package:powersync/powersync.dart' show PowerSyncDatabase;
import 'package:powersync_repository/powersync_repository.dart';
import 'package:stories_repository/stories_repository.dart';
import 'package:treepnet/app/app.dart';
import 'package:treepnet/app/features/app_features.dart';
import 'package:treepnet/chat/chat_share_ref.dart';
import 'package:treepnet/chat/shared_message_card.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:treepnet/stories/stories.dart';
import 'package:treepnet/user_profile/widgets/profile_sync_scope.dart';
import 'package:user_repository/user_repository.dart';

import '../helpers/powersync_test_db.dart';

class _MockAppBloc extends MockBloc<AppEvent, AppState> implements AppBloc {}

class _MockStories extends Mock implements StoriesRepository {}

class _MockUsers extends Mock implements UserRepository {}

class _MockScope extends Mock implements SyncScope {}

class _MockPowerSyncRepository extends Mock implements PowerSyncRepository {}

class _Pushes extends NavigatorObserver {
  int count = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => count++;
}

const _me = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';

/// Stories switched off from the server (AppFeatures): none shows, and none
/// of their work runs — no story watched, synced, fetched or drawn.
void main() {
  late _MockAppBloc app;
  late _MockStories stories;
  late _MockUsers users;

  setUp(() {
    AppFeatures.off.value = const {};
    app = _MockAppBloc();
    stories = _MockStories();
    users = _MockUsers();
    whenListen(
      app,
      const Stream<AppState>.empty(),
      initialState: const AppState.authenticated(User(id: 'me')),
    );
    when(
      () => stories.mergedStories(
        authorId: any(named: 'authorId'),
        userId: any(named: 'userId'),
      ),
    ).thenAnswer((_) => const Stream.empty());
  });

  tearDown(() => AppFeatures.off.value = const {});

  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    List<NavigatorObserver> observers = const [],
  }) => tester.pumpWidget(
    BlocProvider<AppBloc>.value(
      value: app,
      child: MultiRepositoryProvider(
        providers: [
          RepositoryProvider<StoriesRepository>.value(value: stories),
          RepositoryProvider<UserRepository>.value(value: users),
        ],
        child: AppFeaturesScope(
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            navigatorObservers: observers,
            home: Scaffold(body: Center(child: child)),
          ),
        ),
      ),
    ),
  );

  group('an avatar', () {
    String? tapped;
    Widget avatar() => UserStoriesAvatar(
      author: const User(id: 'author', avatarUrl: 'https://a/1.jpg'),
      onAvatarTap: (url) => tapped = url,
    );

    testWidgets('on: their stories watched, for the ring', (tester) async {
      await pump(tester, avatar());
      verify(
        () => stories.mergedStories(authorId: 'author', userId: 'me'),
      ).called(1);
    });

    testWidgets('off: the photo alone; no story watched; a tap is a tap', (
      tester,
    ) async {
      AppFeatures.off.value = {AppFeature.stories};
      tapped = null;
      await pump(tester, avatar());
      expect(find.byType(UserProfileAvatar), findsOneWidget);
      verifyNever(
        () => stories.mergedStories(
          authorId: any(named: 'authorId'),
          userId: any(named: 'userId'),
        ),
      );
      await tester.tap(find.byType(UserProfileAvatar));
      expect(tapped, 'https://a/1.jpg');
    });
  });

  group("a chat's header", () {
    late _MockScope scope;

    setUp(() {
      scope = _MockScope();
      when(
        () =>
            users.chatPeerScope(any(), withStories: any(named: 'withStories')),
      ).thenReturn(scope);
    });

    for (final on in [true, false]) {
      testWidgets(
        on
            ? 'on: their card and stories synced'
            : 'off: their card synced, not their stories',
        (tester) async {
          if (!on) AppFeatures.off.value = {AppFeature.stories};
          await pump(
            tester,
            const ProfileSyncScope(
              userId: 'peer',
              chatHeader: true,
              child: SizedBox(),
            ),
          );
          verify(() => users.chatPeerScope('peer', withStories: on)).called(1);
        },
      );
    }
  });

  testWidgets('a story shared in a chat: "unavailable", not fetched, not '
      'opened', (tester) async {
    AppFeatures.off.value = {AppFeature.stories};
    final pushes = _Pushes();
    await pump(
      tester,
      SizedBox(
        width: 240,
        child: Builder(
          builder: (context) =>
              buildSharedMessage(context, encodeStoryShare('s1')) ??
              const SizedBox(),
        ),
      ),
      observers: [pushes],
    );
    await tester.pump();
    final l10n = tester.element(find.byType(Scaffold)).l10n;
    expect(find.text(l10n.storyUnavailableText), findsOneWidget);
    verifyNever(() => stories.getStoryBy(id: any(named: 'id')));
    final before = pushes.count;
    await tester.tap(find.text(l10n.storyUnavailableText));
    await tester.pump();
    expect(pushes.count, before);
  });

  testWidgets('making a story: the camera never opens', (tester) async {
    AppFeatures.off.value = {AppFeature.stories};
    final pushes = _Pushes();
    await pump(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => startStoryCreation(context, const User(id: 'me')),
          child: const Text('story'),
        ),
      ),
      observers: [pushes],
    );
    final before = pushes.count;
    await tester.tap(find.text('story'));
    await tester.pump();
    expect(pushes.count, before);
  });

  group("a profile globe's regions (on the phone's database)", () {
    late PowerSyncDatabase db;
    late PowerSyncDatabaseClient client;

    setUp(() async {
      AuthSession.instance.update(
        AuthTokens(
          idToken: 'id',
          accessToken: 'id',
          refreshToken: null,
          idTokenExpiry: DateTime.utc(2100),
          claims: const {'sub': _me},
        ),
      );
      db = await openTestPowerSyncDb();
      final repo = _MockPowerSyncRepository();
      when(repo.db).thenReturn(db);
      client = PowerSyncDatabaseClient(powerSyncRepository: repo);
      // A post in Tashkent, a story pinned in Samarkand.
      await db.execute(
        'INSERT INTO posts (id, user_id, created_at, location_region) '
        "VALUES ('p1', ?, '2026-01-01T00:00:00Z', 'UZ-TK')",
        [_me],
      );
      await db.execute("INSERT INTO stories (id, user_id) VALUES ('s1', ?)", [
        _me,
      ]);
      await db.execute(
        'INSERT INTO location_stories (id, user_id, story_id, region_iso, '
        "lat, lng) VALUES ('l1', ?, 's1', 'UZ-SA', 39.6, 66.9)",
        [_me],
      );
    });

    tearDown(AuthSession.instance.clear);

    test('with stories: the story pin colours its region', () async {
      expect(await client.visitedRegionCountsOf(userId: _me).first, {
        'UZ-TK': 1,
        'UZ-SA': 1,
      });
    });

    test('without: the posts alone', () async {
      expect(
        await client
            .visitedRegionCountsOf(userId: _me, withStories: false)
            .first,
        {'UZ-TK': 1},
      );
    });
  });
}
