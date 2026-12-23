import 'dart:async';
import 'dart:math' as math;

import 'package:app_ui/app_ui.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:instagram_blocks_ui/instagram_blocks_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:posts_repository/posts_repository.dart';
import 'package:shared/shared.dart';
import 'package:treepnet/app/app.dart';
import 'package:treepnet/app/features/app_features.dart';
import 'package:treepnet/feed/new_feed/feed_post_globe.dart';
import 'package:treepnet/feed/new_feed/feed_post_place.dart';
import 'package:treepnet/feed/new_feed/post_pin_card.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:treepnet/map/geo_regions.dart';
import 'package:treepnet/map/globe_view.dart';
import 'package:treepnet/user_profile/widgets/user_profile_travel_map.dart';
import 'package:user_repository/user_repository.dart';

import 'helpers/globe_harness.dart';

final _post = globePost;

/// The small card's arrow (on the post's pin).
final _arrow = find.byWidgetPredicate(
  (w) =>
      w is CustomPaint && w.painter.runtimeType.toString() == '_ArrowPainter',
);

/// The new feed (a prototype), its card (FeedGlobeMode's default; Trends'
/// photos: feed_post_globe_test.dart): each post's author's globe, 4:5, facing the
/// post's place, with a small card of the post on its pin — a picture the
/// feed scrolls over.
void main() {
  late GlobeHarness harness;
  late MockPostsRepository posts;
  late MockAppBloc app;

  setUp(() {
    harness = GlobeHarness();
    posts = harness.posts;
    app = harness.app;
  });

  Future<void> pump(WidgetTester tester, Widget child) =>
      harness.pump(tester, child);

  testWidgets('4:5, facing the post, turned and zoomed as on the profile', (
    tester,
  ) async {
    await pump(
      tester,
      SizedBox(width: 300, child: FeedPostGlobe(block: _post)),
    );
    await tester.pump();
    final size = tester.getSize(find.byType(FeedPostGlobe));
    expect(size.height / size.width, closeTo(5 / 4, 0.01));
    final globe = tester.widget<GlobeView>(find.byType(GlobeView));
    // On the post's meridian, turned a little off it (room for the card
    // over the pin).
    final center = globe.initialCenter!;
    expect(center.lng, 69.23);
    expect(center.lat, lessThan(41.36 + 15.01));
    expect(center.lat, greaterThan(41.36 - 20.01));
    expect(globe.claimTap, isNotNull);
    expect(globe.controller, isNotNull);
    // Its +, − and back buttons, drawn over the card (a card turned into
    // their corner never covers them), as Trends has them.
    expect(globe.showButtons, isFalse);
    expect(find.byType(GlobeButtons), findsOneWidget);
    expect(globe.visitedCounts, {'UZ-TK': 1});
    // The globe's own delayed work (its region labels) runs out.
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets("the globe's +, − and back buttons over the card", (
    tester,
  ) async {
    await pump(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 300, child: FeedPostGlobe(block: _post)),
      ),
    );
    await tester.pump();
    // Drawn by the post, above the layer its card is in: a card turned into
    // their corner goes under them.
    final stack = tester.widget<Stack>(
      find
          .ancestor(of: find.byType(GlobeButtons), matching: find.byType(Stack))
          .first,
    );
    int indexOf(Finder finder) => stack.children.indexWhere(
      (child) => find
          .descendant(of: find.byWidget(child), matching: finder)
          .evaluate()
          .isNotEmpty,
    );
    final buttons = indexOf(find.byType(GlobeButtons));
    expect(buttons, greaterThan(indexOf(find.byType(GlobeView))));
    expect(
      buttons,
      greaterThan(indexOf(find.byKey(const ValueKey('pinCardLike')))),
    );
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a drag over the globe turns it, not the feed', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await pump(
      tester,
      ListView(
        controller: scroll,
        children: [
          FeedPostGlobe(block: _post),
          const SizedBox(height: 2000),
        ],
      ),
    );
    await tester.pump();
    final globe = tester.widget<GlobeView>(find.byType(GlobeView));
    final before = globe.controller!.center;
    // Beside the card, on the globe (the card is in the middle, across).
    final globeBox = tester.getRect(find.byType(GlobeView));
    await tester.dragFrom(
      globeBox.topLeft + const Offset(40, 300),
      const Offset(-200, 0),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(scroll.offset, 0);
    expect(globe.controller!.center.lng, isNot(closeTo(before.lng, 1)));
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets("+, − and back to the post's place, as on the profile", (
    tester,
  ) async {
    await pump(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 300, child: FeedPostGlobe(block: _post)),
      ),
    );
    await tester.pump();
    final globe = tester.widget<GlobeView>(find.byType(GlobeView));
    final controller = globe.controller!;
    final opening = controller.center;
    final zoom = controller.zoom;

    /// The globe's flight, frame by frame (it steps per frame).
    Future<void> fly() async {
      for (var i = 0; i < 120; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    await tester.tap(find.byIcon(Icons.add));
    await fly();
    expect(controller.zoom, greaterThan(zoom + 0.5));

    await tester.tap(find.byIcon(Icons.remove));
    await fly();
    expect(controller.zoom, closeTo(zoom, 0.1));

    // Turned away, then back to where it opened: the post's place.
    controller.moveTo(10, 10, zoom: zoom + 3);
    await tester.pump();
    await tester.tap(find.byIcon(Icons.my_location));
    await fly();
    await fly();
    expect(controller.center.lat, closeTo(opening.lat, 0.01));
    expect(controller.center.lng, closeTo(opening.lng, 0.01));
    expect(controller.zoom, closeTo(zoom, 0.1));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the card goes round with the pin, and away behind it', (
    tester,
  ) async {
    await pump(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 300, child: FeedPostGlobe(block: _post)),
      ),
    );
    await tester.pump();
    final controller = tester
        .widget<GlobeView>(find.byType(GlobeView))
        .controller!;
    const spot = (lat: 41.36, lng: 69.23);
    final box = tester.getRect(find.byType(FeedPostGlobe));

    void expectOnPin() {
      final at = box.topLeft + controller.pinAt(spot)!;
      final arrow = tester.getRect(_arrow);
      expect(arrow.center.dx, closeTo(at.dx, 0.5));
      expect(arrow.bottom, closeTo(at.dy - GlobeView.pinIconTop - 2, 0.5));
      final photo = tester.getRect(find.byType(BlurHashImageThumbnail));
      expect(photo.center.dx, closeTo(at.dx, 0.5));
    }

    expectOnPin();
    // Turned east: the pin, and the card, go west of the middle.
    controller.moveTo(41.36, 99.23);
    await tester.pump();
    expect(controller.pinAt(spot)!.dx, lessThan(box.width / 2 - 40));
    expectOnPin();

    // Round the back: no card.
    controller.moveTo(-41.36, -110.77);
    await tester.pump();
    expect(controller.pinAt(spot), isNull);
    expect(find.byType(BlurHashImageThumbnail), findsNothing);
    expect(_arrow, findsNothing);

    // Back in front: the card again.
    controller.moveTo(41.36, 69.23);
    await tester.pump();
    expectOnPin();
    await tester.pump(const Duration(seconds: 1));
  });

  /// Where [globe] draws a pin at [lat] on its meridian (orthographic), in
  /// a [box] panel.
  double pinYOf(Rect box, GlobeView globe, double lat) {
    final r = GlobeView.wholeGlobeRadius(box.size);
    return box.center.dy -
        r * math.sin((lat - globe.initialCenter!.lat) * math.pi / 180);
  }

  for (final (name, lat, lng, width) in [
    ('Tashkent', 41.36, 69.23, 300.0),
    ('Sydney', -33.87, 151.21, 300.0),
    // A wide phone: room to raise the pin, so the card's top is 8% down.
    ('Tashkent, 440 wide', 41.36, 69.23, 440.0),
  ]) {
    testWidgets('the post, small, standing on its pin — $name', (tester) async {
      when(() => posts.travelMapOf(userId: 'author')).thenAnswer(
        (_) async => TravelMap(
          regions: const {},
          pins: [
            (
              postId: 'post-1',
              lat: lat,
              lng: lng,
              name: null,
              thumb: null,
              photos: 1,
            ),
          ],
        ),
      );
      await pump(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: FeedPostGlobe(block: _post),
          ),
        ),
      );
      await tester.pump();
      final box = tester.getRect(find.byType(FeedPostGlobe));
      final globe = tester.widget<GlobeView>(find.byType(GlobeView));
      // Turned so the pin sits a little off the middle: above it on a wide
      // phone, a little below on a narrow one.
      expect(globe.initialCenter!.lng, lng);
      expect(globe.initialCenter!.lat, lessThan(lat + 15.01));
      expect(globe.initialCenter!.lat, greaterThan(lat - 20.01));
      expect(globe.padding, EdgeInsets.zero);

      // Its arrow on the pin, just over the pin's icon.
      final arrow = tester.getRect(_arrow);
      expect(arrow.center.dx, closeTo(box.center.dx, 0.5));
      expect(
        arrow.bottom,
        closeTo(pinYOf(box, globe, lat) - GlobeView.pinIconTop - 2, 0.5),
      );

      // The card over it, a third of the width, inside the globe's box.
      final photo = tester.getRect(find.byType(BlurHashImageThumbnail));
      final save = tester.getRect(find.byKey(const ValueKey('pinCardSave')));
      expect(photo.width, lessThanOrEqualTo(box.width * 0.35));
      expect(photo.height, photo.width);
      expect(photo.center.dx, closeTo(box.center.dx, 0.5));
      expect(photo.top, greaterThanOrEqualTo(box.top));
      expect(save.bottom, closeTo(arrow.top, 0.6));
      if (width == 440) {
        expect(photo.top, closeTo(box.top + box.height * 0.08, 0.6));
        expect(globe.initialCenter!.lat, lessThan(lat));
      } else {
        // Too narrow to raise the pin: the card clear of the travel count,
        // the pin a little below the middle.
        expect(photo.top, closeTo(box.top + 44, 0.6));
        expect(globe.initialCenter!.lat, greaterThan(lat));
      }
      await tester.pump(const Duration(seconds: 1));
    });
  }

  testWidgets("the author's other posts round the card, as their photos", (
    tester,
  ) async {
    when(() => posts.travelMapOf(userId: 'author')).thenAnswer(
      (_) async => const TravelMap(
        regions: {},
        pins: [
          (
            postId: 'post-1',
            lat: 41.36,
            lng: 69.23,
            name: null,
            thumb: null,
            photos: 1,
          ),
          // Istanbul and Mumbai: far enough to show on the whole globe.
          (
            postId: 'post-2',
            lat: 41.01,
            lng: 28.97,
            name: null,
            thumb: 'https://p/2.jpg',
            photos: 1,
          ),
          (
            postId: 'post-3',
            lat: 19.07,
            lng: 72.88,
            name: null,
            thumb: 'https://p/3.jpg',
            photos: 1,
          ),
          // Samarkand: next to Tashkent, under the card.
          (
            postId: 'post-7',
            lat: 39.65,
            lng: 66.96,
            name: null,
            thumb: 'https://p/7.jpg',
            photos: 1,
          ),
        ],
      ),
    );
    when(() => posts.getPostBy(id: 'post-2')).thenAnswer(
      (_) async => Post(
        id: 'post-2',
        createdAt: DateTime(2026),
        author: const User(id: 'author', username: 'author'),
        caption: 'Istanbul',
        media: const [
          ImageMedia(
            id: 'm2',
            url: 'https://p/2-full.jpg',
            thumbUrl: 'https://p/2.jpg',
          ),
        ],
      ),
    );
    when(
      () => posts.like(
        id: any(named: 'id'),
        liked: any(named: 'liked'),
      ),
    ).thenAnswer((_) async {});
    await pump(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 440, child: FeedPostGlobe(block: _post)),
      ),
    );
    await tester.pump();
    await tester.pump();
    final others = find.byWidgetPredicate((w) => w is OtherPinPhoto);
    Finder otherOf(int i) => find.ancestor(
      of: find.byWidgetPredicate(
        (w) => w is BlurHashImageThumbnail && w.url == 'https://p/$i.jpg',
      ),
      matching: others,
    );
    // The post's own card, on its arrow, as ever.
    final card = tester.getRect(find.byType(PostPinCard));
    expect(card.width, greaterThan(140));
    expect(_arrow, findsOneWidget);
    // Istanbul's photo stands on its pin, a small square.
    expect(otherOf(2), findsOneWidget);
    final istanbul = tester.getRect(otherOf(2));
    expect(istanbul.width, istanbul.height);
    expect(istanbul.width, lessThan(card.width * 0.6));
    // Samarkand's would sit under the card: none.
    expect(otherOf(7), findsNothing);
    // None over the post's pin or its arrow.
    final controller = tester
        .widget<GlobeView>(find.byType(GlobeView))
        .controller!;
    final box = tester.getRect(find.byType(FeedPostGlobe));
    final pin = box.topLeft + controller.pinAt((lat: 41.36, lng: 69.23))!;
    final arrow = tester.getRect(_arrow);
    for (final photo in tester.widgetList(others)) {
      final rect = tester.getRect(find.byWidget(photo));
      expect(rect.contains(pin), isFalse);
      expect(rect.overlaps(arrow), isFalse);
    }

    // A tap on Istanbul grows it, with its own buttons; the post's card
    // stays on its pin, with its arrow.
    await tester.tapAt(istanbul.center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    final grown = tester.getRect(
      find.byWidgetPredicate(
        (w) => w is BlurHashImageThumbnail && w.id == 'post-2',
      ),
    );
    expect(grown.width, closeTo(440 - 24, 0.5));
    expect(
      find.byWidgetPredicate(
        (w) => w is BlurHashImageThumbnail && w.url == 'https://p/2-full.jpg',
      ),
      findsOneWidget,
    );
    expect(find.byType(PostPinCard), findsNWidgets(2));
    expect(_arrow, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pinCardLike')).last);
    await tester.pump();
    verify(() => posts.like(id: 'post-2')).called(1);
    // A tap on it again is its own: it shrinks back onto its pin.
    await tester.tapAt(grown.center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(PostPinCard), findsOneWidget);
    expect(otherOf(2), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('like and comment counts on the card', (tester) async {
    await pump(
      tester,
      SizedBox(
        width: 300,
        child: FeedPostGlobe(block: _post, likesCount: 12, commentsCount: 3),
      ),
    );
    await tester.pump();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('pinCardLike')),
        matching: find.text('12'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('pinCardComment')),
        matching: find.text('3'),
      ),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('how far they have travelled, in the top left corner', (
    tester,
  ) async {
    await pump(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(width: 300, child: FeedPostGlobe(block: _post)),
      ),
    );
    await tester.pump();
    final count = find.text('1 country · 1 region');
    expect(count, findsOneWidget);
    final box = tester.getRect(find.byType(FeedPostGlobe));
    final badge = tester.getRect(
      find.ancestor(of: count, matching: find.byType(Container)).first,
    );
    expect(badge.topLeft, box.topLeft + const Offset(8, 8));
    // The card stands below it.
    final photo = tester.getRect(find.byType(BlurHashImageThumbnail));
    expect(photo.top, greaterThan(badge.bottom));
    // Over the card when the globe takes the card under it: drawn last.
    final stack = tester.widget<Stack>(
      find
          .ancestor(
            of: find.byType(TravelCountBadge),
            matching: find.byType(Stack),
          )
          .first,
    );
    final last = stack.children.last;
    expect(last, isA<Positioned>());
    expect((last as Positioned).child, isA<TravelCountBadge>());
    await tester.pump(const Duration(seconds: 1));
  });

  group('a tap on the card', () {
    /// Past the card's growing or shrinking (the photo loads for ever in a
    /// test, so nothing ever settles).
    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    Rect photo(WidgetTester tester) =>
        tester.getRect(find.byType(BlurHashImageThumbnail));

    /// The globe in a feed, its card grown.
    Future<({List<String> taps, ScrollController scroll})> grow(
      WidgetTester tester,
    ) async {
      final taps = <String>[];
      final scroll = ScrollController();
      addTearDown(scroll.dispose);
      await pump(
        tester,
        globeList(scroll, [
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 300,
              child: FeedPostGlobe(
                block: _post,
                onLikeTap: () => taps.add('like'),
                onShareTap: (_) => taps.add('share'),
                onCommentsTap: (_) => taps.add('comment'),
                onSaveTap: () => taps.add('save'),
              ),
            ),
          ),
          const SizedBox(height: 2000),
        ]),
      );
      await tester.pump();
      expect(photo(tester).width, closeTo(102, 0.5));
      await tester.tap(find.byType(BlurHashImageThumbnail));
      await settle(tester);
      return (taps: taps, scroll: scroll);
    }

    testWidgets('grows it in its place, across the globe; nothing else '
        'changes', (tester) async {
      await grow(tester);
      final box = tester.getRect(find.byType(FeedPostGlobe));
      final big = photo(tester);
      expect(big.width, closeTo(300 - 24, 0.5));
      expect(big.height, big.width);
      expect(big.center.dx, closeTo(box.center.dx, 0.5));
      final save = tester.getRect(find.byKey(const ValueKey('pinCardSave')));
      expect(
        Rect.fromLTRB(big.left, big.top, big.right, save.bottom).center.dy,
        closeTo(box.center.dy, 0.5),
      );
      // Still the one card, in the post: no layer over the feed.
      expect(
        find.descendant(
          of: find.byType(FeedPostGlobe),
          matching: find.byKey(const ValueKey('pinCardLike')),
        ),
        findsOneWidget,
      );
      expect(find.byType(BlurHashImageThumbnail), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('a scroll of the feed (an arrow) shrinks it back', (
      tester,
    ) async {
      final (:taps, :scroll) = await grow(tester);
      unawaited(
        scroll.animateTo(
          300,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeInOutCubic,
        ),
      );
      // The scroll, then the shrink it sets off.
      await settle(tester);
      await settle(tester);
      expect(scroll.offset, 300, reason: 'the feed scrolls');
      expect(photo(tester).width, closeTo(102, 0.5));
      expect(taps, isEmpty);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('a jump of the feed (its top bar) shrinks it too', (
      tester,
    ) async {
      final (taps: _, :scroll) = await grow(tester);
      scroll.jumpTo(50);
      await settle(tester);
      expect(photo(tester).width, closeTo(102, 0.5));
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('the buttons row is the feed switch grey', (tester) async {
      await grow(tester);
      final grounds = tester
          .widgetList<DecoratedBox>(
            find.ancestor(
              of: find.byKey(const ValueKey('pinCardLike')),
              matching: find.byType(DecoratedBox),
            ),
          )
          .map((box) => (box.decoration as BoxDecoration).color);
      expect(grounds, contains(AppColors.inputSpace));
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('a tap anywhere off it shrinks it back', (tester) async {
      await grow(tester);
      await tester.tapAt(const Offset(780, 580));
      await settle(tester);
      expect(photo(tester).width, closeTo(102, 0.5));
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('another tap on its photo shrinks it back', (tester) async {
      await grow(tester);
      await tester.tap(find.byType(BlurHashImageThumbnail));
      await settle(tester);
      expect(photo(tester).width, closeTo(102, 0.5));
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('its buttons work with it big, and leave it big', (
      tester,
    ) async {
      final (:taps, scroll: _) = await grow(tester);
      for (final key in ['Like', 'Share', 'Comment', 'Save']) {
        await tester.tap(find.byKey(ValueKey('pinCard$key')));
        await tester.pump();
      }
      expect(taps, ['like', 'share', 'comment', 'save']);
      await settle(tester);
      expect(photo(tester).width, closeTo(276, 0.5));
      await tester.pump(const Duration(seconds: 1));
    });
  });

  testWidgets("the small card's buttons: like, share, comment, save", (
    tester,
  ) async {
    final taps = <String>[];
    await pump(
      tester,
      SizedBox(
        width: 300,
        child: FeedPostGlobe(
          block: _post,
          isLiked: true,
          onLikeTap: () => taps.add('like'),
          onShareTap: (_) => taps.add('share'),
          onCommentsTap: (_) => taps.add('comment'),
          onSaveTap: () => taps.add('save'),
        ),
      ),
    );
    await tester.pump();
    for (final key in ['Like', 'Share', 'Comment', 'Save']) {
      await tester.tap(find.byKey(ValueKey('pinCard$key')));
      // At once, with no wait for a second tap.
      expect(taps.last, key.toLowerCase());
    }
    expect(taps, ['like', 'share', 'comment', 'save']);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Home: their locations too, after their countries and '
      'regions; no place on the globe (under the name)', (tester) async {
    await pump(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 300,
          child: FeedGlobeMode(
            home: true,
            child: FeedPostGlobe(block: _post, authorPlaces: 7),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('1 country · 1 region · 7 locations'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(FeedPostGlobe),
        matching: find.byType(FeedPostPlace),
      ),
      findsNothing,
    );
    expect(find.text('Tashkent'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets("elsewhere (Trends' Maps): no locations over the globe", (
    tester,
  ) async {
    await pump(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 300,
          child: FeedGlobeMode(
            style: FeedGlobeStyle.photos,
            child: FeedPostGlobe(block: _post, authorPlaces: 7),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('1 country · 1 region'), findsOneWidget);
    expect(find.textContaining('locations'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a long count ends in "…", never wider than the globe', (
    tester,
  ) async {
    await pump(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 120,
          child: FeedGlobeMode(
            home: true,
            child: FeedPostGlobe(block: _post, authorPlaces: 1234567),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    final box = tester.getRect(find.byType(FeedPostGlobe));
    final badge = tester.getRect(
      find
          .descendant(
            of: find.byType(TravelCountBadge),
            matching: find.byType(Container),
          )
          .first,
    );
    expect(badge.right, lessThanOrEqualTo(box.right - 8 + 0.5));
    await tester.pump(const Duration(seconds: 1));
  });

  group("Home: the author's wishlist, as on their profile", () {
    // Istanbul: two of it, one with a photo; Mumbai: one, with none. Far
    // enough from the post's pin to show on the whole globe.
    const wishlist = TravelMap(
      regions: {'TR-34': 2, 'IN-MH': 1},
      pins: [
        (
          postId: 'w-1',
          lat: 41.01,
          lng: 28.97,
          name: 'Galata',
          thumb: 'https://w/1.jpg',
          photos: 1,
        ),
        (
          postId: 'w-2',
          lat: 41.01,
          lng: 28.97,
          name: 'Galata',
          thumb: null,
          photos: 1,
        ),
        (
          postId: 'w-3',
          lat: 19.07,
          lng: 72.88,
          name: 'Mumbai',
          thumb: null,
          photos: 1,
        ),
      ],
    );

    setUp(() {
      when(
        () => posts.wishlistGlobeOnce(userId: 'author'),
      ).thenAnswer((_) async => wishlist);
    });
    tearDown(() => AppFeatures.off.value = const {});

    Widget inList(
      Widget child, {
      bool home = true,
      FeedGlobeStyle style = FeedGlobeStyle.card,
      ValueListenable<bool>? onScreen,
    }) => Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: 440,
        child: FeedGlobeMode(
          home: home,
          style: style,
          onScreen: onScreen,
          child: child,
        ),
      ),
    );

    Future<GlobeView> pumpIn(WidgetTester tester, Widget list) async {
      await pump(tester, list);
      await tester.pump();
      await tester.pump();
      return tester.widget<GlobeView>(find.byType(GlobeView));
    }

    testWidgets('its pins and its regions bordered, under their own as on '
        'their profile; asked once', (tester) async {
      final globe = await pumpIn(tester, inList(FeedPostGlobe(block: _post)));
      // The wishlist's own list: the same on each of the author's globes.
      expect(globe.wishPoints, same(wishlist.postPoints));
      expect(globe.wishRegions, {'TR-34': 2, 'IN-MH': 1});
      expect(globe.wishesApart, isFalse);
      expect(globe.onWishTap, isNotNull);
      // How many are on it, after their countries and regions.
      expect(find.text('1 country · 1 region · 3 wishlists'), findsOneWidget);
      // Their own as ever.
      expect(globe.points.map((p) => p.lat), [41.36]);
      verify(() => posts.wishlistGlobeOnce(userId: 'author')).called(1);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets("the one kept at once; the server's when it comes", (
      tester,
    ) async {
      const newer = TravelMap(
        regions: {'IN-MH': 1},
        pins: [
          (
            postId: 'w-3',
            lat: 19.07,
            lng: 72.88,
            name: 'Mumbai',
            thumb: null,
            photos: 1,
          ),
        ],
      );
      final server = Completer<TravelMap>();
      when(
        () => posts.wishlistGlobeKept(userId: 'author'),
      ).thenReturn(wishlist);
      when(
        () => posts.wishlistGlobeOnce(userId: 'author'),
      ).thenAnswer((_) => server.future);
      var globe = await pumpIn(tester, inList(FeedPostGlobe(block: _post)));
      expect(globe.wishPoints, same(wishlist.postPoints));
      expect(globe.wishRegions, wishlist.regions);
      server.complete(newer);
      await tester.pump();
      globe = tester.widget<GlobeView>(find.byType(GlobeView));
      expect(globe.wishPoints, same(newer.postPoints));
      expect(globe.wishRegions, {'IN-MH': 1});
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('the post anew (the feed refreshed) asks again; an answer '
        'no different draws nothing anew', (tester) async {
      // A new answer each time, no different.
      when(() => posts.wishlistGlobeOnce(userId: 'author')).thenAnswer(
        (_) async => TravelMap(
          regions: Map.of(wishlist.regions),
          pins: List.of(wishlist.pins),
        ),
      );
      PostLargeBlock anew() => PostLargeBlock(
        id: _post.id,
        author: _post.author,
        createdAt: _post.createdAt,
        media: _post.media,
        caption: _post.caption,
      );
      final first = await pumpIn(tester, inList(FeedPostGlobe(block: anew())));
      expect(first.wishPoints, hasLength(3));
      await pump(tester, inList(FeedPostGlobe(block: anew())));
      await tester.pump();
      verify(() => posts.wishlistGlobeOnce(userId: 'author')).called(2);
      final again = tester.widget<GlobeView>(find.byType(GlobeView));
      expect(again.wishPoints, same(first.wishPoints));
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('back on screen (its tab shown again): asked again', (
      tester,
    ) async {
      final onScreen = ValueNotifier(true);
      addTearDown(onScreen.dispose);
      await pumpIn(
        tester,
        inList(FeedPostGlobe(block: _post), onScreen: onScreen),
      );
      verify(() => posts.wishlistGlobeOnce(userId: 'author')).called(1);
      onScreen.value = false;
      await tester.pump();
      verifyNever(() => posts.wishlistGlobeOnce(userId: 'author'));
      onScreen.value = true;
      await tester.pump();
      verify(() => posts.wishlistGlobeOnce(userId: 'author')).called(1);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets("Home's look for someone following no one too", (tester) async {
      final globe = await pumpIn(
        tester,
        inList(FeedPostGlobe(block: _post), style: FeedGlobeStyle.photos),
      );
      expect(globe.wishPoints, same(wishlist.postPoints));
      expect(globe.wishRegions, {'TR-34': 2, 'IN-MH': 1});
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets("not on Trends' globes, nor with the wishlist switched off", (
      tester,
    ) async {
      var globe = await pumpIn(
        tester,
        inList(
          FeedPostGlobe(block: _post),
          home: false,
          style: FeedGlobeStyle.photos,
        ),
      );
      expect(globe.wishPoints, isEmpty);
      expect(globe.wishRegions, isEmpty);
      expect(globe.onWishTap, isNull);
      expect(find.text('1 country · 1 region'), findsOneWidget);

      AppFeatures.off.value = const {AppFeature.wishlist};
      await tester.pumpWidget(const SizedBox());
      globe = await pumpIn(tester, inList(FeedPostGlobe(block: _post)));
      expect(globe.wishPoints, isEmpty);
      verifyNever(() => posts.wishlistGlobeOnce(userId: any(named: 'userId')));
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets("a spot's photo grows into its posts, whose each is, a "
        'swipe apart; shrunk, the first again', (tester) async {
      Post post(String id, String user) => Post(
        id: id,
        createdAt: DateTime(2026),
        author: User(id: user, username: user),
        caption: '',
        media: [ImageMedia(id: 'm-$id', url: 'https://w/$id-full.jpg')],
      );
      when(
        () => posts.getPostBy(id: 'w-1'),
      ).thenAnswer((_) async => post('w-1', 'ali'));
      when(
        () => posts.getPostBy(id: 'w-2'),
      ).thenAnswer((_) async => post('w-2', 'vali'));
      await pumpIn(tester, inList(FeedPostGlobe(block: _post)));
      final photo = find.ancestor(
        of: find.byWidgetPredicate(
          (w) => w is BlurHashImageThumbnail && w.url == 'https://w/1.jpg',
        ),
        matching: find.byWidgetPredicate((w) => w is OtherPinPhoto),
      );
      expect(photo, findsOneWidget);
      // Two posts there: the layers mark.
      expect(tester.widget<OtherPinPhoto>(photo).photos, 2);

      await tester.tapAt(tester.getRect(photo).center);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(PostPinCard), findsNWidgets(2));
      final grown = tester.widget<PostPinCard>(find.byType(PostPinCard).last);
      expect(grown.big, isTrue);
      expect(grown.showAuthor, isTrue);
      expect(grown.block.author.username, 'ali');
      expect(find.text('ali'), findsOneWidget);
      expect(find.byType(PinCardPosts), findsOneWidget);
      // Each one's counts, once whose it is is known.
      verify(() => posts.statsOf(postId: 'w-1')).called(1);
      verify(() => posts.statsOf(postId: 'w-2')).called(1);

      // Swiped to the other: its own (and whose it is).
      tester.widget<PinCardPosts>(find.byType(PinCardPosts)).onPost(1);
      await tester.pump();
      expect(
        tester.widget<PostPinCard>(find.byType(PostPinCard).last).block.id,
        'w-2',
      );
      expect(find.text('vali'), findsOneWidget);

      // A tap off it shrinks it, back onto its pin as the one on it;
      // grown again, the first is in front.
      await tester.tapAt(const Offset(5, 5));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        tester.widget<PostPinCard>(find.byType(PostPinCard).last).block.id,
        'w-1',
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(PostPinCard), findsOneWidget);
      await tester.tapAt(tester.getRect(photo).center);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(
        tester.widget<PostPinCard>(find.byType(PostPinCard).last).block.id,
        'w-1',
      );
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets("another author's post: not the last one's wishlist while "
        'theirs comes', (tester) async {
      final theirs = Completer<TravelMap>();
      when(
        () => posts.wishlistGlobeOnce(userId: 'other'),
      ).thenAnswer((_) => theirs.future);
      when(
        () => posts.travelMapOf(userId: 'other'),
      ).thenAnswer((_) async => tashkentMap);
      await pumpIn(tester, inList(FeedPostGlobe(block: _post)));
      expect(
        tester.widget<GlobeView>(find.byType(GlobeView)).wishPoints,
        same(wishlist.postPoints),
      );
      final other = PostLargeBlock(
        id: 'post-9',
        author: const PostAuthor(id: 'other', avatarUrl: '', username: 'o'),
        createdAt: DateTime(2026),
        media: const [ImageMedia(id: 'm9', url: '')],
        caption: '',
      );
      await pump(tester, inList(FeedPostGlobe(block: other)));
      await tester.pump();
      final globe = tester.widget<GlobeView>(find.byType(GlobeView));
      expect(globe.wishPoints, isEmpty);
      expect(globe.wishRegions, isEmpty);
      expect(find.byWidgetPredicate((w) => w is OtherPinPhoto), findsNothing);
      theirs.complete(const TravelMap(regions: {}, pins: []));
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('a pin with no photo opens its post, as on their profile', (
      tester,
    ) async {
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) =>
                Scaffold(body: inList(FeedPostGlobe(block: _post))),
            routes: [
              GoRoute(
                name: AppRoutes.post.name,
                path: 'posts/:id',
                builder: (context, state) =>
                    Text('post ${state.pathParameters['id']}'),
              ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [BlocProvider<AppBloc>.value(value: app)],
          child: RepositoryProvider<PostsRepository>.value(
            value: posts,
            child: MaterialApp.router(
              routerConfig: router,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('en'),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      tester.widget<GlobeView>(find.byType(GlobeView)).onWishTap!((
        lat: 19.07,
        lng: 72.88,
        name: 'Mumbai',
      ));
      await tester.pumpAndSettle();
      expect(find.text('post w-3'), findsOneWidget);
    });
  });

  group('a tap on a pin', () {
    /// On a router, as in the app: the place's page is a route.
    Future<void> pumpRouted(WidgetTester tester) async {
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(width: 300, child: FeedPostGlobe(block: _post)),
              ),
            ),
            routes: [
              GoRoute(
                name: AppRoutes.locationPosts.name,
                path: 'location-posts',
                builder: (context, state) {
                  final q = state.uri.queryParameters;
                  return Scaffold(
                    body: Text(
                      'place ${q['userId']} ${q['iso']} ${q['scope']} '
                      '${q['place']} ${q['lat']}',
                    ),
                  );
                },
              ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [BlocProvider<AppBloc>.value(value: app)],
          child: RepositoryProvider<PostsRepository>.value(
            value: posts,
            child: MaterialApp.router(
              routerConfig: router,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('en'),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
    }

    final tashkent = TravelMapTarget(
      region: GeoRegion(
        iso: 'UZ-TK',
        name: 'Tashkent',
        countryCode: 'UZ',
        countryName: 'Uzbekistan',
        rings: const [],
      ),
      point: (lat: 41.36, lng: 69.23, name: 'City'),
    );

    testWidgets("opens the author's posts there, as on their profile", (
      tester,
    ) async {
      await pumpRouted(tester);
      final globe = tester.widget<GlobeView>(find.byType(GlobeView));
      expect(globe.onTargetTap, isNotNull);
      globe.onTargetTap!(tashkent);
      await tester.pumpAndSettle();
      expect(find.text('place author UZ-TK point City 41.36'), findsOneWidget);
    });

    testWidgets('not while the card is grown', (tester) async {
      await pumpRouted(tester);
      await tester.tap(find.byType(BlurHashImageThumbnail));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final globe = tester.widget<GlobeView>(find.byType(GlobeView));
      globe.onTargetTap!(tashkent);
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.textContaining('place '), findsNothing);
      await tester.pump(const Duration(seconds: 1));
    });
  });

  // A wish of the author's own (Plus's Wishlist) on Home: its card on its
  // wishlist pin, from the phone — their travel map has none.
  group('a wish', () {
    // Just made: a post this new is asked for again while its pin isn't on
    // the map; a wish never is.
    final wish = PostLargeBlock(
      id: 'wish-1',
      author: _post.author,
      createdAt: DateTime.now(),
      media: const [ImageMedia(id: 'm1', url: '')],
      caption: '',
      location: 'Samarkand',
      isWish: true,
    );
    const spot = (lat: 39.65, lng: 66.96);
    setUp(() {
      when(() => posts.wishPinOf(postId: 'wish-1')).thenAnswer(
        (_) async => (
          postId: 'wish-1',
          lat: spot.lat,
          lng: spot.lng,
          name: 'Registan',
          thumb: null,
          photos: 1,
        ),
      );
    });

    Future<GlobeView> pumpWish(WidgetTester tester) async {
      await pump(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(width: 300, child: FeedPostGlobe(block: wish)),
        ),
      );
      await tester.pump();
      return tester.widget<GlobeView>(find.byType(GlobeView));
    }

    testWidgets('its card on its wishlist pin, never hidden under their '
        'own; facing it', (tester) async {
      final globe = await pumpWish(tester);
      expect(globe.wishPoints, [
        (lat: spot.lat, lng: spot.lng, name: 'Registan'),
      ]);
      expect(globe.wishesApart, isTrue);
      // Their own pins as ever.
      expect(globe.points.map((p) => p.lat), [41.36]);
      expect(globe.visitedCounts, {'UZ-TK': 1});
      expect(globe.faceTravels, isFalse);
      expect(globe.initialCenter!.lng, spot.lng);

      final key = GlobeController.pinKeyOf(spot);
      final box = tester.getRect(find.byType(FeedPostGlobe));
      final controller = globe.controller!;
      void expectOnPin() {
        final at = box.topLeft + controller.wishPinsAt({key})[key]!;
        final arrow = tester.getRect(_arrow);
        expect(arrow.center.dx, closeTo(at.dx, 0.5));
        expect(arrow.bottom, closeTo(at.dy - GlobeView.pinIconTop - 2, 0.5));
        final photo = tester.getRect(find.byType(BlurHashImageThumbnail));
        expect(photo.center.dx, closeTo(at.dx, 0.5));
      }

      expectOnPin();
      // Turned: it goes with its pin.
      controller.moveTo(spot.lat, spot.lng + 30);
      await tester.pump();
      expect(controller.wishPinsAt({key})[key]!.dx, lessThan(box.width / 2));
      expectOnPin();
      // Not asked again and again for a pin the map will never have.
      await tester.pump(const Duration(seconds: 3));
      verify(
        () => posts.travelMapOf(
          userId: 'author',
          fresh: any(named: 'fresh'),
        ),
      ).called(1);
    });

    testWidgets('a tap on its pin grows the card, as one on its photo', (
      tester,
    ) async {
      final globe = await pumpWish(tester);
      expect(globe.onWishTap, isNotNull);
      globe.onWishTap!((lat: spot.lat, lng: spot.lng, name: 'Registan'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.widget<PostPinCard>(find.byType(PostPinCard)).big, isTrue);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets("on Home with the author's wishlist, which has it: its spot "
        'once, its card (no photo) on it', (tester) async {
      when(() => posts.wishlistGlobeOnce(userId: 'author')).thenAnswer(
        (_) async => const TravelMap(
          regions: {'UZ-SA': 1},
          pins: [
            (
              postId: 'wish-1',
              lat: 39.65,
              lng: 66.96,
              name: 'Registan',
              thumb: 'https://w/own.jpg',
              photos: 1,
            ),
          ],
        ),
      );
      await pump(
        tester,
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 300,
            child: FeedGlobeMode(home: true, child: FeedPostGlobe(block: wish)),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      final globe = tester.widget<GlobeView>(find.byType(GlobeView));
      expect(globe.wishPoints, [
        (lat: spot.lat, lng: spot.lng, name: 'Registan'),
      ]);
      expect(globe.wishesApart, isTrue);
      expect(globe.wishRegions, {'UZ-SA': 1});
      expect(find.byWidgetPredicate((w) => w is OtherPinPhoto), findsNothing);
      expect(find.byType(PostPinCard), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
    });

    testWidgets('a post: no wishlist pin, its own from the map', (
      tester,
    ) async {
      await pump(
        tester,
        SizedBox(width: 300, child: FeedPostGlobe(block: _post)),
      );
      await tester.pump();
      final globe = tester.widget<GlobeView>(find.byType(GlobeView));
      expect(globe.wishPoints, isEmpty);
      expect(globe.onWishTap, isNull);
      expect(globe.initialCenter!.lng, 69.23);
      verifyNever(() => posts.wishPinOf(postId: any(named: 'postId')));
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
