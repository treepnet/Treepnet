import 'dart:async';
import 'dart:math' as math;

import 'package:app_ui/app_ui.dart';
import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:posts_repository/posts_repository.dart';
import 'package:shared/shared.dart' hide NumDurationExtension;
import 'package:treepnet/app/app.dart';
import 'package:treepnet/comments/comments.dart';
import 'package:treepnet/feed/new_feed/pin_card_delete.dart';
import 'package:treepnet/feed/new_feed/pin_card_place.dart';
import 'package:treepnet/feed/new_feed/post_pin_card.dart';
import 'package:treepnet/feed/post/post.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:treepnet/map/globe_view.dart';
import 'package:treepnet/map/view/location_posts_page.dart';
import 'package:treepnet/navigation/tab_reselect.dart';
import 'package:treepnet/navigation/view/bottom_nav_bar.dart';
import 'package:treepnet/navigation/view/nav_bar_inset.dart';
import 'package:treepnet/navigation/view/top_bar_buttons.dart';
import 'package:user_repository/user_repository.dart';

/// Trends as one globe: every post the user may see that has a spot, each
/// as its small photo on its pin, and the regions coloured by how many posts
/// are there. Where photos crowd (a city, or a region's pins merged while
/// zoomed out), the most popular one shows. A tap on a photo grows its post
/// in the middle — whose it is, its likes, comments, share and save; a tap
/// off it, or on its photo, puts it back.
class TrendsGlobeView extends StatefulWidget {
  const TrendsGlobeView({super.key});

  /// The tab Trends is in the bottom bar (see [TabReselect]).
  static const tab = 1;

  @override
  State<TrendsGlobeView> createState() => _TrendsGlobeViewState();
}

class _TrendsGlobeViewState extends State<TrendsGlobeView>
    with TickerProviderStateMixin {
  TrendsGlobe _globeData = TrendsGlobe.empty;

  /// The user's own posts deleted from here (see [_delete]).
  final _deleted = <String>{};

  /// Asked of the server at least once (answered or failed).
  bool _loaded = false;

  /// The latest fetch: an older one's answer is dropped.
  int _fetches = 0;

  /// The next fetch, after a failed one.
  Timer? _retry;
  int _failures = 0;

  /// One post per spot, the most popular there, with the key the globe
  /// knows its pin by; the most popular first. Posts without a photo have
  /// their pin, but nothing over it.
  List<({TrendsPin pin, String key})> _spots = const [];
  Set<String> _keys = const {};

  final _globe = GlobeController();

  /// 0 on its pin; 1 grown.
  late final AnimationController _grow = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
  )..addStatusListener(_onGrowStatus);
  late final _growCurve = CurvedAnimation(
    parent: _grow,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );

  /// Grown, or growing.
  bool _big = false;

  /// The post grown, growing or shrinking back; null while none is.
  _Shown? _shown;

  /// The grown card, to tell a tap on it from one elsewhere.
  final _cardKey = GlobalKey();

  /// The small photos as last drawn (in the globe's box, the topmost last):
  /// a tap on one grows it. They take no touches themselves, so a drag over
  /// one turns the globe; a [Listener] over them tells the taps.
  List<(TrendsPin, Rect)> _photoHits = const [];

  final _fingers = <int>{};
  int? _tapPointer;
  Offset? _tapDown;
  bool _tapDownOnCard = false;

  StreamSubscription<int>? _reselect;

  /// The spinner over the globe while the Trends tab's tap asks again (the
  /// globe takes every drag, so it is never pulled).
  final _refresh = GlobalKey<RefreshIndicatorState>();

  @override
  void initState() {
    super.initState();
    unawaited(_fetch());
    // The Trends tab tapped again: back to the whole globe, and the posts
    // asked for anew, the spinner up until they are in.
    _reselect = TabReselect.taps
        .where((tab) => tab == TrendsGlobeView.tab)
        .listen((_) {
          if (_big) _shrink();
          _globe.reset();
          unawaited(_refresh.currentState?.show() ?? _fetch());
        });
  }

  @override
  void dispose() {
    _reselect?.cancel();
    _retry?.cancel();
    _closeShown();
    _growCurve.dispose();
    _grow.dispose();
    _globe.dispose();
    super.dispose();
  }

  Future<void> _fetch() async {
    _retry?.cancel();
    final fetch = ++_fetches;
    try {
      final data = await context.read<PostsRepository>().trendsGlobe();
      if (!mounted || fetch != _fetches) return;
      _failures = 0;
      setState(() => _take(data));
    } catch (_) {
      if (!mounted || fetch != _fetches) return;
      if (!_loaded) setState(() => _loaded = true);
      // Offline, or the server busy: again a little later (what is shown
      // stays).
      final wait = _waits[math.min(_failures++, _waits.length - 1)];
      _retry = Timer(wait, () => unawaited(_fetch()));
    }
  }

  static const _waits = [
    Duration(seconds: 5),
    Duration(seconds: 15),
    Duration(minutes: 1),
  ];

  void _take(TrendsGlobe fetched) {
    _loaded = true;
    // Less the user's own posts deleted from here, before the server knows.
    final data = _deleted.isEmpty
        ? fetched
        : TrendsGlobe(
            regions: fetched.regions,
            pins: [
              for (final pin in fetched.pins)
                if (!_deleted.contains(pin.postId)) pin,
            ],
          );
    _globeData = data;
    final keys = <String>{};
    _spots = [
      for (final pin in data.pins)
        if (pin.thumb != null)
          if (GlobeController.pinKeyOf((lat: pin.lat, lng: pin.lng))
              case final key when keys.add(key))
            (pin: pin, key: key),
    ];
    _keys = keys;
  }

  // --- taps on the small photos --------------------------------------------

  /// A tap the globe heard that was the photos' or the card's: one on a
  /// photo (it grows), or any while one is grown (it shrinks).
  bool _claimTap(Offset at) => _big || _photoAt(at) != null;

  /// The topmost photo at [at] (in the globe's box).
  TrendsPin? _photoAt(Offset at) {
    for (final (pin, rect) in _photoHits.reversed) {
      if (rect.contains(at)) return pin;
    }
    return null;
  }

  void _onDown(PointerDownEvent event) {
    _fingers.add(event.pointer);
    if (_fingers.length > 1) {
      // A second finger: a pinch, not a tap.
      _tapPointer = null;
      return;
    }
    _tapPointer = event.pointer;
    _tapDown = event.localPosition;
    _tapDownOnCard = _isOnCard(event.position);
  }

  void _onMove(PointerMoveEvent event) {
    final down = _tapDown;
    // A drag turns the globe.
    if (event.pointer == _tapPointer &&
        down != null &&
        (event.localPosition - down).distance > kTouchSlop) {
      _tapPointer = null;
    }
  }

  void _onUp(PointerUpEvent event) {
    if (!mounted) return;
    _fingers.remove(event.pointer);
    if (event.pointer != _tapPointer) return;
    _tapPointer = null;
    final down = _tapDown;
    // One on the card is the card's own (its photo, its buttons).
    if (down == null || _tapDownOnCard) return;
    // Off the card while one is grown: it goes back.
    if (_big) return _shrink();
    final pin = _photoAt(down);
    if (pin != null) _open(pin);
  }

  void _onCancel(PointerCancelEvent event) {
    _fingers.remove(event.pointer);
    if (event.pointer == _tapPointer) _tapPointer = null;
  }

  bool _isOnCard(Offset onScreen) {
    final box = _cardKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || !box.attached) return false;
    return (box.localToGlobal(Offset.zero) & box.size).contains(onScreen);
  }

  // --- growing and shrinking ------------------------------------------------

  /// Grows [pin]'s post from its photo: at once with the photo the pin has,
  /// the post itself (its full photo, whose it is, its counts, its like and
  /// save) as it comes in.
  void _open(TrendsPin pin) {
    if (_big) return;
    final shown = _Shown(
      pin: pin,
      key: GlobeController.pinKeyOf((lat: pin.lat, lng: pin.lng)),
      bloc:
          PostBloc(
            postId: pin.postId,
            postsRepository: context.read<PostsRepository>(),
            userRepository: context.read<UserRepository>(),
          )..add(
            PostStatsSubscriptionRequested(
              ownerId: pin.userId,
              currentUserId: context.read<AppBloc>().state.user.id,
            ),
          ),
      // One for each grow: the heart's animation leaves a listener on it
      // that is never taken off.
      heart: AnimationController(vsync: this),
      block: PostLargeBlock(
        id: pin.postId,
        author: PostAuthor(id: pin.userId, avatarUrl: '', username: ''),
        createdAt: DateTime.now(),
        media: [
          ImageMedia(id: pin.postId, url: pin.thumb ?? '', thumbUrl: pin.thumb),
        ],
        caption: '',
      ),
    );
    _closeShown();
    setState(() {
      _shown = shown;
      _big = true;
    });
    unawaited(_grow.forward());
    unawaited(
      context.read<PostsRepository>().getPostBy(id: pin.postId).then((post) {
        if (!mounted || !identical(_shown, shown) || post == null) return;
        setState(() {
          shown
            ..block = post.toPostLargeBlock
            ..loaded = true;
        });
      }, onError: (Object _) {}),
    );
  }

  void _shrink() {
    if (!_big) return;
    setState(() => _big = false);
    unawaited(_grow.reverse());
  }

  void _onGrowStatus(AnimationStatus status) {
    // Back on its pin: no post shown big any more.
    if (status != AnimationStatus.dismissed || !mounted || _big) return;
    if (_shown == null) return;
    setState(_closeShown);
  }

  void _closeShown() {
    final shown = _shown;
    if (shown == null) return;
    _shown = null;
    unawaited(shown.bloc.close());
    // Its card may still be on screen this frame.
    WidgetsBinding.instance.addPostFrameCallback((_) => shown.heart.dispose());
  }

  /// A tap on a pin, as on Home's globe and the profile's: the posts there
  /// of whose it is (where several people's share the spot, the most
  /// popular post's).
  void _openPlace(TravelMapTarget target) {
    if (_big) return;
    final point = target.point;
    if (point == null) return;
    final key = GlobeController.pinKeyOf((lat: point.lat, lng: point.lng));
    final pin = _globeData.pins
        .where((p) => GlobeController.pinKeyOf((lat: p.lat, lng: p.lng)) == key)
        .firstOrNull;
    if (pin == null) return;
    final lang = Localizations.localeOf(context).languageCode;
    LocationPostsPage.push(
      context,
      userId: pin.userId,
      regionIso: target.region.iso,
      regionName: target.region.localizedDisplayName(lang),
      // The author's own name for the spot; their words, as on the profile.
      placeName: point.name,
      countryName: target.region.localizedCountryName(lang),
      scope: LocationPostsScope.point,
      lat: point.lat,
      lng: point.lng,
    );
  }

  void _openAuthor(PostBlock block) {
    final id = block.author.id;
    if (id.isEmpty) return;
    context.pushNamed(
      AppRoutes.userProfile.name,
      pathParameters: {'user_id': id},
    );
  }

  void _openComments(PostBlock block) => context.showScrollableModal(
    showFullSized: true,
    pageBuilder: (scrollController, draggableScrollController) => CommentsPage(
      post: block,
      scrollController: scrollController,
      draggableScrollController: draggableScrollController,
    ),
  );

  /// The user's own post grown here deleted (asked first): its photo off
  /// the globe at once, the card fading back.
  void _delete(PostBlock block) => unawaited(
    deletePostAsked(
      context,
      block: block,
      onDeleted: () {
        if (!mounted) return;
        _deleted.add(block.id);
        setState(() => _take(_globeData));
        _shrink();
      },
    ),
  );

  void _openShare(PostBlock block) => context.showScrollableModal(
    pageBuilder: (scrollController, draggableScrollController) => SharePost(
      block: block,
      scrollController: scrollController,
      draggableScrollController: draggableScrollController,
    ),
  );

  // --- build ----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator.adaptive(
      key: _refresh,
      onRefresh: _fetch,
      // Shown from the tab only: no list in here to pull.
      notificationPredicate: (_) => false,
      child: _globeAndPhotos(context),
    );
  }

  Widget _globeAndPhotos(BuildContext context) {
    final below = NavBarInset.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        // What the bottom bar doesn't cover.
        final open = Rect.fromLTRB(
          0,
          0,
          size.width,
          math.max(0, size.height - below),
        );
        return Stack(
          children: [
            Positioned.fill(
              child: GlobeView(
                controller: _globe,
                visitedCounts: _globeData.regions,
                points: _globeData.points,
                viewerId: context.read<AppBloc>().state.user.id,
                claimTap: _claimTap,
                onTargetTap: _openPlace,
                // Its buttons are drawn over the photos (below).
                showButtons: false,
                borderRadius: 0,
                padding: EdgeInsets.only(bottom: below),
                // A whole page of it: stars round it, so it is not empty.
                starry: true,
              ),
            ),
            Positioned.fill(
              child: AnimatedBuilder(
                animation: Listenable.merge([_growCurve, _globe.frames]),
                builder: (context, _) => _onPins(open),
              ),
            ),
            // Taps on the small photos (see [_photoHits]): heard, not taken,
            // so the globe still turns under a drag.
            Positioned.fill(
              child: Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: _onDown,
                onPointerMove: _onMove,
                onPointerUp: _onUp,
                onPointerCancel: _onCancel,
              ),
            ),
            // +, − and back to the whole globe, over the photos; gone while
            // a post is grown.
            Positioned(
              right: GlobeButtons.inset,
              bottom: below + GlobeButtons.inset,
              child: AnimatedBuilder(
                animation: _growCurve,
                builder: (context, child) {
                  final t = _growCurve.value.clamp(0.0, 1.0);
                  return IgnorePointer(
                    ignoring: t > 0,
                    child: Opacity(opacity: 1 - t, child: child),
                  );
                },
                child: GlobeButtons(controller: _globe),
              ),
            ),
            // A new post, from here too: the white pill above the bar, as the
            // story tray's Share; gone, as the buttons, while a post is
            // grown.
            Positioned(
              left: 0,
              right: 0,
              bottom: below + AppSpacing.lg,
              child: Center(
                child: AnimatedBuilder(
                  animation: _growCurve,
                  builder: (context, child) {
                    final t = _growCurve.value.clamp(0.0, 1.0);
                    return IgnorePointer(
                      ignoring: t > 0,
                      child: Opacity(opacity: 1 - t, child: child),
                    );
                  },
                  child: WhitePillButton(
                    key: const ValueKey('trendsPostPill'),
                    label: context.l10n.postText,
                    onTap: () => BottomNavBar.openCreate(context),
                  ),
                ),
              ),
            ),
            if (!_loaded)
              const Positioned(
                top: AppSpacing.md,
                left: 0,
                right: 0,
                child: Center(
                  child: SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// The posts on their pins, in [open] (the globe's box less what the
  /// bottom bar covers): the most popular first, one where none is yet —
  /// none over much of another, none off the box or round the back — at
  /// most [_maxPhotos]; drawn the other way round, so the most popular is
  /// on top. And the post grown, growing or shrinking back.
  Widget _onPins(Rect open) {
    final t = _growCurve.value;
    final photo = Size.square(PinCardPlace.photoSide(open.size));
    final drawn = _globe.isLaidOut
        ? _globe.pinsAt(_keys)
        : const <String, Offset>{};
    final shown = _shown;
    final placed = <(TrendsPin, Rect)>[];
    for (final spot in _spots) {
      if (placed.length >= _maxPhotos) break;
      // Grown from its pin: drawn big below, not small here.
      if (spot.pin.postId == shown?.pin.postId) continue;
      final where = drawn[spot.key];
      if (where == null) continue;
      final rect = PinCardPlace.over(where, photo).card;
      if (!rect.overlaps(open)) continue;
      if (placed.any((p) => _covers(p.$2, rect))) continue;
      placed.add((spot.pin, rect));
    }
    _photoHits = placed.reversed.toList();

    final shownFrom = switch (shown == null ? null : drawn[shown.key]) {
      final where? => PinCardPlace.over(where, photo).card,
      null => null,
    };
    // Grown: across the open box, in its middle (as high as fits).
    final width = math.max(
      photo.width,
      math.min(
        open.width - 2 * _grownMargin,
        open.height - 2 * _grownMargin - PostPinCard.bigFooterHeight,
      ),
    );
    final grown = Rect.fromCenter(
      center: open.center,
      width: width,
      height: width + PostPinCard.bigFooterHeight,
    );

    return Stack(
      children: [
        for (final (pin, rect) in _photoHits)
          Positioned.fromRect(
            key: ValueKey('trends:${pin.postId}'),
            rect: rect,
            child: OtherPinPhoto(url: pin.thumb!, photos: pin.photos),
          ),
        if (shown != null && (shownFrom != null || t > 0))
          Positioned.fromRect(
            rect: shownFrom == null ? grown : Rect.lerp(shownFrom, grown, t)!,
            child: Opacity(
              // Grown with its pin round the back: it fades as it shrinks.
              opacity: shownFrom == null ? t.clamp(0.0, 1.0) : 1,
              child: _ShownCard(
                key: _cardKey,
                shown: shown,
                grown: t,
                big: _big,
                playVideo: _big && _grow.isCompleted,
                onPhotoTap: _shrink,
                onAuthorTap: () => _openAuthor(shown.block),
                onCommentsTap: () => _openComments(shown.block),
                onShareTap: () => _openShare(shown.block),
                onDeleteTap: () => _delete(shown.block),
              ),
            ),
          ),
      ],
    );
  }

  /// Whether [a] would hide much of [b] (over a third of it).
  static bool _covers(Rect a, Rect b) {
    final overlap = a.intersect(b);
    if (overlap.width <= 0 || overlap.height <= 0) return false;
    return overlap.width * overlap.height > b.width * b.height / 3;
  }

  /// At most this many photos at once (a city zoomed into can have dozens
  /// of posts).
  static const _maxPhotos = 40;

  /// The grown card's margin to the box's edges.
  static const double _grownMargin = AppSpacing.md;
}

/// The post grown from its pin.
class _Shown {
  _Shown({
    required this.pin,
    required this.key,
    required this.bloc,
    required this.heart,
    required this.block,
  });

  final TrendsPin pin;

  /// The key the globe knows its pin by.
  final String key;

  /// Its likes, save and counts.
  final PostBloc bloc;

  /// The heart popping on a like.
  final AnimationController heart;

  /// The post: a stand-in made from the pin (its photo) until it is in.
  PostBlock block;
  bool loaded = false;
}

/// [_Shown] as a card: its photo, whose it is, and its buttons once the post
/// is in (a like before its counts are in would undo one already there).
class _ShownCard extends StatelessWidget {
  const _ShownCard({
    required this.shown,
    required this.grown,
    required this.big,
    required this.playVideo,
    required this.onPhotoTap,
    required this.onAuthorTap,
    required this.onCommentsTap,
    required this.onShareTap,
    this.onDeleteTap,
    super.key,
  });

  final _Shown shown;
  final double grown;
  final bool big;
  final bool playVideo;
  final VoidCallback onPhotoTap;
  final VoidCallback onAuthorTap;
  final VoidCallback onCommentsTap;
  final VoidCallback onShareTap;

  /// The user's own post's Delete (shown once it is in and known to be
  /// theirs).
  final VoidCallback? onDeleteTap;

  @override
  Widget build(BuildContext context) {
    final loaded = shown.loaded;
    return BlocBuilder<PostBloc, PostState>(
      bloc: shown.bloc,
      builder: (context, state) => PostPinCard(
        block: shown.block,
        photoOnly: true,
        isLiked: state.isLiked,
        isBookmarked: state.isBookmarked,
        likesCount: state.likes,
        commentsCount: state.commentsCount,
        grown: grown,
        big: big,
        heart: big ? shown.heart : null,
        playVideo: playVideo && loaded,
        showAuthor: true,
        onAuthorTap: onAuthorTap,
        onPhotoTap: onPhotoTap,
        onLikeTap: loaded
            ? () {
                // The heart pops for a like, not for taking one back.
                final heart = shown.heart;
                if (!state.isLiked && heart.duration != null) {
                  unawaited(heart.forward(from: 0));
                }
                shown.bloc.add(const PostLikeRequested());
              }
            : null,
        onSaveTap: loaded
            ? () => shown.bloc.add(const PostBookmarkRequested())
            : null,
        wishlist: loaded
            ? wishlistButtonOf(
                context,
                block: shown.block,
                bloc: shown.bloc,
                state: state,
              )
            : null,
        onShareTap: loaded ? onShareTap : null,
        onCommentsTap: loaded ? onCommentsTap : null,
        onDeleteTap: loaded && state.isOwner && !shown.block.isWish
            ? onDeleteTap
            : null,
      ),
    );
  }
}
