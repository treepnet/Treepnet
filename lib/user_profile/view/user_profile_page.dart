// ignore_for_file: lines_longer_than_80_chars

import 'dart:async';
import 'dart:ui';
import 'package:app_ui/app_ui.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:treepnet/app/app.dart';
import 'package:treepnet/app/features/app_features.dart';
import 'package:treepnet/feed/feed.dart' show FeedBloc, FeedRefreshRequested;
import 'package:treepnet/feed/post/post.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:treepnet/monitoring/crash_reporter.dart';
import 'package:treepnet/navigation/tab_reselect.dart';
import 'package:treepnet/settings/view/referral_badge.dart';
import 'package:treepnet/settings/view/settings_page.dart';
import 'package:treepnet/user_profile/user_profile.dart';
import 'package:treepnet/user_profile/widgets/story_highlights_row.dart';
import 'package:go_router/go_router.dart';
import 'package:instagram_blocks_ui/instagram_blocks_ui.dart';
import 'package:posts_repository/posts_repository.dart';
import 'package:search_repository/search_repository.dart';
import 'package:shared/shared.dart';
import 'package:sliver_tools/sliver_tools.dart';
import 'package:user_repository/user_repository.dart';
import 'package:treepnet/navigation/view/nav_bar_inset.dart';
import 'package:treepnet/navigation/view/top_bar_buttons.dart';

class UserProfilePage extends StatelessWidget {
  const UserProfilePage({
    required this.userId,
    this.props = const UserProfileProps.build(),
    super.key,
  });

  final String userId;
  final UserProfileProps props;

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider(
          create: (context) {
            final bloc =
                UserProfileBloc(
                    userId: userId,
                    postsRepository: context.read<PostsRepository>(),
                    userRepository: context.read<UserRepository>(),
                  )
                  ..add(const UserProfileSubscriptionRequested())
                  ..add(const UserProfilePostsCountSubscriptionRequested())
                  ..add(const UserProfileFollowingsCountSubscriptionRequested())
                  ..add(const UserProfileFollowersCountSubscriptionRequested());
            // How many are on their wishlist: with the wishlist on only.
            if (AppFeatures.isOn(AppFeature.wishlist)) {
              bloc.add(const UserProfileWishlistsCountSubscriptionRequested());
            }
            return bloc;
          },
        ),
      ],
      child: UserProfileView(userId: userId, props: props),
    );
  }
}

class UserProfileView extends StatefulWidget {
  const UserProfileView({required this.props, required this.userId, super.key});

  final String userId;
  final UserProfileProps props;

  @override
  State<UserProfileView> createState() => _UserProfileViewState();
}

class _UserProfileViewState extends State<UserProfileView> {
  final _controller = ScrollController();

  /// Stable identity for the posts grid across rebuilds.
  final Key _gridKey = UniqueKey();

  UserProfileProps get props => widget.props;

  /// The profile's header and grid scroll apart (a NestedScrollView): both
  /// go back to the top when the Profile tab is tapped again.
  final _nestedKey = GlobalKey<NestedScrollViewState>();
  StreamSubscription<int>? _reselect;

  /// The pull to refresh, and what it asks the server for again.
  final _pull = GlobalKey<ProfilePullRefreshState>();
  final _refresh = ProfileRefresh();

  /// How much of the tab under the header the pinned bars cover.
  SliverOverlapAbsorberHandle? _overlap;

  @override
  void initState() {
    super.initState();
    _reselect = TabReselect.taps.where((tab) => tab == 4).listen((_) {
      // Only the tab's own profile, at the root of the tab: not one opened
      // from somewhere else.
      if (!mounted || !(ModalRoute.of(context)?.isFirst ?? false)) return;
      final nested = _nestedKey.currentState;
      if (nested == null) return;
      for (final scroll in [nested.innerController, nested.outerController]) {
        if (!scroll.hasClients) continue;
        unawaited(
          scroll.animateTo(
            0,
            duration: const Duration(milliseconds: 250),
            curve: Curves.ease,
          ),
        );
      }
      // And refreshed, its spinner shown as for a pull.
      final pull = _pull.currentState;
      if (pull != null) unawaited(pull.show());
    });
  }

  /// Whether a finger coming down at [position] may pull to refresh: the
  /// profile at its top (pulled back down to it first, a second pull
  /// refreshes) and the finger above the tab under the header. A drag on
  /// the globe turns the globe.
  bool _startsPull(Offset position) {
    final nested = _nestedKey.currentState;
    final outer = nested?.outerController;
    if (outer == null || !outer.hasClients || outer.offset > 0.5) return false;
    final box = nested!.context.findRenderObject();
    if (box is! RenderBox || !box.attached) return false;
    // At its top, all above the tab is the header: the part that scrolls
    // away, and the pinned bars.
    final tabTop =
        box.localToGlobal(Offset.zero).dy +
        outer.position.maxScrollExtent +
        (_overlap?.layoutExtent ?? 0);
    return position.dy < tabTop;
  }

  /// The parts not kept live, asked again; the spinner stays until they are
  /// in (at most 15s).
  Future<void> _onRefresh() =>
      _refresh().timeout(const Duration(seconds: 15), onTimeout: () {});

  @override
  void dispose() {
    _reselect?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final promoAction =
        props.promoBlockAction as NavigateToSponsoredPostAuthorProfileAction?;
    final user = context.select((UserProfileBloc bloc) => bloc.state.user);
    // The posts grid switched off (AppFeatures): the globe alone, no tabs.
    final grid = AppFeatures.isOnIn(context, AppFeature.profileGrid);

    return TreepNetAmbientBackground(
      child: AppScaffold(
        backgroundColor: Colors.transparent,
        floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
        floatingActionButton: !props.isSponsored
            ? null
            : PromoFloatingAction(
                url: promoAction!.promoUrl,
                promoImageUrl: promoAction.promoPreviewImageUrl,
                title: context.l10n.learnMoreAboutUserPromoText,
                subtitle: context.l10n.visitUserPromoWebsiteText,
              ),
        body: DefaultTabController(
          length: 2,
          // Open on the Map tab; the user taps into Posts themselves.
          initialIndex: 0,
          child: Builder(
            builder: (tabContext) {
              final tabController = DefaultTabController.of(tabContext);
              return AnimatedBuilder(
                animation: tabController,
                builder: (context, _) {
                  // On the map (globe) tab lock the tab-swipe so the globe owns
                  // all pan/zoom gestures (Google-Maps style).
                  //
                  // The header stays wherever the user left it when switching
                  // tabs. (Entering the map tab used to snap it back down: that
                  // dated from when the page scroll was locked there, so a
                  // collapsed header was stuck. The outer scroll is live on
                  // both tabs now and the tab bar is pinned, so dragging the
                  // bars brings the header back.)
                  final onMap = tabController.index == 0;
                  Widget buildScaffold(ProfileAccess access) {
                    // The header, counts and grid are live: a refresh asks
                    // again for what isn't (ProfileRefresh).
                    return NestedScrollView(
                      key: _nestedKey,
                      // Keep the OUTER scroll live on both tabs so the profile
                      // header can be collapsed (map pushed to full-screen) the
                      // moment the profile opens — not only after a round-trip
                      // through the Posts tab. The map keeps its own pan/zoom
                      // because the horizontal tab-swipe stays locked below.
                      physics: null,
                      // Never float. Floating brought the avatar and stats back
                      // on any upward flick — halfway down the grid the profile
                      // would drop in over the posts. Now only the top bar and
                      // the Map/Posts tabs stay put (both are `pinned`), and the
                      // profile block returns when the grid actually reaches the
                      // top. It also has to stay false on the map tab, where a
                      // floating header plus the locked scroll used to strand the
                      // header off-screen with no way back.
                      floatHeaderSlivers: false,
                      controller: _controller,
                      headerSliverBuilder: (context, innerBoxIsScrolled) {
                        final overlap = _overlap =
                            NestedScrollView.sliverOverlapAbsorberHandleFor(
                              context,
                            );
                        return [
                          SliverOverlapAbsorber(
                            handle: overlap,
                            sliver: MultiSliver(
                              children: [
                                UserProfileAppBar(
                                  sponsoredPost: props.sponsoredPost,
                                ),
                                if (!user.isAnonymous ||
                                    props.sponsoredPost != null) ...[
                                  UserProfileHeader(
                                    userId: widget.userId,
                                    sponsoredPost: props.sponsoredPost,
                                  ),
                                  // On a locked or blocked profile the
                                  // Map/Posts tabs are hidden entirely. While
                                  // access is still being worked out they
                                  // stay, as they do for nearly everyone.
                                  // Without the grid there is nothing to
                                  // switch to: no tabs at all.
                                  if (grid &&
                                      (access == ProfileAccess.visible ||
                                          access == ProfileAccess.loading))
                                    SliverPersistentHeader(
                                      // Always pinned: the tab bar has to stay on screen so
                                      // that a tab whose content fills the viewport (the
                                      // full-height travel map) can't scroll it away and
                                      // trap the user with no way back to the grid.
                                      pinned: true,
                                      delegate: _SliverAppBarDelegate(
                                        TabBar(
                                          indicatorSize:
                                              TabBarIndicatorSize.tab,
                                          padding: EdgeInsets.zero,
                                          labelPadding: EdgeInsets.zero,
                                          indicatorWeight: 1,
                                          tabs: [
                                            Tab(
                                              // Figma icon set; the other two tabs stay on
                                              // Material until their icons are exported.
                                              icon: Assets.icons.globusLined
                                                  .svg(
                                                    width:
                                                        AppSize.iconSizeMedium,
                                                    height:
                                                        AppSize.iconSizeMedium,
                                                    colorFilter:
                                                        const ColorFilter.mode(
                                                          AppColors.white,
                                                          BlendMode.srcIn,
                                                        ),
                                                  ),
                                              iconMargin: EdgeInsets.zero,
                                            ),
                                            Tab(
                                              icon: Assets.icons.postsLined.svg(
                                                width: AppSize.iconSizeMedium,
                                                height: AppSize.iconSizeMedium,
                                                colorFilter:
                                                    const ColorFilter.mode(
                                                      AppColors.white,
                                                      BlendMode.srcIn,
                                                    ),
                                              ),
                                              iconMargin: EdgeInsets.zero,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                ],
                              ],
                            ),
                          ),
                        ];
                      },
                      body: switch (access) {
                        ProfileAccess.locked ||
                        ProfileAccess.blockedByOwner =>
                          const _PrivateAccountNotice(),
                        ProfileAccess.blockedByMe => const _BlockedByMeNotice(),
                        // Not the lock: it would flash for someone who may
                        // see the profile.
                        ProfileAccess.loading => const Center(
                          child: SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                        // The globe alone fills the tab bar's room too.
                        ProfileAccess.visible when !grid =>
                          UserProfileTravelMap(
                            userId: widget.userId,
                            refresh: _refresh,
                          ),
                        ProfileAccess.visible => TabBarView(
                          physics: onMap
                              ? const NeverScrollableScrollPhysics()
                              : null,
                          children: [
                            UserProfileTravelMap(
                              userId: widget.userId,
                              refresh: _refresh,
                            ),
                            PostsPage(
                              key: _gridKey,
                              sponsoredPost: props.sponsoredPost,
                            ),
                          ],
                        ),
                      },
                    );
                  }

                  // Locked for a private account the viewer doesn't follow,
                  // and for everyone its owner blocked — even when it is
                  // public to everyone else (see ProfileAccess).
                  return ProfilePullRefresh(
                    key: _pull,
                    onRefresh: _onRefresh,
                    startsAt: _startsPull,
                    // Out from under the pinned top bar.
                    edgeOffset: kToolbarHeight,
                    child: buildScaffold(
                      context.select((UserProfileBloc b) => b.state.access),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

class _SliverAppBarDelegate extends SliverPersistentHeaderDelegate {
  _SliverAppBarDelegate(this.tabBar);

  final TabBar tabBar;

  @override
  double get minExtent => tabBar.preferredSize.height;

  @override
  double get maxExtent => tabBar.preferredSize.height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    // Flat page colour behind the tabs — the blurred glass strip predates the
    // design system.
    return ColoredBox(color: AppColors.background, child: tabBar);
  }

  @override
  bool shouldRebuild(_SliverAppBarDelegate oldDelegate) {
    return tabBar != oldDelegate.tabBar;
  }
}

class _PrivateAccountNotice extends StatelessWidget {
  const _PrivateAccountNotice();

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: [
        SliverOverlapInjector(
          handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
        ),
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.xlg),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 92,
                  height: 92,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.glassBackgroundLight,
                  ),
                  child: const Icon(
                    Icons.lock_outline,
                    color: AppColors.textSecondary,
                    size: 44,
                  ),
                ),
                const Gap.v(AppSpacing.lg),
                Text(
                  context.l10n.privateAccountTitle,
                  style: context.textTheme.titleLarge?.copyWith(
                    color: context.colorScheme.onSurface,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Gap.v(AppSpacing.sm),
                Text(
                  context.l10n.privateAccountSubtitle,
                  textAlign: TextAlign.center,
                  style: context.textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// A profile the viewer blocked: says so, with Unblock. It looked like an
/// empty public account (its posts are hidden from the blocker).
class _BlockedByMeNotice extends StatelessWidget {
  const _BlockedByMeNotice();

  @override
  Widget build(BuildContext context) {
    final user = context.select((UserProfileBloc b) => b.state.user);
    return CustomScrollView(
      slivers: [
        SliverOverlapInjector(
          handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
        ),
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.xlg),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 92,
                  height: 92,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: AppColors.glassBackgroundLight,
                  ),
                  child: const Icon(
                    Icons.block,
                    color: AppColors.textSecondary,
                    size: 44,
                  ),
                ),
                const Gap.v(AppSpacing.lg),
                Text(
                  context.l10n.youBlockedUserText(user.displayUsername),
                  textAlign: TextAlign.center,
                  style: context.textTheme.titleLarge?.copyWith(
                    color: context.colorScheme.onSurface,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Gap.v(AppSpacing.sm),
                Text(
                  context.l10n.youBlockedUserHintText,
                  textAlign: TextAlign.center,
                  style: context.textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const Gap.v(AppSpacing.lg),
                OutlinedButton(
                  onPressed: () => context.confirmAction(
                    title: context.l10n.unblockUserTitleText(
                      user.displayUsername,
                    ),
                    content: context.l10n.unblockConfirmationText,
                    noText: context.l10n.cancelText,
                    yesText: context.l10n.unblockText,
                    fn: () => unawaited(unblockProfile(context)),
                  ),
                  child: Text(context.l10n.unblockText),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Unblocks the profile on screen (its [UserProfileBloc]); the page stays
/// and opens up as the block goes. Live lists update on their own; search
/// and the feed hold a snapshot, so they are refreshed (as after a block).
/// False when the server refused it (it says so).
Future<bool> unblockProfile(BuildContext context) async {
  final profileId = context.read<UserProfileBloc>().userId;
  final currentUserId = context.read<AppBloc>().state.user.id;
  final search = context.read<SearchRepository>();
  final feed = context.read<FeedBloc>();
  final l10n = context.l10n;
  try {
    await context.read<UserRepository>().unblockUser(
      userId: currentUserId,
      blockedId: profileId,
    );
  } catch (error, stackTrace) {
    CrashReporter.instance.report(error, stackTrace, kind: 'profile_menu');
    openSnackbar(
      SnackbarMessage.error(title: l10n.changeNotSavedText),
      clearIfQueue: true,
    );
    return false;
  }
  search.clearCache();
  feed.add(const FeedRefreshRequested());
  openSnackbar(
    SnackbarMessage.success(title: l10n.unblockedText),
    clearIfQueue: true,
  );
  return true;
}

class PostsPage extends StatefulWidget {
  const PostsPage({this.sponsoredPost, super.key});

  final PostSponsoredBlock? sponsoredPost;

  @override
  State<PostsPage> createState() => _PostsPageState();
}

class _PostsPageState extends State<PostsPage>
    with AutomaticKeepAliveClientMixin {
  // Grid is 3 columns; 7 rows a page keeps the reactive window small so a
  // prolific profile doesn't load and decode its whole post history on open.
  static const _pageSize = 21;

  /// Current reactive-window size. Grows by [_pageSize] each time the user
  /// scrolls to the end of what's loaded (the last tile is built).
  int _limit = _pageSize;

  /// The window we've already asked to grow to — guards against scheduling the
  /// same growth twice while one is pending.
  int _requestedLimit = _pageSize;

  /// Memoised stream so ordinary rebuilds don't re-subscribe the watch; only a
  /// change in [_limit] creates a new (wider) window.
  Stream<List<Post>>? _stream;
  int _streamLimit = -1;

  @override
  bool get wantKeepAlive => true;

  Stream<List<Post>> _postsStream(UserProfileBloc bloc) {
    if (_stream == null || _streamLimit != _limit) {
      _streamLimit = _limit;
      _stream = bloc.userPostsRaw(limit: _limit);
    }
    return _stream!;
  }

  /// Called from the grid's [itemBuilder] when the last loaded tile is built —
  /// i.e. the user has scrolled to the end of the current window. Widens it on
  /// the next frame (setState during build is illegal) if more may exist.
  void _maybeGrow(int loadedCount) {
    final hasMore = loadedCount >= _limit;
    if (hasMore && _requestedLimit == _limit) {
      _requestedLimit = _limit + _pageSize;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() => _limit = _requestedLimit);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<UserProfileBloc>();

    super.build(context);
    return CustomScrollView(
      slivers: [
        SliverOverlapInjector(
          handle: NestedScrollView.sliverOverlapAbsorberHandleFor(context),
        ),
        // Highlights are stories: none while stories are switched off.
        if (AppFeatures.isOnIn(context, AppFeature.stories))
          SliverToBoxAdapter(
            child: StoryHighlightsRow(
              userId: bloc.userId,
              isOwner: bloc.isOwner,
            ),
          ),
        BetterStreamBuilder<List<Post>>(
          initialData: const <Post>[],
          // Raw posts (not blocks): passed as feedPosts so a tapped tile
          // scrolls through only this profile's posts — not everyone's.
          // Windowed (paginated) — see [_postsStream] / [_maybeGrow].
          stream: _postsStream(bloc),
          comparator: const ListEquality<Post>().equals,
          builder: (context, posts) {
            if (posts.isEmpty && widget.sponsoredPost == null) {
              return const EmptyPosts();
            }
            return SliverPadding(
              padding: EdgeInsets.zero,
              sliver: SliverGrid.builder(
                // Same tiles as the Trends grid: bigger, square-cornered,
                // hairline gaps.
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 2,
                  crossAxisSpacing: 2,
                  childAspectRatio: 133 / 170,
                ),
                itemCount: widget.sponsoredPost != null ? 1 : posts.length,
                itemBuilder: (context, index) {
                  // Reached the end of the loaded window → widen it. Only for
                  // the real (non-sponsored) grid.
                  if (widget.sponsoredPost == null &&
                      index >= posts.length - 1) {
                    _maybeGrow(posts.length);
                  }
                  final block =
                      widget.sponsoredPost ?? posts[index].toPostSmallBlock;
                  final multiMedia = block.media.length > 1;

                  return PostPopup(
                    // A tile stays its post's when the grid shifts (a post
                    // published or deleted): its long-press like and save
                    // went to the post that used to be there. As Trends'
                    // and a place's grids.
                    key: ValueKey(block.id),
                    block: block,
                    index: index,
                    // The profile already shows whose posts these are.
                    showAuthor: false,
                    // Keep the feed inside this profile; a sponsored tile keeps
                    // the default (newest) feed.
                    feedPosts: widget.sponsoredPost != null ? null : posts,
                    // The grid has loaded a window (21, 42, …); the list
                    // opened from it goes on with the author's older posts.
                    feedLoadMore: widget.sponsoredPost != null
                        ? null
                        : (offset, limit) async =>
                              (await bloc
                                      .userPostsRaw(limit: offset + limit)
                                      .first)
                                  .skip(offset)
                                  .toList(),
                    builder: (_) => PostSmall(
                      key: ValueKey(block.id),
                      pinned: false,
                      isReel: block.isReel,
                      multiMedia: multiMedia,
                      mediaUrl: block.firstMediaUrl ?? '',
                      imageThumbnailBuilder: (_, url) =>
                          PostSmallImage(post: block),
                    ),
                  );
                },
              ),
            );
          },
        ),
        // Room for the floating bottom bar after the last row (none on
        // someone else's profile, which has no bar).
        SliverToBoxAdapter(child: SizedBox(height: NavBarInset.of(context))),
      ],
    );
  }
}

class PostSmallImage extends StatelessWidget {
  const PostSmallImage({required this.post, super.key});

  final PostBlock post;

  @override
  Widget build(BuildContext context) {
    return BlurHashImageThumbnail(
      id: post.id,
      // A third of a phone screen, so a fixed cap is plenty — and it keeps
      // every tile the same shape regardless of screen density.
      decodeWidth: 480,
      url: post.firstMediaThumbUrl ?? '',
      blurHash: post.firstMedia?.blurHash,
    );
  }
}

class UserProfileAppBar extends StatelessWidget {
  const UserProfileAppBar({this.sponsoredPost, super.key});

  final PostSponsoredBlock? sponsoredPost;

  /// The two buttons on the left of the user's own profile (+ and edit).
  static const double _ownSideWidth =
      AppSpacing.sm +
      2 * AppSize.iconSizeMedium +
      AppSpacing.lg +
      AppSpacing.sm;

  @override
  Widget build(BuildContext context) {
    final isOwner = context.select((UserProfileBloc bloc) => bloc.isOwner);
    final user$ = context.select((UserProfileBloc b) => b.state.user);
    // Known from the start; the loaded user's id is empty until the profile
    // has synced (asking for the badge of '' failed the server call it shared
    // with every other card asked for at that moment).
    final profileId = context.select((UserProfileBloc b) => b.userId);
    final user = sponsoredPost == null
        ? user$
        : user$.isAnonymous
        ? sponsoredPost!.author.toUser
        : user$;

    final isRoot = ModalRoute.of(context)!.isFirst;
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
      sliver: SliverAppBar(
        // Opaque: the bar is pinned, so a transparent one let the grid scroll
        // visibly underneath the name and buttons.
        backgroundColor: AppColors.background,
        surfaceTintColor: AppColors.background,
        centerTitle: true,
        // Design: the top bar (nickname, settings, edit) stays fixed while the
        // profile scrolls, so it never disappears.
        pinned: true,
        floating: false,
        // The user's own: a new post (as on Instagram's profile), then
        // edit.
        leadingWidth: isOwner && isRoot ? _ownSideWidth : null,
        leading: isOwner && isRoot
            ? Row(
                children: [
                  const Gap.h(AppSpacing.sm),
                  const CreatePostButton(faded: true),
                  const Gap.h(AppSpacing.lg),
                  Tappable.faded(
                    onTap: () => context.pushNamed(AppRoutes.editProfile.name),
                    child: const Icon(
                      Icons.edit_outlined,
                      size: AppSize.iconSizeMedium,
                    ),
                  ),
                ],
              )
            : null,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                user.displayUsername,
                style: context.titleLarge?.copyWith(
                  fontWeight: AppFontWeight.bold,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 6),
            // The one badge in the app: earned by invites, expires on its own.
            // This used to sit next to a second, server-persisted `referral_tier`
            // mark that never expired, so a profile could wear two different
            // checkmarks at once.
            TravelTierBadge(
              userId: user.isAnonymous ? profileId : user.id,
              size: 20,
            ),
          ],
        ),
        actions: [
          if (!isOwner)
            const UserProfileActions()
          else if (isRoot) ...[
            // Chat, then the settings.
            const ChatButton(faded: true),
            const Gap.h(AppSpacing.lg),
            const UserProfileSettingsButton(),
          ],
        ],
      ),
    );
  }
}

class UserProfileActions extends StatelessWidget {
  const UserProfileActions({super.key});

  Future<void> _showMenu(BuildContext context) async {
    final profileUser = context.read<UserProfileBloc>().state.user;
    // Not the loaded user's id: that is empty until the profile has synced,
    // and saving or blocking then wrote a row with an empty id the server
    // refused.
    final profileId = context.read<UserProfileBloc>().userId;
    final currentUserId = context.read<AppBloc>().state.user.id;
    final userRepo = context.read<UserRepository>();
    final link = 'https://treepnet.com/${profileUser.displayUsername}';
    final linkCopiedTitle = context.l10n.profileLinkCopiedText;
    final notSavedText = context.l10n.changeNotSavedText;

    /// Runs a save or block; if it is refused, says so instead of "Saved" or
    /// "Blocked" (and reports it: it means a bug).
    Future<bool> applied(Future<void> Function() change) async {
      try {
        await change();
        return true;
      } catch (error, stackTrace) {
        CrashReporter.instance.report(error, stackTrace, kind: 'profile_menu');
        openSnackbar(
          SnackbarMessage.error(title: notSavedText),
          clearIfQueue: true,
        );
        return false;
      }
    }

    // Saving profiles switched off (AppFeatures): no Save, nothing read.
    final saving = AppFeatures.isOn(AppFeature.savedProfiles);
    final isSaved =
        saving &&
        await userRepo
            .isProfileSaved(userId: currentUserId, profileId: profileId)
            .first;
    final isBlockedByMe = await userRepo
        .isBlocked(userId: currentUserId, otherUserId: profileId)
        .first;
    if (!context.mounted) return;

    final option = await context.showListOptionsModal(
      options: [
        // Not before the profile has loaded: its link is made of the
        // username, and without one it was treepnet.com/Unknown.
        if (!profileUser.isAnonymous)
          ModalOption(
            name: context.l10n.copyProfileLinkText,
            iconData: Icons.link_rounded,
            onTap: () async {
              await Clipboard.setData(ClipboardData(text: link));
              openSnackbar(
                SnackbarMessage.success(title: linkCopiedTitle),
                clearIfQueue: true,
              );
            },
          ),
        // Saved profiles land under Settings → Saved → Profile.
        if (saving)
          ModalOption(
            name: isSaved ? context.l10n.unsaveText : context.l10n.saveText,
            iconData: isSaved ? Icons.bookmark : Icons.bookmark_border,
            onTap: () async {
              final done = await applied(
                () => isSaved
                    ? userRepo.unsaveProfile(
                        userId: currentUserId,
                        profileId: profileId,
                      )
                    : userRepo.saveProfile(
                        userId: currentUserId,
                        profileId: profileId,
                      ),
              );
              if (!done) return;
              openSnackbar(
                SnackbarMessage.success(
                  title: isSaved
                      ? context.l10n.removedFromSavedText
                      : context.l10n.savedText,
                ),
                clearIfQueue: true,
              );
            },
          ),
        if (isBlockedByMe)
          ModalOption(
            name: context.l10n.unblockText,
            iconData: Icons.block,
            actionTitle: context.l10n.unblockUserTitleText(
              profileUser.displayUsername,
            ),
            actionContent: context.l10n.unblockConfirmationText,
            actionYesText: context.l10n.unblockText,
            actionNoText: context.l10n.cancelText,
            // The page stays, and opens up: it used to close.
            onTap: () => unawaited(unblockProfile(context)),
          )
        else
          ModalOption(
            name: context.l10n.blockText,
            iconData: Icons.block,
            distractive: true,
            actionTitle: context.l10n.blockUserTitleText(
              profileUser.displayUsername,
            ),
            actionContent: context.l10n.blockConfirmationText,
            actionYesText: context.l10n.blockText,
            actionNoText: context.l10n.cancelText,
            onTap: () async {
              final done = await applied(
                () => userRepo.blockUser(
                  userId: currentUserId,
                  blockedId: profileId,
                ),
              );
              if (!done || !context.mounted) return;
              // Live lists update on their own; these two hold a snapshot.
              context.read<SearchRepository>().clearCache();
              context.read<FeedBloc>().add(const FeedRefreshRequested());
              openSnackbar(
                SnackbarMessage.success(title: context.l10n.blockedText),
                clearIfQueue: true,
              );
              if (context.mounted) Navigator.of(context).maybePop();
            },
          ),
      ],
    );
    if (option == null || !context.mounted) return;
    option.onTap(context);
  }

  @override
  Widget build(BuildContext context) {
    return Tappable.faded(
      onTap: () => _showMenu(context),
      // Always the vertical kebab (⋮), matching every other 3-dot menu in the
      // app (chat header, post, story). `Icons.adaptive.more` rendered it
      // horizontal (⋯) on iOS, which looked sideways next to the rest.
      child: const Icon(Icons.more_vert, size: AppSize.iconSizeMedium),
    );
  }
}

class UserProfileSettingsButton extends StatelessWidget {
  const UserProfileSettingsButton({super.key});

  @override
  Widget build(BuildContext context) {
    return Tappable.faded(
      onTap: () => Navigator.of(
        context,
        rootNavigator: true,
      ).push<void>(MaterialPageRoute(builder: (_) => const SettingsPage())),
      child: Assets.icons.settingsLined.svg(
        width: AppSize.iconSizeMedium,
        height: AppSize.iconSizeMedium,
        colorFilter: const ColorFilter.mode(AppColors.white, BlendMode.srcIn),
      ),
    );
  }
}
