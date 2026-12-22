import 'package:database_client/src/travel_map.dart' show pinPhotos;

/// A post on Trends' globe: its spot, its small photo (`thumb`), whose it
/// is (`userId`) and how many photos it has (`photos`).
typedef TrendsPin = ({
  String postId,
  String userId,
  double lat,
  double lng,
  String? name,
  String? thumb,
  int photos,
});

/// What Trends' globe shows, from the server (`trends_globe`): every post
/// the user may see that has a spot, the most popular first, and the
/// regions coloured — region iso to how many of those posts are there.
class TrendsGlobe {
  /// The globe of [regions] and [pins].
  const TrendsGlobe({required this.regions, required this.pins});

  /// From the `trends_globe` row.
  factory TrendsGlobe.fromRow(Map<String, dynamic> row) {
    final regions = <String, int>{};
    final rawRegions = row['regions'];
    if (rawRegions is Map) {
      for (final MapEntry(:key, :value) in rawRegions.entries) {
        if (value is num) regions[key.toString()] = value.toInt();
      }
    }
    final pins = <TrendsPin>[];
    final rawPins = row['points'];
    if (rawPins is List) {
      for (final p in rawPins.whereType<Map<dynamic, dynamic>>()) {
        final postId = p['post_id'];
        final userId = p['user_id'];
        final lat = p['lat'];
        final lng = p['lng'];
        if (postId is! String || userId is! String) continue;
        if (lat is! num || lng is! num) continue;
        final name = p['name'];
        final thumb = p['thumb'];
        pins.add((
          postId: postId,
          userId: userId,
          lat: lat.toDouble(),
          lng: lng.toDouble(),
          name: name is String ? name : null,
          thumb: thumb is String && thumb.isNotEmpty ? thumb : null,
          photos: pinPhotos(p['photos']),
        ));
      }
    }
    return TrendsGlobe(regions: regions, pins: pins);
  }

  /// No posts, no regions (none the user may see, or none asked for yet).
  static const empty = TrendsGlobe(regions: {}, pins: []);

  /// Region iso to how many posts are there.
  final Map<String, int> regions;

  /// The most popular first.
  final List<TrendsPin> pins;

  /// The pins as the globe takes them: the same list each time (a new one
  /// would have the globe build its scene again).
  List<({double lat, double lng, String? name})> get points =>
      _points[this] ??= List.unmodifiable([
        for (final pin in pins) (lat: pin.lat, lng: pin.lng, name: pin.name),
      ]);

  static final _points =
      Expando<List<({double lat, double lng, String? name})>>();
}
