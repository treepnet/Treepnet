import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
// The footer is the card's own part.
// ignore: implementation_imports
import 'package:instagram_blocks_ui/src/post_large/post_footer.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mocktail/mocktail.dart';
import 'package:posts_repository/posts_repository.dart';
import 'package:shared/shared.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:treepnet/app/app.dart';
import 'package:treepnet/app/features/app_features.dart';
import 'package:treepnet/feed/new_feed/post_pin_card.dart';
import 'package:treepnet/feed/post/bloc/post_bloc.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:treepnet/settings/view/saved_posts_page.dart';
import 'package:treepnet/settings/view/settings_page.dart';
import 'package:treepnet/user_profile/bloc/user_profile_bloc.dart';
import 'package:treepnet/user_profile/view/user_profile_page.dart';
import 'package:user_repository/user_repository.dart';

class _MockAppBloc extends MockBloc<AppEvent, AppState> implements AppBloc {}

class _MockPosts extends Mock implements PostsRepository {}

class _MockUsers extends Mock implements UserRepository {}

class _MockProfile extends MockBloc<UserProfileEvent, UserProfileState>
    implements UserProfileBloc {}

const _l10n = AppLocalizations.localizationsDelegates;

/// Parts of the app the server can switch off (version.json's `features`):
/// on until it says otherwise, then as it last said; gone from the screens
/// and doing nothing while off.
void main() {
  // The time under a post's description.
  setUpAll(initializeDateFormatting);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppFeatures.off.value = const {};
  });

  tearDown(() => AppFeatures.off.value = const {});

  final post = PostLargeBlock(
    id: 'post-1',
    author: const PostAuthor(id: 'author', avatarUrl: '', username: 'author'),
    createdAt: DateTime(2026),
    media: const [ImageMedia(id: 'm1', url: '')],
    caption: 'Samarkand at dawn',
  );

  group('the switches', () {
    test('all on, until the server names one false', () async {
      expect(AppFeatures.isOn(AppFeature.savedPosts), isTrue);
      await AppFeatures.apply({'savedPosts': false});
      expect(AppFeatures.isOn(AppFeature.savedPosts), isFalse);
    });

    test('on again when it says true, drops the name, or has no features', () {
      for (final features in <Object?>[
        {'savedPosts': true},
        <String, Object?>{},
        {'savedPosts': 'no'},
        null,
        'false',
      ]) {
        AppFeatures.off.value = {AppFeature.savedPosts};
        AppFeatures.apply(features);
        expect(
          AppFeatures.isOn(AppFeature.savedPosts),
          isTrue,
          reason: '$features',
        );
      }
    });

    test(
      'kept on the phone: as the server last said, from the start',
      () async {
        await AppFeatures.apply({'savedPosts': false, 'unknown': false});
        AppFeatures.off.value = const {};
        AppFeatures.restore(await SharedPreferences.getInstance());
        expect(AppFeatures.off.value, {AppFeature.savedPosts});

        await AppFeatures.apply(null);
        AppFeatures.off.value = {AppFeature.savedPosts};
        AppFeatures.restore(await SharedPreferences.getInstance());
        expect(AppFeatures.off.value, isEmpty);
      },
    );
  });

  group('saved posts off', () {
    testWidgets("the globe card: no Save button, back once it's on", (
      tester,
    ) async {
      await tester.pumpWidget(
        AppFeaturesScope(
          child: MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 160,
                  height: 230,
                  child: PostPinCard(
                    block: post,
                    isLiked: false,
                    isBookmarked: false,
                    likesCount: 0,
                    commentsCount: 0,
                    onSaveTap: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      const save = ValueKey('pinCardSave');
      expect(find.byKey(save), findsOneWidget);
      expect(find.byKey(const ValueKey('pinCardLike')), findsOneWidget);

      AppFeatures.off.value = {AppFeature.savedPosts};
      await tester.pump();
      expect(find.byKey(save), findsNothing);
      expect(find.byKey(const ValueKey('pinCardLike')), findsOneWidget);

      AppFeatures.off.value = const {};
      await tester.pump();
      expect(find.byKey(save), findsOneWidget);
    });

    testWidgets('the usual feed: no bookmark under the post', (tester) async {
      Future<int> actions({required bool withBookmark}) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: PostFooter(
                block: post,
                indicatorValue: ValueNotifier(0),
                mediasUrl: const [],
                isLiked: false,
                likePost: () {},
                isBookmarked: false,
                bookmarkPost: withBookmark ? () {} : null,
                commentsCount: 0,
                onAvatarTap: (_) {},
                onUserTap: (_) {},
                onCommentsTap: (_) {},
                onPostShareTap: (_, _) {},
              ),
            ),
          ),
        );
        return find
            .byWidgetPredicate((w) => w.runtimeType.toString() == '_PostAction')
            .evaluate()
            .length;
      }

      // Share, comment and save beside the like; then save gone.
      expect(await actions(withBookmark: true), 3);
      expect(await actions(withBookmark: false), 2);
    });

    blocTest<PostBloc, PostState>(
      'nothing is saved, whatever asks',
      setUp: () => AppFeatures.off.value = {AppFeature.savedPosts},
      build: () => PostBloc(
        postId: 'post-1',
        postsRepository: _posts,
        userRepository: _MockUsers(),
      ),
      act: (bloc) => bloc.add(const PostBookmarkRequested()),
      expect: () => const <PostState>[],
      verify: (_) =>
          verifyNever(() => _posts.bookmarkPost(postId: any(named: 'postId'))),
    );

    testWidgets('Settings → Saved: the saved profiles alone; no saved post '
        'is read', (tester) async {
      AppFeatures.off.value = {AppFeature.savedPosts};
      final app = _MockAppBloc();
      final posts = _MockPosts();
      final users = _MockUsers();
      whenListen(
        app,
        const Stream<AppState>.empty(),
        initialState: const AppState.authenticated(User(id: 'me')),
      );
      when(
        () => users.savedProfilesOf(userId: 'me'),
      ).thenAnswer((_) => Stream.value(const <User>[]));
      await tester.pumpWidget(
        BlocProvider<AppBloc>.value(
          value: app,
          child: MultiRepositoryProvider(
            providers: [
              RepositoryProvider<PostsRepository>.value(value: posts),
              RepositoryProvider<UserRepository>.value(value: users),
            ],
            child: const MaterialApp(
              localizationsDelegates: _l10n,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: Locale('en'),
              home: SavedPostsPage(),
            ),
          ),
        ),
      );
      await tester.pump();
      final l10n = tester.element(find.byType(SavedPostsPage)).l10n;
      expect(find.byType(TabBar), findsNothing);
      expect(find.text(l10n.postsText), findsNothing);
      expect(find.text(l10n.noSavedProfilesText), findsOneWidget);
      verifyNever(
        () => posts.getSavedPosts(
          offset: any(named: 'offset'),
          limit: any(named: 'limit'),
        ),
      );
      verifyNever(posts.savedPostIds);
    });
  });

  group('saved profiles off', () {
    Future<void> pumpMenu(WidgetTester tester, _MockUsers users) async {
      final app = _MockAppBloc();
      final profile = _MockProfile();
      whenListen(
        app,
        const Stream<AppState>.empty(),
        initialState: const AppState.authenticated(User(id: 'me')),
      );
      whenListen(
        profile,
        const Stream<UserProfileState>.empty(),
        initialState: const UserProfileState.initial(),
      );
      when(() => profile.userId).thenReturn('them');
      when(
        () => users.isProfileSaved(userId: 'me', profileId: 'them'),
      ).thenAnswer((_) => Stream.value(false));
      when(
        () => users.isBlocked(userId: 'me', otherUserId: 'them'),
      ).thenAnswer((_) => Stream.value(false));
      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider<AppBloc>.value(value: app),
            BlocProvider<UserProfileBloc>.value(value: profile),
          ],
          child: RepositoryProvider<UserRepository>.value(
            value: users,
            child: const MaterialApp(
              localizationsDelegates: _l10n,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: Locale('en'),
              home: Scaffold(body: Center(child: UserProfileActions())),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(UserProfileActions));
      await tester.pumpAndSettle();
    }

    testWidgets("a profile's menu: no Save, and whether it is saved is "
        'not read', (tester) async {
      final users = _MockUsers();
      await pumpMenu(tester, users);
      final l10n = tester.element(find.byType(UserProfileActions)).l10n;
      expect(find.text(l10n.saveText), findsOneWidget);
      expect(find.text(l10n.blockText), findsOneWidget);
      Navigator.of(tester.element(find.text(l10n.blockText))).pop();
      await tester.pumpAndSettle();

      AppFeatures.off.value = {AppFeature.savedProfiles};
      clearInteractions(users);
      await pumpMenu(tester, users);
      expect(find.text(l10n.saveText), findsNothing);
      expect(find.text(l10n.blockText), findsOneWidget);
      verifyNever(
        () => users.isProfileSaved(
          userId: any(named: 'userId'),
          profileId: any(named: 'profileId'),
        ),
      );
    });

    testWidgets('Settings → Saved: the saved posts alone; no saved profile '
        'is read', (tester) async {
      AppFeatures.off.value = {AppFeature.savedProfiles};
      final app = _MockAppBloc();
      final posts = _MockPosts();
      final users = _MockUsers();
      whenListen(
        app,
        const Stream<AppState>.empty(),
        initialState: const AppState.authenticated(User(id: 'me')),
      );
      when(
        () => posts.getSavedPosts(
          offset: any(named: 'offset'),
          limit: any(named: 'limit'),
        ),
      ).thenAnswer((_) async => const []);
      when(posts.savedPostIds).thenAnswer((_) => const Stream.empty());
      await tester.pumpWidget(
        BlocProvider<AppBloc>.value(
          value: app,
          child: MultiRepositoryProvider(
            providers: [
              RepositoryProvider<PostsRepository>.value(value: posts),
              RepositoryProvider<UserRepository>.value(value: users),
            ],
            child: const MaterialApp(
              localizationsDelegates: _l10n,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: Locale('en'),
              home: SavedPostsPage(),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(TabBar), findsNothing);
      verify(
        () => posts.getSavedPosts(
          offset: any(named: 'offset'),
          limit: any(named: 'limit'),
        ),
      ).called(1);
      verifyNever(() => users.savedProfilesOf(userId: any(named: 'userId')));
    });

    testWidgets('Settings: Saved while either is on, gone with both off', (
      tester,
    ) async {
      await tester.pumpWidget(
        AppFeaturesScope(
          child: const MaterialApp(
            localizationsDelegates: _l10n,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('en'),
            home: SettingsPage(),
          ),
        ),
      );
      final l10n = tester.element(find.byType(SettingsPage)).l10n;
      final saved = find.text(l10n.savedText);
      expect(saved, findsOneWidget);

      for (final off in [
        {AppFeature.savedPosts},
        {AppFeature.savedProfiles},
      ]) {
        AppFeatures.off.value = off;
        await tester.pump();
        expect(saved, findsOneWidget, reason: '$off');
      }

      AppFeatures.off.value = {AppFeature.savedPosts, AppFeature.savedProfiles};
      await tester.pump();
      expect(saved, findsNothing);
      // The rest of Settings stays.
      expect(find.text(l10n.archiveText), findsOneWidget);
    });

    testWidgets('Settings: no Archive (stories) while stories are off', (
      tester,
    ) async {
      await tester.pumpWidget(
        AppFeaturesScope(
          child: const MaterialApp(
            localizationsDelegates: _l10n,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('en'),
            home: SettingsPage(),
          ),
        ),
      );
      final l10n = tester.element(find.byType(SettingsPage)).l10n;
      expect(find.text(l10n.archiveText), findsOneWidget);
      AppFeatures.off.value = {AppFeature.stories};
      await tester.pump();
      expect(find.text(l10n.archiveText), findsNothing);
      expect(find.text(l10n.savedText), findsOneWidget);
    });
  });
}

final _posts = _MockPosts();
