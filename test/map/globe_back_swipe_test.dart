import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:treepnet/map/globe_view.dart';

/// A globe on a page pushed over another (someone's profile opens on theirs).
/// It claims every touch on it, so on an iPhone the swipe back from the
/// screen's left edge turned the globe and the page never went back.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  late GlobeController controller;

  /// A page with a button that pushes a page that is all globe, as an
  /// iPhone pushes a screen (one that swipes back).
  Future<void> openGlobe(WidgetTester tester) async {
    controller = GlobeController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  CupertinoPageRoute<void>(
                    builder: (_) => Scaffold(
                      body: GlobeView(
                        visitedCounts: const {},
                        controller: controller,
                        viewerId: 'me',
                      ),
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(GlobeView), findsOneWidget);
  }

  /// Lets the globe's own delayed work run out.
  Future<void> settle(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
  }

  testWidgets('iPhone: a swipe from the left edge over the globe goes back', (
    tester,
  ) async {
    await openGlobe(tester);
    final before = controller.center;
    await tester.dragFrom(const Offset(5, 300), const Offset(500, 0));
    // The globe didn't turn under it (looked at before the page goes).
    expect(controller.center, before);
    await settle(tester);
    expect(find.byType(GlobeView), findsNothing);
    expect(find.text('open'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iPhone: anywhere else a drag turns the globe and stays', (
    tester,
  ) async {
    await openGlobe(tester);
    final before = controller.center;
    await tester.dragFrom(const Offset(200, 300), const Offset(300, 0));
    await settle(tester);
    expect(find.byType(GlobeView), findsOneWidget);
    expect(controller.center.lng, isNot(closeTo(before.lng, 1)));
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('Android (no edge swipe): the edge turns the globe too', (
    tester,
  ) async {
    await openGlobe(tester);
    final before = controller.center;
    await tester.dragFrom(const Offset(5, 300), const Offset(300, 0));
    await settle(tester);
    expect(find.byType(GlobeView), findsOneWidget);
    expect(controller.center.lng, isNot(closeTo(before.lng, 1)));
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
