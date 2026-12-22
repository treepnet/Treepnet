import 'dart:async';

import 'package:app_ui/app_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:insta_blocks/insta_blocks.dart';
import 'package:instagram_blocks_ui/instagram_blocks_ui.dart';
import 'package:posts_repository/posts_repository.dart';
import 'package:shared/shared.dart';
import 'package:treepnet/app/app.dart';
import 'package:treepnet/app/features/app_features.dart';
import 'package:treepnet/app/services/pager.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:treepnet/settings/view/referral_badge.dart';
import 'package:user_repository/user_repository.dart';

/// {@template saved_posts_page}
/// The "Saved" collection (Settings → Saved). Shows a 3-column grid of the
/// posts the current user has bookmarked, newest first.
/// {@endtemplate}
class SavedPostsPage extends StatefulWidget {
  /// {@macro saved_posts_page}
  const SavedPostsPage({super.key});

  @override
  State<SavedPostsPage> createState() => _SavedPostsPageState();
}

class _SavedPostsPageState extends State<SavedPostsPage> {
  /// The saved posts, 30 at a time as the grid is scrolled (it used to stop
  /// at 80).
  late final _posts = Pager<Post>(
    fetch: (offset, limit) => context.read<PostsRepository>().getSavedPosts(
      offset: offset,
      limit: limit,
    ),
    idOf: (post) => post.id,
  );

  /// What is saved right now, on the phone: a post unsaved from inside it
  /// leaves the grid at once (it stayed until a pull to refresh), and one
  /// saved elsewhere brings the list up to date.
  StreamSubscription<Set<String>>? _savedSub;

  /// Subscribed to by hand rather than through a `StreamBuilder`. PowerSync's
  /// `watch` is single-subscription, so a rebuilt tab re-listened to it and
  /// threw "Stream has already been listened to"; making it broadcast instead
  /// dropped the first event and left the tab spinning forever. One
  /// subscription, held in state, does neither.
  StreamSubscription<List<User>>? _profilesSub;
  List<User>? _profiles;

  /// Whether saving posts is on (AppFeatures), as the page opened: when off,
  /// the page is the saved profiles alone, and no saved post is read.
  final _withPosts = AppFeatures.isOn(AppFeature.savedPosts);

  /// The same for saving profiles: off, the saved posts alone.
  final _withProfiles = AppFeatures.isOn(AppFeature.savedProfiles);

  @override
  void initState() {
    super.initState();
    if (!_withPosts) return;
    unawaited(_posts.refresh());
    _savedSub = context.read<PostsRepository>().savedPostIds().listen((ids) {
      if (_posts.loading) return;
      final gone = [
        for (final post in _posts.items)
          if (!ids.contains(post.id)) post.id,
      ];
      gone.forEach(_posts.remove);
      // Saved since the list loaded: start again, so it is in its place.
      if (ids.any((id) => !_posts.contains(id)) && !_posts.hasMore) {
        unawaited(_posts.refresh());
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_withProfiles) return;
    _profilesSub ??= context
        .read<UserRepository>()
        .savedProfilesOf(userId: context.read<AppBloc>().state.user.id)
        .listen((rows) {
          if (mounted) setState(() => _profiles = rows);
        });
  }

  @override
  void dispose() {
    _profilesSub?.cancel();
    _savedSub?.cancel();
    _posts.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Both, as tabs; or the one that is on.
    final tabs = _withPosts && _withProfiles;
    return DefaultTabController(
      length: tabs ? 2 : 1,
      child: TreepNetAmbientBackground(
        child: AppScaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            centerTitle: true,
            leading: IconButton(
              icon: Icon(
                Icons.arrow_back,
                color: context.colorScheme.onSurface,
              ),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
            title: Text(
              context.l10n.savedText,
              style: context.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
                color: context.colorScheme.onSurface,
              ),
            ),
            bottom: tabs
                ? TabBar(
                    tabs: [
                      Tab(text: context.l10n.postsText),
                      Tab(text: context.l10n.profileText),
                    ],
                  )
                : null,
          ),
          body: tabs
              ? TabBarView(
                  children: [
                    _postsTab(context),
                    _profilesTab(context),
                  ],
                )
              : _withPosts
              ? _postsTab(context)
              : _profilesTab(context),
        ),
      ),
    );
  }

  Widget _postsTab(BuildContext context) {
    return ListenableBuilder(
      listenable: _posts,
      builder: (context, _) {
        if (_posts.loading) {
          return Center(child: AppCircularProgress(context.colorScheme.primary));
        }
        final posts = _posts.items;
        // The server didn't answer: say so, rather than "Nothing saved".
        if (posts.isEmpty && _posts.error != null) {
          return LoadFailed(onRetry: _posts.retry);
        }

        // A post without media would leave a hole in the grid.
        final blocks = [
          for (final post in posts)
            if (post.toPostSmallBlock case final block
                when block.firstMediaUrl != null)
              block,
        ];
        if (blocks.isEmpty) {
          // Pull to refresh works here too: it used to be outside the
          // RefreshIndicator, so an empty list stayed empty.
          return RefreshIndicator(
            onRefresh: _posts.refresh,
            child: LayoutBuilder(
              builder: (context, box) => SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: box.maxHeight),
                  child: const _EmptySaved(),
                ),
              ),
            ),
          );
        }
        return RefreshIndicator(
          onRefresh: _posts.refresh,
          child: NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            if (notification.metrics.extentAfter < 600) {
              unawaited(_posts.loadMore());
            }
            return false;
          },
          child: GridView.builder(
            padding: EdgeInsets.zero,
            // Same tiles as the Trends grid.
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 2,
              crossAxisSpacing: 2,
              childAspectRatio: 133 / 170,
            ),
            itemCount: blocks.length,
            itemBuilder: (context, index) {
              final block = blocks[index];
              return Tappable.faded(
                onTap: () => context.pushNamed(
                  AppRoutes.post.name,
                  pathParameters: {'id': block.id},
                ),
                child: _SavedThumbnail(block: block),
              );
            },
          ),
          ),
        );
      },
    );
  }

  Widget _profilesTab(BuildContext context) {
    final users = _profiles;
    if (users == null) {
      return Center(child: AppCircularProgress(context.colorScheme.primary));
    }
    if (users.isEmpty) return const _EmptySavedProfiles();
    return ListView.separated(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          itemCount: users.length,
          separatorBuilder: (_, _) => Divider(
            height: 1,
            indent: 76,
            color: Colors.white.withValues(alpha: 0.05),
          ),
          itemBuilder: (context, index) {
            final user = users[index];
            return ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
              ),
              leading: UserProfileAvatar(
                avatarUrl: user.avatarUrl,
                isLarge: false,
                radius: 22,
                enableBorder: false,
              ),
              // Username only. The display name sat above it and said the same
              // thing twice for most people.
              title: NameWithBadge(
                userId: user.id,
                name: user.displayUsername,
                style: context.bodyLarge?.copyWith(
                  fontWeight: AppFontWeight.semiBold,
                ),
              ),
              trailing: Tappable.scaled(
                onTap: () => context.confirmAction(
                  title: context.l10n.removeFromSavedText,
                  content: context.l10n.removeFromSavedConfirmText(
                    user.displayUsername,
                  ),
                  noText: context.l10n.cancelText,
                  yesText: context.l10n.removeText,
                  yesTextStyle: const TextStyle(color: AppColors.red),
                  fn: () => context.read<UserRepository>().unsaveProfile(
                    userId: context.read<AppBloc>().state.user.id,
                    profileId: user.id,
                  ),
                ),
                child: Assets.icons.savedFilled.svg(
                  width: AppSize.iconSizeMedium,
                  height: AppSize.iconSizeMedium,
                  colorFilter: const ColorFilter.mode(
                    AppColors.white,
                    BlendMode.srcIn,
                  ),
                ),
              ),
              onTap: () => context.pushNamed(
                AppRoutes.userProfile.name,
                pathParameters: {'user_id': user.id},
              ),
            );
          },
        );
  }
}

class _SavedThumbnail extends StatelessWidget {
  const _SavedThumbnail({required this.block});

  final PostBlock block;

  @override
  Widget build(BuildContext context) {
    return BlurHashImageThumbnail(
      id: block.id,
      decodeWidth: 480,
      url: block.firstMediaThumbUrl ?? '',
      blurHash: block.firstMedia?.blurHash,
    );
  }
}

class _EmptySavedProfiles extends StatelessWidget {
  const _EmptySavedProfiles();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xlg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 92,
              height: 92,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: AppColors.glassBackgroundLight,
              ),
              child: const Icon(
                Icons.person_outline_rounded,
                color: AppColors.textSecondary,
                size: 46,
              ),
            ),
            const Gap.v(AppSpacing.lg),
            Text(
              context.l10n.noSavedProfilesText,
              style: context.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const Gap.v(AppSpacing.sm),
            Text(
              context.l10n.savedProfilesHintText,
              textAlign: TextAlign.center,
              style: context.textTheme.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptySaved extends StatelessWidget {
  const _EmptySaved();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xlg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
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
                Icons.bookmark_border_rounded,
                color: AppColors.textSecondary,
                size: 46,
              ),
            ),
            const Gap.v(AppSpacing.lg),
            Text(
              context.l10n.nothingSavedText,
              style: context.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const Gap.v(AppSpacing.sm),
            Text(
              context.l10n.savedPostsHintText,
              textAlign: TextAlign.center,
              style: context.textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}
