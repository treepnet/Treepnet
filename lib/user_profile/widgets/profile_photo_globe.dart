import 'dart:async';
import 'dart:math' as math;

import 'package:app_ui/app_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:posts_repository/posts_repository.dart';
import 'package:shared/shared.dart' hide NumDurationExtension;
import 'package:treepnet/app/app.dart';
import 'package:treepnet/comments/comments.dart';
import 'package:treepnet/feed/new_feed/pin_card_place.dart';
import 'package:treepnet/feed/new_feed/post_pin_card.dart';
import 'package:treepnet/feed/post/bloc/post_bloc.dart';
import 'package:treepnet/feed/post/widgets/post_wishlist.dart';
import 'package:treepnet/feed/post/widgets/share_post.dart';
import 'package:treepnet/map/globe_view.dart';
import 'package:user_repository/user_repository.dart';

/// The profile's travel globe with the posts' small photos on their pins, as
/// Trends' Maps tab shows them (FeedPostGlobe's other posts): each spot of a
/// post with a picture shows the newest one's, just over its pin, going
/// round with it (gone round the back; a region's merged while zoomed out).
///
/// A tap on a photo grows it into the middle of the part of the globe left
/// visible, with that post's buttons under it (like, share, comment, save);
/// another tap on it, a tap anywhere else or a scroll of the page shrinks it
/// back onto its pin. Nothing else changes meanwhile. The pins themselves
/// (their icons under the photos) still open the posts there.
///
/// The photos take no touches: a drag over one turns the globe; a listener
/// over them tells their taps (as on Trends).
class ProfilePhotoGlobe extends StatefulWidget {
  const ProfilePhotoGlobe({
    required this.userId,
    required this.controller,
    required this.visitedCounts,
    required this.points,
    required this.pins,
    required this.padding,
    required this.onTargetTap,
    this.viewerId,
    this.grownTop = 0,
    super.key,
  });

  /// Whose globe: the author of every post on it.
  final String userId;

  /// The globe's, kept (and disposed) by whoever passes it.
  final GlobeController controller;

  /// The regions coloured (see [GlobeView.visitedCounts]).
  final Map<String, int> visitedCounts;

  /// The globe's pins: the posts' (as [pins]) and then the stories'.
  final List<({double lat, double lng, String? name})> points;

  /// The posts' pins with their pictures, newest first
  /// (PostsRepository.postPinsOf).
  final List<TravelPin> pins;

  /// What covers the globe's area (see [GlobeView.padding]): the photos, the
  /// grown card and the buttons stay in what is left.
  final EdgeInsets padding;

  /// A tap on a pin, while no post is grown.
  final ValueSetter<TravelMapTarget> onTargetTap;

  /// The signed-in account (see [GlobeView.viewerId]).
  final String? viewerId;

  /// How far below the top of the visible part the grown card starts, at
  /// least: clear of what stands over the globe's top left corner (the
  /// travel count, as on Trends, where the cards keep below it).
  final double grownTop;

  /// The globe's corners (GlobeView's own), which the photos are cut to.
  static const double _radius = 16;

  @override
  State<ProfilePhotoGlobe> createState() => _ProfilePhotoGlobeState();
}

class _ProfilePhotoGlobeState extends State<ProfilePhotoGlobe>
    with TickerProviderStateMixin {
  // --- the photos -----------------------------------------------------------

  /// The posts with a picture, one per spot (the newest there), newest
  /// first.
  List<({TravelPin pin, String key})> _photos = const [];

  /// The pins the photos follow, asked of the globe on each of its frames.
  Set<String> _followed = const {};

  /// The small photos as last drawn (in the globe's box, the topmost last):
  /// a tap on one grows it. They take no touches themselves, so a drag over
  /// one turns the globe; a [Listener] over them tells the taps.
  List<(String, Rect)> _photoHits = const [];

  /// Each photo as last drawn, by its post: the same widget again while its
  /// picture is the same, so a frame of the globe only moves it.
  Map<String, ({String url, int count, Widget photo})> _photoWidgets =
      const {};

  /// The globe, made again only when this widget is (new data, the covered
  /// parts changed, the map's regions in): the card growing, shrinking or
  /// coming in leaves it as it is.
  Widget? _globe;

  /// The card shown big as last drawn, and what it was drawn with: the same
  /// widget again while none of that changed, so the globe turning behind
  /// it (its photos moving) neither builds nor draws it again.
  ({Object key, Widget card})? _cardDrawn;

  // --- the card grown -------------------------------------------------------

  /// The card, to tell a tap on it from one elsewhere.
  final _cardKey = GlobalKey();

  /// 0 small, over the pin; 1 grown.
  late final AnimationController _grow;
  late final CurvedAnimation _growCurve;

  /// What the photos follow: the card growing or shrinking, the globe
  /// moving.
  late Listenable _moves;

  /// The grown card's heart, popping on a like: one for each grow (see
  /// FeedPostGlobe's).
  AnimationController? _heart;

  /// Grown, or growing.
  bool _big = false;

  /// The post grown, growing or shrinking back onto its pin; null while
  /// none is.
  _ShownPost? _shown;

  /// The fingers on the photos, and the one that may be tapping.
  final _fingers = <int>{};
  int? _tapPointer;
  Offset? _tapDown;

  /// Whether that finger went down on the card shown big: the card's own tap
  /// (decided as it goes down; a shrinking card moves away under it).
  bool _tapDownOnCard = false;

  /// The page's scroll while the card is big, and where it stood then.
  ScrollPosition? _scroll;
  double _scrolledFrom = 0;

  /// Listening for taps anywhere on the screen (while the card is big).
  bool _listening = false;

  /// Where a finger went down while the card is big, to shrink it if that
  /// is a tap off the card (not a scroll), and whether it went down on it.
  Offset? _downAt;
  int? _downPointer;
  bool _downOnCard = false;

  @override
  void initState() {
    super.initState();
    _takePins();
    _grow = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
      reverseDuration: const Duration(milliseconds: 260),
    )..addStatusListener(_onGrowStatus);
    _growCurve = CurvedAnimation(
      parent: _grow,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInOutCubic,
    );
    _moves = Listenable.merge([_growCurve, widget.controller.frames]);
  }

  @override
  void didUpdateWidget(covariant ProfilePhotoGlobe oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Whatever came (new pins, the covered parts, the map's regions loaded:
    // the globe sees those only when given anew), the globe takes it.
    _globe = null;
    if (!identical(oldWidget.controller, widget.controller)) {
      _moves = Listenable.merge([_growCurve, widget.controller.frames]);
    }
    if (oldWidget.userId != widget.userId) _shrinkAtOnce();
    if (!identical(oldWidget.pins, widget.pins)) {
      _takePins();
      // The post grown is gone from its spot (deleted, moved, its picture
      // gone): it goes back (onto its pin, if that is still there). Among
      // all the pins: a newer post on the same spot takes the spot's photo,
      // not the one grown.
      final shown = _shown;
      if (_big &&
          shown != null &&
          !widget.pins.any(
            (pin) =>
                pin.postId == shown.pin.postId &&
                pin.thumb != null &&
                GlobeController.pinKeyOf((lat: pin.lat, lng: pin.lng)) ==
                    shown.key,
          )) {
        _big = false;
        _listenWhileBig(false);
        unawaited(_grow.reverse());
      }
    }
  }

  @override
  void dispose() {
    _listenWhileBig(false);
    // A finger still down when this goes (no cancel came: the page changed
    // under it, not a route) taps nothing when it lifts.
    _tapPointer = null;
    _photoHits = const [];
    _closeShown();
    _growCurve.dispose();
    _grow.dispose();
    _heart?.dispose();
    super.dispose();
  }

  /// Takes the pins in: one photo per spot, the newest there with a picture
  /// (as Trends' other posts).
  void _takePins() {
    final spots = <String>{};
    _photos = [
      for (final pin in widget.pins)
        if (pin.postId != null && pin.thumb != null)
          if (GlobeController.pinKeyOf((lat: pin.lat, lng: pin.lng))
              case final key when spots.add(key))
            (pin: pin, key: key),
    ];
    _followed = {for (final photo in _photos) photo.key, ?_shown?.key};
    // None to tap (no layer to draw them, and work their places out, any
    // more).
    if (_photos.isEmpty) _photoHits = const [];
  }

  /// A tap on a pin (or, merged, on its region's): the posts there — not
  /// while a post is grown (the tap shrinks it).
  void _onTargetTap(TravelMapTarget target) {
    if (_big) return;
    widget.onTargetTap(target);
  }

  /// A tap the globe heard that was the photos' or the card's: one on a
  /// photo (it grows), or any while one is grown (it shrinks).
  bool _claimTap(Offset at) => _big || _photoAt(at) != null;

  // --- taps on the photos ---------------------------------------------------

  /// The topmost photo at [at] (in the globe's box), by its post's id.
  String? _photoAt(Offset at) {
    for (final (id, rect) in _photoHits.reversed) {
      if (rect.contains(at)) return id;
    }
    return null;
  }

  void _onPhotosDown(PointerDownEvent event) {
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

  void _onPhotosMove(PointerMoveEvent event) {
    final down = _tapDown;
    // A drag turns the globe.
    if (event.pointer == _tapPointer &&
        down != null &&
        (event.localPosition - down).distance > kTouchSlop) {
      _tapPointer = null;
    }
  }

  void _onPhotosUp(PointerUpEvent event) {
    // A finger lifted after this went (see [dispose]): what it was on is
    // gone.
    if (!mounted) return;
    _fingers.remove(event.pointer);
    if (event.pointer != _tapPointer) return;
    _tapPointer = null;
    final down = _tapDown;
    // While one is grown, a tap off it shrinks it ([_onPointer]); one on it
    // is its own — also while it shrinks (its photo grows it again).
    if (down == null || _big || _tapDownOnCard) return;
    final id = _photoAt(down);
    if (id == null) return;
    for (final photo in _photos) {
      if (photo.pin.postId == id) return _open(photo);
    }
  }

  void _onPhotosCancel(PointerCancelEvent event) {
    _fingers.remove(event.pointer);
    if (event.pointer == _tapPointer) _tapPointer = null;
  }

  /// Whether [onScreen] is on the card shown big (grown, growing or
  /// shrinking).
  bool _isOnCard(Offset onScreen) {
    final box = _cardKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || !box.attached) return false;
    return (box.localToGlobal(Offset.zero) & box.size).contains(onScreen);
  }

  // --- growing and shrinking ------------------------------------------------

  void _onGrowStatus(AnimationStatus status) {
    // Shrunk back onto its pin: no post shown big any more.
    if (status != AnimationStatus.dismissed || !mounted || _big) return;
    if (_shown == null) return;
    setState(_closeShown);
  }

  /// Grows [shown] from its pin.
  void _expand(_ShownPost shown) {
    if (_big) return;
    // Another one still shrinking goes back onto its pin at once; this one
    // grows from its own.
    if (_shown != null && !identical(_shown, shown)) _grow.value = 0;
    setState(() {
      _big = true;
      if (!identical(_shown, shown)) _closeShown();
      _shown = shown;
      // A new heart for this grow; the last one goes once its icon has.
      final last = _heart;
      _heart = AnimationController(vsync: this);
      if (last != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => last.dispose());
      }
    });
    _listenWhileBig(true);
    unawaited(_grow.forward());
  }

  /// Grows a post from its photo on its pin: at once with the photo the pin
  /// has, the post itself (its full photo, its counts, its like and save) as
  /// it comes in.
  void _open(({TravelPin pin, String key}) photo) {
    final pin = photo.pin;
    final id = pin.postId;
    if (_big || id == null) return;
    final bloc =
        PostBloc(
          postId: id,
          postsRepository: context.read<PostsRepository>(),
          userRepository: context.read<UserRepository>(),
        )..add(
          PostStatsSubscriptionRequested(
            ownerId: widget.userId,
            currentUserId: context.read<AppBloc>().state.user.id,
          ),
        );
    final shown = _ShownPost(
      pin: pin,
      key: photo.key,
      bloc: bloc,
      // Only its id and photo show until the post is in.
      block: PostLargeBlock(
        id: id,
        author: PostAuthor(id: widget.userId, avatarUrl: '', username: ''),
        createdAt: DateTime.fromMillisecondsSinceEpoch(0),
        media: [ImageMedia(id: id, url: pin.thumb ?? '', thumbUrl: pin.thumb)],
        caption: '',
      ),
    );
    _expand(shown);
    unawaited(
      context.read<PostsRepository>().getPostBy(id: id).then((post) {
        if (!mounted || !identical(_shown, shown) || post == null) return;
        setState(() {
          shown
            ..block = post.toPostLargeBlock
            ..loaded = true;
        });
      }, onError: (Object _) {}),
    );
  }

  void _closeShown() {
    unawaited(_shown?.bloc.close());
    _shown = null;
    _cardDrawn = null;
  }

  void _shrink() {
    if (!_big) return;
    setState(() => _big = false);
    _listenWhileBig(false);
    unawaited(_grow.reverse());
  }

  /// Back onto its pin with no animation (another person's globe here).
  void _shrinkAtOnce() {
    _big = false;
    _listenWhileBig(false);
    // Before the value: gone already when the animation says it is back.
    _closeShown();
    _grow.value = 0;
  }

  /// While the card is big: a tap off it, or a scroll of the page, shrinks
  /// it.
  void _listenWhileBig(bool on) {
    _listenForTapsOff(on);
    _listenForScroll(on);
  }

  /// A scroll of the page (the header dragged, the Profile tab tapped again)
  /// shrinks the card back.
  void _listenForScroll(bool on) {
    _scroll?.removeListener(_onScroll);
    _scroll = null;
    if (!on) return;
    final position = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    if (position == null) return;
    _scroll = position..addListener(_onScroll);
    _scrolledFrom = position.pixels;
  }

  void _onScroll() {
    final position = _scroll;
    if (position == null) return;
    if ((position.pixels - _scrolledFrom).abs() > 1) _shrink();
  }

  /// Every tap on the screen, heard without taking it from anything (the
  /// page still scrolls, buttons still work): one off the card shrinks it.
  void _listenForTapsOff(bool on) {
    if (on == _listening) return;
    _listening = on;
    final router = GestureBinding.instance.pointerRouter;
    if (on) {
      router.addGlobalRoute(_onPointer);
    } else {
      router.removeGlobalRoute(_onPointer);
      _downAt = null;
    }
  }

  void _onPointer(PointerEvent event) {
    if (event is PointerDownEvent) {
      _downAt = event.position;
      _downPointer = event.pointer;
      _downOnCard = _isOnCard(event.position);
      return;
    }
    if (event.pointer != _downPointer) return;
    if (event is PointerCancelEvent) {
      _downAt = null;
      return;
    }
    if (event is! PointerUpEvent) return;
    final down = _downAt;
    _downAt = null;
    // A drag (a scroll) leaves it big.
    if (down == null || (event.position - down).distance > kTouchSlop) return;
    // The card's own taps are its own (another one on its photo shrinks it).
    if (_downOnCard) return;
    _shrink();
  }

  void _openShare(PostBlock block) => unawaited(
    context.showScrollableModal(
      pageBuilder: (scrollController, draggableScrollController) => SharePost(
        block: block,
        scrollController: scrollController,
        draggableScrollController: draggableScrollController,
      ),
    ),
  );

  void _openComments(PostBlock block) => unawaited(
    context.showScrollableModal(
      showFullSized: true,
      pageBuilder: (scrollController, draggableScrollController) =>
          CommentsPage(
            post: block,
            scrollController: scrollController,
            draggableScrollController: draggableScrollController,
          ),
    ),
  );

  // --- build ----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    // A page over this one, or another tab shown (their tickers off): a
    // grown reel waits, at its start.
    final videoPaused = !TickerMode.valuesOf(context).enabled;
    // What can drag the page (touch, not a mouse): what a drag on the grown
    // card is taken from.
    final dragDevices = ScrollConfiguration.of(context).dragDevices;
    final globe = _globe ??= GlobeView(
      controller: widget.controller,
      visitedCounts: widget.visitedCounts,
      points: widget.points,
      viewerId: widget.viewerId,
      faceTravels: true,
      padding: widget.padding,
      onTargetTap: _onTargetTap,
      claimTap: _claimTap,
      // Drawn below, over the photos (a photo turned into their corner never
      // covers them).
      showButtons: false,
    );
    return Stack(
      children: [
        // Keyed with the layers that come and go: the globe keeps its state
        // (where it looks) when they do.
        Positioned.fill(key: const ValueKey('globe'), child: globe),
        // The photos on their pins, wherever the globe takes them. Placed
        // in the layout, right after the globe's own: on the pins in the
        // same frame as the header resizes the globe. None: nothing follows
        // the globe's frames.
        if (_photos.isNotEmpty || _shown != null)
          Positioned.fill(
            key: const ValueKey('globePhotos'),
            child: RepaintBoundary(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(ProfilePhotoGlobe._radius),
                child: LayoutBuilder(
                  builder: (context, constraints) => AnimatedBuilder(
                    animation: _moves,
                    builder: (context, _) => _onPins(
                      constraints.biggest,
                      videoPaused: videoPaused,
                      dragDevices: dragDevices,
                    ),
                  ),
                ),
              ),
            ),
          ),
        // Taps on the photos (see [_photoHits]): heard, not taken, so the
        // globe still turns under a drag.
        Positioned.fill(
          key: const ValueKey('globePhotoTaps'),
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: _onPhotosDown,
            onPointerMove: _onPhotosMove,
            onPointerUp: _onPhotosUp,
            onPointerCancel: _onPhotosCancel,
          ),
        ),
        // +, − and back to the travels, where the globe draws its own (above
        // what covers its bottom); gone while a post is grown.
        Positioned(
          key: const ValueKey('globeButtons'),
          right: GlobeButtons.inset,
          bottom: GlobeButtons.inset + widget.padding.bottom,
          child: AnimatedBuilder(
            animation: _growCurve,
            builder: (context, child) {
              final t = _growCurve.value.clamp(0.0, 1.0);
              return IgnorePointer(
                ignoring: t > 0,
                child: Opacity(opacity: 1 - t, child: child),
              );
            },
            child: GlobeButtons(controller: widget.controller),
          ),
        ),
      ],
    );
  }

  /// The photos on their pins in the [box] the globe fills: one per pin as
  /// drawn (a region's merged while zoomed out), the newest first; none over
  /// much of another, none out of the visible part or round the back. And
  /// the post grown, growing or shrinking back onto its pin.
  Widget _onPins(
    Size box, {
    required bool videoPaused,
    required Set<PointerDeviceKind> dragDevices,
  }) {
    final globe = widget.controller;
    if (!globe.isLaidOut) {
      _photoHits = const [];
      return const SizedBox.shrink();
    }
    final t = _growCurve.value;
    final drawn = globe.pinsAt(_followed);
    final visible = _visibleRect(box, widget.padding);
    final size = Size.square(PinCardPlace.photoSide(box));

    // The post shown big: where it grows from (none round the back).
    final shown = _shown;
    final shownAt = shown == null ? null : drawn[shown.key];
    final shownSmall = shownAt == null
        ? null
        : PinCardPlace.over(shownAt, size).card;

    final placed = <(String, Rect, String, int)>[];
    final taken = <Rect>[];
    // A region's merged pins are all drawn at one spot: the first there
    // decides for them all.
    final tried = <Offset>{};
    for (final photo in _photos) {
      if (placed.length >= _maxPhotos) break;
      final id = photo.pin.postId!;
      // Grown from its pin: drawn big below, not small here.
      if (id == shown?.pin.postId) continue;
      final at = drawn[photo.key];
      if (at == null || !tried.add(at)) continue;
      final rect = PinCardPlace.over(at, size).card;
      // Under the bars, or off the box: it would take a shown one's place
      // among the few drawn.
      if (!rect.overlaps(visible)) continue;
      if (taken.any((other) => _covers(other, rect))) continue;
      taken.add(rect);
      placed.add((id, rect, photo.pin.thumb!, photo.pin.photos));
    }
    _photoHits = [for (final (id, rect, _, _) in placed) (id, rect)];

    // Grown: across the visible part, in its middle (as high as fits) —
    // below what stands over its top ([ProfilePhotoGlobe.grownTop]).
    final room = Rect.fromLTRB(
      visible.left,
      math.min(
        visible.top + math.max(0, widget.grownTop - _grownMargin),
        visible.bottom,
      ),
      visible.right,
      visible.bottom,
    );
    final width = math.max(
      size.width,
      math.min(
        room.width - 2 * _grownMargin,
        room.height - 2 * _grownMargin - PostPinCard.bigFooterHeight,
      ),
    );
    final height = width + PostPinCard.bigFooterHeight;
    var top = room.center.dy - height / 2;
    // Its buttons kept in the visible part first: below what is over its
    // top only as far as it still fits.
    final lowest = visible.bottom - _grownMargin - height;
    if (top > lowest) top = math.max(lowest, visible.top + _grownMargin);
    // Taller than the visible part either way: in its middle.
    if (height > visible.height - 2 * _grownMargin) {
      top = visible.center.dy - height / 2;
    }
    final grown = Rect.fromLTWH(
      visible.center.dx - width / 2,
      top,
      width,
      height,
    );

    final photos = <String, ({String url, int count, Widget photo})>{};
    final children = <Widget>[];
    for (final (id, rect, url, count) in placed) {
      final last = _photoWidgets[id];
      final photo = last != null && last.url == url && last.count == count
          ? last
          // On a layer of its own: a frame of the globe moves it without
          // drawing it again, and its picture coming in (its spinner) draws
          // it alone, not every photo.
          : (
              url: url,
              count: count,
              photo: RepaintBoundary(
                child: OtherPinPhoto(url: url, photos: count),
              ),
            );
      photos[id] = photo;
      children.add(
        Positioned.fromRect(
          key: ValueKey('photo:$id'),
          rect: rect,
          child: photo.photo,
        ),
      );
    }
    _photoWidgets = photos;

    if (shown != null && (shownSmall != null || t > 0)) {
      final big = _big;
      final heart = big ? _heart : null;
      // A video plays once grown, as on the long-press card.
      final playVideo = big && _grow.isCompleted;
      final key = (
        shown,
        shown.block,
        shown.loaded,
        t,
        big,
        heart,
        playVideo,
        videoPaused,
        dragDevices,
      );
      final last = _cardDrawn;
      final card = last != null && last.key == key
          ? last.card
          : GestureDetector(
              // A drag on it, grown, shrinks it — and is not the page's: it
              // would scroll the header, or the Posts tab kept behind.
              // Not a mouse's: a click moved a pixel would be a drag, not
              // a tap on a button (and a mouse never drags the page).
              supportedDevices: dragDevices,
              onVerticalDragStart: big ? (_) => _shrink() : null,
              child: RepaintBoundary(
                child: _ShownCard(
                  key: _cardKey,
                  shown: shown,
                  grown: t,
                  big: big,
                  heart: heart,
                  playVideo: playVideo,
                  videoPaused: videoPaused,
                  onPhotoTap: () => _big ? _shrink() : _expand(shown),
                  onShareTap: _openShare,
                  onCommentsTap: _openComments,
                ),
              ),
            );
      _cardDrawn = (key: key, card: card);
      children.add(_growing(from: shownSmall, to: grown, t: t, child: card));
    } else {
      _cardDrawn = null;
    }
    return Stack(children: children);
  }

  /// The part of a [box] globe left visible by [padding] (GlobeView's own
  /// rule: the whole box when nothing would be left).
  static Rect _visibleRect(Size box, EdgeInsets padding) {
    final rect = padding.deflateRect(Offset.zero & box);
    return rect.width <= 0 || rect.height <= 0 ? Offset.zero & box : rect;
  }

  /// A card [t] of the way from its pin ([from]) to [to]. Grown with its pin
  /// round the back (no [from]), it fades as it shrinks.
  static Widget _growing({
    required Rect? from,
    required Rect to,
    required double t,
    required Widget child,
  }) => Positioned.fromRect(
    rect: from == null ? to : Rect.lerp(from, to, t)!,
    child: Opacity(opacity: from == null ? t.clamp(0.0, 1.0) : 1, child: child),
  );

  /// Whether [a] would hide much of [b] (over a third of it).
  static bool _covers(Rect a, Rect b) {
    final overlap = a.intersect(b);
    if (overlap.width <= 0 || overlap.height <= 0) return false;
    return overlap.width * overlap.height > b.width * b.height / 3;
  }

  /// At most this many photos at once (a city zoomed into can have dozens of
  /// posts), as on Trends.
  static const _maxPhotos = 40;

  /// The grown card's margin to the visible part's edges.
  static const double _grownMargin = AppSpacing.md;
}

/// A post grown from its photo on its pin.
class _ShownPost {
  _ShownPost({
    required this.pin,
    required this.key,
    required this.bloc,
    required this.block,
  });

  final TravelPin pin;

  /// The key the globe knows its pin by.
  final String key;

  /// Its likes, save and counts.
  final PostBloc bloc;

  /// The post: a stand-in made from the pin (its photo) until it is in.
  PostBlock block;
  bool loaded = false;
}

/// [_ShownPost] grown: Trends' card, with the post's own like, save and
/// counts; its buttons once the post is in (a like before its counts are in
/// would undo one already there).
class _ShownCard extends StatelessWidget {
  const _ShownCard({
    required this.shown,
    required this.grown,
    required this.big,
    required this.playVideo,
    this.videoPaused = false,
    this.heart,
    this.onPhotoTap,
    this.onShareTap,
    this.onCommentsTap,
    super.key,
  });

  final _ShownPost shown;
  final double grown;
  final bool big;
  final bool playVideo;
  final bool videoPaused;
  final AnimationController? heart;
  final VoidCallback? onPhotoTap;
  final ValueSetter<PostBlock>? onShareTap;
  final ValueSetter<PostBlock>? onCommentsTap;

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
        heart: heart,
        playVideo: playVideo && loaded,
        videoPaused: videoPaused,
        onPhotoTap: onPhotoTap,
        onLikeTap: loaded
            ? () {
                // The heart pops for a like, not for taking one back.
                final heart = this.heart;
                if (!state.isLiked && heart?.duration != null) {
                  unawaited(heart!.forward(from: 0));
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
        onShareTap: loaded ? () => onShareTap?.call(shown.block) : null,
        onCommentsTap: loaded ? () => onCommentsTap?.call(shown.block) : null,
      ),
    );
  }
}
