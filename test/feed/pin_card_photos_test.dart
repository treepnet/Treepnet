import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:instagram_blocks_ui/instagram_blocks_ui.dart';
import 'package:shared/shared.dart';
import 'package:treepnet/feed/new_feed/post_pin_card.dart';

PostLargeBlock _post(int photos) => PostLargeBlock(
  id: 'post',
  author: const PostAuthor(id: 'author', avatarUrl: '', username: 'author'),
  createdAt: DateTime(2026),
  caption: '',
  media: [
    for (var i = 1; i <= photos; i++)
      ImageMedia(
        id: 'photo-$i',
        url: 'https://p/$i.jpg',
        thumbUrl: 'https://p/$i-thumb.jpg',
      ),
  ],
);

final _photos = find.byKey(const ValueKey('pinCardPhotos'));
final _several = find.byKey(const ValueKey('pinCardSeveral'));
final _dots = find.byKey(const ValueKey('pinCardDots'));

/// The url of the full photo on screen (a page of the card's photos).
List<String> _shownUrls(WidgetTester tester) => tester
    .widgetList<BlurHashImageThumbnail>(
      find.descendant(
        of: _photos,
        matching: find.byType(BlurHashImageThumbnail),
      ),
    )
    .map((t) => t.url)
    .toList();

/// The page's swipe run out (the photos' own loading never settles).
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// A post of several photos on a globe card: its small card says so (the
/// grids' layers mark); grown, they swipe one by one, with dots for which,
/// starting from the first — and grown again, from the first again.
void main() {
  Future<void> pump(
    WidgetTester tester, {
    required int photos,
    required bool big,
    bool photoOnly = false,
  }) => tester.pumpWidget(
    MaterialApp(
      home: Center(
        child: SizedBox(
          width: 300,
          child: PostPinCard(
            block: _post(photos),
            isLiked: false,
            isBookmarked: false,
            likesCount: 0,
            commentsCount: 0,
            grown: big ? 1 : 0,
            big: big,
            photoOnly: photoOnly,
          ),
        ),
      ),
    ),
  );

  testWidgets('small: the layers mark on a post of several photos only', (
    tester,
  ) async {
    await pump(tester, photos: 3, big: false);
    expect(_several, findsOneWidget);
    expect(_photos, findsNothing);

    await pump(tester, photos: 3, big: false, photoOnly: true);
    expect(_several, findsOneWidget);

    await pump(tester, photos: 1, big: false);
    expect(_several, findsNothing);
  });

  testWidgets('grown: the photos swipe, the dots follow; one photo, no '
      'pages', (tester) async {
    await pump(tester, photos: 3, big: true);
    expect(_several, findsNothing);
    expect(_photos, findsOneWidget);
    expect(_shownUrls(tester), ['https://p/1.jpg']);
    expect(
      find.descendant(of: _dots, matching: find.byType(Container)),
      findsNWidgets(3),
    );
    Offset activeDot() =>
        tester.getCenter(find.byKey(const ValueKey('pinCardDotActive')));
    final first = activeDot();

    await tester.drag(_photos, const Offset(-250, 0));
    await settle(tester);
    expect(_shownUrls(tester), ['https://p/2.jpg']);
    expect(activeDot().dx, greaterThan(first.dx));

    await tester.drag(_photos, const Offset(-250, 0));
    await settle(tester);
    expect(_shownUrls(tester), ['https://p/3.jpg']);

    // Shrunk and grown again: the first photo.
    await pump(tester, photos: 3, big: false);
    await pump(tester, photos: 3, big: true);
    await settle(tester);
    expect(_shownUrls(tester), ['https://p/1.jpg']);

    await pump(tester, photos: 1, big: true);
    expect(_photos, findsNothing);
    expect(_dots, findsNothing);
  });

  testWidgets('just starting to grow (still narrow): the dots of a post of '
      'many photos stay inside the card', (tester) async {
    // Its first frames: a little over the small photo (about 74 wide).
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 90,
            height: 100,
            child: PostPinCard(
              block: _post(10),
              isLiked: false,
              isBookmarked: false,
              likesCount: 0,
              commentsCount: 0,
              grown: 0.05,
              big: true,
              photoOnly: true,
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(
      find.descendant(of: _dots, matching: find.byType(Container)),
      findsNWidgets(10),
    );
    final card = tester.getRect(find.byType(PostPinCard));
    final dots = tester.getRect(_dots);
    expect(dots.left, greaterThanOrEqualTo(card.left));
    expect(dots.right, lessThanOrEqualTo(card.right));
  });

  testWidgets("small pin photos (others' posts): the mark for several", (
    tester,
  ) async {
    final mark = find.byKey(const ValueKey('pinPhotoSeveral'));
    Future<void> photo(int photos) => tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox.square(
            dimension: 60,
            child: OtherPinPhoto(url: 'https://p/1.jpg', photos: photos),
          ),
        ),
      ),
    );
    await photo(4);
    expect(mark, findsOneWidget);
    await photo(1);
    expect(mark, findsNothing);
  });

  testWidgets("a tap on the grown photos is still the card's", (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 300,
            child: PostPinCard(
              block: _post(3),
              isLiked: false,
              isBookmarked: false,
              likesCount: 0,
              commentsCount: 0,
              grown: 1,
              big: true,
              onPhotoTap: () => taps++,
            ),
          ),
        ),
      ),
    );
    await tester.tap(_photos);
    expect(taps, 1);
  });
}
