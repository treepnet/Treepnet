import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:instagram_blocks_ui/instagram_blocks_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:posts_repository/posts_repository.dart';
import 'package:shared/shared.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:treepnet/app/app.dart';
import 'package:treepnet/feed/new_feed/pin_card_place.dart';
import 'package:treepnet/feed/new_feed/post_pin_card.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:treepnet/map/geo_regions.dart';
import 'package:treepnet/map/globe_view.dart';
import 'package:treepnet/navigation/view/nav_bar_inset.dart';
import 'package:treepnet/user_profile/widgets/profile_photo_globe.dart';
import 'package:user_repository/user_repository.dart';

import '../feed/helpers/globe_harness.dart';

typedef _Point = ({double lat, double lng, String? name});

const _istanbul = (lat: 41.01, lng: 28.97);
const _mumbai = (lat: 19.07, lng: 72.88);

/// The author's posts' pins, newest first.
const _pins = <TravelPin>[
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
  // An older post on Istanbul's spot: under the newer one's photo.
  (
    postId: 'post-4',
    lat: 41.01,
    lng: 28.97,
    name: null,
    thumb: 'https://p/4.jpg',
    photos: 1,
  ),
  // No picture: a plain pin.
  (postId: 'post-5', lat: 37.2, lng: 67.3, name: null, thumb: null, photos: 1),
  // Round the back of the globe.
  (
    postId: 'post-6',
    lat: -20,
    lng: -110,
    name: null,
    thumb: 'https://p/6.jpg',
    photos: 1,
  ),
];

/// The globe's pins: the posts', then a story's (no photo).
List<_Point> _pointsOf(List<TravelPin> pins) => [
  for (final pin in pins) (lat: pin.lat, lng: pin.lng, name: pin.name),
  (lat: 40.1, lng: 65.4, name: null),
];

final _photos = find.byType(OtherPinPhoto);

Finder _photoOf(String url) =>
    find.byWidgetPredicate((w) => w is OtherPinPhoto && w.url == url);

/// The post grown (its card's photo).
Finder _card(String id) =>
    find.byWidgetPredicate((w) => w is BlurHashImageThumbnail && w.id == id);

final _like = find.byKey(const ValueKey('pinCardLike'));

Post _post(String id, {List<Media>? media}) => Post(
  id: id,
  createdAt: DateTime(2026),
  author: const User(id: 'author', username: 'author'),
  caption: '',
  media:
      media ??
      [ImageMedia(id: 'm', url: 'https://p/$id-full.jpg', thumbUrl: 'x')],
);

/// The profile's travel globe with the posts' photos on their pins
/// (ProfilePhotoGlobe), as Trends shows them: their places, the taps that
/// grow and shrink them, the globe's own buttons and pins, and nothing drawn
/// or kept for nothing.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // Pins merge by region, as on the phone.
  setUpAll(() async => GeoRegions.instance.load());

  late GlobeHarness harness;
  late MockPostsRepository posts;
  late GlobeController controller;
  late List<TravelMapTarget> targets;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    harness = GlobeHarness();
    posts = harness.posts;
    controller = GlobeController();
    addTearDown(controller.dispose);
    targets = [];
    when(
      () => posts.getPostBy(id: any(named: 'id')),
    ).thenAnswer((call) async => _post(call.namedArguments[#id] as String));
    when(
      () => posts.like(
        id: any(named: 'id'),
        liked: any(named: 'liked'),
      ),
    ).thenAnswer((_) async {});
    when(
      () => posts.bookmarkPost(postId: any(named: 'postId')),
    ).thenAnswer((_) async {});
  });

  ProfilePhotoGlobe globe({
    List<TravelPin> pins = _pins,
    List<_Point>? points,
    EdgeInsets padding = EdgeInsets.zero,
    double grownTop = 0,
  }) => ProfilePhotoGlobe(
    userId: 'author',
    controller: controller,
    visitedCounts: const {},
    points: points ?? _pointsOf(pins),
    pins: pins,
    padding: padding,
    viewerId: 'me',
    onTargetTap: targets.add,
    grownTop: grownTop,
  );

  /// [child] (a globe) [size]d in the top left corner of a page of the app
  /// — or at the top of a page that scrolls, with [scroll].
  Future<void> pump(
    WidgetTester tester,
    Widget child, {
    Size size = const Size(440, 600),
    ScrollController? scroll,
    bool tickers = true,
  }) {
    final box = SizedBox.fromSize(size: size, child: child);
    return tester.pumpWidget(
      MultiBlocProvider(
        providers: [BlocProvider<AppBloc>.value(value: harness.app)],
        child: MultiRepositoryProvider(
          providers: [
            RepositoryProvider<PostsRepository>.value(value: posts),
            RepositoryProvider<UserRepository>.value(value: harness.users),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: Scaffold(
              body: TickerMode(
                enabled: tickers,
                child: scroll == null
                    ? Align(alignment: Alignment.topLeft, child: box)
                    : SingleChildScrollView(
                        controller: scroll,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [box, const SizedBox(height: 2000)],
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Facing Istanbul and Mumbai, whole.
  Future<void> face(WidgetTester tester) async {
    controller.moveTo(35, 50);
    await tester.pump();
  }

  /// Grows Istanbul's photo (post-2), all the way.
  Future<void> grow(WidgetTester tester) async {
    await tester.tapAt(tester.getCenter(_photoOf('https://p/2.jpg')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// Where the photo of the pin drawn [at] stands.
  void expectOnPin(Rect photo, Offset at, {required double side}) {
    expect(photo.center.dx, closeTo(at.dx, 0.5));
    expect(photo.bottom, closeTo(at.dy - GlobeView.pinIconTop - 2, 0.5));
    expect(photo.width, closeTo(side, 0.01));
    expect(photo.height, closeTo(side, 0.01));
  }

  testWidgets('each spot shows the newest photo there, on its pin', (
    tester,
  ) async {
    await pump(tester, globe());
    await face(tester);
    // Stars round it, as round Trends' globe.
    expect(tester.widget<GlobeView>(find.byType(GlobeView)).starry, isTrue);
    expect(
      tester.widgetList<OtherPinPhoto>(_photos).map((photo) => photo.url),
      unorderedEquals(['https://p/2.jpg', 'https://p/3.jpg']),
    );
    final side = PinCardPlace.photoSide(const Size(440, 600));
    expectOnPin(
      tester.getRect(_photoOf('https://p/2.jpg')),
      controller.pinAt(_istanbul)!,
      side: side,
    );
    expectOnPin(
      tester.getRect(_photoOf('https://p/3.jpg')),
      controller.pinAt(_mumbai)!,
      side: side,
    );
    // They go round with their pins.
    controller.moveTo(30, 40);
    await tester.pump();
    expectOnPin(
      tester.getRect(_photoOf('https://p/2.jpg')),
      controller.pinAt(_istanbul)!,
      side: side,
    );
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('close spots: the newer photo, both once zoomed in', (
    tester,
  ) async {
    const pins = <TravelPin>[
      (
        postId: 'tashkent',
        lat: 41.31,
        lng: 69.28,
        name: null,
        thumb: 'https://p/t.jpg',
        photos: 1,
      ),
      (
        postId: 'samarkand',
        lat: 39.65,
        lng: 66.96,
        name: null,
        thumb: 'https://p/s.jpg',
        photos: 1,
      ),
    ];
    await pump(tester, globe(pins: pins));
    controller.moveTo(40.5, 68);
    await tester.pump();
    expect(_photoOf('https://p/t.jpg'), findsOneWidget);
    expect(_photoOf('https://p/s.jpg'), findsNothing);
    controller.moveTo(40.5, 68, zoom: 6);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(_photoOf('https://p/t.jpg'), findsOneWidget);
    expect(_photoOf('https://p/s.jpg'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('at most 40 photos at once', (tester) async {
    tester.view
      ..physicalSize = const Size(1600, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final pins = <TravelPin>[
      for (var lat = -60; lat <= 60; lat += 15)
        for (var lng = -60; lng <= 60; lng += 15)
          (
            postId: 'p$lat:$lng',
            lat: lat.toDouble(),
            lng: lng.toDouble(),
            name: null,
            thumb: 'https://p/$lat:$lng.jpg',
            photos: 1,
          ),
    ];
    await pump(tester, globe(pins: pins), size: const Size(1600, 1600));
    controller.moveTo(0, 0);
    await tester.pump();
    expect(_photos, findsNWidgets(40));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('none under what covers the globe; one half under it shows', (
    tester,
  ) async {
    const pins = <TravelPin>[
      // Its photo all in the top band, over the globe's north.
      (
        postId: 'north',
        lat: 70,
        lng: 50,
        name: null,
        thumb: 'https://p/n.jpg',
        photos: 1,
      ),
      // Its photo across the band's edge.
      (
        postId: 'mid',
        lat: 40,
        lng: 50,
        name: null,
        thumb: 'https://p/m.jpg',
        photos: 1,
      ),
    ];
    await pump(
      tester,
      globe(pins: pins, padding: const EdgeInsets.only(top: 300)),
    );
    controller.moveTo(0, 50);
    await tester.pump();
    expect(_photoOf('https://p/n.jpg'), findsNothing);
    final mid = tester.getRect(_photoOf('https://p/m.jpg'));
    expect(mid.top, lessThan(300));
    expect(mid.bottom, greaterThan(300));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a tap on a photo grows it into the middle, its buttons working; '
      'the globe opens nothing', (tester) async {
    await pump(
      tester,
      globe(padding: const EdgeInsets.only(top: 100, bottom: 80)),
    );
    await face(tester);
    await grow(tester);
    verify(() => posts.getPostBy(id: 'post-2')).called(1);
    verify(() => posts.statsOf(postId: 'post-2')).called(1);
    // Across the part left visible, in its middle: (0,100)–(440,520).
    final card = tester.getRect(_card('post-2'));
    const width = 420 - 24 - PostPinCard.bigFooterHeight;
    expect(card.width, closeTo(width, 0.5));
    expect(card.center.dx, closeTo(220, 0.5));
    expect(
      card.top + (card.width + PostPinCard.bigFooterHeight) / 2,
      closeTo(310, 0.5),
    );
    // The post came in: its full photo.
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is BlurHashImageThumbnail && w.url == 'https://p/post-2-full.jpg',
      ),
      findsOneWidget,
    );
    await tester.tap(_like);
    await tester.pump();
    verify(() => posts.like(id: 'post-2')).called(1);
    await tester.tap(find.byKey(const ValueKey('pinCardSave')));
    await tester.pump();
    verify(() => posts.bookmarkPost(postId: 'post-2')).called(1);
    // Still grown.
    expect(_like, findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(targets, isEmpty);
  });

  testWidgets('a tap off it shrinks it back onto its pin', (tester) async {
    await pump(tester, globe());
    await face(tester);
    await grow(tester);
    expect(_like, findsOneWidget);
    await tester.tapAt(const Offset(430, 590));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(_like, findsNothing);
    // Back on its pin, as a photo again.
    expect(_photoOf('https://p/2.jpg'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(targets, isEmpty);
  });

  testWidgets('a tap on its photo shrinks it; one on it shrinking grows it', (
    tester,
  ) async {
    await pump(tester, globe());
    await face(tester);
    await grow(tester);
    final grown = tester.getRect(_card('post-2'));
    await tester.tapAt(grown.center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    // Shrinking: a tap on it grows it again.
    await tester.tapAt(tester.getCenter(_card('post-2')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.getRect(_card('post-2')).width, closeTo(grown.width, 0.5));
    expect(_like, findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a scroll of the page shrinks it', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await pump(tester, globe(), scroll: scroll);
    await face(tester);
    await grow(tester);
    expect(_like, findsOneWidget);
    scroll.jumpTo(10);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(_like, findsNothing);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a drag over a photo turns the globe, not the page', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await pump(tester, globe(), scroll: scroll);
    await face(tester);
    final before = controller.center;
    await tester.dragFrom(
      tester.getCenter(_photoOf('https://p/2.jpg')),
      const Offset(0, -150),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(controller.center.lat, isNot(closeTo(before.lat, 1)));
    expect(scroll.offset, 0);
    // Nothing grew.
    expect(_like, findsNothing);
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets("a pin's icon under a photo opens its place; the photo doesn't", (
    tester,
  ) async {
    await pump(tester, globe());
    await face(tester);
    final at = controller.pinAt(_istanbul)!;
    await tester.tapAt(at - const Offset(0, 15));
    await tester.pump(const Duration(milliseconds: 500));
    expect(targets, hasLength(1));
    expect(targets.single.point?.lat, 41.01);
    expect(targets.single.point?.lng, 28.97);
    // The photo over it grows instead.
    targets.clear();
    await grow(tester);
    expect(_like, findsOneWidget);
    expect(targets, isEmpty);
    // A pin tapped while it is grown only shrinks it.
    await tester.tapAt(controller.pinAt(_mumbai)! - const Offset(0, 15));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(_like, findsNothing);
    expect(targets, isEmpty);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets("the globe's +, − and back buttons down by the bottom bar (what "
      "covers the globe's bottom), over the photos; gone while one is grown", (
    tester,
  ) async {
    await pump(tester, globe(padding: const EdgeInsets.only(bottom: 85)));
    await face(tester);
    final view = tester.widget<GlobeView>(find.byType(GlobeView));
    expect(view.showButtons, isFalse);
    expect(view.claimTap, isNotNull);
    expect(view.faceTravels, isTrue);
    final buttons = tester.getRect(find.byType(GlobeButtons));
    expect(buttons.right, 440 - GlobeButtons.inset);
    // The last one on the bar's capsule's middle line.
    expect(
      tester.getCenter(find.byIcon(Icons.my_location)).dy,
      600 - 85 + NavBarInset.capsuleMiddle,
    );
    expect(buttons.bottom, 600 - GlobeButtons.bottomBy(85));
    // Drawn after the photos (over them).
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
    expect(indexOf(find.byType(GlobeButtons)), greaterThan(indexOf(_photos)));
    // Their zoom, as the globe's own (it steps per frame).
    Future<void> fly() async {
      for (var i = 0; i < 120; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    final zoom = controller.zoom;
    await tester.tap(find.byIcon(Icons.add));
    await fly();
    expect(controller.zoom, greaterThan(zoom + 0.5));
    await tester.tap(find.byIcon(Icons.remove));
    await fly();
    expect(controller.zoom, closeTo(zoom, 0.1));
    controller.moveTo(35, 50, zoom: zoom);
    await tester.pump();

    await grow(tester);
    final ignoring = tester.widget<IgnorePointer>(
      find
          .ancestor(
            of: find.byType(GlobeButtons),
            matching: find.byType(IgnorePointer),
          )
          .first,
    );
    expect(ignoring.ignoring, isTrue);
    final opacity = tester.widget<Opacity>(
      find
          .ancestor(
            of: find.byType(GlobeButtons),
            matching: find.byType(Opacity),
          )
          .first,
    );
    expect(opacity.opacity, 0);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('at rest, nothing is worked out; with no photos, no layer', (
    tester,
  ) async {
    await pump(tester, globe());
    await face(tester);
    final photo = tester.getRect(_photoOf('https://p/2.jpg'));
    // The globe still: no frame of its for the photos to follow. (The
    // pictures never come in a test: their spinners are what still draws.)
    var frames = 0;
    void count() => frames++;
    controller.frames.addListener(count);
    addTearDown(() => controller.frames.removeListener(count));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    expect(frames, 0);
    expect(tester.getRect(_photoOf('https://p/2.jpg')), photo);
    expect(find.byKey(const ValueKey('globePhotos')), findsOneWidget);

    // No post with a picture: no layer, and nothing drawn at all.
    const plain = <TravelPin>[
      (postId: 'p', lat: 41.01, lng: 28.97, name: null, thumb: null, photos: 1),
    ];
    await pump(tester, globe(pins: plain));
    await tester.pump();
    expect(find.byKey(const ValueKey('globePhotos')), findsNothing);
    expect(_photos, findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('resized (the header collapsing): on their pins that frame', (
    tester,
  ) async {
    await pump(tester, globe());
    await face(tester);
    await pump(tester, globe(), size: const Size(440, 450));
    // One frame: no frame later to catch up in.
    final at = controller.pinAt(_istanbul)!;
    final photo = tester.getRect(_photoOf('https://p/2.jpg'));
    expect(photo.center.dx, closeTo(at.dx, 0.5));
    expect(photo.bottom, closeTo(at.dy - GlobeView.pinIconTop - 2, 0.5));
    expect(
      photo.width,
      closeTo(PinCardPlace.photoSide(const Size(440, 450)), 0.01),
    );
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('the post grown gone: it goes, and its counts with it', (
    tester,
  ) async {
    final stats = StreamController<PostStats>.broadcast();
    var cancelled = false;
    stats.onCancel = () => cancelled = true;
    addTearDown(stats.close);
    when(() => posts.statsOf(postId: 'post-2')).thenAnswer((_) => stats.stream);
    final points = _pointsOf(_pins);
    await pump(tester, globe(points: points));
    await face(tester);
    await grow(tester);
    expect(_like, findsOneWidget);
    expect(stats.hasListener, isTrue);
    // Deleted: not among the pins any more.
    final left = [
      for (final pin in _pins)
        if (pin.postId != 'post-2') pin,
    ];
    await pump(tester, globe(pins: left));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(_like, findsNothing);
    expect(_card('post-2'), findsNothing);
    expect(cancelled, isTrue);
    // The older post on that spot shows now.
    expect(_photoOf('https://p/4.jpg'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('gone while grown: nothing left listening', (tester) async {
    final stats = StreamController<PostStats>.broadcast();
    var cancelled = false;
    stats.onCancel = () => cancelled = true;
    addTearDown(stats.close);
    when(() => posts.statsOf(postId: 'post-2')).thenAnswer((_) => stats.stream);
    await pump(tester, globe());
    await face(tester);
    await grow(tester);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(cancelled, isTrue);
    // No route left on the screen's taps.
    await tester.tapAt(const Offset(100, 100));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a page over the globe (its tickers off): a grown reel waits', (
    tester,
  ) async {
    await pump(tester, globe());
    await face(tester);
    await grow(tester);
    PostPinCard card() => tester.widget<PostPinCard>(find.byType(PostPinCard));
    expect(card().playVideo, isTrue);
    expect(card().videoPaused, isFalse);
    await pump(tester, globe(), tickers: false);
    expect(card().videoPaused, isTrue);
    await pump(tester, globe());
    expect(card().videoPaused, isFalse);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a frame moves the photos only; growing leaves the globe be', (
    tester,
  ) async {
    final points = _pointsOf(_pins);
    await pump(tester, globe(points: points));
    await face(tester);
    final photo = tester.widget(_photoOf('https://p/2.jpg'));
    controller.moveTo(30, 45);
    await tester.pump();
    expect(
      identical(tester.widget(_photoOf('https://p/2.jpg')), photo),
      isTrue,
    );
    final view = tester.widget(find.byType(GlobeView));
    await grow(tester);
    expect(identical(tester.widget(find.byType(GlobeView)), view), isTrue);
    // New pins: the globe gets them.
    await pump(tester, globe(points: [...points]));
    expect(identical(tester.widget(find.byType(GlobeView)), view), isFalse);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('grown below what stands over its top (the travel count)', (
    tester,
  ) async {
    await pump(
      tester,
      globe(padding: const EdgeInsets.only(top: 100, bottom: 80), grownTop: 44),
    );
    await face(tester);
    await grow(tester);
    // The part left visible: (0,100)–(440,520); the card from 144 down.
    final card = tester.getRect(_card('post-2'));
    expect(card.top, greaterThanOrEqualTo(144 - 0.5));
    expect(card.top + card.width + PostPinCard.bigFooterHeight, lessThan(520));
    expect(card.center.dx, closeTo(220, 0.5));
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a newer post on the spot of the one grown leaves it grown', (
    tester,
  ) async {
    await pump(tester, globe());
    await face(tester);
    await grow(tester);
    expect(_like, findsOneWidget);
    // Posted again at the same place (its exact point picked again) while
    // this one is grown.
    await pump(
      tester,
      globe(
        pins: [
          (
            postId: 'post-9',
            lat: 41.01,
            lng: 28.97,
            name: null,
            thumb: 'https://p/9.jpg',
            photos: 1,
          ),
          ..._pins,
        ],
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(_like, findsOneWidget);
    expect(_card('post-2'), findsOneWidget);
    // Shrunk: the spot shows its newest photo.
    await tester.tapAt(const Offset(430, 590));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(_like, findsNothing);
    expect(_photoOf('https://p/9.jpg'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a drag on the grown card shrinks it, the page left still', (
    tester,
  ) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    await pump(tester, globe(), scroll: scroll);
    await face(tester);
    await grow(tester);
    final card = tester.getRect(_card('post-2'));
    await tester.dragFrom(card.center, const Offset(0, -120));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(_like, findsNothing);
    expect(scroll.offset, 0);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('a finger lifted after the globe went taps nothing', (
    tester,
  ) async {
    await pump(tester, globe());
    await face(tester);
    // Down on a photo; the page changes under it (no route: no cancel).
    final finger = await tester.startGesture(
      tester.getCenter(_photoOf('https://p/2.jpg')),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpWidget(const SizedBox());
    await finger.up();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
    verifyNever(() => posts.getPostBy(id: any(named: 'id')));
  });

  testWidgets('the globe turning behind the grown card leaves the card be', (
    tester,
  ) async {
    await pump(tester, globe());
    await face(tester);
    await grow(tester);
    final card = tester.widget(find.byType(PostPinCard));
    // A drag on the globe off the card turns it and leaves the card big.
    await tester.dragFrom(const Offset(430, 590), const Offset(-60, 0));
    await tester.pump(const Duration(milliseconds: 16));
    expect(_like, findsOneWidget);
    expect(identical(tester.widget(find.byType(PostPinCard)), card), isTrue);
    await tester.pump(const Duration(seconds: 2));
    expect(identical(tester.widget(find.byType(PostPinCard)), card), isTrue);
  });

  // Shorter than the card: in its middle, as before. Room for it: its
  // buttons the margin above the bottom.
  for (final (bottom, name, margin) in [
    (70.0, 'shorter than it', 0.0),
    (40.0, 'just fits it', 12.0),
  ]) {
    testWidgets('a short visible part ($name): its buttons stay in it', (
      tester,
    ) async {
      await pump(
        tester,
        globe(padding: EdgeInsets.only(top: 100, bottom: bottom), grownTop: 44),
        size: const Size(380, 300),
      );
      await face(tester);
      await grow(tester);
      final photo = tester.getRect(_card('post-2'));
      final cardBottom = photo.top + photo.width + PostPinCard.bigFooterHeight;
      expect(cardBottom, lessThanOrEqualTo(300 - bottom - margin + 0.5));
      expect(photo.top, greaterThanOrEqualTo(100 - 0.5));
      await tester.pump(const Duration(seconds: 1));
    });
  }

  testWidgets("a mouse click on the grown card's like is a like", (
    tester,
  ) async {
    await pump(tester, globe());
    await face(tester);
    await grow(tester);
    final mouse = await tester.startGesture(
      tester.getCenter(_like),
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveBy(const Offset(0, 2));
    await mouse.up();
    await tester.pump();
    verify(() => posts.like(id: 'post-2')).called(1);
    await tester.pump(const Duration(milliseconds: 500));
    expect(_like, findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });
}
