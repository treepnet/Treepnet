// The globe's scene is private to it: read here through `dynamic`.
// ignore_for_file: avoid_dynamic_calls

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:treepnet/app/features/app_features.dart';
import 'package:treepnet/map/geo_regions.dart';
import 'package:treepnet/map/globe_view.dart';
import 'package:treepnet/map/map_style.dart';

typedef _Point = ({double lat, double lng, String? name});

/// The wishlist on the travel globe: a pin per spot, a region's merged into
/// one while zoomed out — hidden under the person's own pin in a region that
/// has one — a tap opening its post, and a border round each region the
/// person hasn't been to, in the colour of how many wishlist posts are there.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async => GeoRegions.instance.load());

  setUp(() => SharedPreferences.setMockInitialValues({}));

  // Two spots in one region (Moscow), far enough apart to tap one by one
  // once the pins spread out.
  const _Point moscow = (lat: 55.75, lng: 37.62, name: 'Red Square');
  const _Point troitsk = (lat: 55.45, lng: 37.25, name: null);
  // Two in a big region (Navoiy): apart even before they spread out.
  const _Point navoiy = (lat: 40.10, lng: 65.38, name: null);
  const _Point desert = (lat: 42.2, lng: 63.0, name: null);
  const _Point tashkent = (lat: 41.31, lng: 69.28, name: null);

  String isoOf(_Point p) => GeoRegions.instance.regionAt(p.lng, p.lat)!.iso;

  late GlobeController controller;
  late List<_Point> wished;
  late List<TravelMapTarget> opened;

  Future<void> pump(
    WidgetTester tester, {
    required _Point center,
    Map<String, int> visited = const {},
    List<_Point> points = const [],
    List<_Point> wishPoints = const [],
    Map<String, int> wishRegions = const {},
    bool wishesApart = false,
  }) async {
    controller = GlobeController();
    addTearDown(controller.dispose);
    wished = [];
    opened = [];
    await tester.pumpWidget(
      AppFeaturesScope(
        child: MaterialApp(
          home: Center(
            child: SizedBox.square(
              dimension: 400,
              child: GlobeView(
                visitedCounts: visited,
                points: points,
                wishPoints: wishPoints,
                wishRegions: wishRegions,
                wishesApart: wishesApart,
                viewerId: 'viewer',
                controller: controller,
                initialCenter: (lat: center.lat, lng: center.lng),
                onTargetTap: opened.add,
                onWishTap: wished.add,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  /// A tap on the middle of the globe, and long enough for it to count as
  /// one (not half of a double tap).
  Future<void> tapMiddle(WidgetTester tester) async {
    await tester.tapAt(tester.getCenter(find.byType(GlobeView)));
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// Until a zoom or a flight and the pins spreading out are done (a frame
  /// moves them on by a 20th of a second at most).
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 120; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  /// Looks at [point], at the zoom it is at.
  Future<void> look(WidgetTester tester, _Point point) async {
    controller.moveTo(point.lat, point.lng);
    await tester.pump();
  }

  /// Past the globe's own timers.
  Future<void> end(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  /// What the globe works out from its data and draws.
  dynamic sceneOf(WidgetTester tester) {
    final paint = tester.widgetList<CustomPaint>(find.byType(CustomPaint));
    final globe = paint.singleWhere(
      (w) => w.painter.runtimeType.toString() == '_GlobePainter',
    );
    return (globe.painter! as dynamic).scene;
  }

  test('the spots are where these tests need them', () {
    expect(isoOf(moscow), isoOf(troitsk));
    expect(isoOf(navoiy), isoOf(desert));
    expect(isoOf(tashkent), isNot(isoOf(navoiy)));
  });

  testWidgets('a lone wishlist pin opens its post', (tester) async {
    await pump(
      tester,
      wishPoints: const [moscow],
      wishRegions: {isoOf(moscow): 1},
      center: moscow,
    );
    await tapMiddle(tester);
    expect(wished, [moscow]);
    expect(opened, isEmpty);
    await end(tester);
  });

  testWidgets('a region’s several are one pin zoomed out: a tap flies in, '
      'then each opens its own', (tester) async {
    await pump(
      tester,
      wishPoints: const [moscow, troitsk],
      wishRegions: {isoOf(moscow): 2},
      // Where the region's merged pin stands: the middle of its spots.
      center: () {
        final at = GlobeView.zoomedOutPinOf(
          const [moscow, troitsk],
          (lat: moscow.lat, lng: moscow.lng),
        );
        return (lat: at.lat, lng: at.lng, name: null);
      }(),
    );
    final zoom = controller.zoom;
    await tapMiddle(tester);
    expect(wished, isEmpty, reason: 'several spots: none opens yet');
    await settle(tester);
    expect(controller.zoom, greaterThan(zoom + 3), reason: 'it flew in');

    await look(tester, troitsk);
    await tapMiddle(tester);
    expect(wished, [troitsk]);
    expect(opened, isEmpty);
    await end(tester);
  });

  testWidgets('in a region with a pin of the person’s own, zoomed out only '
      'that one shows; zoomed in, the wishlist’s too', (tester) async {
    await pump(
      tester,
      visited: {isoOf(navoiy): 1},
      points: const [navoiy],
      wishPoints: const [desert],
      wishRegions: {isoOf(desert): 1},
      center: desert,
    );
    // Close enough for the two spots to be well apart, not yet spread out.
    controller.zoomBy(3);
    await settle(tester);
    await look(tester, desert);
    await tapMiddle(tester);
    expect(wished, isEmpty, reason: 'not drawn, so not there to tap');
    expect(opened, isEmpty);

    // In past the spreading out: it shows, and opens.
    controller.zoomBy(1);
    await settle(tester);
    await look(tester, desert);
    await tapMiddle(tester);
    expect(wished, [desert]);
    expect(opened, isEmpty);
    await end(tester);
  });

  testWidgets('where the wishlist pins are drawn, for what follows them: '
      'none zoomed out in a region with the person’s own', (tester) async {
    await pump(
      tester,
      visited: {isoOf(navoiy): 1},
      points: const [navoiy],
      wishPoints: const [desert, moscow],
      wishRegions: {isoOf(desert): 1, isoOf(moscow): 1},
      center: desert,
    );
    final keys = {
      GlobeController.pinKeyOf((lat: desert.lat, lng: desert.lng)),
      GlobeController.pinKeyOf((lat: moscow.lat, lng: moscow.lng)),
    };
    var at = controller.wishPinsAt(keys);
    expect(at.keys, [keys.last], reason: 'Moscow’s alone in its region');

    controller.zoomBy(4);
    await settle(tester);
    await look(tester, desert);
    at = controller.wishPinsAt(keys);
    final middle = tester.getSize(find.byType(GlobeView)).center(Offset.zero);
    expect((at[keys.first]! - middle).distance, lessThan(0.5));
    await end(tester);
  });

  // Home's globe of a wish: its card stands on its pin, which never hides.
  testWidgets('apart: shown, tapped and followed in a region with the '
      'person’s own, zoomed out too', (tester) async {
    await pump(
      tester,
      visited: {isoOf(navoiy): 1},
      points: const [navoiy],
      wishPoints: const [desert],
      wishRegions: {isoOf(desert): 1},
      wishesApart: true,
      center: desert,
    );
    final key = GlobeController.pinKeyOf((lat: desert.lat, lng: desert.lng));
    final middle = tester.getSize(find.byType(GlobeView)).center(Offset.zero);
    expect((controller.wishPinsAt({key})[key]! - middle).distance, lessThan(1));
    // Not merged into the person's own: their pin stays where it was.
    expect(sceneOf(tester).wishGroups.single.under, isNull);

    controller.zoomBy(3);
    await settle(tester);
    await look(tester, desert);
    await tapMiddle(tester);
    expect(wished, [desert]);
    expect(opened, isEmpty);
    await end(tester);
  });

  testWidgets('a pin of the person’s own on the same spot is the one tapped', (
    tester,
  ) async {
    await pump(
      tester,
      visited: {isoOf(tashkent): 1},
      points: const [tashkent],
      wishPoints: const [tashkent],
      wishRegions: {isoOf(tashkent): 1},
      center: tashkent,
    );
    // In past the spreading out, where both show.
    controller.zoomBy(4);
    await settle(tester);
    await look(tester, tashkent);
    await tapMiddle(tester);
    expect(opened, hasLength(1));
    expect(wished, isEmpty);
    await end(tester);
  });

  testWidgets('a border round each region not been to, in the colour of its '
      'count; a coloured one stays as it is', (tester) async {
    await pump(
      tester,
      visited: {isoOf(tashkent): 1},
      points: const [tashkent],
      wishPoints: const [tashkent, moscow],
      wishRegions: {isoOf(tashkent): 3, isoOf(moscow): 25},
      center: tashkent,
    );
    final scene = sceneOf(tester);
    final borders = scene.wishBorders as Map<Color, List<Object?>>;
    expect(borders.keys, [travelMapColorForCount(25)]);
    expect(borders.values.single, hasLength(1));
    // Not counted as been to: only the person's own region is coloured.
    final visited = scene.visited as Map<Color, List<Object?>>;
    expect(visited.values.expand((layers) => layers), hasLength(1));
    await end(tester);
  });

  testWidgets('none given: no wishlist pins nor borders', (tester) async {
    await pump(
      tester,
      visited: {isoOf(tashkent): 1},
      points: const [tashkent],
      center: tashkent,
    );
    final scene = sceneOf(tester);
    expect(scene.wishBorders as Map<Color, List<Object?>>, isEmpty);
    expect(scene.wishPins as List<Object?>, isEmpty);
    await end(tester);
  });
}
