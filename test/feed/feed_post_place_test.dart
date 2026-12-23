import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:posts_repository/posts_repository.dart';
import 'package:shared/shared.dart';
import 'package:treepnet/feed/new_feed/feed_post_place.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:treepnet/map/geo_regions.dart';

class _MockPostsRepository extends Mock implements PostsRepository {}

/// Home: under the author's name (as Instagram puts it), the post's country
/// and city, read from its pin on the author's travel map.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // The country and the city come from the map data.
  setUpAll(() async => GeoRegions.instance.load());

  /// The author's map as the globe has it: the post's pin, in Tashkent
  /// unless [lat]/[lng] say otherwise.
  late TravelMap map;

  late _MockPostsRepository posts;

  setUp(() {
    posts = _MockPostsRepository();
    when(
      () => posts.travelMapOf(userId: 'author'),
    ).thenAnswer((_) async => map);
  });

  PostLargeBlock post({String? location}) => PostLargeBlock(
    id: 'post-1',
    author: const PostAuthor(id: 'author', avatarUrl: '', username: 'author'),
    createdAt: DateTime(2026),
    media: const [ImageMedia(id: 'm1', url: '')],
    caption: '',
    location: location,
  );

  void pinNamed(String? name, {double lat = 41.31, double lng = 69.28}) =>
      map = TravelMap(
        regions: const {},
        pins: [
          (
            postId: 'post-1',
            lat: lat,
            lng: lng,
            name: name,
            thumb: null,
            photos: 1,
          ),
        ],
      );

  Future<void> pump(
    WidgetTester tester,
    PostBlock block, {
    String lang = 'en',
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: Locale(lang),
        home: RepositoryProvider<PostsRepository>.value(
          value: posts,
          child: Scaffold(body: FeedPostPlace(block: block)),
        ),
      ),
    );
    await tester.pump();
  }

  GeoRegion tashkent() => GeoRegions.instance.regionAt(69.28, 41.31)!;

  for (final name in ['Magic City', null, 'Tashkent, Uzbekistan']) {
    testWidgets('the country and the city, never the spot ($name)', (
      tester,
    ) async {
      pinNamed(name);
      await pump(tester, post(location: 'Tashkent'));
      final city = tashkent();
      expect(city.localizedCountryName('en'), 'Uzbekistan');
      expect(
        find.text(
          '${city.localizedCountryName('en')}, '
          '${city.localizedDisplayName('en')}',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Magic City'), findsNothing);
      // Text alone, as Instagram's: no pin.
      expect(find.byType(Icon), findsNothing);
    });
  }

  testWidgets("the country and the city in the app's language", (tester) async {
    pinNamed('Magic City');
    await pump(tester, post(location: 'Tashkent'), lang: 'ru');
    final city = tashkent();
    expect(
      find.text(
        '${city.localizedCountryName('ru')}, '
        '${city.localizedDisplayName('ru')}',
      ),
      findsOneWidget,
    );
  });

  testWidgets('out at sea: the region as saved', (tester) async {
    pinNamed('Ferry', lat: 40, lng: -40);
    await pump(tester, post(location: 'Tashkent'));
    expect(find.text('Tashkent'), findsOneWidget);
    expect(find.textContaining('Ferry'), findsNothing);
  });

  testWidgets('no name at all: nothing', (tester) async {
    pinNamed(null, lat: 40, lng: -40);
    await pump(tester, post());
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('the map not in yet: the region as saved, then the country and '
      'city', (tester) async {
    pinNamed(null);
    final later = Completer<TravelMap?>();
    when(
      () => posts.travelMapOf(userId: 'author'),
    ).thenAnswer((_) => later.future);
    await pump(tester, post(location: 'Tashkent'));
    expect(find.text('Tashkent'), findsOneWidget);
    later.complete(map);
    // In, then shown.
    await tester.pump();
    await tester.pump();
    final city = tashkent();
    expect(
      find.text(
        '${city.localizedCountryName('en')}, '
        '${city.localizedDisplayName('en')}',
      ),
      findsOneWidget,
    );
    expect(find.text('Tashkent'), findsNothing);
  });

  group('a wish', () {
    final wish = PostLargeBlock(
      id: 'wish-1',
      author: const PostAuthor(id: 'author', avatarUrl: '', username: 'author'),
      createdAt: DateTime(2026),
      media: const [ImageMedia(id: 'm1', url: '')],
      caption: '',
      location: 'Tashkent',
      isWish: true,
    );

    testWidgets('the wishlist mark, then its country and city, from its '
        'own pin', (tester) async {
      // The author's map has no wish (none is a post of theirs).
      pinNamed(null, lat: 40, lng: -40);
      when(() => posts.wishPinOf(postId: 'wish-1')).thenAnswer(
        (_) async => (
          postId: 'wish-1',
          lat: 41.31,
          lng: 69.28,
          name: 'Magic City',
          thumb: null,
          photos: 1,
        ),
      );
      await pump(tester, wish);
      await tester.pump();
      final city = tashkent();
      expect(
        find.text(
          '${city.localizedCountryName('en')}, '
          '${city.localizedDisplayName('en')}',
        ),
        findsOneWidget,
      );
      final mark = find.byKey(const ValueKey('feedPostWishMark'));
      expect(mark, findsOneWidget);
      expect(
        find.descendant(
          of: mark,
          matching: find.byKey(const ValueKey('wishlistIconOff')),
        ),
        findsOneWidget,
      );
      // Before the place, on its line.
      expect(
        tester.getRect(mark).right,
        lessThanOrEqualTo(tester.getRect(find.byType(Text)).left),
      );
      verifyNever(() => posts.travelMapOf(userId: any(named: 'userId')));
    });

    testWidgets('its pin not on the phone: the region as saved, marked', (
      tester,
    ) async {
      when(
        () => posts.wishPinOf(postId: 'wish-1'),
      ).thenAnswer((_) async => null);
      await pump(tester, wish);
      await tester.pump();
      expect(find.text('Tashkent'), findsOneWidget);
      expect(find.byKey(const ValueKey('feedPostWishMark')), findsOneWidget);
    });

    testWidgets('a post: no mark', (tester) async {
      pinNamed(null);
      await pump(tester, post(location: 'Tashkent'));
      await tester.pump();
      expect(find.byKey(const ValueKey('feedPostWishMark')), findsNothing);
      verifyNever(() => posts.wishPinOf(postId: any(named: 'postId')));
    });
  });

  testWidgets('no map (failed): the region as saved', (tester) async {
    pinNamed(null);
    when(
      () => posts.travelMapOf(userId: 'author'),
    ).thenAnswer((_) async => throw Exception('offline'));
    await pump(tester, post(location: 'Tashkent'));
    await tester.pump();
    expect(find.text('Tashkent'), findsOneWidget);
  });
}
