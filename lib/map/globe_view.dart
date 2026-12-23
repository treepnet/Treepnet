import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui show Picture, PictureRecorder;

import 'package:app_ui/app_ui.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, setEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:treepnet/app/features/app_features.dart';
import 'package:treepnet/map/geo_regions.dart';
import 'package:treepnet/map/geo_point.dart';
import 'package:treepnet/map/map_style.dart';
import 'package:treepnet/map/world_levels.dart';
import 'package:treepnet/navigation/view/nav_bar_inset.dart';

/// The travel map drawn as a rotatable 3D globe.
///
/// What a tap on the map landed on.
///
/// [region] is always present — a pin only exists inside one. [point] is set
/// only when the tap actually hit a pin, which is what lets the caller show
/// "posts from this spot" rather than the whole region.
class TravelMapTarget {
  const TravelMapTarget({required this.region, this.point});

  /// The region under the tap.
  final GeoRegion region;

  /// The pin that was hit, if any.
  final ({double lat, double lng, String? name})? point;
}

/// Orthographic projection, painted by hand: every ring is converted once to
/// unit vectors on the sphere, so a frame is a couple of dot products per point
/// — no trig. The far side of a filled ring is walked around the rim, which
/// keeps it closed. Each layer is decimated to a few levels of detail, picked
/// by the on-screen scale, and rings outside the visible cap are culled.
///
/// The name and border thresholds mirror the old flat map, so the globe shows the
/// same things at the same scale: province borders, then country and province
/// names. On the travel map a region's pins merge into one until zoomed in.
///
/// The globe claims every pointer that lands on it, so dragging it never
/// scrolls the page underneath.
///
/// One globe stands in for each flat map — the profile map and onboarding
/// (the old flat map, [GlobeLook.travelMap]) and the post location picker
/// ([GlobeLook.picker]) — and copies the rules of the one it replaces.
class GlobeView extends StatefulWidget {
  const GlobeView({
    required this.visitedCounts,
    this.points = const [],
    this.look = GlobeLook.travelMap,
    this.onTargetTap,
    this.tapAnyRegion = false,
    this.onPinTap,
    this.wishPoints = const [],
    this.wishRegions = const {},
    this.wishesApart = false,
    this.onWishTap,
    this.focusBounds,
    this.focusToken = 0,
    this.focusMaxZoom = 6,
    this.viewerId,
    this.initialCenter,
    this.initialZoom,
    this.controller,
    this.faceTravels = false,
    this.showButtons = true,
    this.claimTap,
    this.borderRadius = 16,
    this.padding = EdgeInsets.zero,
    this.starry = false,
    super.key,
  });

  /// ISO 3166-2 region code -> post count (same input as the old flat map).
  final Map<String, int> visitedCounts;

  /// Post / story pins.
  final List<({double lat, double lng, String? name})> points;

  /// Which flat map this globe replaces.
  final GlobeLook look;

  /// [GlobeLook.travelMap]: called for a tap on a pin — or on any region when
  /// [tapAnyRegion] (onboarding), as on the old flat map.
  final ValueSetter<TravelMapTarget>? onTargetTap;

  /// Report taps on any region, visited or not (the old flat map's `tapAnyRegion`).
  final bool tapAnyRegion;

  /// [GlobeLook.picker]: called for a tap on one of the pins.
  final ValueSetter<({double lat, double lng, String? name})>? onPinTap;

  /// The places of the posts on the person's wishlist: a pin each in its own
  /// look (a pin with a plus), under [points]' pins. Zoomed out, a region's
  /// merge into one, as [points]' do; in a region that has any of [points]
  /// only that one shows until they spread out. None count as visited.
  final List<({double lat, double lng, String? name})> wishPoints;

  /// How many of the wishlist's posts are in each region (ISO 3166-2): a
  /// region not in [visitedCounts] gets its border in the travel-map colour
  /// of that number; a coloured one stays as it is.
  final Map<String, int> wishRegions;

  /// The [wishPoints]' pins shown apart from [points]' all the time: none
  /// hidden in a region with any of [points] while zoomed out (Home's globe
  /// of a wish, its card on its pin).
  final bool wishesApart;

  /// A tap on one of the [wishPoints]' pins (on a region's merged one, its
  /// only spot; one of several spots flies in to them instead).
  final ValueSetter<({double lat, double lng, String? name})>? onWishTap;

  /// Where to look: applied on first load and whenever [focusToken] changes
  /// (the old flat map's `focusBounds`).
  final LatLngBounds? focusBounds;
  final int focusToken;

  /// Ceiling for a [focusBounds] fit, as a flat-map zoom level.
  final double focusMaxZoom;

  /// The signed-in account. The pins it opened (dimmed) are remembered for
  /// it alone: on a shared phone, what one account opened isn't "seen" for
  /// the next.
  final String? viewerId;

  /// The opening centre and flat-map zoom level, when not [focusBounds].
  /// Without a centre, the globe opens over the user's travels; without a
  /// zoom, whole.
  final ({double lat, double lng})? initialCenter;
  final double? initialZoom;

  /// Reads where the globe is looking and moves it (the location picker).
  final GlobeController? controller;

  /// Until the first touch, turn to face the travels when they arrive (they
  /// stream in after the globe is built). It used to spin as well, until the
  /// first touch: frames at 60 Hz even with the profile's Posts tab shown (a
  /// kept-alive tab's ticker isn't muted), draining the battery.
  final bool faceTravels;

  /// The +, − and "my location" buttons (the old flat map has them; the picker
  /// draws its own).
  final bool showButtons;

  /// Asked about each single tap (where it landed, in the globe's box) before
  /// the globe acts on it: true when what is over the globe used it — a post's
  /// photo tapped, a grown card shrunk by a tap off it (the feed's globes).
  /// The globe then opens nothing for it (and drops a single tap waiting to
  /// open), but still counts it as one tap of a double tap: a second tap
  /// right after it zooms, as ever.
  final bool Function(Offset at)? claimTap;

  final double borderRadius;

  /// Stars round the globe (Trends', which fills a whole page): faint ones
  /// on its grey ground that drift a little as the globe turns, so the space
  /// round it isn't empty. Without it, the plain ground.
  final bool starry;

  /// Parts of the globe's area that something else covers (the profile's
  /// pinned bar and tabs sit over the top of its tab). The globe is sized
  /// and centred in what is left, so nothing it shows hides underneath.
  final EdgeInsets padding;

  /// The whole globe's radius in a [size] panel with no [padding]: how big it
  /// opens without a zoom.
  static double wholeGlobeRadius(Size size) =>
      math.min(size.width, size.height) / 2 * _globeFill;

  /// How far above its spot a travel-map pin's icon starts.
  static const double pinIconTop = _pinIconTop;

  /// Builds every level of detail of the world now (the map loaded first),
  /// for golden tests: see [WorldLevels.buildAll].
  @visibleForTesting
  static Future<void> debugBuildAllLevels() => _GlobeData.levels.buildAll();

  /// Where the zoomed-out globe draws the pin of [point], one of [points]: a
  /// region's pins merge into one at their middle (see [_PinGroup]). The spot
  /// itself until the map data is in (nothing merges before), or out at sea.
  static ({double lat, double lng}) zoomedOutPinOf(
    List<({double lat, double lng, String? name})> points,
    ({double lat, double lng}) point,
  ) {
    final geo = GeoRegions.instance;
    final region = geo.isLoaded ? geo.regionAt(point.lng, point.lat) : null;
    if (region == null) return point;
    // One pin per spot, grouped by region as the scene groups them.
    final spots = <String>{};
    var sx = 0.0;
    var sy = 0.0;
    var sz = 0.0;
    for (final p in points) {
      if (!spots.add(_pinKey(p.lat, p.lng))) continue;
      if (!identical(geo.regionAt(p.lng, p.lat), region)) continue;
      final at = _Anchor(p.lng, p.lat);
      sx += at.x;
      sy += at.y;
      sz += at.z;
    }
    final len = math.sqrt(sx * sx + sy * sy + sz * sz);
    if (len < 1e-9) return point;
    return (
      lat: math.asin((sz / len).clamp(-1.0, 1.0)) / _deg,
      lng: math.atan2(sy, sx) / _deg,
    );
  }

  @override
  State<GlobeView> createState() => _GlobeViewState();
}

/// Which flat map a [GlobeView] stands in for. They draw pins and names a
/// little differently, and the globe copies whichever one it replaces.
enum GlobeLook {
  /// the old flat map: the profile map and onboarding. 26 px pins that dim once
  /// opened, names drawn over the pins.
  travelMap,

  /// The post location picker: 22 px pins drawn over the names.
  picker,
}

/// Drives a [GlobeView] from outside and reports where it is looking. Listeners
/// hear every camera move.
class GlobeController extends ChangeNotifier {
  _GlobeViewState? _view;

  /// The point under the centre of the globe.
  ({double lat, double lng}) get center {
    final cam = _view?._cam;
    return cam == null ? (lat: 0, lng: 0) : (lat: cam.lat, lng: cam.lon);
  }

  /// The current scale, as a flat-map zoom level.
  double get zoom => _view?._flatZoom ?? 3;

  /// Whether the globe is flying somewhere (a search result, a double tap):
  /// [center] is still on its way. Listeners hear when it lands.
  bool get flying => _view?._panTarget != null;

  /// Looks at [lat]/[lng], optionally at flat-map [zoom]. Instant unless
  /// [animate] — an instant move reaches listeners before this returns.
  void moveTo(double lat, double lng, {double? zoom, bool animate = false}) =>
      _view?._moveTo(lat, lng, flatZoom: zoom, animate: animate);

  /// Flies to [lat]/[lng], near enough that the pins there show each on its
  /// own (as a tap on a region's merged pin does), and no longer turns to
  /// face the person's travels when they arrive.
  void flyToPin(double lat, double lng) => _view?._flyToPin(lat, lng);

  /// Zooms by [levels] flat-map zoom levels (each one doubles the scale).
  void zoomBy(double levels) =>
      _view?._zoomBy(math.pow(2, levels).toDouble());

  /// Flies back to the opening view, as the "my location" button does.
  void reset() => _view?._reset();

  /// Fires on each frame the globe moves — a turn, a zoom, its pins
  /// spreading out or gathering in — for what follows a pin ([pinAt]).
  Listenable get frames => _frames;
  final _frames = _Frames();

  /// Where the globe draws the pin of [point] (one of its points) now: the
  /// foot of the pin, in the globe's own box. Merged into its region's pin
  /// while zoomed out, and sliding out of it as the pins spread, as drawn.
  /// Null round the back of the globe, or before it is laid out.
  Offset? pinAt(({double lat, double lng}) point) {
    final key = pinKeyOf(point);
    return pinsAt({key})[key];
  }

  /// [pinAt] for many pins at once (one pass over the globe's pins), by their
  /// [pinKeyOf] keys — worked out once by the caller, not on every frame; a
  /// pin round the back is not in the answer.
  Map<String, Offset> pinsAt(Set<String> keys) =>
      _view?._drawnPinsAt(keys) ?? const {};

  /// [pinsAt] for the wishlist's pins ([GlobeView.wishPoints]), by their
  /// [pinKeyOf] keys: none while only the person's own pin shows in their
  /// region (zoomed out).
  Map<String, Offset> wishPinsAt(Set<String> keys) =>
      _view?._drawnWishPinsAt(keys) ?? const {};

  /// The key [pinsAt] knows [point]'s pin by.
  static String pinKeyOf(({double lat, double lng}) point) =>
      _pinKey(point.lat, point.lng);

  /// Whether the globe has a size and its pins: [pinAt] can answer.
  bool get isLaidOut {
    final view = _view;
    return view != null && view._scene != null && !view._view.isEmpty;
  }

  @override
  void dispose() {
    _frames.dispose();
    super.dispose();
  }
}

/// [GlobeController.frames].
class _Frames extends ChangeNotifier {
  void fire() => notifyListeners();
}

/// The pins a viewer opened on the travel map, and how much each held then:
/// a pin stays white while it holds more posts + stories than when it was
/// last opened, and dims once opened (the old flat map's store and rules).
/// One per viewer, shared by every globe on screen. Each globe used to keep
/// a copy of its own: a pin opened on one stayed white on the next (a feed
/// shows many), and was dropped again when that one saved its stale copy.
class _SeenPins extends ChangeNotifier {
  /// [viewerId]'s store, loaded the first time it is asked for.
  factory _SeenPins.of(String? viewerId) =>
      _byViewer.putIfAbsent(viewerId ?? '', () => _SeenPins._(viewerId));

  _SeenPins._(this._viewerId) {
    unawaited(_load());
  }

  static final _byViewer = <String, _SeenPins>{};

  static const _legacyKey = 'treepnet_seen_map_pins'; // legacy List<String>

  /// The phone-wide store of before; the store is now per account
  /// ([_ownKey]).
  static const _sharedKey = 'treepnet_seen_map_counts'; // JSON {key: count}

  /// How many opened pins are remembered (the flat map's cap, lost in the
  /// move to the globe: the store grew without end).
  static const _max = 2000;

  final String? _viewerId;

  String get _ownKey => '$_sharedKey:${_viewerId ?? ''}';

  /// Pin key -> what it held when last opened; the last opened goes last.
  final _counts = <String, int>{};

  /// Legacy boolean "seen" keys written before counts were tracked. On first
  /// sight they are snapshotted to their current count ([seedLegacy]).
  final _legacy = <String>{};

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final legacy = prefs.getStringList(_legacyKey);
    final own = _ownKey;
    var raw = prefs.getString(own);
    // The phone-wide store of before: the first account to open the map
    // takes it over, and it goes.
    final shared = prefs.getString(_sharedKey);
    if (shared != null && _viewerId != null) {
      if (raw == null) {
        raw = shared;
        await prefs.setString(own, shared);
      }
      await prefs.remove(_sharedKey);
    }
    if (legacy != null) _legacy.addAll(legacy);
    if (raw != null && raw.isNotEmpty) {
      // Pins opened while this loaded stay the newest, at what they held.
      final opened = Map.of(_counts);
      _counts.clear();
      (json.decode(raw) as Map<String, dynamic>).forEach(
        (k, v) => _remember(k, (v as num).toInt()),
      );
      opened.forEach(_remember);
    }
    notifyListeners();
  }

  /// Remembers that pin [key] was opened holding [count]. The last opened
  /// goes last; past [_max] the longest-unopened drop off (they show as
  /// unseen again).
  void _remember(String key, int count) {
    _counts
      ..remove(key)
      ..[key] = count;
    while (_counts.length > _max) {
      _counts.remove(_counts.keys.first);
    }
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_ownKey, json.encode(_counts));
  }

  /// Whether pin [key], holding [count] now, was opened since it last grew.
  bool isSeen(String key, int count) {
    final seen = _counts[key];
    if (seen == null) return _legacy.contains(key);
    return seen >= count;
  }

  /// Pin [key] opened, holding [count]: it dims on every globe.
  void opened(String key, int count) {
    if (_counts[key] == count) return;
    _remember(key, count);
    _legacy.remove(key);
    notifyListeners();
    unawaited(_save());
  }

  /// Snapshots the legacy-seen pins among [pinCounts] (a scene's) to what
  /// they hold now, so they stay dimmed until something new arrives, and
  /// drops them from the legacy set. Nothing on screen changes, so no globe
  /// is told (this runs while one builds).
  void seedLegacy(Map<String, int> pinCounts) {
    if (_legacy.isEmpty) return;
    var changed = false;
    for (final MapEntry(:key, :value) in pinCounts.entries) {
      if (_legacy.remove(key) && !_counts.containsKey(key)) {
        _remember(key, value);
        changed = true;
      }
    }
    if (changed) unawaited(_save());
  }
}

const double _deg = math.pi / 180;
/// The furthest zoom-out: the whole globe at its opening size — further out
/// it only shrinks into a small ball.
const double _minZoom = 1;

/// At zoom 1 the globe spans this share of the visible area's shorter side,
/// leaving a margin for its glow.
const double _globeFill = 0.9;

/// Pixels per degree at a flat-map (Web Mercator) zoom level: 256 px tiles,
/// doubling each level.
double _ppdForFlat(double zoom) => 256 * math.pow(2, zoom) / 360;

/// Zoom-in ceiling, as on both flat maps (zoom 15).
const double _maxFlatZoom = 15;

// Scale (pixels per degree at the globe's centre) at which each layer appears.
// These are the flat map's zoom 3 / 4.5 / 5 thresholds, so both maps read alike.
const double _provincePpd = 5;

/// Province borders: their alpha on the whole globe, and the zoom (px/degree)
/// they start to brighten from towards [_provincePpd].
const double _farProvinceAlpha = 0.06;
const double _minPpdForProvinces = 2.5;

/// The flat map's furthest zoom-out (zoom 3).
const double _flatMinPpd = 5.7;
const double _provinceNamePpd = 16;

// Pin levels, counted in "+" taps from the whole globe (zoom 1; each tap
// doubles it): until the 4th tap a region's pins merge into one pin, from the
// 4th every pin shows, from the 5th with its name. The same on every globe.
const double _pinsSplitZoom = 16;
const double _pinNamesZoom = 32;

/// Whether [zoom] has reached [level] (a pinch can stop a hair short).
bool _atZoom(double zoom, double level) => zoom >= level * 0.999;

// Where each flat map's pin marker puts the icon and the name relative to the
// pin's point. The old flat map: a 96×62 marker centred on it, 24 px bottom padding,
// 26 px icon over the name — icon top 31 px above, name top 5 px above. The
// picker: 96×58, 22 px padding, 22 px icon — 29 and 7 px above.
const double _pinIconTop = 31;
const double _pinNameTop = 5;
const double _pickerPinIconTop = 29;
const double _pickerPinNameTop = 7;

/// The part of a [size] panel left visible by [padding] (never negative).
Rect _visibleRect(Size size, EdgeInsets padding) {
  final rect = padding.deflateRect(Offset.zero & size);
  return rect.width <= 0 || rect.height <= 0 ? Offset.zero & size : rect;
}

/// Decimation steps (degrees) for the levels of detail, coarsest first.
/// No 0.0 ("every point") level: the map file holds points to 0.01°, so it
/// was all but the 0.02 one again (242,455 vs 240,762 province points), kept
/// in memory for nothing.
const _steps = [0.8, 0.32, 0.13, 0.05, 0.02];

/// The coarsest level whose segments stay under ~2.5 px at [ppd].
double _stepFor(double ppd) {
  for (final s in _steps) {
    if (s * ppd <= 2.5) return s;
  }
  return _steps.last;
}

/// The stars behind the globe ([GlobeView.starry]), on its grey ground (the
/// app's): tiny dots, most white, some a little blue or warm, the brightest
/// with a faint halo, repeated in tiles. They drift as the globe turns, a
/// pixel a degree, and wrap round with it (a whole turn is a whole number of
/// tiles).
class _NightSky extends CustomPainter {
  _NightSky({required this.camera}) : super(repaint: camera);

  final _Camera camera;

  /// One tile's side: the stars on it repeat across the sky.
  static const double tile = 360;

  /// How far the sky drifts for a degree the globe turns.
  static const double _drift = 1;

  static final ui.Picture _stars = _drawStars();

  static ui.Picture _drawStars() {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    // The same sky each time.
    final random = math.Random(20261222);
    final paint = Paint();
    for (var i = 0; i < 120; i++) {
      final at = Offset(random.nextDouble() * tile, random.nextDouble() * tile);
      final bright = random.nextDouble() < 0.08;
      final radius = bright
          ? 1.1 + random.nextDouble() * 0.5
          : 0.4 + random.nextDouble() * 0.6;
      final alpha = bright
          ? 0.75 + random.nextDouble() * 0.25
          : 0.2 + random.nextDouble() * 0.5;
      final tint = random.nextDouble();
      final color = tint < 0.12
          ? const Color(0xFFC4DCFF)
          : tint < 0.2
          ? const Color(0xFFFFE9C8)
          : const Color(0xFFFFFFFF);
      if (bright) {
        paint.color = color.withValues(alpha: 0.1);
        canvas.drawCircle(at, radius * 3, paint);
      }
      paint.color = color.withValues(alpha: alpha);
      canvas.drawCircle(at, radius, paint);
    }
    return recorder.endRecording();
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..clipRect(Offset.zero & size);
    final dx = (-camera.lon * _drift) % tile;
    final dy = (camera.lat * _drift) % tile;
    for (var x = dx - tile; x < size.width; x += tile) {
      for (var y = dy - tile; y < size.height; y += tile) {
        canvas
          ..save()
          ..translate(x, y)
          ..drawPicture(_stars)
          ..restore();
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_NightSky oldDelegate) => oldDelegate.camera != camera;
}

/// Where the globe is looking. The painter listens to it, so a rotation frame
/// repaints the globe without rebuilding any widgets.
class _Camera extends ChangeNotifier {
  double lon = 0;
  double lat = 0;
  double zoom = 1;

  void changed() => notifyListeners();
}

class _GlobeViewState extends State<GlobeView>
    with TickerProviderStateMixin {
  final _cam = _Camera();
  /// Created on first use: a globe that never moves on its own never needs
  /// one — and creating it in [dispose] would look up an ancestor that is
  /// already gone.
  Ticker? _ticker;

  /// How far each region's pins have spread out of its merged pin: 0 merged,
  /// 1 every pin in its own place. Eased between the two when the zoom
  /// crosses [_pinsSplitZoom], so pins slide out instead of popping up.
  late final AnimationController _split = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
  );
  bool _splitOpen = false;
  Duration _lastTick = Duration.zero;
  Size _size = Size.zero;

  // Motion.
  late bool _faceTravels = widget.faceTravels;
  double _vLon = 0; // degrees per second
  double _vLat = 0;
  double? _zoomTarget;
  ({double lon, double lat})? _panTarget;

  // Pointers on the globe — handled by hand, see [build].
  final _pointers = <int, Offset>{};
  VelocityTracker? _velocity;
  double _pinchDistance = 0;
  double _pinchZoom = 1;
  Offset? _downAt;
  Duration _downTime = Duration.zero;
  bool _tapCandidate = false;
  Offset? _lastTapAt;
  Duration _lastTapTime = Duration.zero;
  Timer? _tapTimer;

  /// The region labels' warm-up, a moment after the globe opens.
  Timer? _labelsTimer;

  _GlobeScene? _scene;

  /// The opening view, once the globe has a size to frame it in; the "my
  /// location" button returns here (except on the profile, see [_reset]).
  ({double lon, double lat, double zoom})? _initialView;

  @override
  void initState() {
    super.initState();
    final c = _homeCenter();
    _cam
      ..lon = c.lon
      ..lat = c.lat
      ..addListener(_notifyController);
    widget.controller?._view = this;
    _cam.addListener(_syncSplit);
    _split.addListener(_onSplitFrame);
    if (widget.look == GlobeLook.travelMap) {
      _seen = _SeenPins.of(widget.viewerId)..addListener(_onSeenChanged);
    }
    // The two coarse levels, in the background, as soon as the map is in:
    // the whole-globe views need them first.
    unawaited(
      GeoRegions.instance.load().then((_) {
        if (mounted) _GlobeData.levels.prefetch([_steps[0], _steps[1]]);
      }),
    );
    // The region labels while the globe idles (their anchors and boxes were
    // computed when the map loaded).
    _labelsTimer = Timer(const Duration(milliseconds: 500), () {
      final geo = GeoRegions.instance;
      if (!mounted || !geo.isLoaded) return;
      _GlobeData.of(geo).regionLabels.length;
    });
  }

  @override
  void didUpdateWidget(covariant GlobeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      if (identical(oldWidget.controller?._view, this)) {
        oldWidget.controller?._view = null;
      }
      widget.controller?._view = this;
    }
    // A new focus request flies there (the old flat map's `focusToken`).
    final focus = widget.focusBounds;
    if (focus != null &&
        widget.focusToken != oldWidget.focusToken &&
        !_view.isEmpty) {
      final v = _fit(focus);
      _stopMotion();
      _panTarget = (lon: v.lon, lat: v.lat);
      _zoomTarget = v.zoom;
      _ensureTicking();
    }
    // The travel data streams in after the globe is built. Until the user
    // touches it, turn to face their travels once it arrives.
    final hadData =
        oldWidget.visitedCounts.isNotEmpty || oldWidget.points.isNotEmpty;
    final hasData = widget.visitedCounts.isNotEmpty || widget.points.isNotEmpty;
    if (_faceTravels && !hadData && hasData) {
      _panTarget = _homeCenter();
      _ensureTicking();
    }
  }

  @override
  void dispose() {
    _tapTimer?.cancel();
    _labelsTimer?.cancel();
    _seen?.removeListener(_onSeenChanged);
    if (identical(widget.controller?._view, this)) {
      widget.controller?._view = null;
    }
    _ticker?.dispose();
    _split.dispose();
    _cam.dispose();
    super.dispose();
  }

  void _notifyController() {
    widget.controller?.notifyListeners();
    widget.controller?._frames.fire();
  }

  /// The pins spread out or gather in a little more.
  void _onSplitFrame() => widget.controller?._frames.fire();

  /// Where the painter puts a point of the sphere now, in the globe's box
  /// (null round the back); null itself before the globe is laid out.
  Offset? Function(_Anchor p)? _projector() {
    final view = _view;
    if (view.isEmpty) return null;
    final r = _radius;
    final c = view.center;
    final l0 = _cam.lon * _deg;
    final p0 = _cam.lat * _deg;
    final cosL0 = math.cos(l0);
    final sinL0 = math.sin(l0);
    final cosP0 = math.cos(p0);
    final sinP0 = math.sin(p0);
    return (p) {
      final a = p.x * cosL0 + p.y * sinL0;
      if (sinP0 * p.z + cosP0 * a < 0.02) return null;
      return Offset(
        c.dx + r * (p.y * cosL0 - p.x * sinL0),
        c.dy - r * (cosP0 * p.z - sinP0 * a),
      );
    };
  }

  /// See [GlobeController.pinsAt]: one pass over the scene, by pin key, with
  /// the painter's own projection and pin merging (see [_GlobePainter.paint]),
  /// so what follows a pin stays on it to the pixel.
  Map<String, Offset> _drawnPinsAt(Set<String> wanted) =>
      _drawnAt(wanted, wishes: false);

  /// [_drawnPinsAt] for the wishlist's pins (see [GlobeController.wishPinsAt]).
  Map<String, Offset> _drawnWishPinsAt(Set<String> wanted) =>
      _drawnAt(wanted, wishes: true);

  Map<String, Offset> _drawnAt(Set<String> wanted, {required bool wishes}) {
    final scene = _scene;
    final project = _projector();
    final found = <String, Offset>{};
    if (scene == null || project == null || wanted.isEmpty) return found;
    final spread = Curves.easeOutCubic.transform(_split.value);
    // Each group: its pins, where they show merged, and where they spread
    // out from. A wishlist group sharing its region with the person's own
    // pins shows none merged (that pin alone shows), and spreads out from
    // theirs.
    final groups = wishes
        ? [
            for (final wish in scene.wishGroups)
              if (spread > 0 || wish.under == null)
                (pins: wish.pins.pins, at: wish.pins.at, from: wish.from),
          ]
        : [
            for (final group in scene.groups)
              (pins: group.pins, at: group.at, from: group.at),
          ];
    for (final group in groups) {
      Offset? merged;
      var mergedDone = false;
      for (final pin in group.pins) {
        if (!wanted.contains(pin.key)) continue;
        final Offset? at;
        if (spread >= 1) {
          at = project(pin.at);
        } else {
          if (!mergedDone) {
            merged = project(spread <= 0 ? group.at : group.from);
            mergedDone = true;
          }
          if (spread <= 0) {
            at = merged;
          } else {
            final own = project(pin.at);
            at = own == null
                ? null
                : merged == null
                ? own
                : Offset.lerp(merged, own, spread);
          }
        }
        if (at != null) found[pin.key] = at;
      }
    }
    return found;
  }

  /// Spreads the pins out (or gathers them in) as the zoom crosses
  /// [_pinsSplitZoom].
  void _syncSplit() {
    final open = _atZoom(_cam.zoom, _pinsSplitZoom);
    if (open == _splitOpen) return;
    _splitOpen = open;
    if (open) {
      unawaited(_split.forward());
    } else {
      unawaited(_split.reverse());
    }
  }

  /// Sets the opening view the first time the globe has a size — framing
  /// needs the size. Called from layout, so it changes fields only.
  void _applyInitialView() {
    if (_initialView != null || _view.isEmpty) return;
    // Listeners (the picker reads the centre as its spot) hear where the
    // globe opened once this frame is done.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _notifyController();
    });
    final focus = widget.focusBounds;
    final center = widget.initialCenter;
    if (focus != null) {
      _initialView = _fit(focus);
    } else if (center != null) {
      final zoom = widget.initialZoom;
      _initialView = (
        lon: center.lng,
        lat: center.lat,
        zoom: zoom == null ? _cam.zoom : _clampZoom(_zoomForFlat(zoom)),
      );
    } else {
      _initialView = (lon: _cam.lon, lat: _cam.lat, zoom: _cam.zoom);
      return;
    }
    final v = _initialView!;
    _cam
      ..lon = v.lon
      ..lat = v.lat
      ..zoom = v.zoom;
  }

  /// The view that frames [bounds] with a 16 px margin, no closer than
  /// [GlobeView.focusMaxZoom] — the old flat map's fit.
  ({double lon, double lat, double zoom}) _fit(LatLngBounds bounds) {
    final lat = (bounds.north + bounds.south) / 2;
    final lng = (bounds.east + bounds.west) / 2;
    final w = math.max(1e-6, (bounds.east - bounds.west) * math.cos(lat * _deg));
    final h = math.max(1e-6, bounds.north - bounds.south);
    final ppd = math.min(
      math.min((_view.width - 32) / w, (_view.height - 32) / h),
      _ppdForFlat(widget.focusMaxZoom),
    );
    return (lon: lng, lat: lat, zoom: _clampZoom(ppd / (_baseRadius * _deg)));
  }

  void _moveTo(
    double lat,
    double lng, {
    double? flatZoom,
    bool animate = false,
  }) {
    _stopMotion();
    final zoom = flatZoom == null ? null : _clampZoom(_zoomForFlat(flatZoom));
    if (animate) {
      _panTarget = (lon: lng, lat: lat);
      _zoomTarget = zoom;
      _ensureTicking();
      _cam.changed(); // listeners learn at once that a flight has begun
      return;
    }
    _cam
      ..lon = lng
      ..lat = lat;
    if (zoom != null) _cam.zoom = zoom;
    _normalize();
    _cam.changed();
  }

  /// Start over the user's own travels; Uzbekistan when there are none.
  ({double lon, double lat}) _homeCenter() {
    final geo = GeoRegions.instance;
    var sx = 0.0;
    var sy = 0.0;
    var sz = 0.0;
    void add(double lng, double lat) {
      final cl = math.cos(lat * _deg);
      sx += cl * math.cos(lng * _deg);
      sy += cl * math.sin(lng * _deg);
      sz += math.sin(lat * _deg);
    }

    for (final iso in widget.visitedCounts.keys) {
      final r = geo.regionByIso(iso);
      if (r != null) add(r.centroidLngLat.dx, r.centroidLngLat.dy);
    }
    for (final p in widget.points) {
      add(p.lng, p.lat);
    }
    final len = math.sqrt(sx * sx + sy * sy + sz * sz);
    if (len < 1e-6) return (lon: 64.5, lat: 41.3);
    return (lon: math.atan2(sy, sx) / _deg, lat: math.asin(sz / len) / _deg);
  }

  // --- animation ---------------------------------------------------------------

  void _ensureTicking() {
    final ticker = _ticker ??= createTicker(_tick);
    if (!ticker.isActive) {
      _lastTick = Duration.zero;
      ticker.start();
    }
  }

  void _tick(Duration elapsed) {
    final dt = _lastTick == Duration.zero
        ? 1 / 60
        : ((elapsed - _lastTick).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _lastTick = elapsed;
    final ppd = _ppd;
    var changed = false;

    final target = _panTarget;
    if (target != null) {
      final k = math.min(1.0, dt * 6);
      var dLon = target.lon - _cam.lon;
      if (dLon > 180) dLon -= 360;
      if (dLon < -180) dLon += 360;
      final dLat = target.lat - _cam.lat;
      _cam
        ..lon += dLon * k
        ..lat += dLat * k;
      // Within a pixel or so, land exactly on the target and end the flight.
      if ((dLon.abs() + dLat.abs()) * ppd < 1.5) {
        _cam
          ..lon = target.lon
          ..lat = target.lat;
        _panTarget = null;
      }
      changed = true;
    } else if ((_vLon.abs() + _vLat.abs()) * ppd > 15) {
      _cam
        ..lon += _vLon * dt
        ..lat += _vLat * dt;
      final f = math.pow(0.08, dt).toDouble(); // exponential friction
      _vLon *= f;
      _vLat *= f;
      changed = true;
    }

    final zt = _zoomTarget;
    if (zt != null) {
      // Ease in log space so every zoom step feels the same speed.
      _cam.zoom *= math.pow(zt / _cam.zoom, math.min(1.0, dt * 9)).toDouble();
      if ((zt / _cam.zoom - 1).abs() < 0.002) {
        _cam.zoom = zt;
        _zoomTarget = null;
      }
      changed = true;
    }

    if (changed) {
      _normalize();
      _cam.changed();
    } else {
      _ticker?.stop();
    }
  }

  void _normalize() {
    _cam
      ..lat = _cam.lat.clamp(-85.0, 85.0)
      ..lon = ((_cam.lon + 180) % 360 + 360) % 360 - 180;
  }

  // --- geometry ------------------------------------------------------------------

  /// The globe's radius at zoom 1: the whole globe, with a margin.
  /// The visible part of the globe's area ([GlobeView.padding] removed).
  Rect get _view => _visibleRect(_size, widget.padding);

  double get _baseRadius =>
      math.min(_view.width, _view.height) / 2 * _globeFill;

  double get _radius => _baseRadius * _cam.zoom;

  /// Pixels per degree of arc at the centre of the globe.
  double get _ppd => _radius * _deg;

  /// The globe zoom whose scale matches flat-map zoom level [flat].
  double _zoomForFlat(double flat) =>
      _baseRadius > 0 ? _ppdForFlat(flat) / (_baseRadius * _deg) : 1;

  /// The current scale as a flat-map zoom level.
  double get _flatZoom {
    final ppd = _ppd;
    return ppd > 0 ? math.log(ppd * 360 / 256) / math.ln2 : 3;
  }

  /// Out to the whole globe; in to the flat maps' ceiling.
  double _clampZoom(double zoom) {
    final max = _baseRadius > 0 ? _zoomForFlat(_maxFlatZoom) : 2000.0;
    return zoom.clamp(_minZoom, math.max(_minZoom, max));
  }

  /// Drags turn the globe about its axis. Zoomed in, a degree of longitude is
  /// only cos(lat) wide, so scale up to keep the spot under the finger; zoomed
  /// out, the plain spin feels more natural.
  double get _lonScale {
    final t = ((_cam.zoom - 1) / 2).clamp(0.0, 1.0);
    final s = 1 / math.max(0.1, math.cos(_cam.lat * _deg));
    return 1 + (s - 1) * t;
  }

  /// Screen point -> lon/lat (inverse orthographic), or null off the globe.
  ({double lng, double lat})? _unproject(Offset local) {
    final r = _radius;
    final c = _view.center;
    final x = (local.dx - c.dx) / r;
    final y = -(local.dy - c.dy) / r;
    final rho = math.sqrt(x * x + y * y);
    if (rho > 1) return null;
    final p0 = _cam.lat * _deg;
    if (rho < 1e-12) return (lng: _cam.lon, lat: _cam.lat);
    final cc = math.asin(rho);
    final sinC = math.sin(cc);
    final cosC = math.cos(cc);
    final lat = math.asin(cosC * math.sin(p0) + y * sinC * math.cos(p0) / rho);
    final lng =
        _cam.lon * _deg +
        math.atan2(
          x * sinC,
          rho * cosC * math.cos(p0) - y * sinC * math.sin(p0),
        );
    return (lng: lng / _deg, lat: lat / _deg);
  }

  Offset? _project(double lng, double lat) {
    final p0 = _cam.lat * _deg;
    final la = lat * _deg;
    final dl = lng * _deg - _cam.lon * _deg;
    final z =
        math.sin(p0) * math.sin(la) +
        math.cos(p0) * math.cos(la) * math.cos(dl);
    if (z < 0) return null;
    final r = _radius;
    final c = _view.center;
    final x = math.cos(la) * math.sin(dl);
    final y =
        math.cos(p0) * math.sin(la) -
        math.sin(p0) * math.cos(la) * math.cos(dl);
    return Offset(c.dx + r * x, c.dy - r * y);
  }

  // --- gestures ------------------------------------------------------------------
  //
  // Raw pointers rather than a GestureDetector: the profile page scrolls
  // vertically, and a scale recogniser only wins the gesture arena after a
  // 36 px slop — the page's vertical drag (18 px) won first, so dragging the
  // globe scrolled the whole profile instead. An EagerGestureRecognizer claims
  // every pointer that lands on the globe, and these handlers do the rest —
  // all but one going down where iOS's back swipe starts ([_leftToBackSwipe]).

  /// How wide iOS's back swipe is at the screen's leading edge (Flutter's
  /// Cupertino page: 20, or the safe area there if that is wider).
  static const double _backSwipeWidth = 20;

  /// A finger going down at the screen's leading edge, on an iPhone page that
  /// can go back: it is the back swipe's, not the globe's. The globe claims
  /// every touch on it, so a swipe back from someone's profile, which opens
  /// on the globe, turned the globe instead.
  bool _leftToBackSwipe(PointerDownEvent e) {
    if (!mounted || defaultTargetPlatform != TargetPlatform.iOS) return false;
    final route = ModalRoute.of(context);
    if (route is! PageRoute || !route.popGestureEnabled) return false;
    final padding = MediaQuery.paddingOf(context);
    return switch (Directionality.of(context)) {
      TextDirection.ltr =>
        e.position.dx < math.max(_backSwipeWidth, padding.left),
      TextDirection.rtl =>
        e.position.dx >
            MediaQuery.sizeOf(context).width -
                math.max(_backSwipeWidth, padding.right),
    };
  }

  void _stopMotion() {
    final wasFlying = _panTarget != null;
    _faceTravels = false;
    _vLon = 0;
    _vLat = 0;
    _panTarget = null;
    _zoomTarget = null;
    // A touch can cut a flight short without moving anything; still tell
    // listeners it is over (see [GlobeController.flying]).
    if (wasFlying) _cam.changed();
  }

  Offset get _focal {
    var sum = Offset.zero;
    for (final p in _pointers.values) {
      sum += p;
    }
    return sum / _pointers.length.toDouble();
  }

  void _startPinch() {
    final pts = _pointers.values.toList();
    _pinchDistance = (pts[0] - pts[1]).distance;
    _pinchZoom = _cam.zoom;
  }

  // A gesture outlives its globe when the globe is built anew under the
  // finger (a new map for it): what is left of it touches nothing.

  void _onPointerDown(PointerDownEvent e) {
    if (!mounted || _leftToBackSwipe(e)) return;
    _pointers[e.pointer] = e.localPosition;
    _stopMotion();
    if (_ticker?.isActive ?? false) _ticker!.stop();
    if (_pointers.length == 1) {
      _velocity = VelocityTracker.withKind(e.kind)
        ..addPosition(e.timeStamp, e.localPosition);
      _downAt = e.localPosition;
      _downTime = e.timeStamp;
      _tapCandidate = true;
    } else {
      _tapCandidate = false;
      _velocity = null;
      _startPinch();
    }
  }

  void _onPointerMove(PointerMoveEvent e) {
    if (!mounted) return;
    if (!_pointers.containsKey(e.pointer)) return;
    final before = _focal;
    final r0 = _radius;
    _pointers[e.pointer] = e.localPosition;
    final after = _focal;

    if (_pointers.length >= 2) {
      if (_pinchDistance > 0) {
        final pts = _pointers.values.toList();
        final distance = (pts[0] - pts[1]).distance;
        _cam.zoom = _clampZoom(_pinchZoom * distance / _pinchDistance);
        // Zoom about the fingers: keep the spot under them where it is.
        final r1 = _radius;
        final f = after - _view.center;
        _cam
          ..lon += (f.dx / r0 - f.dx / r1) / _deg * _lonScale
          ..lat -= (f.dy / r0 - f.dy / r1) / _deg;
      }
    } else {
      _velocity?.addPosition(e.timeStamp, e.localPosition);
      final down = _downAt;
      if (down != null && (e.localPosition - down).distance > kTouchSlop) {
        _tapCandidate = false;
      }
    }

    // Drag rotates: moving the surface right turns the view west, down turns
    // it north. Scaled by the radius so the finger stays on the same spot.
    final d = after - before;
    final r = _radius;
    _cam
      ..lon -= d.dx / r / _deg * _lonScale
      ..lat += d.dy / r / _deg;
    _normalize();
    _cam.changed();
  }

  void _onPointerEnd(PointerEvent e) {
    if (!mounted) return;
    if (_pointers.remove(e.pointer) == null) return;
    if (_pointers.length >= 2) {
      _startPinch();
      return;
    }
    if (_pointers.length == 1) {
      // Pinch over: the remaining finger keeps rotating, but never flings.
      _velocity = null;
      _downAt = null;
      return;
    }
    if (e is PointerUpEvent &&
        _tapCandidate &&
        e.timeStamp - _downTime < const Duration(milliseconds: 350)) {
      // Used by what is over the globe (a photo grown, a grown card shrunk
      // by it): still half of a double tap, but it opens nothing itself.
      final claimed = widget.claimTap?.call(e.localPosition) ?? false;
      _onTap(e.localPosition, e.timeStamp, open: !claimed);
    } else {
      final v = _velocity?.getVelocity().pixelsPerSecond;
      if (v != null && v.distance > 80) {
        final r = _radius;
        _vLon = -v.dx / r / _deg * _lonScale;
        _vLat = v.dy / r / _deg;
      }
    }
    _velocity = null;
    _ensureTicking();
  }

  void _onPointerSignal(PointerSignalEvent e) {
    if (!mounted || e is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(e, (event) {
      final scroll = event as PointerScrollEvent;
      _stopMotion();
      _zoomTarget = _clampZoom(
        _cam.zoom * math.pow(2, -scroll.scrollDelta.dy / 200),
      );
      _ensureTicking();
    });
  }

  /// A single tap opens what is under it ([open]: unless what is over the
  /// globe used it); it waits out the double-tap window first, since a
  /// double tap zooms instead.
  void _onTap(Offset at, Duration time, {bool open = true}) {
    final last = _lastTapAt;
    if (last != null &&
        time - _lastTapTime < kDoubleTapTimeout &&
        (at - last).distance < kDoubleTapSlop) {
      _tapTimer?.cancel();
      _lastTapAt = null;
      _zoomInAt(at);
      return;
    }
    _lastTapAt = at;
    _lastTapTime = time;
    _tapTimer?.cancel();
    // One waiting goes too: a grown card's tap off it isn't a pin's.
    if (!open) return;
    _tapTimer = Timer(kDoubleTapTimeout, () {
      _lastTapAt = null;
      if (mounted) _openAt(at);
    });
  }

  void _zoomInAt(Offset at) {
    final ll = _unproject(at);
    _stopMotion();
    if (ll != null) _panTarget = (lon: ll.lng, lat: ll.lat);
    _zoomTarget = _clampZoom(_cam.zoom * 2.2);
    _ensureTicking();
  }

  void _zoomBy(double factor) {
    // Quick repeated taps add up rather than restarting from mid-animation.
    final from = _zoomTarget ?? _cam.zoom;
    _stopMotion();
    _zoomTarget = _clampZoom(from * factor);
    _ensureTicking();
  }

  /// "My location": back to the opening view. The profile globe opens whole,
  /// over the user's travels, which may have loaded since — so it re-centres.
  void _reset() {
    _stopMotion();
    final v = _initialView;
    if (v != null &&
        (widget.focusBounds != null || widget.initialCenter != null)) {
      _panTarget = (lon: v.lon, lat: v.lat);
      _zoomTarget = v.zoom;
    } else {
      _panTarget = _homeCenter();
      _zoomTarget = 1;
    }
    _ensureTicking();
  }

  /// How near a tap must land (in logical pixels) to count as hitting a pin,
  /// measured to the pin's point — each flat map's own radius.
  double get _pinHitRadius => widget.look == GlobeLook.picker ? 28 : 24;

  /// The one of [items] nearest [at] on screen (each where [place] says)
  /// and how far it is from it; null when none is on the side facing you.
  (T, double)? _nearest<T extends Object>(
    Iterable<T> items,
    ({double lat, double lng}) Function(T item) place,
    Offset at,
  ) {
    T? best;
    var bestDistance = double.infinity;
    for (final item in items) {
      final p = place(item);
      final s = _project(p.lng, p.lat);
      if (s == null) continue;
      final d = (s - at).distance;
      if (d < bestDistance) {
        bestDistance = d;
        best = item;
      }
    }
    return best == null ? null : (best, bestDistance);
  }

  static ({double lat, double lng}) _pinPlace(_GlobePin pin) =>
      (lat: pin.point.lat, lng: pin.point.lng);

  static ({double lat, double lng}) _groupPlace(_PinGroup group) =>
      group.latLng;

  /// The pin nearest [at] within [_pinHitRadius], or null.
  _GlobePin? _pinAt(Offset at) {
    final scene = _scene;
    if (scene == null) return null;
    final hit = _nearest(scene.pins, _pinPlace, at);
    return hit != null && hit.$2 <= _pinHitRadius ? hit.$1 : null;
  }

  /// Whether each region's pins are merged into one (zoomed out).
  bool get _pinsMerged => !_atZoom(_cam.zoom, _pinsSplitZoom);

  /// A merged pin of several places flies in to where they show one by one;
  /// returns the single place of a one-pin region instead (or null on a miss).
  _GlobePin? _mergedPinAt(Offset at) {
    final group = _groupAt(at);
    if (group == null || group.pins.length == 1) return group?.pins.first;
    _flyInto(group);
    return null;
  }

  /// Flies in to where [group]'s pins show one by one.
  void _flyInto(_PinGroup group) {
    final c = group.latLng;
    _flyToPin(c.lat, c.lng);
  }

  void _flyToPin(double lat, double lng) {
    _stopMotion(); // and no turning to the travels after this
    _panTarget = (lon: lng, lat: lat);
    _zoomTarget = _clampZoom(math.max(_cam.zoom, _pinsSplitZoom));
    _ensureTicking();
    _cam.changed(); // listeners learn at once that a flight has begun
  }

  /// The merged pin nearest [at] within [_pinHitRadius], or null.
  _PinGroup? _groupAt(Offset at) {
    final scene = _scene;
    if (scene == null) return null;
    final hit = _nearest(scene.groups, _groupPlace, at);
    return hit != null && hit.$2 <= _pinHitRadius ? hit.$1 : null;
  }

  /// A tap on a wishlist pin opens its post ([GlobeView.onWishTap]); one on a
  /// region's merged one of several spots flies in to them. False when none
  /// is within [_pinHitRadius] of [at], or a pin of the person's own (drawn
  /// over them) is as near.
  bool _openWishAt(Offset at) {
    final onTap = widget.onWishTap;
    final scene = _scene;
    if (onTap == null || scene == null || scene.wishPins.isEmpty) return false;
    final merged = _pinsMerged;
    final List<_GlobePin> spots;
    final _PinGroup? group;
    final double distance;
    if (merged) {
      // Only the merged ones drawn: none in a region with pins of its own.
      final hit = _nearest(
        [
          for (final wish in scene.wishGroups)
            if (wish.under == null) wish.pins,
        ],
        _groupPlace,
        at,
      );
      if (hit == null) return false;
      group = hit.$1;
      spots = hit.$1.pins;
      distance = hit.$2;
    } else {
      final hit = _nearest(scene.wishPins, _pinPlace, at);
      if (hit == null) return false;
      group = null;
      spots = [hit.$1];
      distance = hit.$2;
    }
    if (distance > _pinHitRadius) return false;
    final own = merged
        ? _nearest(scene.groups, _groupPlace, at)
        : _nearest(scene.pins, _pinPlace, at);
    if (own != null && own.$2 <= distance) return false;
    if (spots.length == 1 || group == null) {
      onTap(spots.first.point);
    } else {
      _flyInto(group);
    }
    return true;
  }

  void _openAt(Offset at) {
    if (widget.look == GlobeLook.picker) {
      // The picker: tapping one of your existing places re-picks it.
      final hit = _pinsMerged ? _mergedPinAt(at) : _pinAt(at);
      if (hit != null) widget.onPinTap?.call(hit.point);
      return;
    }

    if (_openWishAt(at)) return;

    // the old flat map's rule: a pin wins; otherwise only onboarding
    // ([GlobeView.tapAnyRegion]) reports the region under the tap. On the
    // profile a bare tap on a province — even a visited one — does nothing;
    // its whole-region feed is reached from inside a pin's page.
    final onTap = widget.onTargetTap;
    final geo = GeoRegions.instance;
    final scene = _scene;
    if (onTap == null || !geo.isLoaded || scene == null) return;
    final hit = _pinsMerged ? _mergedPinAt(at) : _pinAt(at);
    final probe = hit == null
        ? _unproject(at)
        : (lng: hit.point.lng, lat: hit.point.lat);
    if (probe == null) return;
    final region = geo.regionAt(probe.lng, probe.lat);
    // Ocean: nothing under the tap.
    if (region == null) return;
    if (!widget.tapAnyRegion && hit == null) return;

    onTap(TravelMapTarget(region: region, point: hit?.point));
    if (hit == null) return;

    // Opening a pin shows all of its content, so catch its seen count up to
    // whatever it holds now. New posts/stories later push the count higher
    // and the pin goes white again.
    // Every globe showing it dims it at once (they share the store).
    // Switched off (seenPins), pins stay white and none is marked seen.
    if (AppFeatures.isOn(AppFeature.seenPins)) {
      _seen?.opened(hit.key, scene.pinCounts[hit.key] ?? 1);
    }
  }

  // --- pin seen-state -------------------------------------------------------------
  //
  // The old flat map's store and rules (see [_SeenPins]): one store per
  // viewer, shared by every globe on screen.

  /// [GlobeView.viewerId]'s opened pins (the travel map only).
  _SeenPins? _seen;

  /// The scene the legacy seen keys were last seeded against.
  _GlobeScene? _seededScene;

  void _onSeenChanged() {
    if (!mounted) return;
    // Re-seed against what just arrived.
    setState(() => _seededScene = null);
  }

  // --- build ---------------------------------------------------------------------

  _GlobeScene _sceneFor(String lang, String? fontFamily) {
    final s = _scene;
    if (s != null &&
        s.isFor(
          counts: widget.visitedCounts,
          points: widget.points,
          wishPoints: widget.wishPoints,
          wishRegions: widget.wishRegions,
          wishesApart: widget.wishesApart,
          look: widget.look,
          lang: lang,
          fontFamily: fontFamily,
        )) {
      return s;
    }
    return _scene = _GlobeScene.of(
      counts: widget.visitedCounts,
      points: widget.points,
      wishPoints: widget.wishPoints,
      wishRegions: widget.wishRegions,
      wishesApart: widget.wishesApart,
      look: widget.look,
      lang: lang,
      fontFamily: fontFamily,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scene = _sceneFor(
      Localizations.localeOf(context).languageCode,
      DefaultTextStyle.of(context).style.fontFamily,
    );
    // Only the old flat map dims opened pins; the picker's pins never change
    // colour. Nor any, the switch off (seenPins): all white.
    var seen = const <String>{};
    final store = AppFeatures.isOnIn(context, AppFeature.seenPins)
        ? _seen
        : null;
    if (store != null) {
      if (!identical(_seededScene, scene)) {
        _seededScene = scene;
        store.seedLegacy(scene.pinCounts);
      }
      seen = {
        for (final pin in scene.pins)
          if (store.isSeen(pin.key, scene.pinCounts[pin.key] ?? 0)) pin.key,
      };
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.borderRadius),
      child: ColoredBox(
        color: const Color(0xFF15181B),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (widget.starry)
              IgnorePointer(
                child: RepaintBoundary(
                  child: CustomPaint(painter: _NightSky(camera: _cam)),
                ),
              ),
            LayoutBuilder(
              builder: (context, constraints) {
                final size = constraints.biggest;
                if (size != _size && !_size.isEmpty) {
                  // Resized (a turn of the phone, split screen): what follows
                  // a pin moves with it now, not at the next turn.
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) _notifyController();
                  });
                }
                _size = size;
                _applyInitialView();
                final painted = RepaintBoundary(
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: _GlobePainter(
                      camera: _cam,
                      scene: scene,
                      seen: seen,
                      padding: widget.padding,
                      split: _split,
                    ),
                  ),
                );
                return RawGestureDetector(
                  behavior: HitTestBehavior.opaque,
                  gestures: <Type, GestureRecognizerFactory>{
                    _GlobeClaim:
                        GestureRecognizerFactoryWithHandlers<_GlobeClaim>(
                          () => _GlobeClaim(leaves: _leftToBackSwipe),
                          (_) {},
                        ),
                  },
                  child: Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: _onPointerDown,
                    onPointerMove: _onPointerMove,
                    onPointerUp: _onPointerEnd,
                    onPointerCancel: _onPointerEnd,
                    onPointerSignal: _onPointerSignal,
                    child: painted,
                  ),
                );
              },
            ),
            if (widget.showButtons)
              Positioned(
                right: GlobeButtons.inset,
                // Above what covers the bottom of the area (the profile's
                // floating bottom bar), as the globe itself is.
                bottom: GlobeButtons.inset + widget.padding.bottom,
                child: GlobeButtons._(
                  onZoomIn: () => _zoomBy(2),
                  onZoomOut: () => _zoomBy(0.5),
                  onReset: _reset,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Claims every pointer on the globe at once, as [EagerGestureRecognizer]
/// does (so the page never scrolls under a drag on it), but one that
/// [leaves] says is the page's.
class _GlobeClaim extends EagerGestureRecognizer {
  _GlobeClaim({required this.leaves});

  final bool Function(PointerDownEvent event) leaves;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      !leaves(event) && super.isPointerAllowed(event);
}

/// The globe's +, − and "my location" buttons, as [GlobeView.showButtons]
/// draws them in its bottom right corner, for a globe drawn without them
/// (showButtons false) that has things over it the buttons must stay above
/// (Trends' photos on their pins).
class GlobeButtons extends StatelessWidget {
  /// [controller]'s globe's buttons: each zoom a flat-map level (×2, ÷2), as
  /// the globe's own.
  GlobeButtons({required GlobeController controller, super.key})
    : onZoomIn = (() => controller.zoomBy(1)),
      onZoomOut = (() => controller.zoomBy(-1)),
      onReset = controller.reset;

  const GlobeButtons._({
    required this.onZoomIn,
    required this.onZoomOut,
    required this.onReset,
  });

  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;
  final VoidCallback onReset;

  /// Each button's side.
  static const double size = 36;

  /// The column's margin to the globe's right and bottom edges.
  static const double inset = 8;

  /// The column's distance from the bottom of a globe whose lowest [barCover]
  /// the floating bottom bar covers (up to the top of the bar's room, see
  /// [NavBarInset]): down by the bar, its last button beside the capsule, on
  /// the capsule's middle line. Wherever the bar is lifted to (over Android's
  /// three system buttons), the column goes with it, never under the phone's
  /// own buttons. No bar over it: [inset] above the globe's bottom.
  static double bottomBy(double barCover) => barCover > 0
      ? math.max(inset, barCover - NavBarInset.capsuleMiddle - size / 2)
      : inset;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _GlobeButton(icon: Icons.add, onTap: onZoomIn),
        const SizedBox(height: 8),
        _GlobeButton(icon: Icons.remove, onTap: onZoomOut),
        const SizedBox(height: 8),
        _GlobeButton(icon: Icons.my_location, onTap: onReset),
      ],
    );
  }
}

class _GlobeButton extends StatelessWidget {
  const _GlobeButton({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: 0.55),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: GlobeButtons.size,
          height: GlobeButtons.size,
          child: Icon(icon, size: 20, color: AppColors.white),
        ),
      ),
    );
  }
}

// --- data -------------------------------------------------------------------------

/// A point on the unit sphere.
class _Anchor {
  _Anchor(double lng, double lat)
    : x = math.cos(lat * _deg) * math.cos(lng * _deg),
      y = math.cos(lat * _deg) * math.sin(lng * _deg),
      z = math.sin(lat * _deg);

  _Anchor._unit(this.x, this.y, this.z);

  final double x;
  final double y;
  final double z;
}

/// One region's pins, drawn as a single pin while the travel-map globe is
/// zoomed out (see [_pinsSplitZoom]).
class _PinGroup {
  _PinGroup._(this.pins, this.at);

  /// Sits at the middle of its pins (their mean direction on the sphere).
  factory _PinGroup.of(List<_GlobePin> pins) {
    var sx = 0.0;
    var sy = 0.0;
    var sz = 0.0;
    for (final pin in pins) {
      sx += pin.at.x;
      sy += pin.at.y;
      sz += pin.at.z;
    }
    final len = math.sqrt(sx * sx + sy * sy + sz * sz);
    return _PinGroup._(
      pins,
      len < 1e-9 ? pins.first.at : _Anchor._unit(sx / len, sy / len, sz / len),
    );
  }

  final List<_GlobePin> pins;
  final _Anchor at;

  ({double lat, double lng}) get latLng => (
    lat: math.asin(at.z.clamp(-1.0, 1.0)) / _deg,
    lng: math.atan2(at.y, at.x) / _deg,
  );
}

/// A region's wishlist pins. Zoomed out they show as one, unless the region
/// has pins of the person's own ([under]): then only that one shows, and
/// they spread out from it.
class _WishGroup {
  _WishGroup(this.pins, this.under);

  final _PinGroup pins;
  final _PinGroup? under;

  /// Where the pins spread out from as the zoom crosses [_pinsSplitZoom].
  _Anchor get from => under?.at ?? pins.at;
}

/// The old flat map's pin key — also the seen-state key,
/// so both maps read and write the same entries.
String _pinKey(double lat, double lng) => '$lat,$lng';

class _GlobePin {
  _GlobePin(this.point, this.label)
    : key = _pinKey(point.lat, point.lng),
      at = _Anchor(point.lng, point.lat);

  /// The first post/story at this spot — what a tap opens, as on the flat map.
  final ({double lat, double lng, String? name}) point;
  final String key;
  final _Anchor at;

  /// The place name printed under the pin once zoomed in.
  String label;
}

class _CountryName {
  _CountryName(this.label) : at = _Anchor(label.center.dx, label.center.dy);

  final CountryLabel label;
  final _Anchor at;
}

class _RegionName {
  _RegionName(this.region, Rect bounds)
    : at = _Anchor(region.centroidLngLat.dx, region.centroidLngLat.dy),
      widthDeg = bounds.width * math.cos(region.centroidLngLat.dy * _deg),
      heightDeg = bounds.height;

  final GeoRegion region;
  final _Anchor at;

  /// On-sphere size of the region's bounding box, in degrees of arc.
  final double widthDeg;
  final double heightDeg;
}

/// Everything the painter needs that changes only with the data or language.
class _GlobeScene {
  _GlobeScene._({
    required this.counts,
    required this.points,
    required this.wishPoints,
    required this.wishRegions,
    required this.wishesApart,
    required this.look,
    required this.lang,
    required this.fontFamily,
    required this.geoLoaded,
    required this.visited,
    required this.pins,
    required this.groups,
    required this.wishBorders,
    required this.wishPins,
    required this.wishGroups,
    required this.pinCounts,
    required this.pinNames,
  });

  /// The scene of these travels: one built lately for the same data (the
  /// same lists, as the globes of one person's posts in a feed share them),
  /// or a new one.
  factory _GlobeScene.of({
    required Map<String, int> counts,
    required List<({double lat, double lng, String? name})> points,
    required List<({double lat, double lng, String? name})> wishPoints,
    required Map<String, int> wishRegions,
    required bool wishesApart,
    required GlobeLook look,
    required String lang,
    required String? fontFamily,
  }) {
    for (var i = _recent.length - 1; i >= 0; i--) {
      final scene = _recent[i];
      if (!scene.isFor(
        counts: counts,
        points: points,
        wishPoints: wishPoints,
        wishRegions: wishRegions,
        wishesApart: wishesApart,
        look: look,
        lang: lang,
        fontFamily: fontFamily,
      )) {
        continue;
      }
      _recent
        ..removeAt(i)
        ..add(scene);
      return scene;
    }
    final scene = _GlobeScene.build(
      counts: counts,
      points: points,
      wishPoints: wishPoints,
      wishRegions: wishRegions,
      wishesApart: wishesApart,
      look: look,
      lang: lang,
      fontFamily: fontFamily,
    );
    _recent.add(scene);
    if (_recent.length > _kept) _recent.removeAt(0);
    return scene;
  }

  factory _GlobeScene.build({
    required Map<String, int> counts,
    required List<({double lat, double lng, String? name})> points,
    required List<({double lat, double lng, String? name})> wishPoints,
    required Map<String, int> wishRegions,
    required bool wishesApart,
    required GlobeLook look,
    required String lang,
    required String? fontFamily,
  }) {
    final geo = GeoRegions.instance;
    final visited = <Color, List<_Layer>>{};
    final pins = <String, _GlobePin>{};
    final pinCounts = <String, int>{};
    final pinNames = <String>{};
    if (geo.isLoaded) {
      for (final e in counts.entries) {
        final region = geo.regionByIso(e.key);
        if (region == null) continue;
        visited
            .putIfAbsent(travelMapColorForCount(e.value), () => [])
            .add(_GlobeData.region(region));
      }
    }
    for (final p in points) {
      // The flat map draws one identical pin per post; posts from one spot
      // share a single pin here. As there, a tap opens the first point at the
      // spot, the label shown is the last one's, and the count (posts +
      // stories) drives the seen state. The picker prints the stored name
      // as-is; the old flat map localizes a name that is just the region's.
      final String label;
      if (look == GlobeLook.picker) {
        label = (p.name?.trim().isNotEmpty ?? false) ? p.name! : '';
      } else {
        label = geo.isLoaded ? _pinLabel(p, lang) : (p.name ?? '');
      }
      final key = _pinKey(p.lat, p.lng);
      pins.putIfAbsent(key, () => _GlobePin(p, label)).label = label;
      pinCounts[key] = (pinCounts[key] ?? 0) + 1;
      final name = p.name?.trim() ?? '';
      if (name.isNotEmpty) pinNames.add(name.toLowerCase());
    }
    // A region's pins merge while zoomed out. A pin outside every region
    // (out at sea) stays on its own.
    final byRegion = <String, List<_GlobePin>>{};
    for (final pin in pins.values) {
      final iso = geo.isLoaded
          ? geo.regionAt(pin.point.lng, pin.point.lat)?.iso
          : null;
      byRegion.putIfAbsent(iso ?? pin.key, () => []).add(pin);
    }
    final groups = {
      for (final MapEntry(:key, :value) in byRegion.entries)
        key: _PinGroup.of(value),
    };

    // The wishlist: a border round each region it has posts in that isn't
    // coloured, and a pin per spot, merged by region as the pins above.
    final wishBorders = <Color, List<_Layer>>{};
    if (geo.isLoaded) {
      for (final MapEntry(:key, :value) in wishRegions.entries) {
        if (value <= 0 || counts.containsKey(key)) continue;
        final region = geo.regionByIso(key);
        if (region == null) continue;
        wishBorders
            .putIfAbsent(travelMapColorForCount(value), () => [])
            .add(_GlobeData.region(region));
      }
    }
    final wishPins = <String, _GlobePin>{};
    for (final p in wishPoints) {
      final label = geo.isLoaded ? _pinLabel(p, lang) : (p.name ?? '');
      final key = _pinKey(p.lat, p.lng);
      wishPins.putIfAbsent(key, () => _GlobePin(p, label)).label = label;
      final name = p.name?.trim() ?? '';
      if (name.isNotEmpty) pinNames.add(name.toLowerCase());
    }
    final wishByRegion = <String, List<_GlobePin>>{};
    for (final pin in wishPins.values) {
      final iso = geo.isLoaded
          ? geo.regionAt(pin.point.lng, pin.point.lat)?.iso
          : null;
      wishByRegion.putIfAbsent(iso ?? pin.key, () => []).add(pin);
    }
    return _GlobeScene._(
      counts: counts,
      points: points,
      wishPoints: wishPoints,
      wishRegions: wishRegions,
      wishesApart: wishesApart,
      look: look,
      lang: lang,
      fontFamily: fontFamily,
      geoLoaded: geo.isLoaded,
      visited: visited,
      pins: pins.values.toList(),
      groups: groups.values.toList(),
      wishBorders: wishBorders,
      wishPins: wishPins.values.toList(),
      wishGroups: [
        for (final MapEntry(:key, :value) in wishByRegion.entries)
          _WishGroup(_PinGroup.of(value), wishesApart ? null : groups[key]),
      ],
      pinCounts: pinCounts,
      pinNames: pinNames,
    );
  }

  /// Scenes built lately, the last used last.
  static final _recent = <_GlobeScene>[];
  static const _kept = 8;

  /// Whether this scene shows these travels, as of the map data now.
  bool isFor({
    required Map<String, int> counts,
    required List<({double lat, double lng, String? name})> points,
    required List<({double lat, double lng, String? name})> wishPoints,
    required Map<String, int> wishRegions,
    required bool wishesApart,
    required GlobeLook look,
    required String lang,
    required String? fontFamily,
  }) =>
      this.look == look &&
      this.lang == lang &&
      this.fontFamily == fontFamily &&
      geoLoaded == GeoRegions.instance.isLoaded &&
      identical(this.counts, counts) &&
      identical(this.points, points) &&
      identical(this.wishPoints, wishPoints) &&
      identical(this.wishRegions, wishRegions) &&
      this.wishesApart == wishesApart;

  /// Same rule as the flat map: the author's own name for the spot, else the
  /// region it falls in, in the app language.
  static String _pinLabel(
    ({double lat, double lng, String? name}) p,
    String lang,
  ) {
    final typed = p.name?.trim() ?? '';
    final region = GeoRegions.instance.regionAt(p.lng, p.lat);
    // Any of the region's own names (in any language, e.g. a post added on
    // a region page) is no name of the author's: shown in the viewer's.
    if (region != null && (typed.isEmpty || region.isOwnName(typed))) {
      return region.localizedDisplayName(lang);
    }
    return typed;
  }

  final Map<String, int> counts;
  final List<({double lat, double lng, String? name})> points;
  final List<({double lat, double lng, String? name})> wishPoints;
  final Map<String, int> wishRegions;
  final bool wishesApart;
  final GlobeLook look;
  final String lang;
  final String? fontFamily;
  final bool geoLoaded;

  /// Visited regions grouped by their travel-map colour.
  final Map<Color, List<_Layer>> visited;
  final List<_GlobePin> pins;

  /// The pins by region, for the zoomed-out view.
  final List<_PinGroup> groups;

  /// The regions the wishlist has posts in and the person hasn't been to,
  /// by the colour of their border.
  final Map<Color, List<_Layer>> wishBorders;

  /// The wishlist's pins, one per spot.
  final List<_GlobePin> wishPins;

  /// The wishlist's pins by region, for the zoomed-out view.
  final List<_WishGroup> wishGroups;

  /// How many points (posts + stories) sit at each pin key.
  final Map<String, int> pinCounts;

  /// Lower-cased names the author gave their pins.
  final Set<String> pinNames;

  // A crisp 1px outline (four hard offset copies, no blur) — as on the flat map.
  static const _outline = <Shadow>[
    Shadow(color: AppColors.black, offset: Offset(0, 1)),
    Shadow(color: AppColors.black, offset: Offset(0, -1)),
    Shadow(color: AppColors.black, offset: Offset(1, 0)),
    Shadow(color: AppColors.black, offset: Offset(-1, 0)),
  ];

  late final countryStyle = TextStyle(
    fontFamily: fontFamily,
    color: AppColors.white,
    fontSize: 13,
    height: 1,
    fontWeight: FontWeight.w600,
    shadows: _outline,
  );

  late final provinceStyle = countryStyle.copyWith(
    color: const Color(0xFFDCE6FF),
  );

  late final pinNameStyle = TextStyle(
    fontFamily: fontFamily,
    color: AppColors.white,
    fontSize: 11,
    height: 1,
    // Heaviest label on the map: a place the user named outranks the
    // country/province names underneath it.
    fontWeight: FontWeight.w900,
    shadows: _outline,
  );

  static final pinGlyph = String.fromCharCode(Icons.location_on.codePoint);

  /// White while a pin holds content you haven't opened yet. Drawn over
  /// [pinBorderStyle], a black border a little thicker than the 1 px outline
  /// it had, so it stands out more.
  static final pinStyle = TextStyle(
    fontFamily: Icons.location_on.fontFamily,
    package: Icons.location_on.fontPackage,
    color: AppColors.white,
    fontSize: 26,
    height: 1,
  );

  /// A pin glyph stroked in [color]: the border drawn under a pin.
  static TextStyle _pinBorder(Color color, double fontSize, double width) =>
      TextStyle(
        fontFamily: Icons.location_on.fontFamily,
        package: Icons.location_on.fontPackage,
        fontSize: fontSize,
        height: 1,
        foreground: Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..strokeJoin = StrokeJoin.round
          ..color = color,
      );

  /// The black border under a white pin (1.5 px outside it).
  static final pinBorderStyle = _pinBorder(AppColors.black, 26, 3);

  /// The same under the location picker's smaller pin.
  static final pickerPinBorderStyle = _pinBorder(AppColors.black, 22, 3);

  /// Dimmed once you have opened everything behind it (the flat map's
  /// `_seenPinColor`). Drawn over [seenPinBorderStyle], which rings it in
  /// white: a dark pin on the dark globe was hard to see.
  static final seenPinStyle = pinStyle.copyWith(
    color: const Color(0xFF414141),
    shadows: const <Shadow>[],
  );

  /// The white border under a dimmed pin: the same glyph, stroked.
  static final seenPinBorderStyle = _pinBorder(AppColors.white, 26, 3);

  /// The location picker's smaller pin.
  static final pickerPinStyle = pinStyle.copyWith(fontSize: 22);

  /// A wishlist pin, around its point: the app's wishlist icon filled (a pin
  /// with a plus in a circle), as big as the pin glyph and with its point
  /// where that one's is.
  static final wishPin = () {
    // The icon's 24-unit box at the glyph's size (the glyph fills its em).
    const s = 26 / 24;
    // The glyph's point is at (12, 22) of its box: the icon's, at (10, 23),
    // goes there.
    const dx = -10 * s;
    const dy = -_pinIconTop + 22 * s - 23 * s;
    final icon = Path()
      ..fillType = PathFillType.evenOdd
      // The pin, cut round the badge.
      ..moveTo(17.86, 10.5)
      ..arcToPoint(
        const Offset(3.26, 13.31),
        radius: const Radius.circular(8),
        largeArc: true,
        clockwise: false,
      )
      ..lineTo(9.16, 22.54)
      ..arcToPoint(
        const Offset(10.84, 22.54),
        radius: const Radius.circular(1),
        clockwise: false,
      )
      ..lineTo(11.89, 20.91)
      ..arcToPoint(const Offset(17.86, 10.5), radius: const Radius.circular(7))
      ..close()
      // Its hole.
      ..addOval(Rect.fromCircle(center: const Offset(10, 9), radius: 2))
      // The badge, and the plus cut out of it.
      ..addOval(Rect.fromCircle(center: const Offset(18, 17.5), radius: 5.5))
      ..addPolygon(const [
        Offset(17, 14.1),
        Offset(19, 14.1),
        Offset(19, 16.5),
        Offset(21.4, 16.5),
        Offset(21.4, 18.5),
        Offset(19, 18.5),
        Offset(19, 20.9),
        Offset(17, 20.9),
        Offset(17, 18.5),
        Offset(14.6, 18.5),
        Offset(14.6, 16.5),
        Offset(17, 16.5),
      ], true);
    return icon.transform(
      Float64List.fromList([s, 0, 0, 0, 0, s, 0, 0, 0, 0, 1, 0, dx, dy, 0, 1]),
    );
  }();

  /// White, as the pins of the person's own.
  static final wishPinFill = Paint()..color = AppColors.white;

  /// The black border under it, as under theirs (1.5 px outside it).
  static final wishPinBorder = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3
    ..strokeJoin = StrokeJoin.round
    ..color = AppColors.black;
}

/// A set of lng/lat rings, put on the sphere lazily at each level of detail on
/// first use.
class _Layer {
  _Layer(this._rings);

  final List<List<Offset>> _rings;
  final _levels = <double, List<_SphereRing>>{};

  List<_SphereRing> at(double step) => _levels.putIfAbsent(step, () {
    final out = <_SphereRing>[];
    for (final ring in _rings) {
      final s = _SphereRing.fromLngLat(ring, step);
      if (s != null) out.add(s);
    }
    return out;
  });
}

/// The whole world on the sphere at one level of detail: country rings (land
/// and borders) and every region's rings (province borders).
class _WorldLevel {
  _WorldLevel(this.countries, this.provinces);

  final List<_SphereRing> countries;
  final List<_SphereRing> provinces;

  /// Builds the level for [step] in a background isolate, from the map file
  /// itself ([GeoRegions.geoBytes]): one 2 MB copy in, and the result comes
  /// back without copying (Isolate.run hands it over).
  static Future<_WorldLevel> inBackground(double step) {
    final bytes = GeoRegions.instance.geoBytes;
    if (bytes == null) return Future.error(StateError('Map not loaded'));
    return Isolate.run(() => _build(bytes, step));
  }

  static _WorldLevel _build(ByteData bytes, double step) {
    final rings = GeoRegions.readWorldRings(bytes);
    List<_SphereRing> onSphere(List<List<Offset>> list) => [
      for (final ring in list) ?_SphereRing.fromLngLat(ring, step),
    ];
    return _WorldLevel(onSphere(rings.countries), onSphere(rings.regions));
  }
}

/// The base geometry on the sphere, built once per session and shared.
class _GlobeData {
  _GlobeData._(this._geo);

  final GeoRegions _geo;

  /// The world's levels of detail, each built in the background on first
  /// need ([WorldLevels]); the painter repaints when one lands.
  static final levels = WorldLevels<_WorldLevel>(
    steps: _steps,
    build: _WorldLevel.inBackground,
  );

  late final countryLabels = [
    for (final label in _geo.countryLabels) _CountryName(label),
  ];

  late final regionLabels = _regionLabels();

  List<_RegionName> _regionLabels() {
    final out = <_RegionName>[];
    for (final region in _geo.allRegions) {
      final bounds = region.lngLatBounds;
      if (bounds != Rect.zero) out.add(_RegionName(region, bounds));
    }
    return out;
  }

  static _GlobeData? _instance;
  static final _regions = <String, _Layer>{};

  static _GlobeData of(GeoRegions geo) => _instance ??= _GlobeData._(geo);

  static _Layer region(GeoRegion region) =>
      _regions.putIfAbsent(region.iso, () => _Layer(region.rings));
}

/// One ring as unit vectors (x, y, z per point) plus the smallest spherical
/// cap around (cx, cy, cz) that holds it — used to cull whole rings.
class _SphereRing {
  _SphereRing(this.xyz, this.cx, this.cy, this.cz, this.cap);

  final Float32List xyz;
  final double cx;
  final double cy;
  final double cz;

  /// Angular radius of the smallest cap around (cx, cy, cz) holding the ring.
  final double cap;

  static _SphereRing? fromLngLat(List<Offset> ring, double minStepDeg) {
    if (ring.length < 3) return null;
    final out = <double>[];
    double? lastLng;
    double? lastLat;
    for (var i = 0; i < ring.length; i++) {
      final p = ring[i];
      if (lastLng != null && i != ring.length - 1) {
        final dLng = (p.dx - lastLng).abs() * math.cos(p.dy * _deg);
        if (dLng + (p.dy - lastLat!).abs() < minStepDeg) continue;
      }
      lastLng = p.dx;
      lastLat = p.dy;
      final la = p.dy * _deg;
      final lo = p.dx * _deg;
      final cl = math.cos(la);
      out
        ..add(cl * math.cos(lo))
        ..add(cl * math.sin(lo))
        ..add(math.sin(la));
    }
    if (out.length < 9) return null;
    var sx = 0.0;
    var sy = 0.0;
    var sz = 0.0;
    for (var i = 0; i < out.length; i += 3) {
      sx += out[i];
      sy += out[i + 1];
      sz += out[i + 2];
    }
    final len = math.sqrt(sx * sx + sy * sy + sz * sz);
    double cx;
    double cy;
    double cz;
    if (len < 1e-9) {
      cx = 1;
      cy = 0;
      cz = 0;
    } else {
      cx = sx / len;
      cy = sy / len;
      cz = sz / len;
    }
    var minDot = 1.0;
    for (var i = 0; i < out.length; i += 3) {
      final d = out[i] * cx + out[i + 1] * cy + out[i + 2] * cz;
      if (d < minDot) minDot = d;
    }
    final cap = len < 1e-9 ? math.pi : math.acos(minDot.clamp(-1.0, 1.0));
    return _SphereRing(Float32List.fromList(out), cx, cy, cz, cap);
  }
}

// --- painter ----------------------------------------------------------------------

class _GlobePainter extends CustomPainter {
  _GlobePainter({
    required this.camera,
    required this.scene,
    required this.seen,
    required this.padding,
    this.split,
  }) : super(
         // A level of detail that finishes building repaints too.
         repaint: Listenable.merge([camera, split, _GlobeData.levels]),
       );

  final _Camera camera;
  final _GlobeScene scene;

  /// Keys of the pins whose content has all been opened (drawn dimmed).
  final Set<String> seen;

  /// See [GlobeView.padding].
  final EdgeInsets padding;

  /// See [_GlobeViewState._split].
  final Animation<double>? split;

  static Float64List _buf = Float64List(4096);

  // Laid-out labels, reused across frames.
  static final _texts = <String, TextPainter>{};

  static TextPainter _text(
    String text,
    TextStyle style, {
    double maxWidth = double.infinity,
  }) {
    final key = '${style.hashCode}|$maxWidth|$text';
    return _texts[key] ??= TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: maxWidth.isFinite ? '…' : null,
    )..layout(maxWidth: maxWidth);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    // Trim the label cache between frames, never mid-paint: a disposed
    // painter must not be drawn.
    if (_texts.length > 4000) {
      for (final t in _texts.values) {
        t.dispose();
      }
      _texts.clear();
    }
    final view = _visibleRect(size, padding);
    final c = view.center;
    final r =
        math.min(view.width, view.height) / 2 * _globeFill * camera.zoom;
    final ppd = r * _deg;
    final l0 = camera.lon * _deg;
    final p0 = camera.lat * _deg;
    final cosL0 = math.cos(l0);
    final sinL0 = math.sin(l0);
    final cosP0 = math.cos(p0);
    final sinP0 = math.sin(p0);
    final vx = cosP0 * cosL0;
    final vy = cosP0 * sinL0;
    final vz = sinP0;

    // Half-angle of the sphere that can reach the viewport (smaller zoomed in),
    // from the panel corner farthest from the globe's centre.
    var halfDiag = 0.0;
    for (final corner in [
      Offset.zero,
      size.topRight(Offset.zero),
      size.bottomLeft(Offset.zero),
      size.bottomRight(Offset.zero),
    ]) {
      halfDiag = math.max(halfDiag, (corner - c).distance);
    }
    final visAngle = r > halfDiag ? math.asin(halfDiag / r) : math.pi / 2;
    // Zoomed in far enough, the disc covers the whole panel: no edge to draw,
    // no glow and no clip (a blur or clip that size would be very costly).
    final edgeVisible = r < halfDiag;

    final globe = Rect.fromCircle(center: c, radius: r);
    final ocean = Paint()
      ..shader = const RadialGradient(
        center: Alignment(-0.35, -0.4),
        radius: 1.1,
        colors: [
          Color(0xFF3E464E),
          MapColors.oceanColor,
          Color(0xFF181B1E),
        ],
        stops: [0, 0.55, 1],
      ).createShader(globe);

    if (edgeVisible) {
      // Atmosphere glow, then the ocean with a soft light from the upper left.
      canvas
        ..drawCircle(
          c,
          r * 1.015,
          Paint()
            ..color = const Color(0x6658A6FF)
            ..maskFilter = MaskFilter.blur(BlurStyle.outer, r * 0.06),
        )
        ..drawCircle(c, r, ocean)
        ..save()
        ..clipPath(Path()..addOval(globe));
    } else {
      canvas.drawRect(Offset.zero & size, ocean);
    }

    /// Whether [ring] can't touch the screen: wholly on the far side, or
    /// outside the cap the viewport can see.
    bool culled(_SphereRing ring) {
      final d = ring.cx * vx + ring.cy * vy + ring.cz * vz;
      if (ring.cap < math.pi / 2 && d < -math.sin(ring.cap)) return true;
      if (visAngle + ring.cap < math.pi && d < math.cos(visAngle + ring.cap)) {
        return true;
      }
      return false;
    }

    /// Adds [ring] to an [area] to fill and/or an [outline] to stroke.
    ///
    /// The fill must stay closed, so the part behind the horizon is walked
    /// around the rim: each far-side point goes to the rim in its own
    /// direction, with rim points in between when two of them are far apart.
    /// (Joining them straight cut chords across the visible side — long
    /// lines and wedges over the ocean.) The outline just lifts the pen
    /// behind the horizon, so no border is drawn along the rim.
    void addRing(_SphereRing ring, {Path? area, Path? outline}) {
      if (culled(ring)) return;
      final xyz = ring.xyz;
      var n = 0;
      var anyVisible = false;
      var pen = false;
      var behind = false;
      var lastAngle = 0.0;
      void put(double x, double y) {
        if (_buf.length < n + 2) {
          _buf = Float64List(_buf.length * 2)..setRange(0, n, _buf);
        }
        _buf[n++] = x;
        _buf[n++] = y;
      }

      for (var i = 0; i < xyz.length; i += 3) {
        final x0 = xyz[i];
        final y0 = xyz[i + 1];
        final z0 = xyz[i + 2];
        final a = x0 * cosL0 + y0 * sinL0;
        final x = y0 * cosL0 - x0 * sinL0;
        final y = cosP0 * z0 - sinP0 * a;
        final z = sinP0 * z0 + cosP0 * a;
        if (z >= 0) {
          anyVisible = true;
          behind = false;
          final sx = c.dx + r * x;
          final sy = c.dy - r * y;
          if (area != null) put(sx, sy);
          if (outline != null) {
            if (pen) {
              outline.lineTo(sx, sy);
            } else {
              outline.moveTo(sx, sy);
              pen = true;
            }
          }
          continue;
        }
        pen = false;
        if (area == null) continue;
        final angle = math.atan2(y, x);
        if (behind) {
          // The shorter way round — right for any path that doesn't cross
          // the exact point opposite the view.
          var d = angle - lastAngle;
          if (d > math.pi) d -= 2 * math.pi;
          if (d < -math.pi) d += 2 * math.pi;
          final steps = (d.abs() / 0.1).floor();
          for (var k = 1; k <= steps; k++) {
            final t = lastAngle + d * k / (steps + 1);
            put(c.dx + r * math.cos(t), c.dy - r * math.sin(t));
          }
        }
        put(c.dx + r * math.cos(angle), c.dy - r * math.sin(angle));
        behind = true;
        lastAngle = angle;
      }
      // A ring wholly behind would only trace the rim (and could wrap the
      // whole globe), so it adds nothing.
      if (area == null || !anyVisible || n < 6) return;
      area.moveTo(_buf[0], _buf[1]);
      for (var j = 2; j < n; j += 2) {
        area.lineTo(_buf[j], _buf[j + 1]);
      }
      area.close();
    }

    // Screen position of an anchor, written to (px, py); returns its depth
    // (above 0 on the near side).
    var px = 0.0;
    var py = 0.0;
    double project(_Anchor p) {
      final a = p.x * cosL0 + p.y * sinL0;
      px = c.dx + r * (p.y * cosL0 - p.x * sinL0);
      py = c.dy - r * (cosP0 * p.z - sinP0 * a);
      return sinP0 * p.z + cosP0 * a;
    }

    bool onScreen(double margin) =>
        px > -margin &&
        py > -margin &&
        px < size.width + margin &&
        py < size.height + margin;

    // Graticule every 30° — faint, under the land; it's what reads as a globe
    // over the open ocean. Only at globe scale.
    if (ppd < 40) {
      final grid = Path();
      for (var lo = -180; lo < 180; lo += 30) {
        _addLine(grid, [
          for (var la = -90; la <= 90; la += 3)
            Offset(lo.toDouble(), la.toDouble()),
        ], c, r, cosL0, sinL0, cosP0, sinP0);
      }
      for (var la = -60; la <= 60; la += 30) {
        _addLine(grid, [
          for (var lo = -180; lo <= 180; lo += 3)
            Offset(lo.toDouble(), la.toDouble()),
        ], c, r, cosL0, sinL0, cosP0, sinP0);
      }
      canvas.drawPath(
        grid,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.6
          ..color = const Color(0x14FFFFFF),
      );
    }

    final step = _stepFor(ppd);
    final data = scene.geoLoaded ? _GlobeData.of(GeoRegions.instance) : null;

    // The level for this zoom, or the closest one built while it's built in
    // the background (null only in the moment before the first one lands).
    final level = data == null ? null : _GlobeData.levels.at(step);
    if (data != null && level != null) {
      // Land.
      final land = Path();
      final borders = Path();
      for (final ring in level.countries) {
        if (ring.cap * r < 0.6) continue; // smaller than a pixel
        addRing(ring, area: land, outline: borders);
      }
      // The flat map's country style (MapBaseLayers: dark land, 1.1 px white
      // border), softened only below its zoom range, where the whole globe
      // shows and full-strength borders would crowd it.
      final b = ((ppd - 3) / (_flatMinPpd - 3)).clamp(0.0, 1.0);
      canvas
        ..drawPath(land, Paint()..color = MapColors.landColor)
        ..drawPath(
          borders,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.6 + 0.5 * b
            ..color = MapColors.countryBorderColor.withValues(
              alpha: 0.55 + 0.45 * b,
            ),
        );

      // Province borders over the country lines (as on the flat map): faint
      // on the whole globe, full at its province zoom. They were left out
      // below 3.5 px/degree to spare the strokes, and the whole-globe view
      // (about 3 on a phone) lost them: the countries showed empty. Below
      // 2.5 they had already faded to nothing on smaller screens.
      final t = ((ppd - _minPpdForProvinces) /
              (_provincePpd - _minPpdForProvinces))
          .clamp(0.0, 1.0);
      final provinces = Path();
      for (final ring in level.provinces) {
        if (ring.cap * r < 1.5) continue;
        addRing(ring, outline: provinces);
      }
      canvas.drawPath(
        provinces,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.6
          ..color = MapColors.provinceBorderColor.withValues(
            alpha: _farProvinceAlpha + (0.25 - _farProvinceAlpha) * t,
          ),
      );
    }

    // Visited regions in the travel-map colour bands. Finer than the base so
    // small regions (a city) still show at globe scale.
    final visitedStep = math.min(step, 0.05);
    for (final entry in scene.visited.entries) {
      final area = Path();
      final outline = Path();
      for (final layer in entry.value) {
        for (final ring in layer.at(visitedStep)) {
          addRing(ring, area: area, outline: outline);
        }
      }
      // The flat map's style: 85% fill, 1 px white border.
      canvas
        ..drawPath(area, Paint()..color = entry.key.withValues(alpha: 0.85))
        ..drawPath(
          outline,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = AppColors.white,
        );
    }

    // The regions the wishlist has posts in and the person hasn't been to:
    // only their border, in the travel-map colour of how many there are.
    for (final entry in scene.wishBorders.entries) {
      final outline = Path();
      for (final layer in entry.value) {
        for (final ring in layer.at(visitedStep)) {
          addRing(ring, outline: outline);
        }
      }
      canvas.drawPath(
        outline,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round
          ..color = entry.key,
      );
    }

    // Pins and names, in the replaced map's layer order — the old flat map puts
    // its names over its pins, the picker its pins over its names. Every pin,
    // place name, country and province name is drawn, overlapping or not,
    // exactly as there.
    final picker = scene.look == GlobeLook.picker;

    // Pins: that map's pin icon at every zoom. Each region's pins merge into
    // one until zoomed in (see [_pinsSplitZoom]), then slide apart; their
    // names show further in.
    void drawPins() {
      final glyph = _text(
        _GlobeScene.pinGlyph,
        picker ? _GlobeScene.pickerPinStyle : _GlobeScene.pinStyle,
      );
      final seenGlyph = _text(_GlobeScene.pinGlyph, _GlobeScene.seenPinStyle);
      final border = _text(
        _GlobeScene.pinGlyph,
        picker ? _GlobeScene.pickerPinBorderStyle : _GlobeScene.pinBorderStyle,
      );
      final seenBorder = _text(
        _GlobeScene.pinGlyph,
        _GlobeScene.seenPinBorderStyle,
      );
      final iconTop = picker ? _pickerPinIconTop : _pinIconTop;
      final nameTop = picker ? _pickerPinNameTop : _pinNameTop;
      void drawIcon(Offset at, {required bool dimmed}) {
        final g = dimmed ? seenGlyph : glyph;
        final topLeft = at.translate(-g.width / 2, -iconTop);
        // The border first (white round a dimmed pin, black round a white
        // one), the pin over it.
        (dimmed ? seenBorder : border).paint(canvas, topLeft);
        g.paint(canvas, topLeft);
      }

      // A wishlist pin: its own shape, white over a black border as the
      // others (never dimmed).
      void drawWish(Offset at) {
        canvas
          ..save()
          ..translate(at.dx, at.dy)
          ..drawPath(_GlobeScene.wishPin, _GlobeScene.wishPinBorder)
          ..drawPath(_GlobeScene.wishPin, _GlobeScene.wishPinFill)
          ..restore();
      }

      final spread = Curves.easeOutCubic.transform(split?.value ?? 1);
      final names = _atZoom(camera.zoom, _pinNamesZoom);
      // The wishlist's pins first, under the person's own.
      for (final wish in scene.wishGroups) {
        if (spread <= 0) {
          // A region's as one, where it has no pins of the person's own.
          if (wish.under != null) continue;
          if (project(wish.pins.at) < 0.02 || !onScreen(60)) continue;
          drawWish(Offset(px, py));
          continue;
        }
        // Each one sliding out from where its region's pin was to its own
        // place, then there.
        final fromVisible = spread < 1 && project(wish.from) >= 0.02;
        final from = Offset(px, py);
        for (final pin in wish.pins.pins) {
          if (project(pin.at) < 0.02) continue;
          final to = Offset(px, py);
          final at = fromVisible ? Offset.lerp(from, to, spread)! : to;
          px = at.dx;
          py = at.dy;
          if (!onScreen(60)) continue;
          drawWish(at);
          if (spread < 1 || !names || pin.label.isEmpty) continue;
          final tp = _text(pin.label, scene.pinNameStyle, maxWidth: 96);
          tp.paint(canvas, at.translate(-tp.width / 2, -nameTop));
        }
      }

      if (spread <= 0) {
        // One pin per region, dimmed only once all of its pins are.
        for (final group in scene.groups) {
          if (project(group.at) < 0.02 || !onScreen(60)) continue;
          drawIcon(
            Offset(px, py),
            dimmed: group.pins.every((pin) => seen.contains(pin.key)),
          );
        }
        return;
      }
      if (spread < 1) {
        // Mid-way: each pin slides between its region's merged pin and its
        // own place. Dimmed pins go first, so while they still overlap the
        // stack reads white whenever any of them is.
        for (final group in scene.groups) {
          final groupVisible = project(group.at) >= 0.02;
          final from = Offset(px, py);
          for (final dimmedPass in const [true, false]) {
            for (final pin in group.pins) {
              final dimmed = seen.contains(pin.key);
              if (dimmed != dimmedPass) continue;
              if (project(pin.at) < 0.02) continue;
              final to = Offset(px, py);
              final at = groupVisible ? Offset.lerp(from, to, spread)! : to;
              px = at.dx;
              py = at.dy;
              if (!onScreen(60)) continue;
              drawIcon(at, dimmed: dimmed);
            }
          }
        }
        return;
      }
      for (final pin in scene.pins) {
        if (project(pin.at) < 0.02 || !onScreen(60)) continue;
        final at = Offset(px, py);
        drawIcon(at, dimmed: seen.contains(pin.key));
        if (!names || pin.label.isEmpty) continue;
        final tp = _text(pin.label, scene.pinNameStyle, maxWidth: 96);
        tp.paint(canvas, at.translate(-tp.width / 2, -nameTop));
      }
    }

    // The flat map's FittedBox label: centred on [at], shrunk (never grown) to
    // fit a [w]×[h] box.
    void drawName(String text, Offset at, double w, double h, TextStyle style) {
      final tp = _text(text, style);
      if (tp.width <= 0 || tp.height <= 0) return;
      final s = math.min(1.0, math.min(w / tp.width, h / tp.height));
      canvas
        ..save()
        ..translate(at.dx, at.dy)
        ..scale(s);
      tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
      canvas.restore();
    }

    void drawNames() {
      if (data == null) return;
      final lang = scene.lang;
      // Country names: appear once the country is wide enough on screen.
      for (final name in data.countryLabels) {
        final span = name.label.spanDeg * ppd;
        if (span < 55 || span > 900) continue;
        // Away from the rim, where the globe's edge would clip the word.
        if (project(name.at) < 0.4 || !onScreen(0)) continue;
        drawName(
          name.label.localizedName(lang).toUpperCase(),
          Offset(px, py),
          span.clamp(40, 150),
          (span * 0.5).clamp(16, 44),
          scene.countryStyle,
        );
      }

      // Province names: only when zoomed in, sized to each province.
      if (ppd < _provinceNamePpd) return;
      for (final name in data.regionLabels) {
        final w = name.widthDeg * ppd;
        if (w < 42) continue;
        if (project(name.at) < 0.4 || !onScreen(0)) continue;
        final region = name.region;
        // As on the old flat map: a pin named after its province would print the same
        // word twice, so that province gets the suffix too. The picker
        // always prints the display name (matching its search).
        final clashesWithPin =
            !picker &&
            !region.sharesNameWithCity &&
            (scene.pinNames.contains(region.name.trim().toLowerCase()) ||
                region.name.trim().toLowerCase() ==
                    region.countryName.trim().toLowerCase());
        final label = clashesWithPin
            ? (lang == 'ru'
                  ? '${region.localizedName(lang)} (регион)'
                  : '${region.localizedName(lang)} Region')
            : region.localizedDisplayName(lang);
        drawName(
          label,
          Offset(px, py),
          w.clamp(36, 140),
          (name.heightDeg * ppd * 0.7).clamp(14, 34),
          scene.provinceStyle,
        );
      }
    }

    if (picker) {
      drawNames();
      drawPins();
    } else {
      drawPins();
      drawNames();
    }

    if (edgeVisible) {
      canvas
        ..restore()
        // Sphere shading + rim on top.
        ..drawCircle(
          c,
          r,
          Paint()
            ..shader = const RadialGradient(
              center: Alignment(-0.4, -0.45),
              radius: 1.15,
              colors: [Color(0x14FFFFFF), Color(0x00000000), Color(0x73000000)],
              stops: [0, 0.5, 1],
            ).createShader(globe),
        )
        ..drawCircle(
          c,
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = const Color(0x2EFFFFFF),
        );
    }
  }

  /// A grid line through [lngLat]; the pen lifts behind the horizon.
  static void _addLine(
    Path path,
    List<Offset> lngLat,
    Offset c,
    double r,
    double cosL0,
    double sinL0,
    double cosP0,
    double sinP0,
  ) {
    var pen = false;
    for (final p in lngLat) {
      final la = p.dy * _deg;
      final lo = p.dx * _deg;
      final cl = math.cos(la);
      final x0 = cl * math.cos(lo);
      final y0 = cl * math.sin(lo);
      final z0 = math.sin(la);
      final a = x0 * cosL0 + y0 * sinL0;
      final z = sinP0 * z0 + cosP0 * a;
      if (z < 0) {
        pen = false;
        continue;
      }
      final x = c.dx + r * (y0 * cosL0 - x0 * sinL0);
      final y = c.dy - r * (cosP0 * z0 - sinP0 * a);
      if (pen) {
        path.lineTo(x, y);
      } else {
        path.moveTo(x, y);
        pen = true;
      }
    }
  }

  @override
  bool shouldRepaint(_GlobePainter old) =>
      !identical(old.camera, camera) ||
      !identical(old.scene, scene) ||
      !setEquals(old.seen, seen) ||
      old.padding != padding ||
      !identical(old.split, split);
}
