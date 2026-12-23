import 'dart:async';

import 'package:app_ui/app_ui.dart';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
// `show`: the package also exports sqlite3's `Row`, which collides with the
// widget of the same name.
import 'package:posts_repository/posts_repository.dart'
    show PostOrder, PostsRepository;
import 'package:powersync_repository/powersync_repository.dart'
    show PowerSyncRepository;
import 'package:treepnet/feed/feed.dart';
import 'package:treepnet/feed/post/post.dart';
import 'package:treepnet/feed/post/video/widgets/video_player_inherited_widget.dart';
import 'package:treepnet/app/app.dart';
import 'package:treepnet/app/features/app_features.dart';
import 'package:treepnet/app/services/media_upload_queue.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:treepnet/stories/stories.dart';
import 'package:treepnet/feed/feed_mode.dart';
import 'package:treepnet/feed/new_feed/feed_post_globe.dart';
import 'package:inview_notifier_list/inview_notifier_list.dart';
import 'package:instagram_blocks_ui/instagram_blocks_ui.dart'
    show postImageCacheManager;
import 'package:shared/shared.dart';
import 'package:sliver_tools/sliver_tools.dart';
import 'package:stories_repository/stories_repository.dart';
import 'package:treepnet/navigation/view/nav_bar_inset.dart';
import 'package:user_repository/user_repository.dart';

class FeedPage extends StatelessWidget {
  const FeedPage({super.key});

  // Followings aren't loaded here any more: only the share sheets use them,
  // and they load their own when opened. Every feed open used to fetch them
  // all — seconds for someone following hundreds.
  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) =>
          StoriesBloc(storiesRepository: context.read<StoriesRepository>())
            ..add(const StoriesFetchUserFollowingsStories()),
      child: const FeedView(),
    );
  }
}

/// {@template feed_view}
/// The main FeedView widget that builds the UI for the feed screen.
/// {@endtemplate}
class FeedView extends StatefulWidget {
  const FeedView({super.key});

  @override
  State<FeedView> createState() => _FeedViewState();
}

class _FeedViewState extends State<FeedView> {
  late ScrollController _nestedScrollController;

  /// 0 = Posts, 1 = Stories. The design splits the feed into two tabs instead
  /// of stacking a stories row above the posts.
  int _tab = 0;

  /// Drives the swipe between the two tabs. A horizontal drag here used to
  /// reach the camera / chats through the home PageView; those now open from
  /// the bottom bar instead.
  final _tabController = PageController();

  /// Refreshes the feed each time PowerSync finishes a sync round.
  StreamSubscription<void>? _syncSub;

  /// Pauses feed videos while the Stories tab or the new feed is shown.
  FeedTabsVideoGate? _videoGate;

  /// The usual feed or the new one, on the Posts tab (the switch at the top
  /// left; kept on the phone).
  FeedMode _mode = _wanted;

  /// The feed to show: the one picked, or the new one alone while the usual
  /// one is switched off (AppFeatures; the pick is kept for when it is on).
  static FeedMode get _wanted => AppFeatures.isOn(AppFeature.classicFeed)
      ? FeedModeStore.mode.value
      : FeedMode.globe;

  /// The new feed's list (the usual one's is [_nestedScrollController]).
  final _globeScrollController = ScrollController();

  /// Each list is built the first time it is picked, then kept (where it was
  /// left): the new feed's globes cost a call to the server and their scenes
  /// for every post, for nothing the usual feed's readers ever see.
  late bool _classicBuilt = _mode == FeedMode.classic;
  late bool _globeBuilt = _mode == FeedMode.globe;

  /// Whether the new feed is on screen (its side picked, the Posts tab
  /// shown): a grown card's video plays only then.
  late final _globeOnScreen = ValueNotifier(_mode == FeedMode.globe);

  ScrollController get _shownScroll => _mode == FeedMode.classic
      ? _nestedScrollController
      : _globeScrollController;

  /// Whether [controller]'s list is at its top (or not built yet).
  static bool _atTop(ScrollController controller) =>
      !controller.hasClients || controller.offset <= 48;

  void _onModeChanged() {
    if (!mounted) return;
    // Switched off, the usual feed goes, and with it all it was doing.
    if (_classicBuilt && !AppFeatures.isOn(AppFeature.classicFeed)) {
      setState(() => _classicBuilt = false);
    }
    final mode = _wanted;
    if (mode == _mode) return;
    setState(() {
      _mode = mode;
      _classicBuilt |= mode == FeedMode.classic;
      _globeBuilt |= mode == FeedMode.globe;
    });
    _globeOnScreen.value = _tab == 0 && mode == FeedMode.globe;
    _videoGate?.modeChanged(classic: mode == FeedMode.classic);
    // The Feed tab tapped again scrolls the list on screen.
    FeedPageController().usePostsScroll(_shownScroll);
  }

  void _onFeaturesChanged() {
    _onModeChanged();
    // Stories switched off on their tab: back to Posts (the tab goes).
    if (!mounted || _tab == 0 || AppFeatures.isOn(AppFeature.stories)) return;
    setState(() => _tab = 0);
    _globeOnScreen.value = _mode == FeedMode.globe;
    _videoGate?.tabChanged(0);
    if (_tabController.hasClients) _tabController.jumpToPage(0);
  }

  @override
  void initState() {
    super.initState();
    final videoPlayer = VideoPlayerInheritedWidget.maybeOf(context);
    if (videoPlayer != null) {
      _videoGate = FeedTabsVideoGate(videoPlayer.videoPlayerState)
        ..modeChanged(classic: _mode == FeedMode.classic);
    }
    FeedModeStore.mode.addListener(_onModeChanged);
    AppFeatures.off.addListener(_onFeaturesChanged);
    unawaited(FeedModeStore.load());
    context.read<FeedBloc>().add(const FeedPageRequested(page: 0));
    unawaited(_refetchWhenFirstSyncLands());

    _nestedScrollController = ScrollController();
    FeedPageController().init(
      // The list on screen: the usual feed's, or the new one's if that is
      // the one picked.
      nestedScrollController: _shownScroll,
      context: context,
      currentTab: () => _tab,
      showTab: (tab) {
        if (tab == _tab || !_tabController.hasClients) return;
        if (tab == 1 && !AppFeatures.isOn(AppFeature.stories)) return;
        _tabController.animateToPage(
          tab,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
        );
      },
    );
  }

  /// The first fetch above runs on frame one, when PowerSync has usually not
  /// finished streaming this account's rows — the read comes back empty and,
  /// because it is a one-shot query rather than a `watch`, nothing ever asks
  /// again. That is why the feed sat blank until a manual pull-to-refresh.
  ///
  /// Watches the status stream rather than `waitForFirstSync`, which can
  /// return before this account's own rows have arrived (it only says some
  /// sync has completed).
  Future<void> _refetchWhenFirstSyncLands() async {
    final db = context.read<PowerSyncRepository>().db();
    DateTime? lastSeen = db.currentStatus.lastSyncedAt;

    _syncSub = db.statusStream.listen((status) {
      final syncedAt = status.lastSyncedAt;
      if (syncedAt == null || syncedAt == lastSeen) return;
      lastSeen = syncedAt;
      if (!mounted) return;
      // This exists ONLY to rescue the cold-start blank feed (the one-shot
      // initial query can return empty before PowerSync streamed this account's
      // rows). Running a full FeedRefreshRequested on EVERY later sync round
      // refetches just the first page (7 posts) and replaces the whole list —
      // so if the user had scrolled down and paginated, the list shrinks and
      // the viewport snaps back up to the 7th post. Only refresh the feed while
      // it is still empty; once it has posts, leave pagination/scroll alone
      // (pull-to-refresh still updates it on demand).
      if (context.read<FeedBloc>().state.feed.feedPage.blocks.isEmpty) {
        context.read<FeedBloc>().add(const FeedRefreshRequested());
      }
      // The stories tray is a LIVE subscription (StoriesBloc.emit.forEach over a
      // PowerSync watch), started once when the bloc is created — new/expired
      // stories flow in on their own. Re-dispatching the fetch on every sync
      // just restarts that subscription and makes the tray flicker/reload, so
      // we no longer do it here.
    });
  }

  @override
  void dispose() {
    _syncSub?.cancel();
    FeedModeStore.mode.removeListener(_onModeChanged);
    AppFeatures.off.removeListener(_onFeaturesChanged);
    _videoGate?.dispose();
    FeedPageController()
      ..detach(_nestedScrollController)
      ..detach(_globeScrollController);
    _nestedScrollController.dispose();
    _globeScrollController.dispose();
    _globeOnScreen.dispose();
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // No switch between the feeds while the usual one is switched off.
    final classic = AppFeatures.isOnIn(context, AppFeature.classicFeed);
    // No Stories tab while stories are switched off.
    final stories = AppFeatures.isOnIn(context, AppFeature.stories);
    return AppScaffold(
      releaseFocus: true,
      body: Column(
        children: [
          FeedTopBar(
            currentTab: _tab,
            showStories: stories,
            feedMode: _mode,
            onFeedModeChanged: classic
                ? (mode) => unawaited(FeedModeStore.set(mode))
                : null,
            onTabChanged: (tab) {
              if (tab == _tab) return;
              _tabController.animateToPage(
                tab,
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutCubic,
              );
            },
          ),
          Expanded(
            child: PageView(
              controller: _tabController,
              onPageChanged: (tab) {
                setState(() => _tab = tab);
                _globeOnScreen.value = tab == 0 && _mode == FeedMode.globe;
                _videoGate?.tabChanged(tab);
              },
              // Both tabs stay alive: coming back to Posts finds the list
              // where it was left, not rebuilt from the top.
              children: [
                // The usual feed or the new one; once built, each stays
                // alive behind the other, where it was left.
                FeedKeepAliveTab(
                  child: IndexedStack(
                    index: _mode == FeedMode.classic ? 0 : 1,
                    children: [
                      if (_classicBuilt)
                        FeedBody(
                          scrollController: _nestedScrollController,
                          isShown: () => _mode == FeedMode.classic,
                          otherAtTop: () => _atTop(_globeScrollController),
                        )
                      else
                        const SizedBox.shrink(),
                      if (_globeBuilt)
                        FeedBody(
                          scrollController: _globeScrollController,
                          globe: true,
                          onScreen: _globeOnScreen,
                          isShown: () => _mode == FeedMode.globe,
                          otherAtTop: () => _atTop(_nestedScrollController),
                        )
                      else
                        const SizedBox.shrink(),
                    ],
                  ),
                ),
                if (stories) const FeedKeepAliveTab(child: StoriesGridView()),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class FeedBody extends StatefulWidget {
  const FeedBody({
    this.scrollController,
    this.globe = false,
    this.onScreen,
    this.isShown,
    this.otherAtTop,
    super.key,
  });

  /// The posts list's controller: the Feed tab tapped again, or a post just
  /// shared, scroll it back to the top (FeedPageController).
  final ScrollController? scrollController;

  /// The new feed: the same posts, each with its author's globe in place of
  /// the photos ([FeedGlobeMode]).
  final bool globe;

  /// The new feed: whether it is on screen ([FeedGlobeMode.onScreen]).
  final ValueListenable<bool>? onScreen;

  /// Whether this list is the one on screen (the usual feed and the new one
  /// are both kept): only that one looks for new posts.
  final bool Function()? isShown;

  /// Whether the other list (kept behind this one) is at its top: new posts
  /// refresh the feed in place only then, as the refresh takes both back to
  /// the first page.
  final bool Function()? otherAtTop;

  @override
  State<FeedBody> createState() => _FeedBodyState();
}

class _FeedBodyState extends State<FeedBody> {
  StreamSubscription<void>? _syncSub;
  DateTime? _lastSyncedAt;
  DateTime? _lastCheck;
  bool _checking = false;

  /// Posts newer than any on screen came in (shown as a button).
  bool _hasNewPosts = false;

  /// The newest post when the button went up: once the list holds it (the
  /// other list's refresh brought it, both reading one feed), the button
  /// goes, and this list looks for new posts again.
  String? _newestId;

  /// The feed's scroll position, from its scroll notifications.
  ScrollPosition? _position;

  /// Close enough to the top to take new posts in place.
  bool get _atTop => (_position?.pixels ?? 0) <= 48;

  /// The pull to refresh, shown from the Feed tab too (tapped again at the
  /// first post).
  final _refresh = GlobalKey<RefreshIndicatorState>();

  void _refreshFromTab() => unawaited(_refresh.currentState?.show());

  @override
  void initState() {
    super.initState();
    if (widget.scrollController case final scroll?) {
      FeedPageController().attachRefresh(scroll, _refreshFromTab);
    }
    final db = context.read<PowerSyncRepository>().db();
    _lastSyncedAt = db.currentStatus.lastSyncedAt;
    // Sync brings other people's posts, but the list only changed on a pull
    // to refresh: new posts never showed up on their own.
    _syncSub = db.statusStream.listen((status) {
      final syncedAt = status.lastSyncedAt;
      if (syncedAt == null || syncedAt == _lastSyncedAt) return;
      _lastSyncedAt = syncedAt;
      unawaited(_checkForNewPosts());
    });
  }

  @override
  void dispose() {
    if (widget.scrollController case final scroll?) {
      FeedPageController().detachRefresh(scroll, _refreshFromTab);
    }
    _syncSub?.cancel();
    super.dispose();
  }

  /// Whether the newest post is on screen; if not, refreshes in place at the
  /// top of the feed, or offers the "New posts" button further down (the
  /// reader's place is left alone). The new feed always offers the button:
  /// its reader may be turning the first post's globe, or watching its card
  /// grown — a refresh in place slid that post down, away from them. An own
  /// new post is already at the top.
  Future<void> _checkForNewPosts() async {
    if (_checking || _hasNewPosts || !mounted) return;
    if (!(widget.isShown?.call() ?? true)) return;
    final now = DateTime.now();
    final last = _lastCheck;
    if (last != null && now.difference(last) < const Duration(seconds: 10)) {
      return;
    }
    final feed = context.read<FeedBloc>();
    final shown = feed.state.feed.feedPage.blocks;
    // An empty feed is FeedView's to fill (the first sync after sign-in).
    if (shown.isEmpty || feed.state.status.isLoading) return;
    _checking = true;
    _lastCheck = now;
    try {
      // The top of the feed in its own order: a new post that doesn't go to
      // the top (someone you don't follow, while you follow people) isn't
      // "new posts" above you.
      final newest = await context.read<PostsRepository>().getPage(
        offset: 0,
        limit: 1,
        order: PostOrder.feed,
      );
      if (!mounted || newest.isEmpty) return;
      final id = newest.first.id;
      if (shown.any((block) => block is PostBlock && block.id == id)) return;
      if (!widget.globe && _atTop && (widget.otherAtTop?.call() ?? true)) {
        feed.add(const FeedRefreshRequested());
      } else {
        setState(() {
          _hasNewPosts = true;
          _newestId = id;
        });
      }
    } catch (_) {
      // Only a hint: the next sync round looks again.
    } finally {
      _checking = false;
    }
  }

  Future<void> _showNewPosts() async {
    setState(() {
      _hasNewPosts = false;
      _newestId = null;
    });
    final position = _position;
    if (position != null && position.hasPixels) {
      await position.animateTo(0, duration: 300.ms, curve: Curves.easeOut);
    }
    if (!mounted) return;
    context.read<FeedBloc>().add(const FeedRefreshRequested());
  }

  Future<void> _onPullToRefresh() async {
    setState(() {
      _hasNewPosts = false;
      _newestId = null;
    });
    // The wishlists on its globes asked for again too (someone's may have
    // changed since: kept half a minute).
    context.read<PostsRepository>().refreshWishlistGlobes();
    final feed = context.read<FeedBloc>()..add(const FeedRefreshRequested());
    // (Read, the stories' bloc starts their live feed: not while off.)
    if (AppFeatures.isOn(AppFeature.stories)) {
      context.read<StoriesBloc>().add(
        const StoriesFetchUserFollowingsStories(),
      );
    }
    // The spinner stays until the new page is in. It used to wait a fixed
    // second first, then close before anything had loaded.
    await feed.stream
        .firstWhere((state) => !state.status.isLoading)
        .timeout(const Duration(seconds: 15), onTimeout: () => feed.state);
  }

  bool _trackScroll(ScrollNotification notification) {
    if (notification.depth == 0 && notification.metrics.axis == Axis.vertical) {
      final context = notification.context;
      if (context != null) _position = Scrollable.maybeOf(context)?.position;
    }
    return false;
  }

  /// The newest post the button stood for is in the list now: no button.
  void _onFeed(BuildContext context, FeedState state) {
    final newest = _newestId;
    if (newest == null) return;
    final blocks = state.feed.feedPage.blocks;
    if (!blocks.any((block) => block is PostBlock && block.id == newest)) {
      return;
    }
    setState(() {
      _hasNewPosts = false;
      _newestId = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final list = Stack(
      children: [
        RefreshIndicator.adaptive(
          key: _refresh,
          onRefresh: _onPullToRefresh,
          child: NotificationListener<ScrollNotification>(
            onNotification: _trackScroll,
            child: widget.globe ? _globeList() : _feedScrollView(),
          ),
        ),
        Positioned(
          top: AppSpacing.md,
          left: 0,
          right: 0,
          child: IgnorePointer(
            ignoring: !_hasNewPosts,
            child: AnimatedOpacity(
              opacity: _hasNewPosts ? 1 : 0,
              duration: 200.ms,
              child: Center(child: _NewPostsButton(onTap: _showNewPosts)),
            ),
          ),
        ),
      ],
    );
    return BlocListener<FeedBloc, FeedState>(
      listenWhen: (previous, current) =>
          _hasNewPosts &&
          previous.feed.feedPage.blocks != current.feed.feedPage.blocks,
      listener: _onFeed,
      child: list,
    );
  }

  /// The new feed's list, telling its posts how tall it shows (a post too
  /// tall for it gets a shorter globe, its arrows on screen) and when the
  /// upload banner over its first post comes or goes. Built once: a new
  /// height, or a new look, reaches only the posts.
  Widget _globeList() {
    final list = _feedScrollView();
    final uploads = context.read<MediaUploadQueue>().status;
    return StreamBuilder<FeedGlobeStyle>(
      stream: _globeStyle,
      initialData: FeedGlobeStyle.card,
      builder: (context, style) => LayoutBuilder(
        builder: (context, constraints) => FeedGlobeMode(
          style: style.data ?? FeedGlobeStyle.card,
          home: true,
          onScreen: widget.onScreen,
          // What the floating bar leaves of it: a post's arrows (the list's
          // only way on) must stay above the bar.
          viewportHeight:
              _viewport.of(context, constraints) - NavBarInset.of(context),
          aboveFirstPost: uploads,
          child: list,
        ),
      ),
    );
  }

  /// The new feed's look: while the user follows no one (all it has is
  /// other people's posts), Trends' — each post's author's posts all as
  /// small photos on their pins, none in front; once they follow someone,
  /// each post as its card in front of the rest. Opened once (the phone's
  /// watch takes one listener).
  late final Stream<FeedGlobeStyle> _globeStyle = context
      .read<UserRepository>()
      .followingsCountOf(userId: context.read<AppBloc>().state.user.id)
      .map(FeedGlobeStyle.forFollowings)
      .distinct();

  final _viewport = GlobeListHeight();

  Widget _feedScrollView() {
    return InViewNotifierCustomScrollView(
      controller: widget.scrollController,
      // The new feed scrolls by its arrows only (under each post): a drag
      // there turns the post's globe.
      physics: widget.globe ? const NeverScrollableScrollPhysics() : null,
      initialInViewIds: const ['0'],
      isInViewPortCondition: (deltaTop, deltaBottom, vpHeight) {
        return deltaTop < (0.5 * vpHeight) + 80.0 &&
            deltaBottom > (0.5 * vpHeight) - 80.0;
      },
      slivers: [
        // Stories moved to their own tab, so the posts list starts at the top.
        const _UploadProgressBanner(),
        BlocBuilder<FeedBloc, FeedState>(
          buildWhen: (previous, current) {
            // `isFailure` has to be in here. Without it a failed fetch never
            // rebuilt the widget, so the shimmer from the preceding `loading`
            // build stayed on screen with no way out but a manual refresh.
            return current.status.isFailure ||
                (current.status.isLoading && current.feed.feedPage.page == 0) ||
                (previous.status.isLoading && current.status.isPopulated) ||
                (current.status.isPopulated &&
                    !const ListEquality<InstaBlock>().equals(
                      previous.feed.feedPage.blocks,
                      current.feed.feedPage.blocks,
                    ));
          },
          builder: (context, state) {
            final feedPage = state.feed.feedPage;

            // A failure with posts already on screen keeps the posts — only
            // an empty feed has nothing better to show than the error.
            if (state.status.isFailure && feedPage.blocks.isEmpty) {
              return SliverToBoxAdapter(
                child: _FeedLoadFailure(
                  onRetry: () => context.read<FeedBloc>().add(
                    const FeedRefreshRequested(),
                  ),
                ),
              );
            }

            final isLoading = state.status.isLoading;

            return SliverAnimatedSwitcher(
              duration: 150.ms,
              child: !isLoading
                  ? FeedPageListView(
                      blocks: feedPage.blocks,
                      hasMore: feedPage.hasMore,
                      failed: state.status.isFailure,
                    )
                  : const SliverToBoxAdapter(
                      child: Column(
                        children: [
                          FeedLoadingBlock(),
                          Gap.v(AppSpacing.md),
                          FeedLoadingBlock(),
                        ],
                      ),
                    ),
            );
          },
        ),
        // Room for the floating bottom bar after the last post.
        SliverToBoxAdapter(child: SizedBox(height: NavBarInset.of(context))),
      ],
    );
  }
}

/// The "New posts" button over the feed: back to the top, refreshed.
class _NewPostsButton extends StatelessWidget {
  const _NewPostsButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // White with black text, as the app's other white buttons (Follow).
    return Material(
      color: AppColors.white,
      shape: const StadiumBorder(),
      elevation: 4,
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.sm,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.arrow_upward_rounded,
                size: 18,
                color: AppColors.black,
              ),
              const Gap.h(AppSpacing.xs),
              Text(
                context.l10n.newPostsText,
                style: context.labelLarge?.copyWith(
                  color: AppColors.black,
                  fontWeight: AppFontWeight.semiBold,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Non-blocking "Posting… N%" banner shown under the stories row while a post
/// or story is being published. Driven by [MediaUploadQueue.status], so it
/// also shows a post still on its way after the app was reopened, says when
/// it is waiting for the network, and offers Retry / Cancel when publishing
/// fails.
class _UploadProgressBanner extends StatelessWidget {
  const _UploadProgressBanner();

  @override
  Widget build(BuildContext context) {
    final queue = context.read<MediaUploadQueue>();
    return SliverToBoxAdapter(
      child: ValueListenableBuilder<PostPublishStatus?>(
        valueListenable: queue.status,
        builder: (context, status, _) {
          if (status == null) return const SizedBox.shrink();
          final pct = (status.progress * 100).clamp(0, 100).round();
          final thumbnail = status.thumbnail;
          final l10n = context.l10n;
          final label = status.posted
              ? (status.isStory
                    ? l10n.storyPostedText
                    : status.isWish
                    ? l10n.wishPostedText
                    : l10n.postedText)
              : status.waitingForNetwork
              ? l10n.waitingForNetworkText
              : status.isStory
              ? l10n.storyPostingText
              : status.isWish
              ? l10n.wishPostingText
              : l10n.postingText;
          return Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.sm,
              AppSpacing.md,
              AppSpacing.xs,
            ),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: thumbnail != null
                      ? Image.memory(
                          thumbnail,
                          width: 46,
                          height: 46,
                          cacheWidth: 138,
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                        )
                      : Container(
                          width: 46,
                          height: 46,
                          color: AppColors.glassBackgroundLight,
                          child: Icon(
                            Icons.image_outlined,
                            color: AppColors.textSecondary,
                            size: 22,
                          ),
                        ),
                ),
                const Gap.h(AppSpacing.md),
                Expanded(
                  child: status.failed
                      ? Row(
                          children: [
                            Expanded(
                              child: Text(
                                status.isStory
                                    ? l10n.storyNotPublishedText
                                    : status.isWish
                                    ? l10n.wishNotPublishedText
                                    : l10n.postNotPublishedText,
                                style: context.bodyMedium?.copyWith(
                                  fontWeight: AppFontWeight.semiBold,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: () => queue.retry(status.id),
                              child: Text(context.l10n.retryText),
                            ),
                            TextButton(
                              onPressed: () => queue.cancel(status.id),
                              child: Text(context.l10n.cancelText),
                            ),
                          ],
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  label,
                                  style: context.bodyMedium?.copyWith(
                                    fontWeight: AppFontWeight.semiBold,
                                  ),
                                ),
                                Text(
                                  '$pct%',
                                  style: context.textTheme.bodyMedium?.copyWith(
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                            const Gap.v(AppSpacing.xs),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: status.progress,
                                minHeight: 4,
                                backgroundColor: AppColors.glassBackgroundLight,
                              ),
                            ),
                          ],
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Shown when the feed fails to load and there is nothing cached to fall back
/// on. Before this existed a failure just left the loading shimmer up forever.
class _FeedLoadFailure extends StatelessWidget {
  const _FeedLoadFailure({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.xxxlg,
      ),
      child: Column(
        children: [
          Text(
            context.l10n.somethingWentWrongText,
            textAlign: TextAlign.center,
            style: context.titleMedium,
          ),
          const Gap.v(AppSpacing.md),
          Tappable.scaled(
            onTap: onRetry,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.sm,
              ),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(AppSpacing.sm),
                border: Border.all(color: AppColors.borderOutline),
              ),
              child: Text(context.l10n.refreshText, style: context.bodyLarge),
            ),
          ),
        ],
      ),
    );
  }
}

class FeedPageListView extends StatefulWidget {
  const FeedPageListView({
    required this.blocks,
    required this.hasMore,
    this.failed = false,
    super.key,
  });

  final List<InstaBlock> blocks;

  /// Whether the feed has more real posts to load. Passed down from the parent
  /// [BlocBuilder] because `context.select` cannot reach the [FeedBloc]
  /// provider from inside a [SliverList] itemBuilder.
  final bool hasMore;

  /// The last page request failed: the list ends in a Retry instead of a
  /// loader (which asks once, on appearing, and would spin for good).
  final bool failed;

  @override
  State<FeedPageListView> createState() => _FeedPageListViewState();
}

class _FeedPageListViewState extends State<FeedPageListView> {
  List<InstaBlock> get blocks => widget.blocks;

  final _listItemsMap = <String, int>{};

  @override
  void didUpdateWidget(covariant FeedPageListView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.blocks != widget.blocks) {
      _updateBlocks();
    }
  }

  void _updateBlocks() {
    for (var i = 0; i < blocks.length; i++) {
      // The id straight from the post: it serialised every block to JSON,
      // twice, on each change of the list, to read it.
      final block = blocks[i];
      if (block is PostBlock) _listItemsMap[block.id] = i;
    }
  }

  /// The list length the next page was last asked for at, so it's asked once.
  int? _pageAskedAt;

  /// Asks for the next page while 3 posts are still left, instead of when the
  /// spinner at the end shows (a fast scroll met it every page).
  void _askEarly(BuildContext context, int index) {
    if (!widget.hasMore || widget.failed) return;
    if (index < blocks.length - 3 || _pageAskedAt == blocks.length) return;
    _pageAskedAt = blocks.length;
    context.read<FeedBloc>().add(const FeedPageRequested());
  }

  /// Photos already fetched ahead.
  final _prefetched = <String>{};

  /// Fetches the first photo of the next 3 posts into the image cache (the
  /// file only, not decoded), so it's there when the card scrolls in: on a
  /// mobile connection a ~200 KB photo from Frankfurt showed up late. The
  /// new feed shows each post's small photo on its card (the full one only
  /// once grown): those of the next 3, and the next post's full photo.
  void _prefetchAfter(BuildContext context, int index) {
    final globe = FeedGlobeMode.maybeOf(context) != null;
    for (var i = index + 1; i <= index + 3 && i < blocks.length; i++) {
      final block = blocks[i];
      if (block is! PostBlock) continue;
      final photo = block.firstMedia is ImageMedia
          ? block.firstMedia!.url
          : null;
      if (!globe) {
        _prefetch(photo);
        continue;
      }
      _prefetch(block.firstMediaThumbUrl);
      if (i == index + 1) _prefetch(photo);
    }
  }

  void _prefetch(String? url) {
    if (url == null ||
        url.isEmpty ||
        url.startsWith('file://') ||
        !_prefetched.add(url)) {
      return;
    }
    unawaited(
      postImageCacheManager
          .getSingleFile(url, key: url)
          .then<void>((_) {}, onError: (Object _) => _prefetched.remove(url)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SliverList.builder(
      // +1 for the trailing loader, kept as its own item so the last (oldest)
      // real post still renders instead of being replaced by the loader.
      itemCount: blocks.length + 1,
      findChildIndexCallback: (key) {
        final valueKey = key as ValueKey<String>;
        final val = _listItemsMap[valueKey.value];
        return val;
      },
      itemBuilder: (context, index) {
        if (index == blocks.length) {
          // Trailing loader. Hidden once real posts have loaded AND the feed is
          // exhausted, so it doesn't spin forever; an empty feed still waiting
          // for PowerSync keeps retrying instead of getting stuck empty.
          if (!widget.hasMore && blocks.isNotEmpty) {
            return const SizedBox.shrink();
          }
          if (widget.failed && blocks.isNotEmpty) {
            return PageLoadRetry(
              onRetry: () =>
                  context.read<FeedBloc>().add(const FeedPageRequested()),
            );
          }
          return Padding(
            padding: EdgeInsets.only(top: blocks.isEmpty ? AppSpacing.md : 0),
            child: FeedLoaderItem(
              onPresented: () =>
                  context.read<FeedBloc>().add(const FeedPageRequested()),
            ),
          );
        }
        final block = blocks[index];
        _askEarly(context, index);
        _prefetchAfter(context, index);
        return _buildBlock(
          context: context,
          index: index,
          feedLength: blocks.length,
          block: block,
        );
      },
    );
  }

  Widget _buildBlock({
    required BuildContext context,
    required int index,
    required int feedLength,
    required InstaBlock block,
  }) {
    if (block is PostBlock) {
      return PostView(
        key: ValueKey(block.id),
        block: block,
        postIndex: index,
        withInViewNotifier: block.isReel,
      );
    }

    return Text('Unknown block type: ${block.type}');
  }
}
