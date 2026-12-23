import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:posts_repository/posts_repository.dart';
import 'package:treepnet/app/features/app_features.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:treepnet/user_profile/user_profile.dart';
import 'package:user_repository/user_repository.dart';

class _MockUserRepository extends Mock implements UserRepository {}

class _MockPostsRepository extends Mock implements PostsRepository {}

class _MockUserProfileBloc extends MockBloc<UserProfileEvent, UserProfileState>
    implements UserProfileBloc {}

/// How many posts are on someone's wishlist, on their profile: after their
/// posts, before their followers.
void main() {
  test('the count follows their wishlist', () async {
    final users = _MockUserRepository();
    final posts = _MockPostsRepository();
    final counts = StreamController<int>();
    addTearDown(counts.close);
    // Their own: nothing else (blocks, follows) asked.
    when(() => users.currentUserId).thenReturn('owner');
    when(() => users.profileScope(any())).thenReturn(SyncScope.none());
    when(
      () => posts.wishlistCountOf(userId: 'owner'),
    ).thenAnswer((_) => counts.stream);
    final bloc = UserProfileBloc(
      userRepository: users,
      postsRepository: posts,
      userId: 'owner',
    )..add(const UserProfileWishlistsCountSubscriptionRequested());
    addTearDown(bloc.close);
    await pumpEventQueue();
    expect(bloc.state.wishlistsCount, 0);
    counts.add(7);
    await pumpEventQueue();
    expect(bloc.state.wishlistsCount, 7);
    counts.add(8);
    await pumpEventQueue();
    expect(bloc.state.wishlistsCount, 8);
  });

  group('the counts under the avatar', () {
    late _MockUserProfileBloc profile;

    setUp(() {
      profile = _MockUserProfileBloc();
      whenListen(
        profile,
        const Stream<UserProfileState>.empty(),
        initialState: const UserProfileState.initial().copyWith(
          postsCount: 3,
          wishlistsCount: 7,
          followersCount: 12,
          followingsCount: 5,
        ),
      );
    });
    tearDown(() => AppFeatures.off.value = const {});

    Future<void> pump(WidgetTester tester) => tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(
          body: BlocProvider<UserProfileBloc>.value(
            value: profile,
            child: UserProfileStatisticsCounts(onStatisticTap: (_) {}),
          ),
        ),
      ),
    );

    testWidgets('posts, wishlists, followers, following', (tester) async {
      await pump(tester);
      final names = ['posts', 'wishlists', 'followers', 'subscribes'];
      final xs = [for (final name in names) tester.getCenter(find.text(name))];
      for (var i = 1; i < xs.length; i++) {
        expect(xs[i].dx, greaterThan(xs[i - 1].dx));
      }
      final wishlists = tester.getCenter(find.text('wishlists'));
      expect(
        (tester.getCenter(find.text('7')).dx - wishlists.dx).abs(),
        lessThan(1),
      );
    });

    testWidgets('one: its own word', (tester) async {
      whenListen(
        profile,
        const Stream<UserProfileState>.empty(),
        initialState: const UserProfileState.initial().copyWith(
          wishlistsCount: 1,
        ),
      );
      await pump(tester);
      expect(find.text('wishlist'), findsOneWidget);
    });

    testWidgets('the wishlist switched off: none', (tester) async {
      AppFeatures.off.value = const {AppFeature.wishlist};
      await pump(tester);
      expect(find.text('wishlists'), findsNothing);
      expect(find.text('7'), findsNothing);
      expect(find.text('posts'), findsOneWidget);
    });
  });
}
