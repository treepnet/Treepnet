import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A part of the app the server can switch off, in its config's `features`
/// (version.json, read by AppUpdateGate):
///
/// ```json
/// { "features": { "savedPosts": false }, "android": {...}, "ios": {...} }
/// ```
///
/// Switched off, it is gone from every screen and does none of its work;
/// what people made with it is kept, and back when it is switched on again.
enum AppFeature {
  /// Saving posts (the bookmark on every post) and the saved posts list.
  savedPosts,

  /// Saving profiles (Save in a profile's menu) and the saved profiles list.
  /// With [savedPosts] also off, Settings has no Saved.
  savedProfiles,

  /// The usual feed: off, Home is the new (globe) feed alone, with no switch
  /// between the two, and the usual one is never built.
  classicFeed,

  /// Stories, all of them: the Stories tab, making one, the rings round
  /// avatars, highlights, story pins on the globes, a place's stories, the
  /// story cards in chats, the archive. Off, none shows and none of their
  /// work runs (stories waiting to upload wait).
  stories,

  /// Trends as one globe of everyone's posts. Off, Trends is as it was
  /// before (its Maps and Posts tabs), and the globe is never built.
  newTrends,

  /// A profile's posts grid, and the globe/grid tabs above it. Off, the
  /// profile shows its globe alone, in the tabs' room as well, and the grid
  /// is never built (nor its posts read).
  profileGrid,

  /// The globes' pins going dark once opened (seen). Off, every pin stays
  /// white, opened or not, and none is marked seen.
  seenPins,

  /// The wishlist: its button under others' posts with a place, the count
  /// beside it and the list of who added it. Off, nothing is added or taken
  /// off (what is there stays).
  wishlist,
}

/// Which [AppFeature]s are off: on until the server says otherwise, then as
/// it last said, kept on the phone (offline, or before the config comes, a
/// screen doesn't show a feature for a moment and take it away).
abstract final class AppFeatures {
  static const _key = 'treepnet_features_off';

  /// The features off now.
  static final ValueNotifier<Set<AppFeature>> off = ValueNotifier(const {});

  /// Whether [feature] is on now. Read in a build, see [isOnIn].
  static bool isOn(AppFeature feature) => !off.value.contains(feature);

  /// Whether [feature] is on; [context] is built again when it is switched
  /// (under [AppFeaturesScope]).
  static bool isOnIn(BuildContext context, AppFeature feature) {
    context.dependOnInheritedWidgetOfExactType<AppFeaturesScope>();
    return isOn(feature);
  }

  /// Takes the ones the server last switched off from [preferences], already
  /// open (at start-up, before the first frame).
  static void restore(SharedPreferences preferences) {
    try {
      final names = preferences.getStringList(_key) ?? const <String>[];
      off.value = {
        for (final feature in AppFeature.values)
          if (names.contains(feature.name)) feature,
      };
    } catch (_) {}
  }

  /// What the server's config says, its `features` ([features], null when it
  /// has none: all on), now and for next time. A feature it doesn't name, or
  /// names with anything but `false`, is on.
  static Future<void> apply(Object? features) async {
    final now = <AppFeature>{
      if (features is Map)
        for (final feature in AppFeature.values)
          if (features[feature.name] == false) feature,
    };
    if (!setEquals(now, off.value)) off.value = now;
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setStringList(_key, [
        for (final feature in now) feature.name,
      ]);
    } catch (_) {}
  }
}

/// Builds again what reads [AppFeatures.isOnIn] under it when a feature is
/// switched. Over the whole app.
class AppFeaturesScope
    extends InheritedNotifier<ValueNotifier<Set<AppFeature>>> {
  AppFeaturesScope({required super.child, super.key})
    : super(notifier: AppFeatures.off);
}
