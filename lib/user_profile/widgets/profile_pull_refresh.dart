import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// What a profile asks the server for again on a pull to refresh, or the
/// Profile tab tapped again: the parts the phone doesn't keep live (the rest
/// is synced and changes on its own). Each part adds itself while it is on
/// screen.
class ProfileRefresh {
  final _parts = <Future<void> Function()>{};

  void add(Future<void> Function() part) => _parts.add(part);

  void remove(Future<void> Function() part) => _parts.remove(part);

  /// Every part asked again: done once each has its answer.
  Future<void> call() async {
    await Future.wait([
      for (final part in [..._parts]) part(),
    ]);
  }
}

/// A pull to refresh over the profile, with the app's usual spinner.
///
/// The profile's NestedScrollView doesn't pull past its top: there it hands
/// the drag to the lists inside it, and the globe's tab has none, so nothing
/// moved and a RefreshIndicator never heard of it. The finger is followed
/// here instead, from the moment it comes down, and only from where
/// [startsAt] says (the profile at its top, the finger above the globe):
/// the globe turns, it doesn't refresh.
class ProfilePullRefresh extends StatefulWidget {
  const ProfilePullRefresh({
    required this.onRefresh,
    required this.startsAt,
    required this.child,
    this.edgeOffset = 0,
    super.key,
  });

  final RefreshCallback onRefresh;

  /// Whether a finger coming down at this point (global) may pull.
  final bool Function(Offset position) startsAt;

  /// Where the spinner comes out from, below the top of [child].
  final double edgeOffset;

  final Widget child;

  @override
  State<ProfilePullRefresh> createState() => ProfilePullRefreshState();
}

class ProfilePullRefreshState extends State<ProfilePullRefresh> {
  final _indicator = GlobalKey<RefreshIndicatorState>();

  /// Below the indicator: the pull is told to it from here.
  BuildContext? _below;

  /// The finger followed, where it came down, and whether it pulls yet.
  int? _pointer;
  Offset _down = Offset.zero;
  bool _pulling = false;

  /// Shows the spinner and refreshes, as a pull does.
  Future<void> show() => _indicator.currentState?.show() ?? Future.value();

  void _onDown(PointerDownEvent event) {
    // A second finger: the first one's pull goes on alone.
    if (_pointer != null) return;
    if (!widget.startsAt(event.position)) return;
    _pointer = event.pointer;
    _down = event.position;
    _pulling = false;
  }

  void _onMove(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    final moved = event.position - _down;
    if (!_pulling) {
      if (moved.distance < kTouchSlop) return;
      // Up or sideways (the highlights row): not a pull.
      if (moved.dy <= moved.dx.abs()) return _forget();
      _pulling = true;
      _tell(
        (below) => _PullStart(
          metrics: _metrics,
          context: below,
          dragDetails: DragStartDetails(globalPosition: event.position),
        ),
      );
    }
    // Back above where it came down: the profile scrolls, it isn't pulled.
    if (moved.dy <= 0) return _end();
    _tell(
      (below) => _PullMove(
        metrics: _metrics,
        context: below,
        overscroll: -event.delta.dy,
        dragDetails: DragUpdateDetails(
          globalPosition: event.position,
          delta: Offset(0, event.delta.dy),
          primaryDelta: event.delta.dy,
        ),
      ),
    );
  }

  void _onUp(PointerEvent event) {
    if (event.pointer == _pointer) _end();
  }

  /// Let go: far enough, it refreshes; not, the spinner goes.
  void _end() {
    if (_pulling) {
      _tell(
        (below) => _PullEnd(
          metrics: _metrics,
          context: below,
          dragDetails: DragEndDetails(),
        ),
      );
    }
    _forget();
  }

  void _forget() {
    _pointer = null;
    _pulling = false;
  }

  /// Tells the indicator, from below it.
  void _tell(ScrollNotification Function(BuildContext below) notification) {
    final below = _below;
    if (below != null && below.mounted) notification(below).dispatch(below);
  }

  /// A list at its top, as tall as the profile: how far a pull has to go is
  /// a share of it, as for any list.
  ScrollMetrics get _metrics => FixedScrollMetrics(
    minScrollExtent: 0,
    maxScrollExtent: 0,
    pixels: 0,
    viewportDimension: context.size?.height ?? 0,
    axisDirection: AxisDirection.down,
    devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
  );

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator.adaptive(
      key: _indicator,
      edgeOffset: widget.edgeOffset,
      onRefresh: widget.onRefresh,
      // Only the pull followed here: the profile's own scrolling (and its
      // lists') is not a pull.
      notificationPredicate: (notification) => notification is _Pull,
      child: Listener(
        onPointerDown: _onDown,
        onPointerMove: _onMove,
        onPointerUp: _onUp,
        onPointerCancel: _onUp,
        child: Builder(
          builder: (context) {
            _below = context;
            return widget.child;
          },
        ),
      ),
    );
  }
}

/// The pull, told to the indicator as a list's pull past its top would be.
mixin _Pull on ScrollNotification {}

class _PullStart extends ScrollStartNotification with _Pull {
  _PullStart({
    required super.metrics,
    required super.context,
    required super.dragDetails,
  });
}

class _PullMove extends OverscrollNotification with _Pull {
  _PullMove({
    required super.metrics,
    required super.context,
    required super.overscroll,
    required super.dragDetails,
  });
}

class _PullEnd extends ScrollEndNotification with _Pull {
  _PullEnd({
    required super.metrics,
    required super.context,
    required super.dragDetails,
  });
}
