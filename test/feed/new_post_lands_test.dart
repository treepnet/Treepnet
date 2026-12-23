import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared/shared.dart' show SelectedByte;
import 'package:treepnet/app/services/media_upload_queue.dart';
import 'package:treepnet/feed/widgets/feed_page_controller.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:user_repository/user_repository.dart';

class _MockQueue extends Mock implements MediaUploadQueue {}

class _MockUserRepository extends Mock implements UserRepository {}

/// Where a new post takes the user once it is queued: Home, a video alone
/// too (its tab was Reels', then Chat's, and is gone); a wish, the profile.
void main() {
  late _MockQueue queue;
  late _MockUserRepository users;
  late StatefulNavigationShell shown;
  final scroll = ScrollController();

  setUpAll(() => registerFallbackValue(<PostSourceFile>[]));

  setUp(() {
    queue = _MockQueue();
    users = _MockUserRepository();
    when(() => users.currentUserId).thenReturn('me');
    when(
      () => queue.startPost(
        postId: any(named: 'postId'),
        userId: any(named: 'userId'),
        caption: any(named: 'caption'),
        files: any(named: 'files'),
        location: any(named: 'location'),
        locationCountry: any(named: 'locationCountry'),
        locationRegion: any(named: 'locationRegion'),
        locationName: any(named: 'locationName'),
        locationLat: any(named: 'locationLat'),
        locationLng: any(named: 'locationLng'),
        isWish: any(named: 'isWish'),
      ),
    ).thenAnswer((_) async {});
  });
  tearDown(() => FeedPageController().detach(scroll));

  /// The app's tabs, on Trends, where the post is made from.
  Future<void> pump(WidgetTester tester) async {
    GoRoute page(String path) =>
        GoRoute(path: path, builder: (context, state) => Text(path));
    final router = GoRouter(
      initialLocation: '/trends',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, shell) {
            shown = shell;
            return shell;
          },
          branches: [
            StatefulShellBranch(routes: [page('/feed')]),
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/trends',
                  builder: (context, state) {
                    FeedPageController().init(
                      nestedScrollController: scroll,
                      context: context,
                    );
                    return const Text('/trends');
                  },
                ),
              ],
            ),
            StatefulShellBranch(routes: [page('/create')]),
            StatefulShellBranch(routes: [page('/chat')]),
            StatefulShellBranch(routes: [page('/me')]),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider<MediaUploadQueue>.value(value: queue),
          RepositoryProvider<UserRepository>.value(value: users),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
        ),
      ),
    );
    await tester.pump();
    expect(shown.currentIndex, 1);
  }

  SelectedByte picked({required bool image}) => SelectedByte(
    isThatImage: image,
    selectedFile: File(image ? 'a.jpg' : 'a.mp4'),
    selectedByte: Uint8List(0),
  );

  Future<void> post(
    WidgetTester tester,
    List<SelectedByte> files, {
    bool isWish = false,
  }) async {
    await FeedPageController().processPostMedia(
      selectedFiles: files,
      postId: 'p',
      caption: '',
      pickVideo: false,
      isWish: isWish,
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a video alone: Home, not the Chat branch', (tester) async {
    await pump(tester);
    await post(tester, [picked(image: false)]);
    expect(shown.currentIndex, 0);
  });

  testWidgets('photos: Home', (tester) async {
    await pump(tester);
    await post(tester, [picked(image: true), picked(image: true)]);
    expect(shown.currentIndex, 0);
  });

  testWidgets('a wish: the profile', (tester) async {
    await pump(tester);
    await post(tester, [picked(image: true)], isWish: true);
    expect(shown.currentIndex, 4);
  });
}
