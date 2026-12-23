import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treepnet/app/features/app_features.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:treepnet/user_profile/widgets/user_profile_create_post.dart';

final _post = find.byKey(const Key('createKindPost'));
final _wish = find.byKey(const Key('createKindWish'));

/// Plus's bar over the gallery: Post | Wishlist (and Story while stories are
/// on). Which of Post and Wishlist is chosen is what the picked photos
/// become; the bar hides on the camera, its choice kept. Wishes of one's own
/// are paused ([CreateSurface.ownWishes] false): switched on here to keep
/// the flow checked, but for the test of the pause itself.
void main() {
  late bool Function() isWish;
  late ValueChanged<bool> onCamera;
  // As the app starts: before any test switches it.
  final atStart = CreateSurface.ownWishes;

  test("wishes of one's own are paused as the app starts", () {
    expect(atStart, isFalse);
  });

  setUp(() {
    AppFeatures.off.value = const {AppFeature.stories};
    CreateSurface.ownWishes = true;
  });
  tearDown(() {
    AppFeatures.off.value = const {};
    CreateSurface.ownWishes = false;
  });

  Future<void> pump(WidgetTester tester) => tester.pumpWidget(
    AppFeaturesScope(
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(
          body: CreateSurface(
            builder: (onCameraTabChanged, wish) {
              onCamera = onCameraTabChanged;
              isWish = wish;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    ),
  );

  Text label(WidgetTester tester, Finder of) =>
      tester.widget<Text>(find.descendant(of: of, matching: find.byType(Text)));

  testWidgets('Post | Wishlist: a post at first, a wish once Wishlist is '
      'chosen, a post again on Post', (tester) async {
    await pump(tester);
    expect(find.text('Post'), findsOneWidget);
    expect(find.text('Wishlist'), findsOneWidget);
    expect(find.text('Story'), findsNothing, reason: 'stories are off');
    expect(CreateSurface.hasBar(), isTrue);
    expect(isWish(), isFalse);
    expect(label(tester, _post).style?.color, Colors.white);

    await tester.tap(_wish);
    await tester.pump();
    expect(isWish(), isTrue);
    expect(label(tester, _wish).style?.color, Colors.white);
    expect(label(tester, _post).style?.color, isNot(Colors.white));

    // On the camera: no bar, the choice kept for a photo taken there.
    onCamera(true);
    await tester.pump();
    expect(_wish, findsNothing);
    expect(isWish(), isTrue);
    onCamera(false);
    await tester.pump();

    await tester.tap(_post);
    await tester.pump();
    expect(isWish(), isFalse);
  });

  testWidgets('paused: no Wishlist (none with stories off), every pick a '
      'post, though the wishlist itself is on', (tester) async {
    CreateSurface.ownWishes = false;
    await pump(tester);
    expect(_post, findsNothing);
    expect(_wish, findsNothing);
    expect(CreateSurface.hasBar(), isFalse);
    expect(isWish(), isFalse);
    expect(AppFeatures.isOn(AppFeature.wishlist), isTrue);

    // Stories on: Post | Story, no Wishlist.
    AppFeatures.off.value = const {};
    await tester.pump();
    expect(find.text('Story'), findsOneWidget);
    expect(_wish, findsNothing);
    expect(CreateSurface.hasBar(), isTrue);
    expect(isWish(), isFalse);
  });

  testWidgets('stories on too: Post | Wishlist | Story', (tester) async {
    AppFeatures.off.value = const {};
    await pump(tester);
    expect(find.text('Post'), findsOneWidget);
    expect(find.text('Wishlist'), findsOneWidget);
    expect(find.text('Story'), findsOneWidget);
  });

  testWidgets('wishes switched off: no Wishlist, and a post even if it was '
      'chosen', (tester) async {
    await pump(tester);
    await tester.tap(_wish);
    await tester.pump();
    expect(isWish(), isTrue);

    AppFeatures.off.value = const {AppFeature.stories, AppFeature.wishlist};
    await tester.pump();
    expect(isWish(), isFalse);
    // Nothing but a post to make: no bar at all.
    expect(_post, findsNothing);
    expect(_wish, findsNothing);
    expect(CreateSurface.hasBar(), isFalse);

    // Stories back on: Post | Story, Post chosen.
    AppFeatures.off.value = const {AppFeature.wishlist};
    await tester.pump();
    expect(find.text('Story'), findsOneWidget);
    expect(_wish, findsNothing);
    expect(label(tester, _post).style?.color, Colors.white);
  });
}
