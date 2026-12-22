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
import 'package:treepnet/user_profile/widgets/profile_photo_globe.dart';

/// Profile tab showing the user's "travel map": every ISO 3166-2 region they
/// have posted from is highlighted on an interactive globe, each post's
/// small photo on its pin as on Trends' Maps tab ([ProfilePhotoGlobe]).
///
/// The map fills the tab. It used to be pinned to a fixed height at the top,
/// which left dead space underneath once the profile header collapsed and the
/// tab grew.
class UserProfileTravelMap extends StatefulWidget {
  const UserProfileTravelMap({required this.userId, super.key});

  /// Breathing room so the map doesn't touch the panel edges.
  static const _inset = 5.0;

  /// How far down the globe's visible part a grown photo starts, at least:
  /// below the travel count in its top left corner (a [AppSpacing.sm] down,
  /// its label and padding about 28 tall), with as much again under it.
  static const _belowCount = AppSpacing.sm + 28 + AppSpacing.sm;

  final String userId;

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

  /// The globe flies back to its opening view when the Profile tab is
  /// tapped again, as the profile itself goes back to its top.
  final _globeController = GlobeController();
  StreamSubscription<int>? _reselect;

  @override
  void initState() {
    super.initState();
    _subscribe();
    _reselect = TabReselect.taps.where((tab) => tab == 4).listen((_) {
      // Only on the tab's own profile, at the root of the tab.
      if (mounted && (ModalRoute.of(context)?.isFirst ?? false)) {
        _globeController.reset();
      }
    });
  }

  @override
  void didUpdateWidget(covariant UserProfileTravelMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userId == widget.userId) return;
    _unsubscribe();
    _visited = const {};
    _postPoints = const [];
    _storyPoints = const [];
    _pins = const [];
    _points = const [];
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
  }

  void _unsubscribe() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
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
/// the profile's globe and the new feed's.
class TravelCountBadge extends StatelessWidget {
  const TravelCountBadge({required this.visited, super.key});

  final Map<String, int> visited;

  @override
  Widget build(BuildContext context) {
    if (visited.isEmpty) return const SizedBox.shrink();
    final (:countries, :regions) = travelCounts(visited);
    final l10n = context.l10n;
    return IgnorePointer(
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: AppColors.black.withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Text(
          '${l10n.countriesCountText(countries)} · '
          '${l10n.regionsCountText(regions)}',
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
