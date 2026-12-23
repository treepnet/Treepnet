import 'dart:async';
import 'dart:math' as math;

import 'package:app_ui/app_ui.dart';
import 'package:flutter/foundation.dart' show listEquals, mapEquals;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:posts_repository/posts_repository.dart';
import 'package:treepnet/app/app.dart';
import 'package:treepnet/app/features/app_features.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:treepnet/map/map.dart';
import 'package:treepnet/navigation/tab_reselect.dart';
import 'package:treepnet/navigation/view/nav_bar_inset.dart';
import 'package:treepnet/user_profile/widgets/profile_globe_focus.dart';
import 'package:treepnet/user_profile/widgets/profile_photo_globe.dart';
import 'package:treepnet/user_profile/widgets/profile_pull_refresh.dart';

/// Profile tab showing the user's "travel map": every ISO 3166-2 region they
/// have posted from is highlighted on an interactive globe, each post's
/// small photo on its pin as on Trends' Maps tab ([ProfilePhotoGlobe]).
///
/// The map fills the tab. It used to be pinned to a fixed height at the top,
/// which left dead space underneath once the profile header collapsed and the
/// tab grew.
class UserProfileTravelMap extends StatefulWidget {
  const UserProfileTravelMap({required this.userId, this.refresh, super.key});

  /// Breathing room so the map doesn't touch the panel edges.
  static const _inset = 5.0;

  /// How far down the globe's visible part a grown photo starts, at least:
  /// below the travel count in its top left corner (a [AppSpacing.sm] down,
  /// its label and padding about 28 tall), with as much again under it.
  static const _belowCount = AppSpacing.sm + 28 + AppSpacing.sm;

  final String userId;

  /// The profile's refresh: the wishlist is asked again (the rest is live).
  final ProfileRefresh? refresh;

  @override
  State<UserProfileTravelMap> createState() => _UserProfileTravelMapState();
}

class _UserProfileTravelMapState extends State<UserProfileTravelMap>
    with AutomaticKeepAliveClientMixin {
  /// Captured once; see [VisitedRegionsPage] — a per-build future resets the map.
  static final Future<void> _geoReady = GeoRegions.instance.load();

  // Keep the map alive across profile tab switches. Rebuilding it on every
  // return from the Posts tab re-subscribed its streams and re-fit the camera,
  // which is the stutter you see switching Posts → Map.
  @override
  bool get wantKeepAlive => true;

  /// The pinned app bar and tabs overlap the top of this tab (the header's
  /// overlap is absorbed, and a map tab has no sliver to inject it back), so
  /// the globe is kept in the part below them. The handle reports the overlap
  /// during the profile's own build and layout, when rebuilding is not
  /// allowed — so a change is picked up on the next frame.
  SliverOverlapAbsorberHandle? _overlapHandle;
  double _overlap = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final handle = NestedScrollView.sliverOverlapAbsorberHandleFor(context);
    if (identical(handle, _overlapHandle)) return;
    _overlapHandle?.removeListener(_onOverlapChanged);
    _overlapHandle = handle..addListener(_onOverlapChanged);
    _overlap = handle.layoutExtent ?? 0;
    // On the first build the profile hasn't been laid out yet, so there is
    // no overlap to read until after this frame.
    _onOverlapChanged();
  }

  void _onOverlapChanged() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final overlap = _overlapHandle?.layoutExtent ?? 0;
      if (mounted && overlap != _overlap) setState(() => _overlap = overlap);
    });
  }

  @override
  void dispose() {
    widget.refresh?.remove(_askWishesAgain);
    ProfileGlobeFocus.request.removeListener(_onFocusRequest);
    _overlapHandle?.removeListener(_onOverlapChanged);
    _reselect?.cancel();
    _globeController.dispose();
    _unsubscribe();
    super.dispose();
  }

  // The travel data, kept here and subscribed to once. The streams used to be
  // created inside build, so every rebuild — any data change, the header
  // collapsing — closed the database queries and opened them again.
  final _subscriptions = <StreamSubscription<Object?>>[];
  Map<String, int> _visited = const {};
  List<({double lat, double lng, String? name})> _postPoints = const [];
  List<({double lat, double lng, String? name})> _storyPoints = const [];

  /// The posts' pins with their pictures (the photos on the globe).
  List<TravelPin> _pins = const [];

  /// Posts' and stories' pins together. Rebuilt only when one of them
  /// changes, so the globe sees the same list until then and keeps what it
  /// worked out from it.
  List<({double lat, double lng, String? name})> _points = const [];

  /// The person's wishlist as the server shows it to the viewer: its posts'
  /// pins (newest first), their places as the globe takes them, and how
  /// many are in each region.
  List<TravelPin> _wishes = const [];
  List<({double lat, double lng, String? name})> _wishPoints = const [];
  Map<String, int> _wishRegions = const {};

  /// The wishlist's (asked again on its own), and a refresh waiting for its
  /// answer.
  StreamSubscription<TravelMap>? _wishSub;
  Completer<void>? _wishAsked;

  /// The globe flies back to its opening view when the Profile tab is
  /// tapped again, as the profile itself goes back to its top.
  final _globeController = GlobeController();
  StreamSubscription<int>? _reselect;

  @override
  void initState() {
    super.initState();
    _subscribe();
    widget.refresh?.add(_askWishesAgain);
    _reselect = TabReselect.taps.where((tab) => tab == 4).listen((_) {
      // Only on the tab's own profile, at the root of the tab.
      if (mounted && (ModalRoute.of(context)?.isFirst ?? false)) {
        _globeController.reset();
      }
    });
    // A wish just made: shown where it is (once this is built, for one
    // asked for before).
    ProfileGlobeFocus.request.addListener(_onFocusRequest);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onFocusRequest());
  }

  /// A spot asked for ([ProfileGlobeFocus]): on the Profile tab's own
  /// profile, its globe tab brought forward and the globe flown there.
  void _onFocusRequest() {
    if (!mounted || ProfileGlobeFocus.request.value == null) return;
    final own = widget.userId == context.read<AppBloc>().state.user.id;
    if (!own || !(ModalRoute.of(context)?.isFirst ?? false)) return;
    final spot = ProfileGlobeFocus.take()!;
    DefaultTabController.maybeOf(context)?.animateTo(0);
    _flyTo(spot);
  }

  /// Flies the globe to [spot] once it is laid out (it may only just have
  /// been built), trying for [frames] more frames at most.
  void _flyTo(({double lat, double lng}) spot, [int frames = 120]) {
    if (!mounted) return;
    if (_globeController.isLaidOut) {
      _globeController.flyToPin(spot.lat, spot.lng);
      return;
    }
    if (frames <= 0) return;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _flyTo(spot, frames - 1))
      ..scheduleFrame();
  }

  @override
  void didUpdateWidget(covariant UserProfileTravelMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refresh != widget.refresh) {
      oldWidget.refresh?.remove(_askWishesAgain);
      widget.refresh?.add(_askWishesAgain);
    }
    if (oldWidget.userId == widget.userId) return;
    _unsubscribe();
    _visited = const {};
    _postPoints = const [];
    _storyPoints = const [];
    _pins = const [];
    _points = const [];
    _wishes = const [];
    _wishPoints = const [];
    _wishRegions = const {};
    _subscribe();
  }

  void _subscribe() {
    final posts = context.read<PostsRepository>();
    final userId = widget.userId;
    // Stories switched off: no story pins, nor their regions, nor their
    // queries.
    final stories = AppFeatures.isOn(AppFeature.stories);
    // Errors leave the last data in place, as the StreamBuilders did.
    void ignore(Object _) {}
    // The queries run again on any change to posts or stories, anyone's:
    // the same answer again changes nothing (the globe isn't built anew).
    _subscriptions.addAll([
      // Story pins are counted in here too, by the region saved with each pin.
      posts.visitedRegionCountsOf(userId: userId, withStories: stories).listen((
        visited,
      ) {
        if (mapEquals(visited, _visited)) return;
        setState(() => _visited = visited);
      }, onError: ignore),
      // The posts' pins, each with its picture: the globe's pins and the
      // photos on them.
      posts.postPinsOf(userId: userId).listen((pins) {
        if (listEquals(pins, _pins)) return;
        final points = [
          for (final pin in pins) (lat: pin.lat, lng: pin.lng, name: pin.name),
        ];
        setState(() {
          _pins = pins;
          // Only a picture changed (an upload finished): the globe keeps
          // its pins, and what it worked out from them.
          if (!listEquals(points, _postPoints)) {
            _postPoints = points;
            _points = [..._postPoints, ..._storyPoints];
          }
        });
      }, onError: ignore),
      // Story locations also drop a pin — and they persist here even after
      // the 24h story has expired.
      if (stories)
        posts.storyPointsOf(userId: userId).listen((points) {
          if (listEquals(points, _storyPoints)) return;
          setState(() {
            _storyPoints = points;
            _points = [..._postPoints, ..._storyPoints];
          });
        }, onError: ignore),
    ]);
    _wishSub = _watchWishes();
  }

  /// The wishlist (switched off: none, nor its asking). The server's answer,
  /// asked again whenever the person's wishlist changes on the phone.
  StreamSubscription<TravelMap>? _watchWishes() {
    if (!AppFeatures.isOn(AppFeature.wishlist)) return null;
    return context
        .read<PostsRepository>()
        .wishlistGlobeOf(userId: widget.userId)
        .listen(
          (wishes) {
            _wishesIn();
            final points = wishes.postPoints;
            final samePoints = listEquals(points, _wishPoints);
            final sameRegions = mapEquals(wishes.regions, _wishRegions);
            if (samePoints && sameRegions && listEquals(wishes.pins, _wishes)) {
              return;
            }
            setState(() {
              _wishes = wishes.pins;
              // The same again: the globe keeps what it worked out from them.
              if (!samePoints) _wishPoints = points;
              if (!sameRegions) _wishRegions = wishes.regions;
            });
          },
          // The last answer stays.
          onError: (Object _) => _wishesIn(),
        );
  }

  /// The profile refreshed: the wishlist asked of the server again (someone
  /// else's is otherwise asked once). Done once it answers.
  Future<void> _askWishesAgain() {
    if (!mounted || !AppFeatures.isOn(AppFeature.wishlist)) {
      return Future.value();
    }
    _wishesIn();
    unawaited(_wishSub?.cancel());
    final asked = _wishAsked = Completer<void>();
    _wishSub = _watchWishes();
    return asked.future;
  }

  /// An answer (or a failure): a refresh waiting for it is done.
  void _wishesIn() {
    final asked = _wishAsked;
    _wishAsked = null;
    if (asked != null && !asked.isCompleted) asked.complete();
  }

  void _unsubscribe() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    unawaited(_wishSub?.cancel());
    _wishSub = null;
    _wishesIn();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    // The globe draws the region polygons, so they must be in memory first.
    // `load()` caches, so this resolves instantly after the first call.
    return FutureBuilder<void>(
      future: _geoReady,
      builder: (context, _) => _buildMap(context),
    );
  }

  Widget _buildMap(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(UserProfileTravelMap._inset),
      // Fills whatever the tab gives it, header collapsed or not.
      child: Stack(
        children: [
          Positioned.fill(child: _globe(context)),
          Positioned(
            top:
                math.max(0, _overlap - UserProfileTravelMap._inset) +
                AppSpacing.sm,
            left: AppSpacing.sm,
            child: TravelCountBadge(visited: _visited),
          ),
        ],
      ),
    );
  }

  Widget _globe(BuildContext context) {
    return ProfilePhotoGlobe(
      userId: widget.userId,
      controller: _globeController,
      visitedCounts: _visited,
      points: _points,
      pins: _pins,
      wishes: _wishes,
      wishPoints: _wishPoints,
      wishRegions: _wishRegions,
      viewerId: context.read<AppBloc>().state.user.id,
      grownTop: UserProfileTravelMap._belowCount,
      padding: EdgeInsets.only(
        top: math.max(0, _overlap - UserProfileTravelMap._inset),
        // The floating bottom bar covers the bottom of the tab.
        bottom: math.max(
          0,
          NavBarInset.of(context) - UserProfileTravelMap._inset,
        ),
      ),
      onTargetTap: (target) => LocationPostsPage.push(
        context,
        userId: widget.userId,
        regionIso: target.region.iso,
        // Localized to the app language (matches the map labels).
        regionName: target.region.localizedDisplayName(
          Localizations.localeOf(context).languageCode,
        ),
        // The name the author gave this spot — the heading of the
        // page, since "Magic city bogi" is what they remember,
        // not the province it happens to fall in. User content —
        // never translated.
        placeName: target.point?.name,
        countryName: target.region.localizedCountryName(
          Localizations.localeOf(context).languageCode,
        ),
        scope: target.point == null
            ? LocationPostsScope.region
            : LocationPostsScope.point,
        lat: target.point?.lat,
        lng: target.point?.lng,
      ),
    );
  }
}

/// "5 countries · 12 regions" over the globe: how much someone has travelled,
/// which the map alone didn't say. The regions are those the globe colours;
/// their countries are counted once each. Nothing until there is one. Over
/// the profile's globe and the new feed's (there, "· 28 locations" too, and
/// on Home "· 7 wishlists").
class TravelCountBadge extends StatelessWidget {
  const TravelCountBadge({
    required this.visited,
    this.locations,
    this.wishlists,
    this.maxWidth = double.infinity,
    super.key,
  });

  final Map<String, int> visited;

  /// Their locations (every post put on a place), last; none while there
  /// are none (or not yet known).
  final int? locations;

  /// How many posts are on their wishlist, after their locations; none
  /// while there are none (or not yet known).
  final int? wishlists;

  /// At most this wide (what the globe leaves): a longer line ends in "…".
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    if (visited.isEmpty) return const SizedBox.shrink();
    final (:countries, :regions) = travelCounts(visited);
    final l10n = context.l10n;
    return IgnorePointer(
      child: Container(
        constraints: BoxConstraints(maxWidth: maxWidth),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: AppColors.black.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          [
            l10n.countriesCountText(countries),
            l10n.regionsCountText(regions),
            if (locations case final locations? when locations > 0)
              l10n.locationsCountText(locations),
            if (wishlists case final wishlists? when wishlists > 0)
              l10n.wishlistsCountText(wishlists),
          ].join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.labelLarge?.copyWith(
            color: AppColors.white,
            fontWeight: AppFontWeight.semiBold,
          ),
        ),
      ),
    );
  }
}

/// How many countries and regions [visited] (the regions the travel globe
/// colours, by ISO 3166-2 code) covers; each country counted once.
@visibleForTesting
({int countries, int regions}) travelCounts(Map<String, int> visited) => (
  countries: {
    for (final iso in visited.keys)
      GeoRegions.instance.regionByIso(iso)?.countryCode ?? iso.split('-').first,
  }.length,
  regions: visited.length,
);
