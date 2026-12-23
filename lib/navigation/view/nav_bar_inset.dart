import 'dart:io' show Platform;

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:shared/shared.dart' show logE;

/// The bottom bar is iOS 26/27's floating Liquid Glass capsule
/// (liquid_glass_widgets): the tab pages run on underneath it, seen through
/// the glass. These two calls set the glass up; [bootstrap] makes them.
abstract final class LiquidGlassSetup {
  /// Loads the glass shaders before the first frame, so the bar never shows
  /// an unshaded frame.
  ///
  /// It runs just before `runApp`, so it must never keep the app from
  /// opening: the package doesn't catch a premium shader that fails to load,
  /// and a load that hangs would hold the splash for good. Either way the app
  /// opens; the glass widgets load their shaders again when they first build.
  static Future<void> initialize() async {
    try {
      await LiquidGlassWidgets.initialize(
        // Its warning of slow frames (debug builds only, sent on to the crash
        // log) measures the iOS simulator's GPU there, which says nothing of
        // a phone's: on for phones only.
        enablePerformanceMonitor: !await _onIosSimulator(),
      ).timeout(const Duration(seconds: 3));
    } catch (error, stackTrace) {
      logE('Liquid Glass setup failed', error: error, stackTrace: stackTrace);
    }
  }

  /// Whether this is the iOS simulator. Not asked in a release build (the
  /// monitor is off there anyway). Dart sees no environment on iOS, so the
  /// simulator's own variables can't tell.
  static Future<bool> _onIosSimulator() async {
    if (kReleaseMode || !Platform.isIOS) return false;
    try {
      final ios = await DeviceInfoPlugin().iosInfo.timeout(
        const Duration(seconds: 1),
      );
      return !ios.isPhysicalDevice;
    } catch (_) {
      return false;
    }
  }

  /// The app, inside what the glass widgets need. The app is a
  /// `MaterialApp`, so the glass follows its theme, not the phone's.
  static Widget wrap(Widget app) => LiquidGlassWidgets.wrap(
    child: app,
    brightnessResolver: Theme.maybeBrightnessOf,
  );
}

/// How much of the bottom of a tab page the floating bottom bar covers.
///
/// The tab pages run on under the bar, with no bottom inset of their own, so
/// the glass has them behind it. Each page leaves this much room after its
/// last row (a list's end, a grid's end, a button pinned to the bottom), so
/// nothing ends up behind the bar for good. Zero anywhere outside the tabs:
/// pages pushed over them have no bar.
class NavBarInset extends InheritedWidget {
  const NavBarInset({required this.height, required super.child, super.key});

  final double height;

  /// The bar's glass capsule: its height, and the room the glass keeps above
  /// and below it (the bar is that room, the capsule and that room again,
  /// lifted over Android's three system buttons when they are there).
  static const double capsuleHeight = 64;
  static const double capsuleGap = 20;

  /// How far down from the top of the bar's room ([height]) the middle of
  /// its capsule is, wherever the bar is lifted to.
  static const double capsuleMiddle = capsuleGap + capsuleHeight / 2;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<NavBarInset>()?.height ?? 0;

  @override
  bool updateShouldNotify(NavBarInset oldWidget) => height != oldWidget.height;
}
