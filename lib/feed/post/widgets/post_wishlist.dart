import 'package:app_ui/app_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:shared/shared.dart';
import 'package:treepnet/app/features/app_features.dart';
import 'package:treepnet/feed/post/bloc/post_bloc.dart';
import 'package:treepnet/feed/post/view/post_likers_page.dart';

/// A post's wishlist button: whether the post is on the user's wishlist
/// (`on`), how many have it there (`count`), what a tap on it does
/// (`onTap`: on or off, or on the user's own post the list) and a tap on
/// the count (`onCountTap`: who has it).
typedef WishlistButton = ({
  bool on,
  int count,
  VoidCallback onTap,
  VoidCallback onCountTap,
});

/// Whether [block] can have a wishlist button at all: the switch is on
/// (AppFeatures; [context] is built again when it is switched) and the post
/// has a place.
bool hasWishlist(BuildContext context, PostBlock block) =>
    AppFeatures.isOnIn(context, AppFeature.wishlist) && hasPlace(block);

/// Whether [block] has a place (only such a post goes on a wishlist).
bool hasPlace(PostBlock block) => block.location?.trim().isNotEmpty ?? false;

/// [block]'s wishlist button, from its [bloc]'s [state]; null where it has
/// none ([hasWishlist]). The user's own post can't be on their wishlist: its
/// button only shows the count, and a tap on it opens who added it.
WishlistButton? wishlistButtonOf(
  BuildContext context, {
  required PostBlock block,
  required PostBloc bloc,
  required PostState state,
}) {
  if (!hasWishlist(context, block)) return null;
  void openList() => openWishlisters(context, postId: block.id);
  return (
    on: !state.isOwner && state.isWishlisted,
    count: state.wishlists,
    // What the button showed, not a flip: a flip of a stale state could
    // undo the tap.
    onTap: state.isOwner
        ? openList
        : () => bloc.add(PostWishlistRequested(wished: !state.isWishlisted)),
    onCountTap: openList,
  );
}

/// Opens who has the post [postId] on their wishlist.
void openWishlisters(BuildContext context, {required String postId}) {
  Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => PostLikersPage(postId: postId, wishlist: true),
    ),
  );
}

/// The wishlist icon: filled and red once on the wishlist (as a liked
/// heart), lined in [color] (the foreground) before.
Widget wishlistIcon(
  BuildContext context, {
  required bool on,
  required double size,
  Color? color,
}) => (on ? Assets.icons.wishlistFilled : Assets.icons.wishlistLined).svg(
  key: ValueKey(on ? 'wishlistIconOn' : 'wishlistIconOff'),
  width: size,
  height: size,
  colorFilter: ColorFilter.mode(
    on ? AppColors.red : color ?? context.adaptiveColor,
    BlendMode.srcIn,
  ),
);

/// The wishlist button in a post's row under it (the like row): the icon,
/// and beside it the count, which opens who added it.
class PostWishlistAction extends StatelessWidget {
  /// Creates a [PostWishlistAction].
  const PostWishlistAction({required this.block, super.key});

  /// The post.
  final PostBlock block;

  @override
  Widget build(BuildContext context) {
    final bloc = context.read<PostBloc>();
    final state = context.select((PostBloc bloc) => bloc.state);
    final button = wishlistButtonOf(
      context,
      block: block,
      bloc: bloc,
      state: state,
    );
    if (button == null) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Tappable.scaled(
          key: ValueKey('wishlist-${block.id}'),
          onTap: button.onTap,
          child: wishlistIcon(
            context,
            on: button.on,
            size: AppSize.iconSizeMedium,
          ),
        ),
        if (button.count > 0) ...[
          const Gap.h(AppSpacing.xs),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: button.onCountTap,
            child: Text(
              '${button.count}',
              key: ValueKey('wishlists-count-${block.id}'),
              style: context.titleMedium?.copyWith(
                fontWeight: AppFontWeight.semiBold,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
