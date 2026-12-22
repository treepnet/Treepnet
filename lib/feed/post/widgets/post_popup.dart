import 'dart:async';

import 'package:app_ui/app_ui.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:treepnet/app/app.dart';
import 'package:treepnet/app/features/app_features.dart';
import 'package:treepnet/comments/view/comments_page.dart';
import 'package:treepnet/feed/post/post.dart';
import 'package:treepnet/feed/post/view/newest_posts_page.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:go_router/go_router.dart';
import 'package:instagram_blocks_ui/instagram_blocks_ui.dart';
import 'package:posts_repository/posts_repository.dart';
import 'package:shared/shared.dart' hide NumDurationExtension;
import 'package:user_repository/user_repository.dart';

typedef ListPositionDimension = ({
  PositionDimension likeButton,
  PositionDimension commentOrViewProfileButton,
  PositionDimension sharePost,
  PositionDimension options,
});

class PositionDimension extends Equatable {
  const PositionDimension({
    required this.positionTop,
    required this.positionBottom,
    required this.positionLeft,
    required this.positionRight,
    required this.positionCenter,
  });

  const PositionDimension.zero()
    : this(
        positionTop: 0,
        positionBottom: 0,
        positionLeft: 0,
        positionRight: 0,
        positionCenter: 0,
      );

  final double positionTop;
  final double positionBottom;
  final double positionLeft;
  final double positionRight;
  final double positionCenter;

  @override
  List<Object> get props => [
    positionTop,
    positionBottom,
    positionLeft,
    positionRight,
    positionCenter,
  ];
}

class PostPopup extends StatelessWidget {
  const PostPopup({
    required this.block,
    required this.index,
    required this.builder,
    this.showComments = true,
    this.showAuthor = true,
    this.feedPosts,
    this.feedLoadMore,
    this.postOrder = PostOrder.newest,
    super.key,
  });

  final PostBlock block;
  final int index;
  final WidgetBuilder builder;
  final bool showComments;

  /// The author's avatar and name above the photo. A profile grid leaves
  /// them out: the profile already says whose posts these are.
  final bool showAuthor;

  /// The feed a tap should scroll through. Null falls back to every post in
  /// [postOrder] — right for Trends and a profile, wrong for a place.
  final List<Post>? feedPosts;

  /// Where [feedPosts] goes on, when it is only what has loaded so far (a
  /// profile grid's window).
  final PostsLoader? feedLoadMore;

  /// The order of that fallback: the grid's own (Trends ranks its posts).
  final PostOrder postOrder;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      // No live query per grid tile: the popup asks for the liked state when
      // it opens (see PopupModal.onLongPress).
      create: (context) => PostBloc(
        postId: block.id,
        postsRepository: context.read<PostsRepository>(),
        userRepository: context.read<UserRepository>(),
      ),
      child: PopupModal(
        block: block,
        index: index,
        builder: builder,
        showComments: showComments,
        showAuthor: showAuthor,
        feedPosts: feedPosts,
        feedLoadMore: feedLoadMore,
        postOrder: postOrder,
      ),
    );
  }
}

class PopupModal extends StatefulWidget {
  const PopupModal({
    required this.block,
    required this.index,
    required this.builder,
    required this.showComments,
    this.showAuthor = true,
    this.feedPosts,
    this.feedLoadMore,
    this.postOrder = PostOrder.newest,
    super.key,
  });

  final PostBlock block;
  final int index;
  final WidgetBuilder builder;
  final bool showComments;
  final bool showAuthor;
  final List<Post>? feedPosts;
  final PostsLoader? feedLoadMore;
  final PostOrder postOrder;

  @override
  State<PopupModal> createState() => _PostPopupState();
}

class _PostPopupState extends State<PopupModal>
    with TickerProviderStateMixin, SafeSetStateMixin {
  late AnimationController _likeAnimationController;
  late AnimationController _popupDialogAnimationController;

  final _likeButtonKey = GlobalKey();
  final _commentOrViewProfileButtonKey = GlobalKey();
  final _sharePostKey = GlobalKey();
  final _saveKey = GlobalKey();
  final _wishlistKey = GlobalKey();

  OverlayEntry? _popupDialog;
  OverlayEntry? _popupEmptyDialog;

  final _messageVisibility = ValueNotifier(false);
  final _likeVisibility = ValueNotifier(false);
  final _commentOrViewProfileVisibility = ValueNotifier(false);
  final _sharePostVisibility = ValueNotifier(false);
  final _saveVisibility = ValueNotifier(false);
  final _wishlistVisibility = ValueNotifier(false);

  final _messagePositionLeft = ValueNotifier<double>(0);
  final _messageText = ValueNotifier('');

  final _isLiked = ValueNotifier(false);
  StreamSubscription<PostState>? _isLikedSubscription;

  /// The author's avatar or name was tapped: their profile opens once the
  /// card has gone.
  bool _openAuthor = false;

  /// Whether the post's stats (the liked state) have been asked for — on the
  /// first long press, so a grid of tiles keeps no live queries.
  bool _statsRequested = false;

  @override
  void initState() {
    super.initState();
    _likeAnimationController = AnimationController(vsync: this);
    _popupDialogAnimationController = AnimationController(
      vsync: this,
      duration: 150.ms,
      reverseDuration: 400.ms,
    )..addStatusListener(_popupDialogStatusListener);

    _isLikedSubscription = context.read<PostBloc>().stream.listen((state) {
      _isLiked.value = state.isLiked;
    });
  }

  Future<void> _popupDialogStatusListener(AnimationStatus status) async {
    if (status == AnimationStatus.dismissed) {
      _removeOverlays();
      final comments = _commentOrViewProfileVisibility.value;
      final share = _sharePostVisibility.value;
      final profile = _openAuthor;
      _clearChoice();
      if (comments) await showCommentsOrViewProfile();
      if (share) await sharePost();
      if (profile) await _showAuthorProfile();
    }
  }

  /// No button chosen. The choice was cleared only when the finger moved off
  /// every button, and on iOS a finger held still sends no moves: the next
  /// peek of a tile, released in place, repeated the last action (a like
  /// toggled again, Share or the profile opened again).
  void _clearChoice() {
    _openAuthor = false;
    _likeVisibility.value = false;
    _commentOrViewProfileVisibility.value = false;
    _sharePostVisibility.value = false;
    _saveVisibility.value = false;
    _wishlistVisibility.value = false;
    _messageVisibility.value = false;
  }

  /// Takes the card off the screen (once: the tile can go while it shows).
  void _removeOverlays() {
    if (_popupDialog?.mounted ?? false) _popupDialog!.remove();
    if (_popupEmptyDialog?.mounted ?? false) _popupEmptyDialog!.remove();
    _popupDialog = null;
    _popupEmptyDialog = null;
  }

  @override
  void dispose() {
    // The grid rebuilt under an open card: it goes with its tile.
    _removeOverlays();
    _likeAnimationController.dispose();
    _popupDialogAnimationController
      ..removeStatusListener(_popupDialogStatusListener)
      ..dispose();
    _messageVisibility.dispose();
    _likeVisibility.dispose();
    _commentOrViewProfileVisibility.dispose();
    _sharePostVisibility.dispose();
    _saveVisibility.dispose();
    _wishlistVisibility.dispose();
    _isLiked.dispose();
    _isLikedSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: _isLiked,
      child: RepaintBoundary(
        key: ValueKey(
          '${widget.block.id}${widget.block.createdAt}-repaintBoundary',
        ),
        child: widget.builder.call(context),
      ),
      builder: (context, isLiked, child) {
        return Tappable.faded(
          key: ValueKey(widget.block.id + widget.block.createdAt.toString()),
          enableFeedback: false,
          // A tap opens a scrollable feed of the newest posts starting on this
          // one — not just this single post.
          onTap: () => Navigator.of(context, rootNavigator: true).push<void>(
            MaterialPageRoute(
              builder: (_) => NewestPostsPage(
                startPostId: widget.block.id,
                posts: widget.feedPosts,
                loadMore: widget.feedLoadMore,
                order: widget.postOrder,
              ),
            ),
          ),
          onLongPressMoveUpdate: (details) => onLongPressMoveUpdate(
            details,
            l10n: context.l10n,
            isLiked: isLiked,
            context: context,
          ),
          onLongPress: () => onLongPress(context.read<PostBloc>()),
          onLongPressEnd: (details) =>
              onLongPressEnd(details, isLiked: isLiked, context: context),
          child: child!,
        );
      },
    );
  }

  void onLongPressMoveUpdate(
    LongPressMoveUpdateDetails details, {
    required AppLocalizations l10n,
    required BuildContext context,
    required bool isLiked,
  }) {
    final likePosition = _getOffset(_likeButtonKey);
    final commentPosition = _getOffset(_commentOrViewProfileButtonKey);
    final sharePosition = _getOffset(_sharePostKey);
    final savePosition = _getOffset(_saveKey);
    final wishlistPosition = _getOffset(_wishlistKey);

    bool isInside(PositionDimension dimension) =>
        details.globalPosition.dy > dimension.positionTop &&
        details.globalPosition.dy < dimension.positionBottom &&
        details.globalPosition.dx > dimension.positionLeft &&
        details.globalPosition.dx < dimension.positionRight;

    if (isInside(likePosition)) {
      _messageText.value = isLiked ? l10n.unlikeText : l10n.likeText;
      _messagePositionLeft.value =
          likePosition.positionLeft -
          likePosition.positionCenter -
          (isLiked ? 15 : 7);
      _likeVisibility.value = true;
      _messageVisibility.value = true;
    } else if (_wishlistKey.currentContext != null &&
        isInside(wishlistPosition)) {
      // (None on the user's own post, one without a place, or switched off:
      // as Save's below.)
      final on = context.read<PostBloc>().state.isWishlisted;
      _messageText.value = on
          ? l10n.removeFromWishlistText
          : l10n.addToWishlistText;
      _messagePositionLeft.value =
          wishlistPosition.positionLeft -
          wishlistPosition.positionCenter -
          (on ? 66 : 50);
      _wishlistVisibility.value = true;
      _messageVisibility.value = true;
    } else if (isInside(commentPosition)) {
      _messageText.value = widget.showComments
          ? l10n.commentText
          : l10n.viewProfileText;
      _messagePositionLeft.value =
          commentPosition.positionLeft - commentPosition.positionCenter - 30;
      _commentOrViewProfileVisibility.value = true;
      _messageVisibility.value = true;
    } else if (isInside(sharePosition)) {
      _messageText.value = l10n.sharePostText;
      _messagePositionLeft.value =
          sharePosition.positionLeft - sharePosition.positionCenter - 12;
      _sharePostVisibility.value = true;
      _messageVisibility.value = true;
    } else if (_saveKey.currentContext != null && isInside(savePosition)) {
      // (No save button when saving is switched off: a finger at the
      // screen's top left corner, where a missing one "is", saves nothing.)
      final saved = context.read<PostBloc>().state.isBookmarked;
      _messageText.value = saved ? l10n.removeFromSavedText : l10n.saveText;
      _messagePositionLeft.value =
          savePosition.positionLeft -
          savePosition.positionCenter -
          (saved ? 60 : 22);
      _saveVisibility.value = true;
      _messageVisibility.value = true;
    } else {
      _messageText.value = '';
      _messagePositionLeft.value = 0;
      _likeVisibility.value = false;
      _commentOrViewProfileVisibility.value = false;
      _sharePostVisibility.value = false;
      _saveVisibility.value = false;
      _wishlistVisibility.value = false;
      _messageVisibility.value = false;
    }

    // _popupEmptyDialog = _createPopupEmptyDialog();
    // Overlay.of(context).insert(_popupEmptyDialog!);
  }

  void onLongPress(PostBloc bloc) {
    _clearChoice();
    if (!_statsRequested) {
      _statsRequested = true;
      bloc.add(
        PostStatsSubscriptionRequested(
          ownerId: widget.block.author.id,
          currentUserId: context.read<AppBloc>().state.user.id,
        ),
      );
    }
    _popupDialog = _createPopupDialog(bloc);
    Overlay.of(context).insert(_popupDialog!);
    _popupEmptyDialog = _createPopupEmptyDialog();
    Overlay.of(context).insert(_popupEmptyDialog!);
  }

  Future<void> onLongPressEnd(
    LongPressEndDetails details, {
    required bool isLiked,
    required BuildContext context,
  }) async {
    final chose =
        _likeVisibility.value ||
        _saveVisibility.value ||
        _wishlistVisibility.value ||
        _commentOrViewProfileVisibility.value ||
        _sharePostVisibility.value;
    // Let go off the buttons: the card stays, for its buttons to be tapped;
    // a tap outside it, or Back, closes it. It used to go at once.
    if (!chose) {
      _messageVisibility.value = false;
      return;
    }
    if (_saveVisibility.value) {
      context.read<PostBloc>().add(const PostBookmarkRequested());
    }
    if (_wishlistVisibility.value) {
      // What the button showed (as the like's below).
      final bloc = context.read<PostBloc>();
      bloc.add(PostWishlistRequested(wished: !bloc.state.isWishlisted));
    }
    if (_likeVisibility.value) {
      // What the button showed, not a flip: a flip of a stale state could
      // undo a like.
      context.read<PostBloc>().add(PostLikeRequested(liked: !isLiked));
      if (!isLiked) {
        _animateLike();
        await Future<void>.delayed(550.ms);
      }
    }

    _messageVisibility.value = false;
    _animateDialogBack();
  }

  void _animateLike() => _likeAnimationController.loop(count: 1);

  void _animateDialogBack() => _popupDialogAnimationController.reverse();

  /// Closes the open card without doing anything.
  void _dismiss() {
    _clearChoice();
    _animateDialogBack();
  }

  void _onLikeTap() {
    final bloc = context.read<PostBloc>();
    final liked = bloc.state.isLiked;
    bloc.add(PostLikeRequested(liked: !liked));
    if (!liked) _animateLike();
  }

  void _onSaveTap() =>
      context.read<PostBloc>().add(const PostBookmarkRequested());

  void _onWishlistTap() {
    final bloc = context.read<PostBloc>();
    bloc.add(PostWishlistRequested(wished: !bloc.state.isWishlisted));
  }

  /// Whether the card has the wishlist button: a post with a place, not the
  /// user's own (it can't be on their wishlist), the switch on.
  bool get _hasWishlist =>
      AppFeatures.isOn(AppFeature.wishlist) &&
      hasPlace(widget.block) &&
      widget.block.author.id != context.read<AppBloc>().state.user.id;

  /// Comments (or the author's profile) and Share open once the card has
  /// gone (see [_popupDialogStatusListener]).
  void _onCommentOrViewProfileTap() {
    _clearChoice();
    _commentOrViewProfileVisibility.value = true;
    _animateDialogBack();
  }

  void _onShareTap() {
    _clearChoice();
    _sharePostVisibility.value = true;
    _animateDialogBack();
  }

  void _onAuthorTap() {
    _clearChoice();
    _openAuthor = true;
    _animateDialogBack();
  }

  Future<void> _showAuthorProfile() => context.pushNamed(
    AppRoutes.userProfile.name,
    pathParameters: {'user_id': widget.block.author.id},
  );

  Future<void> showCommentsOrViewProfile() async {
    if (widget.showComments) {
      await context.showScrollableModal(
        showFullSized: true,
        pageBuilder: (scrollController, draggableScrollController) =>
            CommentsPage(
              post: widget.block,
              scrollController: scrollController,
              draggableScrollController: draggableScrollController,
            ),
      );
    } else {
      await context.pushNamed(
        AppRoutes.userProfile.name,
        pathParameters: {'user_id': widget.block.author.id},
      );
    }
  }

  Future<void> sharePost() => context.showScrollableModal(
    pageBuilder: (scrollController, draggableScrollController) => SharePost(
      block: widget.block,
      scrollController: scrollController,
      draggableScrollController: draggableScrollController,
    ),
  );

  PositionDimension _getOffset(GlobalKey key) {
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    final position = box?.localToGlobal(Offset.zero) ?? Offset.zero;
    final widgetSize = key.currentContext?.size ?? Size.zero;
    final widgetWidth = widgetSize.width;
    final positionDimension = PositionDimension(
      positionTop: position.dy,
      positionBottom: position.dy + 50,
      positionLeft: position.dx,
      positionRight: position.dx + 50,
      positionCenter: widgetWidth / 2,
    );

    return positionDimension;
  }

  OverlayEntry _createPopupDialog(PostBloc bloc) => OverlayEntry(
    builder: (context) => BlocProvider.value(
      value: bloc,
      child: PostPopupDialog(
        block: widget.block,
        popupDialogAnimationController: _popupDialogAnimationController,
        likeIconAnimationController: _likeAnimationController,
        messageVisibility: _messageVisibility,
        messageText: _messageText,
        messagePositionLeft: _messagePositionLeft,
        likeButtonKey: _likeButtonKey,
        commentOrViewProfileButtonKey: _commentOrViewProfileButtonKey,
        sharePostKey: _sharePostKey,
        saveKey: _saveKey,
        wishlistKey: _wishlistKey,
        showComments: widget.showComments,
        showAuthor: widget.showAuthor,
        onAuthorTap: _onAuthorTap,
        onDismiss: _dismiss,
        onLikeTap: _onLikeTap,
        onCommentOrViewProfileTap: _onCommentOrViewProfileTap,
        onShareTap: _onShareTap,
        onSaveTap: _onSaveTap,
        onWishlistTap: _hasWishlist ? _onWishlistTap : null,
      ),
    ),
  );

  OverlayEntry _createPopupEmptyDialog() =>
      OverlayEntry(builder: (context) => const SizedBox());
}
