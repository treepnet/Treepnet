import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treepnet/l10n/l10n.dart';

/// Russian says "вишлист", the word itself in Cyrillic letters, not a
/// translation of it ("Хочу посетить").
void main() {
  test('Russian: вишлист everywhere', () async {
    final ru = await AppLocalizations.delegate.load(const Locale('ru'));
    expect(ru.wishlistText, 'Вишлист');
    expect(ru.addToWishlistText, 'Добавить в вишлист');
    expect(ru.removeFromWishlistText, 'Убрать из вишлиста');
    expect(ru.wishPostingText, 'Добавляем в вишлист…');
    expect(ru.wishPostedText, 'Добавлено в вишлист');
    expect(ru.wishNotPublishedText, 'Не добавлено в вишлист');
  });

  test('Russian wishlist counts take the right form', () async {
    final ru = await AppLocalizations.delegate.load(const Locale('ru'));
    expect(ru.wishlistsCountText(1), '1 вишлист');
    expect(ru.wishlistsCountText(3), '3 вишлиста');
    expect(ru.wishlistsCountText(5), '5 вишлистов');
    expect(ru.wishlistsCountText(11), '11 вишлистов');
    expect(ru.wishlistsCountText(21), '21 вишлист');
    expect(ru.wishlistsCount(1), 'Вишлист');
    expect(ru.wishlistsCount(3), 'Вишлиста');
    expect(ru.wishlistsCount(5), 'Вишлистов');
  });

  test('English', () async {
    final en = await AppLocalizations.delegate.load(const Locale('en'));
    expect(en.wishlistsCountText(1), '1 wishlist');
    expect(en.wishlistsCountText(3), '3 wishlists');
    expect(en.wishlistsCount(1), 'Wishlist');
    expect(en.wishlistsCount(3), 'Wishlists');
  });
}
