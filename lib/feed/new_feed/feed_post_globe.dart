import 'dart:async';
import 'dart:math' as math;

import 'package:app_ui/app_ui.dart';
import 'package:flutter/foundation.dart' show ValueListenable, listEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:posts_repository/posts_repository.dart';
import 'package:shared/shared.dart' hide NumDurationExtension;
import 'package:treepnet/app/app.dart';
import 'package:treepnet/app/features/app_features.dart';
import 'package:treepnet/feed/new_feed/feed_globe_mode.dart';
import 'package:treepnet/feed/new_feed/feed_post_steps.dart';
import 'package:treepnet/feed/new_feed/pin_card_delete.dart';
import 'package:treepnet/feed/new_feed/pin_card_place.dart';
import 'package:treepnet/feed/new_feed/post_pin_card.dart';
import 'package:treepnet/feed/post/bloc/post_bloc.dart';
import 'package:treepnet/feed/post/widgets/post_wishlist.dart';
import 'package:treepnet/map/geo_regions.dart';
import 'package:treepnet/map/globe_view.dart';
import 'package:treepnet/map/view/location_posts_page.dart';
import 'package:treepnet/user_profile/widgets/user_profile_travel_map.dart'
    show TravelCountBadge;
import 'package:user_repository/user_repository.dart';

export 'package:treepnet/feed/new_feed/feed_globe_mode.dart';

/// A post's author's travel globe, 4:5, in place of the post's photos (the
/// new feed, Trends' Maps tab — see [FeedGlobeMode]): the whole globe as on
/// their profile, turned to the post's place, with how far they have
/// travelled in its top left corner (on Home, their locations too).
///
/// - The new feed ([FeedGlobeStyle.card]): the post's small card (as the
///   profile grid's long-press one) stands over its pin, its buttons
///   working, the globe turned to it (its country and city are under its
///   author's name). A wish (`PostBlock.isWish`) stands on its wishlist pin,
///   which never hides under the author's own. The author's other posts
///   stand round it as their small photos on their pins, as on Trends.
/// - On Home (either style, [FeedGlobeMode.home]), the author's wishlist as
///   their profile shows it: its pins, the borders of the regions it has
///   posts in (those not coloured), a photo per spot growing into that
///   spot's posts, whose each is on it.
/// - Trends ([FeedGlobeStyle.photos]): every post of the author as its
///   small photo on its pin.
///
/// A tap on a post's photo grows it, in its place, to the globe's width with
/// that post's buttons under it (like, share, comment, save); another tap on
/// it, a tap anywhere else, or a scroll of the list shrinks it back. Nothing
/// else changes meanwhile: no dimming. The globe turns and zooms as on the
/// profile; the cards and photos go round with their pins (gone round the
/// back); its pins open the author's posts there.
class FeedPostGlobe extends StatefulWidget {
  const FeedPostGlobe({
    required this.block,
    this.isLiked = false,
    this.isBookmarked = false,
    this.likesCount = 0,
    this.commentsCount = 0,
    this.onLikeTap,
    this.onShareTap,
    this.onCommentsTap,
    this.onSaveTap,
    this.onDeleteTap,
    this.wishlist,
    this.authorPlaces = 0,
    super.key,
  });

  final PostBlock block;
  final bool isLiked;
  final bool isBookmarked;
  final int likesCount;
  final int commentsCount;

  /// This post's like and save (another post grown on the globe has its
  /// own, see [_OtherPost]).
  final VoidCallback? onLikeTap;
  final VoidCallback? onSaveTap;

  /// This post's wishlist button (see [wishlistButtonOf]); none without.
  final WishlistButton? wishlist;

  /// The user's own post: its Delete, asked first (see [deletePostAsked]);
  /// none on another's. (Another of theirs grown here has its own.)
  final Future<void> Function()? onDeleteTap;

  /// The author's locations (every post of theirs put on a place, as their
  /// post's stats count them): over the globe on Home
  /// ([FeedGlobeMode.locationsOnGlobe]), after their countries and regions.
  final int authorPlaces;

  /// Share and comments, for the post grown: this one, or another of the
  /// author's.
  final ValueSetter<PostBlock>? onShareTap;
  final ValueSetter<PostBlock>? onCommentsTap;

  /// The globe's ground (as [GlobeView] paints it), while it loads.
  static const _ground = Color(0xFF15181B);

  /// The globe's +, − and back buttons' margin to its right and bottom
  /// edges (the arrows under the post line up under them, FeedPostSteps).
  static const double buttonsInset = GlobeButtons.inset;

  @override
  State<FeedPostGlobe> createState() => _FeedPostGlobeState();
}

class _FeedPostGlobeState extends State<FeedPostGlobe>
    with TickerProviderStateMixin {
  // --- the author's travel map ----------------------------------------------

  /// Fetched, or failed, once at least: the globe shows (bare, without one).
  bool _loaded = false;
  TravelMap? _map;

  /// Counts the maps shown: each builds the globe anew, opening on the post.
  int _shown = 0;

  /// The latest fetch: an older one's answer is dropped.
  int _fetches = 0;

  /// The next fetch, after a failed one or one without the post's pin.
  Timer? _again;
  int _tries = 0;

  /// The pins as the globe takes them: the map's own list each build (a new
  /// one would have the globe build its scene again).
  List<({double lat, double lng, String? name})> _points = const [];

  /// The post's spot, and the key the globe knows its pin by.
  ({double lat, double lng})? _spot;
  String? _spotKey;

  /// A wish's pin, from the phone (the author's travel map has none: a wish
  /// is no post of theirs), as the globe takes it; none for a post. The same
  /// list each build, as [_points].
  List<({double lat, double lng, String? name})> _wishPoints = const [];

  /// The author's other posts with a photo, one per spot, newest first
  /// (Trends shows them on their pins at the same time as this one).
  List<({TravelPin pin, String key})> _others = const [];

  /// The user's own posts deleted from here (see [_deleteOther]): gone from
  /// the globe at once, before the map knows.
  final _deleted = <String>{};

  /// The author's wishlist (on Home, see [_withWishlist]), newest first: a
  /// tap on a pin of it with no photo opens the post there.
  List<TravelPin> _wishlist = const [];

  /// It as it came ([_takeWishlist]), and the last ask for it.
  TravelMap? _wishlistMap;

  /// How many posts are on it (over the globe, after the author's
  /// locations).
  int _wishlistCount = 0;
  var _wishlistAsks = 0;

  /// Its places and how many are in each region, for the globe (as on the
  /// author's profile, [GlobeView.wishRegions]).
  List<({double lat, double lng, String? name})> _wishlistPoints = const [];
  Map<String, int> _wishRegions = const {};

  /// The wishlist's spots with a photo, each with its posts, the one whose
  /// photo is on the pin first.
  List<_WishSpot> _wishPhotos = const [];

  /// The wish pins the globe draws: a wish's own (the card's) and the
  /// wishlist's, each spot once. The same list each build, as [_points].
  List<({double lat, double lng, String? name})> _allWishPoints = const [];

  /// The wish pins the photos and a wish's card follow
  /// ([GlobeController.wishPinsAt]).
  Set<String> _wishFollowed = const {};

  /// The pins the photos follow, asked of the globe on each of its frames.
  Set<String> _followed = const {};

  /// Where the globe was turned to (its opening centre, kept: it reads it
  /// only once), set the first time it shows with the map.
  ({double lat, double lng})? _camera;

  /// Where the zoomed-out globe draws the post's pin (a region's pins merge
  /// into one, see [GlobeView.zoomedOutPinOf]): worked out again once the
  /// map data is in.
  ({double lat, double lng})? _drawnPin;
  bool _drawnWithRegions = false;

  /// Where the globe looks, and where it draws the pins.
  final _globe = GlobeController();

  /// Whether the list is on screen ([FeedGlobeMode.onScreen]).
  ValueListenable<bool>? _onScreen;

  /// Fingers on the globe. A map that comes in meanwhile (a retry, a fresh
  /// one) waits for them to lift: built anew under a finger, the globe would
  /// drop the gesture halfway.
  int _fingersOnGlobe = 0;
  ({TravelMap? map})? _waiting;

  // --- the card grown -------------------------------------------------------

  /// The card, to tell a tap on it from one elsewhere.
  final _cardKey = GlobalKey();

  /// Another post's card grown ([_OtherCard]): a key of its own, as the new
  /// feed's card stays on its pin meanwhile, with [_cardKey].
  final _otherCardKey = GlobalKey();

  /// 0 small, over the pin; 1 grown.
  late final AnimationController _grow;
  late final Animation<double> _growCurve;

  /// The grown card's heart, popping on a like (the long-press card's): one
  /// for each grow. The heart's animation leaves a listener on it that is
  /// never taken off: shared by every grow, those piled up.
  AnimationController? _heart;

  /// Grown, or growing.
  bool _big = false;

  /// The post grown, growing or shrinking back: this one, or another of the
  /// author's ([_other]); null while none is.
  String? _shownId;

  /// Another post grown from its photo on its pin: another of the author's,
  /// or a wishlist spot's posts.
  _OtherPost? _other;

  /// The small photos as last drawn (in the globe's box, the topmost
  /// last): a tap on one grows it. They take no touches themselves, so a
  /// drag over one turns the globe; a [Listener] over them tells the taps.
  List<(String, Rect)> _photoHits = const [];

  /// The fingers on the photos, and the one that may be tapping.
  final _fingers = <int>{};
  int? _tapPointer;
  Offset? _tapDown;

  /// Whether that finger went down on the card shown big: the card's own tap
  /// (decided as it goes down; a shrinking card moves away under it).
  bool _tapDownOnCard = false;

  /// The feed's list while the card is big, and where it stood then.
  ScrollPosition? _scroll;
  double _scrolledFrom = 0;

  /// Listening for taps anywhere on the screen (while the card is big).
  bool _listening = false;

  /// Where a finger went down while the card is big, to shrink it if that
  /// is a tap off the card (not a scroll), and whether it went down on it.
  Offset? _downAt;
  int? _downPointer;
  bool _downOnCard = false;

  bool get _isOnScreen => _onScreen?.value ?? true;

  @override
  void initState() {
    super.initState();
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
    final geo = GeoRegions.instance;
    if (!geo.isLoaded) {
      // Once in, the post's pin merges with its region's: the card follows.
      unawaited(
        geo.load().then((_) {
          if (mounted) setState(() {});
        }, onError: (Object _) {}),
      );
    }
    unawaited(_fetch());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final mode = FeedGlobeMode.maybeOf(context);
    final onScreen = mode?.onScreen;
    if (!identical(onScreen, _onScreen)) {
      _onScreen?.removeListener(_onScreenChanged);
      _onScreen = onScreen?..addListener(_onScreenChanged);
    }
    final above = mode?.aboveFirstPost;
    if (!identical(above, _aboveFirstPost)) {
      _aboveFirstPost?.removeListener(_measureAboveSoon);
      _aboveFirstPost = above?..addListener(_measureAboveSoon);
    }
  }

  @override
  void didUpdateWidget(covariant FeedPostGlobe oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Another post in this place (lists key their posts, so only should
    // one not): everything of the old one goes.
    if (oldWidget.block.id != widget.block.id ||
        oldWidget.block.author.id != widget.block.author.id) {
      _shrinkAtOnce();
      _again?.cancel();
      _tries = 0;
      _waiting = null;
      _loaded = false;
      _map = null;
      _takeWishlist(null);
      unawaited(_fetch());
    } else if (!identical(oldWidget.block, widget.block) && _withWishlist) {
      // The post anew (the feed refreshed): its author's wishlist may be
      // newer too.
      unawaited(_fetchWishlist());
    }
  }

  @override
  void dispose() {
    _again?.cancel();
    _onScreen?.removeListener(_onScreenChanged);
    _aboveFirstPost?.removeListener(_measureAboveSoon);
    _listenForTapsOff(false);
    _listenForScroll(false);
    // A finger still down when this goes (no cancel came: the list changed
    // under it, not a route) taps nothing when it lifts.
    _tapPointer = null;
    _photoHits = const [];
    _closeOther();
    _grow.dispose();
    _heart?.dispose();
    _globe.dispose();
    super.dispose();
  }

  // --- the map --------------------------------------------------------------

  /// Fetches the author's map ([fresh]: not the one kept from before) and
  /// shows it. A failed fetch is tried again a little later (the globe bare
  /// until then); so is one without this post's pin, while the post is new
  /// (the map kept from before it, or the post not uploaded yet). A wish's
  /// pin is the phone's own.
  Future<void> _fetch({bool fresh = false}) async {
    final fetch = ++_fetches;
    final posts = context.read<PostsRepository>();
    final author = widget.block.author.id;
    final wish = widget.block.isWish
        ? posts
              .wishPinOf(postId: widget.block.id)
              .then<TravelPin?>((pin) => pin, onError: (Object _) => null)
        : null;
    if (_withWishlist) unawaited(_fetchWishlist());
    TravelMap? map;
    var failed = false;
    try {
      map = await (fresh
          ? posts.travelMapOf(userId: author, fresh: true)
          : posts.travelMapOf(userId: author));
    } catch (_) {
      failed = true;
    }
    final wishPin = await wish;
    if (!mounted || fetch != _fetches) return;
    _wish = wishPin;
    final missing =
        !failed &&
        map != null &&
        !widget.block.isWish &&
        map.pinOf(widget.block.id) == null;
    if (failed) {
      // Nothing yet: the globe shows bare meanwhile. Shown already: it stays.
      if (!_loaded) setState(() => _show(null));
      _fetchAgainLater(fresh: fresh);
      return;
    }
    // A fresh map that still lacks the pin changes nothing on screen.
    if (!(fresh && missing)) _showOrWait(map);
    if (missing && _isNew) {
      _fetchAgainLater(fresh: true);
    } else {
      _tries = 0;
    }
  }

  /// Placed, and posted lately: its pin may not be in a map fetched before
  /// it, or before it was uploaded.
  bool get _isNew =>
      (widget.block.location?.trim().isNotEmpty ?? false) &&
      DateTime.now().difference(widget.block.createdAt) <
          const Duration(hours: 1);

  /// Waits between tries: the first again at once when asking for a map
  /// newer than the one kept, then longer and longer.
  static const _waits = [
    Duration(seconds: 2),
    Duration(seconds: 5),
    Duration(seconds: 15),
    Duration(seconds: 30),
    Duration(seconds: 60),
  ];

  void _fetchAgainLater({bool fresh = false}) {
    if (_tries >= _waits.length) return;
    final wait = fresh && _tries == 0 ? Duration.zero : _waits[_tries];
    _tries++;
    _again?.cancel();
    _again = Timer(wait, () {
      if (mounted) unawaited(_fetch(fresh: fresh));
    });
  }

  /// Shows [map] — once no finger is on the globe, if one is shown already.
  void _showOrWait(TravelMap? map) {
    if (_loaded && _fingersOnGlobe > 0) {
      _waiting = (map: map);
      return;
    }
    setState(() => _show(map));
  }

  void _onGlobeDown(PointerDownEvent _) => _fingersOnGlobe++;

  void _offGlobe(PointerEvent _) {
    _fingersOnGlobe = math.max(0, _fingersOnGlobe - 1);
    final waiting = _waiting;
    if (_fingersOnGlobe > 0 || waiting == null || !mounted) return;
    _waiting = null;
    setState(() => _show(waiting.map));
  }

  /// A wish's own pin ([_fetch]), kept for [_show].
  TravelPin? _wish;

  /// Whether the author's wishlist shows: on Home's globes, with the
  /// wishlist switched on.
  bool get _withWishlist =>
      (FeedGlobeMode.maybeOf(context)?.home ?? false) &&
      AppFeatures.isOn(AppFeature.wishlist);

  /// Fetches the author's wishlist and shows it: the one kept from before
  /// at once, then the server's (asked again when the one kept is old).
  /// None shown when it can't be had.
  Future<void> _fetchWishlist() async {
    final ask = ++_wishlistAsks;
    final posts = context.read<PostsRepository>();
    final author = widget.block.author.id;
    final kept = posts.wishlistGlobeKept(userId: author);
    if (kept != null && !identical(kept, _wishlistMap)) {
      setState(() => _takeWishlist(kept));
    }
    final TravelMap wishes;
    try {
      wishes = await posts.wishlistGlobeOnce(userId: author);
    } catch (_) {
      return;
    }
    // The same as shown: the globe draws nothing anew.
    if (!mounted || ask != _wishlistAsks || identical(wishes, _wishlistMap)) {
      return;
    }
    setState(() => _takeWishlist(wishes));
  }

  /// Takes the author's wishlist in (null: none), as their profile does:
  /// one photo per spot (only the posts on its very spot are on its card),
  /// the newest there with a picture.
  void _takeWishlist(TravelMap? wishes) {
    _wishlistMap = wishes;
    _wishlist = wishes?.pins ?? const [];
    _wishlistCount = _wishlist.where((wish) => wish.postId != null).length;
    _wishlistPoints = wishes?.postPoints ?? const [];
    _wishRegions = wishes?.regions ?? const {};
    final spots = <String, List<TravelPin>>{};
    for (final wish in _wishlist) {
      if (wish.postId == null) continue;
      spots
          .putIfAbsent(
            GlobeController.pinKeyOf((lat: wish.lat, lng: wish.lng)),
            () => [],
          )
          .add(wish);
    }
    _wishPhotos = [
      for (final MapEntry(:key, value: posts) in spots.entries)
        if (posts.indexWhere((post) => post.thumb != null) case final i
            when i >= 0)
          (key: key, posts: [posts[i], ...posts.take(i), ...posts.skip(i + 1)]),
    ];
    _takeWishPoints();
  }

  /// [_allWishPoints] and [_wishFollowed] anew, from a wish's own pin and
  /// the wishlist's.
  void _takeWishPoints() {
    final List<({double lat, double lng, String? name})> all;
    if (_wishPoints.isEmpty || _wishlistPoints.isEmpty) {
      // One of them as it is: the author's wishlist the same list on each of
      // their posts' globes (as [_points]), which share one scene.
      all = _wishPoints.isEmpty ? _wishlistPoints : _wishPoints;
    } else {
      // A wish's own spot and the wishlist's once.
      final seen = <String>{};
      all = List.unmodifiable([
        for (final point in [..._wishPoints, ..._wishlistPoints])
          if (seen.add(
            GlobeController.pinKeyOf((lat: point.lat, lng: point.lng)),
          ))
            point,
      ]);
    }
    // No different: the same list, the globe's scene kept.
    if (!listEquals(all, _allWishPoints)) _allWishPoints = all;
    _wishFollowed = {
      for (final spot in _wishPhotos) spot.key,
      if (widget.block.isWish) ?_spotKey,
      if (_other case final other? when other.wish) other.key,
    };
    // A wish's pin merges with the wishlist's in its region: the card
    // follows where it is drawn.
    _drawnPin = null;
  }

  /// Takes [fetched] in (null: none to show), less the posts deleted here.
  void _show(TravelMap? fetched) {
    final map = fetched == null || _deleted.isEmpty
        ? fetched
        : TravelMap(
            regions: fetched.regions,
            pins: [
              for (final pin in fetched.pins)
                if (!_deleted.contains(pin.postId)) pin,
            ],
          );
    _loaded = true;
    _map = map;
    _shown++;
    // No story pins while stories are switched off.
    final stories = AppFeatures.isOn(AppFeature.stories);
    _points = (stories ? map?.points : map?.postPoints) ?? const [];
    final wish = widget.block.isWish ? _wish : null;
    _wishPoints = wish == null
        ? const []
        : List.unmodifiable([(lat: wish.lat, lng: wish.lng, name: wish.name)]);
    final pin = widget.block.isWish ? wish : map?.pinOf(widget.block.id);
    final spot = pin == null ? null : (lat: pin.lat, lng: pin.lng);
    _spot = spot;
    _spotKey = spot == null ? null : GlobeController.pinKeyOf(spot);
    _camera = null;
    _drawnPin = null;
    final spots = <String>{};
    // The author's other posts with a photo: on both globes (the new feed's
    // round this post's card, Trends' round its photo).
    _others = [
      if (map != null)
        for (final pin in map.pins)
          if (pin.postId case final id?
              when id != widget.block.id && pin.thumb != null)
            if (GlobeController.pinKeyOf((lat: pin.lat, lng: pin.lng))
                case final key when spots.add(key))
              (pin: pin, key: key),
    ];
    _followed = {
      if (!widget.block.isWish) ?_spotKey,
      for (final other in _others) other.key,
    };
    _takeWishPoints();
  }

  /// Where the zoomed-out globe draws the post's pin, if it has one.
  ({double lat, double lng})? _drawnPinNow() {
    final spot = _spot;
    if (spot == null) return null;
    final withRegions = GeoRegions.instance.isLoaded;
    if (_drawnPin == null || withRegions != _drawnWithRegions) {
      // A wish's pin merges with none of the author's own (see
      // [GlobeView.wishesApart]).
      _drawnPin = GlobeView.zoomedOutPinOf(
        widget.block.isWish ? _allWishPoints : _points,
        spot,
      );
      _drawnWithRegions = withRegions;
    }
    return _drawnPin;
  }

  /// A tap on a pin (or, merged, on its region's), as on the author's
  /// profile: their posts there.
  void _openPlace(TravelMapTarget target) {
    if (_big) return;
    final lang = Localizations.localeOf(context).languageCode;
    LocationPostsPage.push(
      context,
      userId: widget.block.author.id,
      regionIso: target.region.iso,
      regionName: target.region.localizedDisplayName(lang),
      // The author's own name for the spot; their words, as on the profile.
      placeName: target.point?.name,
      countryName: target.region.localizedCountryName(lang),
      scope: target.point == null
          ? LocationPostsScope.region
          : LocationPostsScope.point,
      lat: target.point?.lat,
      lng: target.point?.lng,
    );
  }

  /// A tap on a wish pin: a wish's own grows its card (as one on its
  /// photo); one of the wishlist's opens its newest post there, as on the
  /// author's profile (one with a photo grows from it, [_openWishSpot]).
  void _onWishTap(({double lat, double lng, String? name}) point) {
    final key = GlobeController.pinKeyOf((lat: point.lat, lng: point.lng));
    if (widget.block.isWish && key == _spotKey) return _onPhotoTap();
    if (_big) return;
    for (final wish in _wishlist) {
      final id = wish.postId;
      if (id == null || wish.lat != point.lat || wish.lng != point.lng) {
        continue;
      }
      unawaited(
        context.pushNamed(AppRoutes.post.name, pathParameters: {'id': id}),
      );
      return;
    }
  }

  /// A tap the globe heard that was the photos' or the card's: one on a
  /// photo (it grows), or any while one is grown (it shrinks).
  bool _claimTap(Offset at) => _big || _photoAt(at) != null;

  // --- taps on the small photos --------------------------------------------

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
    if (id == widget.block.id) return _expand();
    for (final other in _others) {
      if (other.pin.postId == id) return _openOther(other);
    }
    for (final spot in _wishPhotos) {
      if (_wishPhotoId(spot.key) == id) return _openWishSpot(spot);
    }
  }

  void _onPhotosCancel(PointerCancelEvent event) {
    _fingers.remove(event.pointer);
    if (event.pointer == _tapPointer) _tapPointer = null;
  }

  /// Whether [onScreen] is on the card shown big (grown, growing or
  /// shrinking).
  bool _isOnCard(Offset onScreen) {
    final key = _other != null ? _otherCardKey : _cardKey;
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || !box.attached) return false;
    return (box.localToGlobal(Offset.zero) & box.size).contains(onScreen);
  }

  // --- growing and shrinking ------------------------------------------------

  void _onGrowStatus(AnimationStatus status) {
    // Shrunk back onto its pin: no post shown big any more.
    if (status != AnimationStatus.dismissed || !mounted || _big) return;
    if (_shownId == null && _other == null) return;
    setState(() {
      _shownId = null;
      _closeOther();
    });
  }

  /// A tap on this post's photo: on its pin it grows; grown, it shrinks;
  /// shrinking, it grows again.
  void _onPhotoTap() =>
      _big && _shownId == widget.block.id ? _shrink() : _expand();

  /// Grows this post, or [other] (another of the author's).
  void _expand({_OtherPost? other}) {
    if (_big) return;
    final id = other?.id ?? widget.block.id;
    // Another one still shrinking goes back onto its pin at once; this one
    // grows from its own.
    if (_shownId != null && _shownId != id) _grow.value = 0;
    setState(() {
      _big = true;
      if (!identical(_other, other)) _closeOther();
      _other = other;
      _shownId = id;
      // A wishlist spot's card follows its pin.
      if (other != null && other.wish) {
        _wishFollowed = {..._wishFollowed, other.key};
      }
      // A new heart for this grow; the last one goes once its icon has.
      final last = _heart;
      _heart = AnimationController(vsync: this);
      if (last != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) => last.dispose());
      }
    });
    _listenForTapsOff(true);
    _listenForScroll(true);
    unawaited(_grow.forward());
  }

  /// Grows another of the author's posts from its photo on its pin: at once
  /// with the photo the pin has, the post itself (its full photo, its
  /// counts, its like and save) as it comes in.
  void _openOther(({TravelPin pin, String key}) spot) {
    if (_big || spot.pin.postId == null) return;
    final other = _OtherPost(
      key: spot.key,
      items: [_itemOf(spot.pin, author: widget.block.author)],
    );
    _expand(other: other);
    _load(other);
  }

  /// Grows a wishlist spot's posts from its photo, as on the author's
  /// profile: the one on the pin first, the others a swipe away. Anyone's:
  /// whose each is, and so its counts, once it is in.
  void _openWishSpot(_WishSpot spot) {
    if (_big) return;
    final other = _OtherPost(
      key: spot.key,
      wish: true,
      items: [for (final pin in spot.posts) _itemOf(pin)],
    );
    _expand(other: other);
    _load(other);
  }

  /// A post to grow, from its pin: only its id and photo show until it is
  /// in. Its counts are asked for at once when whose it is is known
  /// ([author]), else once it is in.
  _OtherItem _itemOf(TravelPin pin, {PostAuthor? author}) {
    final id = pin.postId!;
    final bloc = PostBloc(
      postId: id,
      postsRepository: context.read<PostsRepository>(),
      userRepository: context.read<UserRepository>(),
    );
    if (author != null) _countsOf(bloc, author.id);
    return _OtherItem(
      pin: pin,
      bloc: bloc,
      counted: author != null,
      block: PostLargeBlock(
        id: id,
        author: author ?? PostAuthor.empty,
        createdAt: author != null
            ? widget.block.createdAt
            : DateTime.fromMillisecondsSinceEpoch(0),
        media: [ImageMedia(id: id, url: pin.thumb ?? '', thumbUrl: pin.thumb)],
        caption: '',
      ),
    );
  }

  void _countsOf(PostBloc bloc, String ownerId) => bloc.add(
    PostStatsSubscriptionRequested(
      ownerId: ownerId,
      currentUserId: context.read<AppBloc>().state.user.id,
    ),
  );

  /// Asks for [other]'s posts, each taking its place as it comes in.
  void _load(_OtherPost other) {
    final posts = context.read<PostsRepository>();
    for (final item in other.items) {
      unawaited(
        posts.getPostBy(id: item.pin.postId!).then((post) {
          if (!mounted || !identical(_other, other) || post == null) return;
          setState(() {
            item
              ..block = post.toPostLargeBlock
              ..loaded = true;
            if (!item.counted) {
              item.counted = true;
              _countsOf(item.bloc, post.author.id);
            }
          });
        }, onError: (Object _) {}),
      );
    }
  }

  /// A wishlist post's author tapped (its card says whose it is).
  void _openAuthor(PostBlock block) {
    final id = block.author.id;
    if (id.isEmpty) return;
    unawaited(
      context.pushNamed(
        AppRoutes.userProfile.name,
        pathParameters: {'user_id': id},
      ),
    );
  }

  void _closeOther() {
    for (final item in _other?.items ?? const <_OtherItem>[]) {
      unawaited(item.bloc.close());
    }
    _other = null;
  }

  void _shrink() {
    if (!_big) return;
    setState(() {
      _big = false;
      // Back onto its pin as the one on it.
      _other?.index = 0;
    });
    _listenForTapsOff(false);
    _listenForScroll(false);
    unawaited(_grow.reverse());
  }

  /// While [ask]'s question is up, its taps are not taps off the card: it
  /// stays grown under them (listening again once it is gone).
  Future<void> _asked(Future<void> Function() ask) async {
    _listenForTapsOff(false);
    try {
      await ask();
    } finally {
      if (mounted && _big) _listenForTapsOff(true);
    }
  }

  /// Another of the user's own posts grown here deleted (asked first): its
  /// card goes back at once, its photo and pin off the globe.
  void _deleteOther(PostBlock block) => unawaited(
    _asked(
      () => deletePostAsked(
        context,
        block: block,
        onDeleted: () {
          if (!mounted) return;
          setState(() {
            _deleted.add(block.id);
            _shrinkAtOnce();
            _show(_map);
          });
        },
      ),
    ),
  );

  /// Back onto its pin with no animation (another post took this place).
  void _shrinkAtOnce() {
    _big = false;
    _listenForTapsOff(false);
    _listenForScroll(false);
    _shownId = null;
    _closeOther();
    _grow.value = 0;
  }

  /// A scroll of the feed (a drag, a fling, the top bar's scroll to the top)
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
  /// feed still scrolls, buttons still work): one off the card shrinks it.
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

  /// The list went off screen, or came back: a grown card's video stops, or
  /// plays again.
  void _onScreenChanged() {
    if (!mounted) return;
    if (_big) setState(() {});
    // Back on screen (its tab shown again): the author's wishlist may have
    // changed meanwhile.
    if ((_onScreen?.value ?? false) && _withWishlist) {
      unawaited(_fetchWishlist());
    }
  }

  /// The heart pops for a like on the grown card, not for taking one back.
  void _popHeart() {
    final heart = _heart;
    if (heart?.duration != null) unawaited(heart!.forward(from: 0));
  }

  void _onLikeTap() {
    // The heart is the grown card's: not when the like was on this post's
    // card on its pin, another post grown (the new feed).
    if (_big && _shownId == widget.block.id && !widget.isLiked) _popHeart();
    widget.onLikeTap?.call();
  }

  // --- build ----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final mode = FeedGlobeMode.maybeOf(context);
    final photos = mode?.photosOnPins ?? false;
    final locations = (mode?.locationsOnGlobe ?? false)
        ? widget.authorPlaces
        : null;
    final viewport = FeedGlobeMode.viewportHeightOf(context);
    if (viewport != null) _measureAboveSoon();
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final size = Size(width, _heightFor(width, viewport));
        return SizedBox.fromSize(
          size: size,
          child: !_loaded
              ? const ColoredBox(color: FeedPostGlobe._ground)
              : _globeIn(size, photos: photos, locations: locations),
        );
      },
    );
  }

  // --- its height -----------------------------------------------------------

  /// How far below its post's top a globe starts (the post's header), as
  /// last measured on any: a first guess for a globe not measured yet.
  static double _lastAbove = 60;

  /// How far below the list's top this globe starts with its post at the
  /// top: its own header — and, for the list's first post, what the list
  /// shows above it (the upload banner). Null until measured.
  double? _above;

  /// Fires when what is above the list's first post changes.
  Listenable? _aboveFirstPost;

  /// What this globe's height was last worked out with.
  double _aboveUsed = _lastAbove;
  double _naturalUsed = 0;
  double? _viewportUsed;
  bool _measuring = false;

  /// Under the globe, down to the arrows' bottom: the gap over the line
  /// under the post (8), its top padding (4), the arrows. A post that fits
  /// so keeps its 4:5 globe, its arrows whole on screen.
  static const double _below = 8 + 4 + FeedPostSteps.height;

  /// The least it is made, however short the screen.
  static const double _minHeight = 160;

  /// 4:5 ([AspectRatio]'s sum, to the bit) — or, where its post wouldn't fit
  /// the list's [viewport] with the arrows on screen, as much shorter as
  /// that takes.
  double _heightFor(double width, double? viewport) {
    final natural = width / (4 / 5);
    final above = _above ?? _lastAbove;
    _aboveUsed = above;
    _naturalUsed = natural;
    _viewportUsed = viewport;
    if (viewport == null) return natural;
    final room = viewport - above - _below;
    return room >= natural ? natural : math.max(room, _minHeight);
  }

  /// Measures, once laid out, how far down the list the globe starts with
  /// its post at the top: if that isn't what its height was worked out
  /// with, and it matters (the post doesn't fit with either), works it out
  /// again.
  void _measureAboveSoon() {
    if (_measuring) return;
    _measuring = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measuring = false;
      final box = mounted ? context.findRenderObject() : null;
      if (box is! RenderBox || !box.attached) return;
      // The post: the list's own child holding the globe.
      RenderObject post = box;
      var list = post.parent;
      while (list != null && list is! RenderSliverMultiBoxAdaptor) {
        post = list;
        list = list.parent;
      }
      if (list is! RenderSliverMultiBoxAdaptor || post is! RenderBox) return;
      final header = box.localToGlobal(Offset.zero, ancestor: post).dy;
      _lastAbove = header;
      // The first post: below what the list shows over it.
      final data = post.parentData;
      final first = data is SliverMultiBoxAdaptorParentData && data.index == 0;
      final above =
          header + (first ? list.constraints.precedingScrollExtent : 0);
      final was = _aboveUsed;
      _above = above;
      final viewport = _viewportUsed;
      if (viewport == null || (above - was).abs() < 0.5) return;
      bool fits(double a) => viewport - a - _below >= _naturalUsed;
      if (fits(above) && fits(was)) return;
      setState(() {});
    });
  }

  Widget _globeIn(Size size, {required bool photos, int? locations}) {
    final map = _map;
    final pin = _drawnPinNow();
    final place = photos
        ? PinCardPlace.photo(size: size, pin: pin, camera: _camera)
        : PinCardPlace.card(size: size, pin: pin, camera: _camera);
    if (pin != null) _camera ??= place.camera;
    // Grown: across the globe, in its middle (as high as fits).
    final width = math.max(
      place.card.width,
      math.min(
        size.width - 2 * _grownMargin,
        size.height - 2 * _grownMargin - PostPinCard.bigFooterHeight,
      ),
    );
    final grown = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: width,
      height: width + PostPinCard.bigFooterHeight,
    );
    return Stack(
      children: [
        Positioned.fill(
          // Counts the fingers on the globe (see [_fingersOnGlobe]); takes
          // nothing from it.
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: _onGlobeDown,
            onPointerUp: _offGlobe,
            onPointerCancel: _offGlobe,
            child: GlobeView(
              // Built anew with each map, so it opens on the post.
              key: ValueKey('${widget.block.id}:$_shown'),
              controller: _globe,
              visitedCounts: map?.regions ?? const {},
              points: _points,
              // A wish's own pin, its card on it, never under the author's
              // own; on Home the author's wishlist too, as on their profile.
              // A tap on a wish pin: see [_onWishTap].
              wishPoints: _allWishPoints,
              wishRegions: _wishRegions,
              wishesApart: widget.block.isWish,
              onWishTap: _allWishPoints.isEmpty ? null : _onWishTap,
              viewerId: context.read<AppBloc>().state.user.id,
              initialCenter: _camera,
              // No pin for the post (none fetched): their travels, as on
              // their profile.
              faceTravels: pin == null,
              // A pin tapped opens the author's posts there, as on their
              // profile.
              onTargetTap: _openPlace,
              claimTap: _claimTap,
              // Its +, − and back-to-the-post buttons are drawn over the
              // posts on it (below), so a card turned into their corner
              // never covers them.
              showButtons: false,
              borderRadius: 0,
              // Stars round it, as round Trends' globe.
              starry: true,
            ),
          ),
        ),
        // The posts on their pins, wherever the globe takes them.
        Positioned.fill(
          child: AnimatedBuilder(
            animation: Listenable.merge([_growCurve, _globe.frames]),
            builder: (context, _) =>
                _onPins(box: size, place: place, grown: grown, photos: photos),
          ),
        ),
        // Taps on the small photos (see [_photoHits]): heard, not taken, so
        // the globe still turns under a drag.
        if (photos || _others.isNotEmpty || _wishPhotos.isNotEmpty)
          Positioned.fill(
            child: Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: _onPhotosDown,
              onPointerMove: _onPhotosMove,
              onPointerUp: _onPhotosUp,
              onPointerCancel: _onPhotosCancel,
            ),
          ),
        // +, − and back to the post's place, as on the profile, in the bottom
        // right corner — over the posts on the globe (a card turned into the
        // corner never hides them); gone while a post is grown there.
        Positioned(
          right: FeedPostGlobe.buttonsInset,
          bottom: FeedPostGlobe.buttonsInset,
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
        // How far they have travelled, as on their profile (on Home, their
        // locations too): over the card when the globe takes it under (it
        // takes no touches, so the card under it still does).
        Positioned(
          top: AppSpacing.sm,
          left: AppSpacing.sm,
          child: TravelCountBadge(
            visited: map?.regions ?? const {},
            locations: locations,
            // How many are on the author's wishlist (Home's: none fetched
            // elsewhere).
            wishlists: _wishlistCount,
            maxWidth: size.width - 2 * AppSpacing.sm,
          ),
        ),
      ],
    );
  }

  /// The posts on their pins, in the [box] the globe fills: this post's on
  /// its pin (where it opens until the globe is laid out; growing to
  /// [grown]), and on Trends the author's other posts' around it — one per
  /// pin as drawn (a region's merge while zoomed out), the newest, none over
  /// another, none off the box or round the back.
  Widget _onPins({
    required Size box,
    required PinCardPlace place,
    required Rect grown,
    required bool photos,
  }) {
    final t = _growCurve.value;
    final size = place.card.size;
    // The other posts' photos: small squares on either globe (the new
    // feed's own card is bigger).
    final photoSize = Size.square(PinCardPlace.photoSide(box));
    final laidOut = _globe.isLaidOut;
    final drawn = laidOut ? _globe.pinsAt(_followed) : const <String, Offset>{};
    final wishDrawn = laidOut && _wishFollowed.isNotEmpty
        ? _globe.wishPinsAt(_wishFollowed)
        : const <String, Offset>{};
    final spot = _spotKey;
    // A wish's card on its wishlist pin.
    final at = spot == null
        ? null
        : widget.block.isWish
        ? wishDrawn[spot]
        : drawn[spot];
    final Rect? small;
    // The new feed's card hangs from an arrow on its pin.
    Rect? arrow;
    if (spot == null || !laidOut) {
      // No pin, or not laid out yet: where it opens.
      small = place.card;
      if (spot != null) arrow = place.arrow;
    } else if (at == null) {
      small = null;
    } else {
      final onPin = PinCardPlace.over(at, size, withArrow: !photos);
      small = onPin.card;
      arrow = onPin.arrow;
    }

    // Another post grown, growing or shrinking: where it grows from.
    final shownOther = _other;
    final otherSmall = switch (shownOther == null
        ? null
        : (shownOther.wish ? wishDrawn : drawn)[shownOther.key]) {
      final where? => PinCardPlace.over(where, photoSize).card,
      null => null,
    };

    // The others, the newest first; one where another already is goes (this
    // post's photo or card first), and one off the box (it would take an
    // on-screen one's place among the few shown).
    final taken = <Rect>[?small];
    // The new feed's post stays in sight: no photo over its arrow or its
    // pin.
    final clear = <Rect>[
      if (!photos) ...[
        ?arrow,
        if (at != null) Rect.fromCircle(center: at, radius: _pinClear),
      ],
    ];
    final others = <(TravelPin, Rect)>[];
    final onBox = Offset.zero & box;
    for (final other in _others) {
      if (others.length >= _maxOthers) break;
      // Grown from its pin: drawn big below, not small here.
      if (other.pin.postId == _shownId) continue;
      final where = drawn[other.key];
      if (where == null) continue;
      final rect = PinCardPlace.over(where, photoSize).card;
      if (!rect.overlaps(onBox)) continue;
      if (clear.any(rect.overlaps)) continue;
      if (taken.any((placed) => _covers(placed, rect))) continue;
      taken.add(rect);
      others.add((other.pin, rect));
    }
    // The author's wishlist (Home), where their own leave room: the same
    // rules, as on their profile. A region's merged pins are drawn at one
    // spot: the first there decides for them all.
    final wishes = <(String, Rect, String, int)>[];
    final triedWish = <Offset>{};
    for (final wish in _wishPhotos) {
      if (others.length + wishes.length >= _maxOthers) break;
      // A wish's own spot: its card is on it.
      if (widget.block.isWish && wish.key == spot) continue;
      final id = _wishPhotoId(wish.key);
      // Grown from its pin: drawn big below, not small here.
      if (id == _shownId) continue;
      final where = wishDrawn[wish.key];
      if (where == null || !triedWish.add(where)) continue;
      final rect = PinCardPlace.over(where, photoSize).card;
      if (!rect.overlaps(onBox)) continue;
      if (clear.any(rect.overlaps)) continue;
      if (taken.any((placed) => _covers(placed, rect))) continue;
      taken.add(rect);
      final first = wish.posts.first;
      wishes.add((
        id,
        rect,
        first.thumb!,
        // Several posts there: the layers mark, as for several photos.
        math.max(first.photos, wish.posts.length),
      ));
    }

    final thisShown = _shownId == widget.block.id;
    // The photos take no touches (a drag over one turns the globe; the
    // listener over them tells their taps); the new feed's card takes its
    // own (its buttons, its photo), and is drawn over them.
    _photoHits = [
      for (final (pin, rect) in others) (pin.postId!, rect),
      for (final (id, rect, _, _) in wishes) (id, rect),
      if (photos && !thisShown && small != null) (widget.block.id, small),
    ];
    // A video plays once grown, as on the long-press card; it waits while
    // the list is off screen.
    final playing = _big && _grow.isCompleted;
    final paused = !_isOnScreen;
    Widget thisCard({required double grown}) => PostPinCard(
      key: thisShown || !photos ? _cardKey : null,
      block: widget.block,
      photoOnly: photos,
      isLiked: widget.isLiked,
      isBookmarked: widget.isBookmarked,
      likesCount: widget.likesCount,
      commentsCount: widget.commentsCount,
      grown: grown,
      big: thisShown && _big,
      // Only the grown card's like pops a heart.
      heart: thisShown && _big ? _heart : null,
      playVideo: thisShown && playing,
      videoPaused: paused,
      onPhotoTap: _onPhotoTap,
      onLikeTap: _onLikeTap,
      onShareTap: () => widget.onShareTap?.call(widget.block),
      onCommentsTap: () => widget.onCommentsTap?.call(widget.block),
      onSaveTap: widget.onSaveTap,
      onDeleteTap: switch (widget.onDeleteTap) {
        final delete? => () => unawaited(_asked(delete)),
        null => null,
      },
      wishlist: widget.wishlist,
    );

    return Stack(
      children: [
        for (final (pin, rect) in others)
          Positioned.fromRect(
            key: ValueKey('other:${pin.postId}'),
            rect: rect,
            child: OtherPinPhoto(url: pin.thumb!, photos: pin.photos),
          ),
        for (final (id, rect, url, count) in wishes)
          Positioned.fromRect(
            key: ValueKey('other:$id'),
            rect: rect,
            child: OtherPinPhoto(url: url, photos: count),
          ),
        // The new feed's card hangs from its arrow, gone as it grows (and
        // kept while another post grows: the card stays on its pin).
        if (arrow != null && (!thisShown || t < 1))
          Positioned.fromRect(
            rect: arrow,
            child: thisShown
                ? Opacity(
                    opacity: 1 - t.clamp(0.0, 1.0),
                    child: const PinArrow(),
                  )
                : const PinArrow(),
          ),
        // This post on its pin, unless it is the one grown. On Trends a
        // picture, as the others (its taps are told by the listener over
        // them); on the new feed its card, taking its own taps.
        if (!thisShown && small != null)
          Positioned.fromRect(
            rect: small,
            child: photos
                ? IgnorePointer(child: thisCard(grown: 0))
                : thisCard(grown: 0),
          ),
        // The post grown, growing or shrinking back onto its pin.
        if (thisShown && (small != null || t > 0))
          _growing(
            from: small,
            to: grown,
            t: t,
            child: thisCard(grown: t),
          ),
        if (shownOther != null && (otherSmall != null || t > 0))
          _growing(
            from: otherSmall,
            to: grown,
            t: t,
            child: _OtherCard(
              key: _otherCardKey,
              other: shownOther,
              grown: t,
              big: _big,
              heart: _big ? _heart : null,
              playVideo: playing,
              videoPaused: paused,
              onPhotoTap: () => _big ? _shrink() : _expand(other: shownOther),
              onShareTap: widget.onShareTap,
              onCommentsTap: widget.onCommentsTap,
              onAuthorTap: _openAuthor,
              onDeleteTap: _deleteOther,
              onPost: (index) {
                if (!identical(_other, shownOther) ||
                    shownOther.index == index) {
                  return;
                }
                setState(() => shownOther.index = index);
              },
            ),
          ),
      ],
    );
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

  /// At most this many other photos at once (a city zoomed into can have
  /// dozens of posts).
  static const _maxOthers = 40;

  /// How far round the new feed's pin no other photo stands.
  static const double _pinClear = 10;

  /// The grown card's margin to the globe's edges.
  static const double _grownMargin = AppSpacing.md;
}

/// A wishlist spot with a picture: its posts, the one whose photo is on the
/// pin first.
typedef _WishSpot = ({String key, List<TravelPin> posts});

/// A wishlist spot's photo's id among the photos (never a post's).
String _wishPhotoId(String key) => 'wish:$key';

/// Another post grown from its photo on its pin: another of the author's,
/// or a wishlist spot's posts (anyone's), one shown at a time.
class _OtherPost {
  _OtherPost({required this.key, required this.items, this.wish = false});

  /// The key the globe knows its pin by.
  final String key;

  /// A wishlist spot's (the globe has its pin among
  /// [GlobeController.wishPinsAt]): whose each post is shows on it.
  final bool wish;

  /// Its posts, the one grown from the pin first.
  final List<_OtherItem> items;

  /// The one shown (swiped to).
  int index = 0;

  _OtherItem get current => items[index];

  /// What it is known by among the photos and as the one grown.
  String get id => wish ? _wishPhotoId(key) : items.first.pin.postId!;
}

/// One of an [_OtherPost]'s posts.
class _OtherItem {
  _OtherItem({
    required this.pin,
    required this.bloc,
    required this.block,
    required this.counted,
  });

  final TravelPin pin;

  /// Its own likes, save and counts (the feed card's bloc is this post's).
  final PostBloc bloc;

  /// The post: a stand-in made from the pin (its photo) until it is in.
  PostBlock block;
  bool loaded = false;

  /// Whether its counts have been asked for (they need whose it is).
  bool counted;
}

/// [_OtherPost] grown: the same card as the post's own, with the shown
/// post's own like, save and counts; its buttons once the post is in (a
/// like before its counts are in would undo one already there). A wishlist
/// spot's: whose it is, its posts a swipe apart.
class _OtherCard extends StatelessWidget {
  const _OtherCard({
    required this.other,
    required this.grown,
    required this.big,
    required this.playVideo,
    this.videoPaused = false,
    this.heart,
    this.onPhotoTap,
    this.onShareTap,
    this.onCommentsTap,
    this.onAuthorTap,
    this.onDeleteTap,
    this.onPost,
    super.key,
  });

  final _OtherPost other;
  final double grown;
  final bool big;
  final bool playVideo;
  final bool videoPaused;
  final AnimationController? heart;
  final VoidCallback? onPhotoTap;
  final ValueSetter<PostBlock>? onShareTap;
  final ValueSetter<PostBlock>? onCommentsTap;

  /// A wishlist post's author tapped.
  final ValueSetter<PostBlock>? onAuthorTap;

  /// The user's own post's Delete (one of theirs grown on their globe, not
  /// a wishlist's).
  final ValueSetter<PostBlock>? onDeleteTap;

  /// Another of a wishlist spot's posts swiped to.
  final ValueChanged<int>? onPost;

  @override
  Widget build(BuildContext context) {
    final item = other.current;
    final loaded = item.loaded;
    return BlocBuilder<PostBloc, PostState>(
      bloc: item.bloc,
      builder: (context, state) => PostPinCard(
        block: item.block,
        photoOnly: true,
        // A wishlist's post (anyone's): whose it is.
        showAuthor: other.wish,
        onAuthorTap: () => onAuthorTap?.call(item.block),
        posts: other.items.length > 1
            ? PinCardPosts(
                key: ValueKey('wishPosts:${other.key}'),
                blocks: [for (final item in other.items) item.block],
                dots: grown.clamp(0.0, 1.0),
                onPost: (index) => onPost?.call(index),
              )
            : null,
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
                item.bloc.add(const PostLikeRequested());
              }
            : null,
        onSaveTap: loaded
            ? () => item.bloc.add(const PostBookmarkRequested())
            : null,
        wishlist: loaded
            ? wishlistButtonOf(
                context,
                block: item.block,
                bloc: item.bloc,
                state: state,
              )
            : null,
        onShareTap: loaded ? () => onShareTap?.call(item.block) : null,
        onCommentsTap: loaded ? () => onCommentsTap?.call(item.block) : null,
        onDeleteTap:
            loaded &&
                state.isOwner &&
                !other.wish &&
                !item.block.isWish &&
                onDeleteTap != null
            ? () => onDeleteTap!(item.block)
            : null,
      ),
    );
  }
}
