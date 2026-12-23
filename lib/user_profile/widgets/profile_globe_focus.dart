import 'package:flutter/foundation.dart';

/// A spot the Profile tab's own globe is asked to turn to: where a wish was
/// just made (Plus's Wishlist), its pin about to show there.
///
/// The tab's own profile takes it — its globe tab brought forward — once it
/// is built, or at once if it already is. Nobody else does: another
/// profile, or the user's own opened from somewhere else, leaves it waiting.
abstract final class ProfileGlobeFocus {
  /// The spot waiting to be shown; null once taken.
  static final ValueNotifier<({double lat, double lng})?> request =
      ValueNotifier(null);

  /// Asks the Profile tab's globe to turn to [lat]/[lng].
  static void show(double lat, double lng) =>
      request.value = (lat: lat, lng: lng);

  /// The spot waiting, now no longer waiting.
  static ({double lat, double lng})? take() {
    final spot = request.value;
    request.value = null;
    return spot;
  }
}
