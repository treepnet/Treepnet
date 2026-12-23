// ignore_for_file: avoid_positional_boolean_parameters

import 'package:app_ui/app_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:treepnet/feed/post/video/video.dart';
import 'package:treepnet/home/home.dart';
import 'package:treepnet/navigation/navigation.dart';
import 'package:treepnet/stories/stories.dart';
import 'package:treepnet/user_profile/user_profile.dart';
import 'package:go_router/go_router.dart';
import 'package:posts_repository/posts_repository.dart';
import 'package:shared/shared.dart';
import 'package:user_repository/user_repository.dart';
import 'package:treepnet/app/services/media_upload_queue.dart';

class HomePage extends StatelessWidget {
  const HomePage({required this.navigationShell, super.key});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => UserProfileBloc(
        userRepository: context.read<UserRepository>(),
        postsRepository: context.read<PostsRepository>(),
      ),
      lazy: false,
      child: HomeView(navigationShell: navigationShell),
    );
  }
}

/// {@template home_view}
/// Main view of the application. It contains the [navigationShell] that will
/// handle the navigation between the different bottom navigation bars.
/// {@endtemplate}
class HomeView extends StatefulWidget {
  /// {@macro home_view}
  const HomeView({required this.navigationShell, Key? key})
    : super(key: key ?? const ValueKey<String>('ScaffoldWithNavBar'));

  /// Navigation shell that will handle the navigation between the different
  /// bottom navigation bars.
  final StatefulNavigationShell navigationShell;

  @override
  State<HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends State<HomeView> {
  late VideoPlayerState _videoPlayerState;
  late PageController _pageController;
  bool _isNearCamera = false;

  /// The settled page (1 = main shell). Used to make hardware-back return to
  /// the main page instead of exiting the app from the camera/chat pages.
  int _currentPage = 1;

  @override
  void initState() {
    super.initState();

    _pageController = PageController(initialPage: 1)
      ..addListener(() {
        final page = _pageController.hasClients
            ? (_pageController.page ?? 1)
            : 1;
        final isNearCamera = page < 0.95;
        final settled = page.round();
        if (isNearCamera != _isNearCamera || settled != _currentPage) {
          setState(() {
            _isNearCamera = isNearCamera;
            _currentPage = settled;
          });
        }
      })
      ..addListener(_onPageScroll);
    _videoPlayerState = VideoPlayerState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      HomeProvider().setPageController(_pageController);
    });
  }

  /// The scroll position the "scrolling stopped" listener is on, so it is
  /// added once. This ran on every scroll frame and added it again each time
  /// (a ChangeNotifier keeps duplicates), never removed: every open or close
  /// of New post or Chat left a dozen more copies, all run on each scroll.
  ScrollPosition? _listenedPosition;

  void _onPageScroll() {
    final position = _pageController.position;
    if (identical(position, _listenedPosition)) return;
    _listenedPosition?.isScrollingNotifier.removeListener(_isPageScrolling);
    _listenedPosition = position
      ..isScrollingNotifier.addListener(_isPageScrolling);
  }

  void _isPageScrolling() {
    final isScrolling =
        _pageController.position.isScrollingNotifier.value == true;
    final mainPageView = _pageController.page == 1;
    final navigationBarIndex = widget.navigationShell.currentIndex;
    final isFeed = !isScrolling && mainPageView && navigationBarIndex == 0;
    final isTimeline = !isScrolling && mainPageView && navigationBarIndex == 1;
    final isReels = !isScrolling && mainPageView && navigationBarIndex == 3;

    if (isScrolling) {
      _videoPlayerState.stopAll();
    }
    switch ((isFeed, isTimeline, isReels)) {
      case (true, false, false):
        _videoPlayerState.playFeed();
      case (false, true, false):
        _videoPlayerState.playTimeline();
      case (false, false, true):
        _videoPlayerState.playReels();
      case _:
        _videoPlayerState.stopAll();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The feed used to enable this PageView so a horizontal swipe reached the
    // camera (page 0). The feed now owns that gesture for its own
    // Posts/Stories tabs, so it stays disabled here; the + button gets there
    // via `animateToPage`.
  }

  @override
  void dispose() {
    _listenedPosition?.isScrollingNotifier.removeListener(_isPageScrolling);
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) =>
          CreateStoriesBloc(mediaUploadQueue: context.read<MediaUploadQueue>()),
      child: VideoPlayerInheritedWidget(
        videoPlayerState: _videoPlayerState,
        child: ListenableBuilder(
          listenable: HomeProvider(),
          builder: (context, child) {
            return PopScope(
              // Only the main shell (page 1) may pop out of the app. The
              // camera (0) and chats (2) both slide back to the feed instead —
              // relying on the picker's own WillPopScope let back exit.
              canPop: _currentPage == 1,
              onPopInvokedWithResult: (didPop, _) {
                if (didPop) return;
                // On the New post camera, back returns to the gallery grid
                // rather than leaving New post for the feed.
                final picker = customImagePickerKey.currentState;
                if (_currentPage == 0 && (picker?.isOnCamera ?? false)) {
                  picker!.backToGrid();
                  return;
                }
                HomeProvider().animateToPage(1);
              },
              child: PageView.builder(
                // The camera and the app. A third page held a second chat
                // inbox no button led to (the Chats tab is a route); a swipe
                // on the bottom bar could still land there.
                itemCount: 2,
                controller: _pageController,
                physics: HomeProvider().enablePageView
                    ? null
                    : const NeverScrollableScrollPhysics(),
                onPageChanged: (page) {
                  if (page == 1) {
                    customImagePickerKey.currentState?.resetAll();
                  }
                  if (page == 1) {
                    HomeProvider().togglePageView(enable: false);
                  }
                },
                itemBuilder: (context, index) {
                  return switch (index) {
                    0 =>
                      _isNearCamera
                          ? UserProfileCreatePost(
                              canPop: false,
                              imagePickerKey: customImagePickerKey,
                              onPopInvoked: () =>
                                  HomeProvider().animateToPage(1),
                              onBackButtonTap: () =>
                                  HomeProvider().animateToPage(1),
                            )
                          : const Scaffold(body: SizedBox()),
                    _ => HomeMainPage(
                      shown: _currentPage == 1,
                      child: AppScaffold(
                        // The bar floats (Liquid Glass): the tab pages run on
                        // underneath it, so the glass has them behind it.
                        extendBody: true,
                        bottom: false,
                        // The Builder's context is inside the scaffold, where
                        // the bottom inset is the bar's height and the top one
                        // is already used by the SafeArea (the page's own
                        // context brought it back and pushed every page down).
                        // The pages get no bottom inset of their own, or their
                        // SafeAreas would stop them above the bar; each leaves
                        // NavBarInset of room after its last row instead.
                        body: Builder(
                          builder: (context) => NavBarInset(
                            height: MediaQuery.paddingOf(context).bottom,
                            child: MediaQuery.removePadding(
                              context: context,
                              removeBottom: true,
                              child: widget.navigationShell,
                            ),
                          ),
                        ),
                        bottomNavigationBar: BottomNavBar(
                          navigationShell: widget.navigationShell,
                        ),
                      ),
                    ),
                  };
                },
              ),
            );
          },
        ),
      ),
    );
  }
}

/// {@template home_main_page}
/// The app itself (its tabs and bar) in the home pager, kept while the New
/// post camera (page 0) is shown. A pager drops a page out of sight: the tabs
/// were thrown away whenever New post opened, unless something in them
/// happened to ask to be kept (the profile's globe did, once opened). Then
/// the feed's controller, still holding the dropped feed, failed on Share and
/// the post was never queued. Out of sight ([shown] false), its animations
/// stop.
/// {@endtemplate}
class HomeMainPage extends StatefulWidget {
  /// {@macro home_main_page}
  const HomeMainPage({required this.shown, required this.child, super.key});

  /// Whether it is the page the pager is on.
  final bool shown;

  /// The app's scaffold.
  final Widget child;

  @override
  State<HomeMainPage> createState() => _HomeMainPageState();
}

class _HomeMainPageState extends State<HomeMainPage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return TickerMode(enabled: widget.shown, child: widget.child);
  }
}
