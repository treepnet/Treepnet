import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:app_ui/app_ui.dart';
import 'package:flutter/material.dart';
import 'package:instagram_blocks_ui/instagram_blocks_ui.dart';
import 'package:shared/shared.dart';
import 'package:treepnet/app/features/app_features.dart';
import 'package:treepnet/feed/new_feed/pin_card_place.dart';
import 'package:treepnet/feed/post/view/post_likers_page.dart';
import 'package:treepnet/feed/post/widgets/post_popup_dialog.dart'
    show LikeAnimatedIcon;
import 'package:treepnet/feed/post/widgets/post_wishlist.dart';

/// A post on its pin: on Trends ([photoOnly]) its first photo alone (a
/// video's first frame), small, white-edged; on the new feed its card — the
/// photo and the feed card's buttons under it (like, wishlist and comment
/// with their counts, share, save) on the switch's grey. [grown] (0 on the
/// pin, 1 across the globe) takes it to the profile grid's long-press card's
/// size, the buttons coming in under a lone photo; once [big], the full
/// photo and the video playing. A post of several photos says so on its
/// small card (the grids' layers mark), and grown, they swipe, with dots for
/// which.
class PostPinCard extends StatelessWidget {
  const PostPinCard({
    required this.block,
    required this.isLiked,
    required this.isBookmarked,
    required this.likesCount,
    required this.commentsCount,
    this.grown = 0,
    this.big = false,
    this.photoOnly = false,
    this.heart,
    this.playVideo = false,
    this.videoPaused = false,
    this.onPhotoTap,
    this.onLikeTap,
    this.onShareTap,
    this.onCommentsTap,
    this.onSaveTap,
    this.onDeleteTap,
    this.wishlist,
    this.showAuthor = false,
    this.onAuthorTap,
    this.onMoreTap,
    this.posts,
    super.key,
  });

  final PostBlock block;
  final bool isLiked;
  final bool isBookmarked;
  final int likesCount;
  final int commentsCount;

  /// How far grown: 0 small, 1 grown.
  final double grown;

  /// Grown or growing: the full photo.
  final bool big;

  /// On its pin, the photo alone (Trends'), not the card.
  final bool photoOnly;

  /// The popping heart of a like.
  final AnimationController? heart;

  /// Grown: its video (a reel's) on, playing unless [videoPaused].
  final bool playVideo;

  /// Its list off screen (another tab shown): the video waits, at its start,
  /// and goes on from there when the list is back — not loaded again.
  final bool videoPaused;
  final VoidCallback? onPhotoTap;
  final VoidCallback? onLikeTap;
  final VoidCallback? onShareTap;
  final VoidCallback? onCommentsTap;
  final VoidCallback? onSaveTap;

  /// The user's own post: its Delete, last of the buttons (see
  /// `deletePostAsked`); none without.
  final VoidCallback? onDeleteTap;

  /// The wishlist button, after the like (see [wishlistButtonOf]); none
  /// without.
  final WishlistButton? wishlist;

  /// Grown: whose post it is, over the top of its photo (Trends' globe,
  /// where the posts are anyone's); a tap on it is [onAuthorTap].
  final bool showAuthor;
  final VoidCallback? onAuthorTap;

  /// Grown: the post's menu ("…"), in the top right corner of its photo (the
  /// owner's, on their wish on their profile's globe: delete); none without.
  final VoidCallback? onMoreTap;

  /// The card holds several posts ([block] the one shown; a wishlist spot's,
  /// see [PinCardPosts]): grown, their photos in place of its own; small,
  /// the layers mark.
  final Widget? posts;

  /// Behind the buttons: the grey of the feed switch's pill.
  static const Color footerColor = AppColors.inputSpace;

  /// The grown card's buttons' row (the long-press card's).
  static const double bigFooterHeight = 52;

  /// How wide the small photo is decoded: the grown card's photo shows that
  /// copy, already decoded, while its full one comes (no blur in between).
  int get _smallDecodeWidth => photoOnly ? 240 : 480;

  Widget _button(
    BuildContext context,
    String name,
    VoidCallback? onTap,
    SvgGenImage icon, {
    required double size,
    required double countSize,
    Color? color,
    int count = 0,
    VoidCallback? onCountTap,
    Widget? iconWidget,
  }) => Expanded(
    child: GestureDetector(
      key: ValueKey('pinCard$name'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        // The whole button's height takes the tap; a long count shrinks to
        // its button rather than spill over.
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                iconWidget ??
                    icon.svg(
                      width: size,
                      height: size,
                      colorFilter: ColorFilter.mode(
                        color ?? context.adaptiveColor,
                        BlendMode.srcIn,
                      ),
                    ),
                if (count > 0)
                  // A tap on the count, where it has its own (the wishlist's:
                  // who added it), is the count's; the gap before it and the
                  // icon's height are its too.
                  GestureDetector(
                    key: onCountTap == null
                        ? null
                        : ValueKey('pinCard${name}Count'),
                    behavior: HitTestBehavior.opaque,
                    onTap: onCountTap,
                    child: Padding(
                      padding: EdgeInsets.only(left: size / 6),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: size),
                        child: Center(
                          widthFactor: 1,
                          heightFactor: 1,
                          child: Text(
                            '$count',
                            style: context.bodySmall?.copyWith(
                              fontSize: countSize,
                              fontWeight: AppFontWeight.semiBold,
                              color: context.adaptiveColor,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final t = grown;
    final radius = BorderRadius.circular(
      lerpDouble(photoOnly ? 10 : 12, 16, t)!,
    );
    final footer = lerpDouble(
      photoOnly ? 0 : PinCardPlace.cardFooterHeight,
      bigFooterHeight,
      t.clamp(0.0, 1.0),
    )!;
    // Trends' small photo's white edge, gone as it grows.
    final edge = photoOnly ? (1 - t).clamp(0.0, 1.0) : 0.0;
    final icon = lerpDouble(18, 28, t)!;
    final countSize = lerpDouble(12, 15, t)!;
    final video = block.firstMedia is VideoMedia;
    // Several photos: all of them, grown (a video first keeps its player).
    final several = block.media.length > 1 && !video;
    final posts = this.posts;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: edge <= 0
            ? null
            : Border.all(
                color: AppColors.white.withValues(alpha: edge),
                width: 2,
              ),
      ),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: footerColor,
          borderRadius: radius,
          boxShadow: const [
            BoxShadow(
              color: Color(0x66000000),
              blurRadius: 12,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: Column(
            children: [
              GestureDetector(
                onTap: onPhotoTap,
                child: AspectRatio(
                  aspectRatio: 1,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (big && posts != null)
                        posts
                      else if (big && several)
                        _Photos(
                          block: block,
                          smallDecodeWidth: _smallDecodeWidth,
                          dots: t.clamp(0.0, 1.0),
                        )
                      else if (big)
                        // The full photo, over the small one while it comes.
                        BlurHashImageThumbnail(
                          id: block.id,
                          decodeWidth: 1080,
                          url: block.firstMediaUrl ?? '',
                          previewUrl: block.firstMediaThumbUrl,
                          previewAlsoAt: _smallDecodeWidth,
                          blurHash: block.firstMedia?.blurHash,
                        )
                      else
                        BlurHashImageThumbnail(
                          id: block.id,
                          decodeWidth: _smallDecodeWidth,
                          url: block.firstMediaThumbUrl ?? '',
                          blurHash: block.firstMedia?.blurHash,
                        ),
                      if (!big && (several || posts != null))
                        Positioned(
                          top: photoOnly ? 3 : 6,
                          right: photoOnly ? 3 : 6,
                          child: Icon(
                            Icons.layers,
                            key: const ValueKey('pinCardSeveral'),
                            size: photoOnly ? 14 : 18,
                            color: AppColors.white,
                            shadows: const [Shadow(blurRadius: 2)],
                          ),
                        ),
                      if (big && video && playVideo && posts == null)
                        InlineVideo(
                          videoSettings: VideoSettings.build(
                            // Its own: the grid's reels have none, and one
                            // detector key for all mixed up their
                            // seen/unseen.
                            id: 'postPinCard:${block.id}',
                            videoUrl: block.firstMedia?.url ?? '',
                            blurHash: block.firstMedia?.blurHash,
                            aspectRatio: 1,
                            withPlayerController: false,
                            shouldPlay: !videoPaused,
                          ),
                        ),
                      if (showAuthor && big && block.author.username.isNotEmpty)
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: Opacity(
                            opacity: t.clamp(0.0, 1.0),
                            child: _Author(
                              author: block.author,
                              onTap: onAuthorTap,
                            ),
                          ),
                        ),
                      if (big && onMoreTap != null)
                        Positioned(
                          top: 0,
                          right: 0,
                          child: Opacity(
                            opacity: t.clamp(0.0, 1.0),
                            child: GestureDetector(
                              key: const ValueKey('pinCardMore'),
                              behavior: HitTestBehavior.opaque,
                              onTap: onMoreTap,
                              child: const Padding(
                                padding: EdgeInsets.all(AppSpacing.md),
                                child: Icon(
                                  Icons.more_vert,
                                  size: AppSize.iconSizeMedium,
                                  color: AppColors.white,
                                  shadows: [Shadow(blurRadius: 2)],
                                ),
                              ),
                            ),
                          ),
                        ),
                      // Only drawn: a swipe over it is the photos' (it
                      // stands in the middle of them).
                      if (heart case final heart?)
                        IgnorePointer(
                          child: LikeAnimatedIcon(controller: heart),
                        ),
                    ],
                  ),
                ),
              ),
              // The buttons: on the new feed's card always; on Trends only as
              // it grows (on the pin, the photo alone).
              if (footer >= 1)
                SizedBox(
                  height: footer,
                  child: Opacity(
                    opacity: photoOnly ? t.clamp(0.0, 1.0) : 1,
                    child: Row(
                      children: [
                        _button(
                          context,
                          'Like',
                          onLikeTap,
                          isLiked
                              ? Assets.icons.heartFilled
                              : Assets.icons.heartLined,
                          size: icon,
                          countSize: countSize,
                          color: isLiked ? AppColors.red : null,
                          count: likesCount,
                          // Who liked it, as the feed's count opens.
                          onCountTap: () =>
                              openLikers(context, postId: block.id),
                        ),
                        if (wishlist case final wishlist?)
                          _button(
                            context,
                            'Wishlist',
                            wishlist.onTap,
                            Assets.icons.wishlistLined,
                            iconWidget: wishlistIcon(
                              context,
                              on: wishlist.on,
                              size: icon,
                            ),
                            size: icon,
                            countSize: countSize,
                            count: wishlist.count,
                            onCountTap: wishlist.onCountTap,
                          ),
                        _button(
                          context,
                          'Comment',
                          onCommentsTap,
                          Assets.icons.commentLined,
                          size: icon,
                          countSize: countSize,
                          count: commentsCount,
                        ),
                        _button(
                          context,
                          'Share',
                          onShareTap,
                          Assets.icons.shareLined,
                          size: icon,
                          countSize: countSize,
                        ),
                        // None when saving is switched off (AppFeatures).
                        if (AppFeatures.isOnIn(
                          context,
                          AppFeature.savedPosts,
                        ))
                          _button(
                            context,
                            'Save',
                            onSaveTap,
                            isBookmarked
                                ? Assets.icons.savedFilled
                                : Assets.icons.savedLined,
                            size: icon,
                            countSize: countSize,
                          ),
                        if (onDeleteTap case final onDeleteTap?)
                          _button(
                            context,
                            'Delete',
                            onDeleteTap,
                            Assets.icons.trash,
                            size: icon,
                            countSize: countSize,
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A grown card's photos, a post of several: swiped one by one, the first
/// as the card had it (the grow unchanged), dots over the bottom for which.
/// Made as the card grows, gone as it shrinks: it is the first again next
/// time.
class _Photos extends StatefulWidget {
  const _Photos({
    required this.block,
    required this.smallDecodeWidth,
    required this.dots,
  });

  final PostBlock block;

  /// How wide the card's small photo is decoded (the first's preview).
  final int smallDecodeWidth;

  /// How far in the dots are (with the card's growing).
  final double dots;

  @override
  State<_Photos> createState() => _PhotosState();
}

class _PhotosState extends State<_Photos> {
  final _page = ValueNotifier<int>(0);

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  Widget _photo(int index) {
    final block = widget.block;
    if (index == 0) {
      // The full photo, over the small one while it comes.
      return BlurHashImageThumbnail(
        id: block.id,
        decodeWidth: 1080,
        url: block.firstMediaUrl ?? '',
        previewUrl: block.firstMediaThumbUrl,
        previewAlsoAt: widget.smallDecodeWidth,
        blurHash: block.firstMedia?.blurHash,
      );
    }
    final media = block.media[index];
    // A video among them: its first frame (no player here).
    final url = media is VideoMedia ? media.firstFrameUrl : media.url;
    final thumb = media is ImageMedia ? media.thumbUrl : null;
    return BlurHashImageThumbnail(
      id: media.id,
      decodeWidth: 1080,
      url: url,
      previewUrl: thumb == null || thumb.isEmpty ? null : thumb,
      blurHash: media.blurHash,
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.block.media.length;
    return Stack(
      fit: StackFit.expand,
      children: [
        PageView.builder(
          key: const ValueKey('pinCardPhotos'),
          itemCount: count,
          onPageChanged: (page) => _page.value = page,
          itemBuilder: (context, index) => _photo(index),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: AppSpacing.sm,
          child: IgnorePointer(
            child: Opacity(
              opacity: widget.dots,
              child: Center(
                // Many: smaller, never wider than the card (still narrow as
                // it starts to grow).
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: ValueListenableBuilder<int>(
                    valueListenable: _page,
                    builder: (context, page, _) =>
                        _Dots(count: count, active: page),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A grown card's photos when it holds several posts (a wishlist spot's):
/// each post's photos in turn, swiped one by one as a post's own are
/// ([PostPinCard]'s), dots over the bottom for which; [onPost] is told
/// whose photo shows (the card's buttons are that post's). A video shows its
/// first frame (no player here); a post that starts with one shows only it,
/// as its own card would. The first as the card had it (the grow
/// unchanged). Made as the card grows, gone as it shrinks.
class PinCardPosts extends StatefulWidget {
  const PinCardPosts({
    required this.blocks,
    required this.onPost,
    this.dots = 1,
    super.key,
  });

  /// The posts, the first shown first. A post's photos come in with it.
  final List<PostBlock> blocks;

  /// Whose photo shows now, by its place in [blocks].
  final ValueChanged<int> onPost;

  /// How far in the dots are (with the card's growing).
  final double dots;

  /// How wide the small photo (Trends', on the pin) is decoded.
  static const int _smallDecodeWidth = 240;

  @override
  State<PinCardPosts> createState() => _PinCardPostsState();
}

class _PinCardPostsState extends State<PinCardPosts> {
  final _controller = PageController();

  /// Every photo, as (post, photo of it).
  late List<(int, int)> _pages = _pagesOf(widget.blocks);

  /// The one shown.
  final _shown = ValueNotifier<(int, int)>((0, 0));

  static List<(int, int)> _pagesOf(List<PostBlock> blocks) => [
    for (var i = 0; i < blocks.length; i++)
      for (
        var m = 0;
        m <
            (blocks[i].firstMedia is VideoMedia
                ? 1
                : math.max(1, blocks[i].media.length));
        m++
      )
        (i, m),
  ];

  @override
  void didUpdateWidget(covariant PinCardPosts oldWidget) {
    super.didUpdateWidget(oldWidget);
    _pages = _pagesOf(widget.blocks);
    // A post coming in (its photos) moves the ones after it: the one shown
    // stays shown (moved to after this frame, not while it is built).
    var at = _pages.indexOf(_shown.value);
    if (at < 0) at = _pages.indexWhere((page) => page.$1 == _shown.value.$1);
    if (at < 0) at = 0;
    final page = at;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.hasClients) return;
      if (_controller.page?.round() != page) _controller.jumpToPage(page);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _shown.dispose();
    super.dispose();
  }

  void _onPage(int index) {
    if (index < 0 || index >= _pages.length) return;
    final page = _pages[index];
    final post = _shown.value.$1;
    _shown.value = page;
    if (page.$1 != post) widget.onPost(page.$1);
  }

  Widget _photo((int, int) page) {
    final (post, index) = page;
    final block = widget.blocks[post];
    if (index == 0) {
      // The full photo (a video's first frame), over the small one while
      // it comes.
      return BlurHashImageThumbnail(
        id: block.id,
        decodeWidth: 1080,
        url: block.firstMediaUrl ?? '',
        previewUrl: block.firstMediaThumbUrl,
        previewAlsoAt: PinCardPosts._smallDecodeWidth,
        blurHash: block.firstMedia?.blurHash,
      );
    }
    final media = block.media[index];
    final url = media is VideoMedia ? media.firstFrameUrl : media.url;
    final thumb = media is ImageMedia ? media.thumbUrl : null;
    return BlurHashImageThumbnail(
      id: media.id,
      decodeWidth: 1080,
      url: url,
      previewUrl: thumb == null || thumb.isEmpty ? null : thumb,
      blurHash: media.blurHash,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        PageView.builder(
          key: const ValueKey('pinCardPosts'),
          controller: _controller,
          itemCount: _pages.length,
          onPageChanged: _onPage,
          itemBuilder: (context, index) => _photo(_pages[index]),
        ),
        Positioned(
          left: AppSpacing.sm,
          right: AppSpacing.sm,
          bottom: AppSpacing.sm,
          child: IgnorePointer(
            child: Opacity(
              opacity: widget.dots,
              child: Center(
                // Many: smaller, never wider than the card.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: ValueListenableBuilder<(int, int)>(
                    valueListenable: _shown,
                    builder: (context, shown, _) => _Dots(
                      count: _pages.length,
                      active: math.max(0, _pages.indexOf(shown)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Which of a post's photos is shown: a dot each, the shown one bigger and
/// white, on a faint shade so they read over any photo.
class _Dots extends StatelessWidget {
  const _Dots({required this.count, required this.active});

  final int count;
  final int active;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    key: const ValueKey('pinCardDots'),
    decoration: BoxDecoration(
      color: const Color(0x4D000000),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < count; i++)
            Container(
              key: i == active ? const ValueKey('pinCardDotActive') : null,
              margin: const EdgeInsets.symmetric(horizontal: 2.5),
              width: i == active ? 7 : 5.5,
              height: i == active ? 7 : 5.5,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i == active
                    ? AppColors.white
                    : AppColors.white.withValues(alpha: 0.5),
              ),
            ),
        ],
      ),
    ),
  );
}

/// Whose a grown card's post is: their avatar and name over the top of the
/// photo, on a shade so they read over any photo.
class _Author extends StatelessWidget {
  const _Author({required this.author, this.onTap});

  final PostAuthor author;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x99000000), Color(0x00000000)],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.md,
          AppSpacing.md,
          AppSpacing.xlg,
        ),
        child: Align(
          alignment: Alignment.centerLeft,
          child: GestureDetector(
            key: const ValueKey('pinCardAuthor'),
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                UserProfileAvatar(
                  userId: author.id,
                  avatarUrl: author.avatarUrl,
                  radius: 16,
                  isLarge: false,
                  enableBorder: false,
                ),
                const Gap.h(AppSpacing.sm),
                Flexible(
                  child: Text(
                    author.username,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.bodyLarge?.copyWith(
                      fontWeight: AppFontWeight.semiBold,
                      color: AppColors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Another of the author's posts on its pin (Trends): its small photo,
/// white-edged (more faintly than the post's own), with the grids' layers
/// mark when the post has several [photos]. A picture: a drag over it turns
/// the globe; its taps are told by a listener over the photos.
class OtherPinPhoto extends StatelessWidget {
  const OtherPinPhoto({required this.url, this.photos = 1, super.key});

  final String url;

  /// How many photos its post has.
  final int photos;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(10);
    return IgnorePointer(
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(
            color: AppColors.white.withValues(alpha: 0.7),
            width: 1.5,
          ),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: PostPinCard.footerColor,
            borderRadius: radius,
            boxShadow: const [
              BoxShadow(
                color: Color(0x66000000),
                blurRadius: 8,
                offset: Offset(0, 3),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: photos <= 1
                ? BlurHashImageThumbnail(url: url, decodeWidth: 240)
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      BlurHashImageThumbnail(url: url, decodeWidth: 240),
                      const Positioned(
                        top: 3,
                        right: 3,
                        child: Icon(
                          Icons.layers,
                          key: ValueKey('pinPhotoSeveral'),
                          size: 13,
                          color: AppColors.white,
                          shadows: [Shadow(blurRadius: 2)],
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// The new feed's small card's arrow, pointing down at the pin, in the grey
/// of the card's buttons' row it hangs from.
class PinArrow extends StatelessWidget {
  const PinArrow({super.key});

  @override
  Widget build(BuildContext context) =>
      const CustomPaint(painter: _ArrowPainter(PostPinCard.footerColor));
}

class _ArrowPainter extends CustomPainter {
  const _ArrowPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width / 2, size.height)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_ArrowPainter oldDelegate) => oldDelegate.color != color;
}
