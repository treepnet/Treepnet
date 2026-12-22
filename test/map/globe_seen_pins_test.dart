import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:treepnet/app/features/app_features.dart';
import 'package:treepnet/map/geo_regions.dart';
import 'package:treepnet/map/globe_view.dart';

/// A pin opened on the globe goes dark (seen) — unless the server switched
/// that off (seenPins): then every pin stays white.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async => GeoRegions.instance.load());

  setUp(() => SharedPreferences.setMockInitialValues({}));

  tearDown(() => AppFeatures.off.value = const {});

  const tashkent = (lat: 41.31, lng: 69.28, name: 'Tashkent');

  /// The pins drawn dark now.
  Set<String> seen(WidgetTester tester) {
    final paint = tester.widgetList<CustomPaint>(find.byType(CustomPaint));
    final globe = paint.singleWhere(
      (w) => w.painter.runtimeType.toString() == '_GlobePainter',
    );
    return (globe.painter! as dynamic).seen as Set<String>;
  }

  /// A travel globe of Tashkent's pin, for [viewer] (each test its own: the
  /// seen pins are kept per viewer), and a tap on the pin.
  Future<void> openPin(WidgetTester tester, String viewer) async {
    final controller = GlobeController();
    var opened = 0;
    await tester.pumpWidget(
      AppFeaturesScope(
        child: MaterialApp(
          home: Center(
            child: SizedBox.square(
              dimension: 400,
              child: GlobeView(
                visitedCounts: const {'UZ-TK': 1},
                points: const [tashkent],
                viewerId: viewer,
                controller: controller,
                initialCenter: (lat: tashkent.lat, lng: tashkent.lng),
                onTargetTap: (_) => opened++,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(seen(tester), isEmpty);
    final at = controller.pinAt((lat: tashkent.lat, lng: tashkent.lng))!;
    final globe = tester.getTopLeft(find.byType(GlobeView));
    await tester.tapAt(globe + at);
    await tester.pump(const Duration(milliseconds: 500));
    expect(opened, 1, reason: 'the tap opened the pin');
    await tester.pump();
  }

  /// Past the globe's own timers.
  Future<void> end(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('opened, a pin goes dark', (tester) async {
    await openPin(tester, 'viewer-on');
    expect(seen(tester), hasLength(1));
    await end(tester);
  });

  testWidgets('switched off: opened, it stays white', (tester) async {
    AppFeatures.off.value = {AppFeature.seenPins};
    await openPin(tester, 'viewer-off');
    expect(seen(tester), isEmpty);

    // Nor was it marked seen: switched back on, it is still white.
    AppFeatures.off.value = const {};
    await tester.pump();
    expect(seen(tester), isEmpty);
    await end(tester);
  });

  testWidgets('switched off, the pins opened before are white too', (
    tester,
  ) async {
    await openPin(tester, 'viewer-before');
    expect(seen(tester), hasLength(1));
    AppFeatures.off.value = {AppFeature.seenPins};
    await tester.pump();
    expect(seen(tester), isEmpty);
    await end(tester);
  });
}
