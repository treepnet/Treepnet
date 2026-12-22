import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// How a list's posts show their author's travel globe in place of their
/// photos ([FeedGlobeMode]).
enum FeedGlobeStyle {
  /// The new feed: the post on the globe as its small card (photo,
  /// buttons, an arrow down to its pin), the author's other posts round it
  /// as their small photos; its country and city under its author's name;
  /// its description beside the arrows under the globe.
  card,

  /// Trends' Maps tab: every post of the author as its small photo on its
  /// pin, any of them growing with its own buttons; the arrows alone under
  /// the globe.
  photos;

  /// The post itself on its pin as its small photo, as the author's other
  /// posts are (the new feed: as its card).
  bool get photosOnPins => this == photos;

  /// One post in front (its card), so one place: its country and city
  /// under its author's name (Trends' look has neither).
  bool get showPlace => this == card;

  /// The new feed's style for someone following [count] people: Trends'
  /// while they follow no one (the feed is then other people's posts alone),
  /// else each post's card.
  static FeedGlobeStyle forFollowings(int count) => count == 0 ? photos : card;

  /// The post's description beside the arrows under the globe, and its time.
  bool get showCaption => this == card;
}

/// Marks a list whose posts show their author's globe in place of their
/// photos (FeedPostGlobe): the new feed, and Trends' Maps tab. Posts
/// anywhere else are as ever.
class FeedGlobeMode extends InheritedWidget {
  const FeedGlobeMode({
    required super.child,
    this.style = FeedGlobeStyle.card,
    this.home = false,
    this.onScreen,
    this.viewportHeight,
    this.aboveFirstPost,
    super.key,
  });

  final FeedGlobeStyle style;

  /// The Home feed's list (not Trends' Maps tab's): over each globe, how
  /// many countries, regions and locations its author has been to, the
  /// locations no more under their name. Under it instead, as Instagram
  /// puts it, the post's country and city while one post is in front
  /// ([showPlace]); nothing in Trends' look (no one post, no one place).
  final bool home;

  /// The author's locations over their globe, with their countries and
  /// regions, not under their name.
  bool get locationsOnGlobe => home;

  /// The post's country and city under its author's name.
  bool get placeUnderName => home && showPlace;

  /// Whether the list is the one on screen (its tab shown, its feed picked):
  /// a grown card's video plays only then — it would play on, aloud, behind
  /// the other tab. Null: always on screen.
  final ValueListenable<bool>? onScreen;

  /// How tall the list's visible part is. On a screen too short for a whole
  /// post (its header, its 4:5 globe and the arrows under it), its globe is
  /// made as much shorter as that takes: the arrows, the list's only way
  /// on, would be off its bottom. Null: always 4:5.
  final double? viewportHeight;

  /// Fires when what the list shows above its first post changes (the
  /// upload banner coming or going): the first post's globe, made shorter
  /// for a short screen, makes room for it too.
  final Listenable? aboveFirstPost;

  bool get photosOnPins => style.photosOnPins;
  bool get showPlace => style.showPlace;
  bool get showCaption => style.showCaption;

  /// The mode [context] is in, if any, read once: for whether there is one
  /// (a list keeps it) and what stays. Its [style] can change (the new feed
  /// follows whether the user follows anyone): see [of].
  static FeedGlobeMode? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<FeedGlobeMode>();

  /// The mode [context] is in, if any; [context] is built again when it
  /// changes (its [style] among others).
  static FeedGlobeMode? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FeedGlobeMode>();

  /// The [viewportHeight] of the list [context] is in; [context] is built
  /// again when it changes.
  static double? viewportHeightOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<FeedGlobeMode>()
      ?.viewportHeight;

  @override
  bool updateShouldNotify(FeedGlobeMode oldWidget) =>
      style != oldWidget.style ||
      home != oldWidget.home ||
      onScreen != oldWidget.onScreen ||
      viewportHeight != oldWidget.viewportHeight ||
      aboveFirstPost != oldWidget.aboveFirstPost;
}

/// How tall a globe list shows, for [FeedGlobeMode.viewportHeight]: its
/// height — but not one the keyboard takes away (a comment being typed in a
/// sheet over the list): that is no short screen, and the globes keep their
/// size (made shorter and taller again on every frame of the keyboard
/// coming, they each laid their whole world out again).
class GlobeListHeight {
  double? _last;

  /// The height for a list laid out in [constraints].
  double of(BuildContext context, BoxConstraints constraints) {
    final keyboard = View.of(context).viewInsets.bottom > 0;
    final last = _last;
    if (keyboard && last != null) return last;
    return _last = constraints.maxHeight;
  }
}
