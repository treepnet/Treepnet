import 'dart:async';
import 'dart:math' as math;

import 'package:app_ui/app_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:treepnet/app/bloc/app_bloc.dart';
import 'package:treepnet/chat/chat.dart';
import 'package:treepnet/feed/feed.dart';
import 'package:treepnet/feed/post/video/video.dart';
import 'package:treepnet/home/home.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:treepnet/navigation/tab_reselect.dart';
import 'package:treepnet/navigation/view/nav_bar_inset.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:user_repository/user_repository.dart';

/// {@template main_bottom_navigation_bar}
/// Bottom navigation bar of the application. It contains the [navigationShell]
/// that will handle the navigation between the different bottom navigation
/// bars.
/// {@endtemplate}
class BottomNavBar extends StatelessWidget {
  /// {@macro bottom_nav_bar}
  const BottomNavBar({required this.navigationShell, super.key});

  /// Navigation shell that will handle the navigation between the different
  /// bottom navigation bars.
  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    final navigationBarItems = mainNavigationBarItems(
      isSelected: (index) => navigationShell.currentIndex == index,
      homeLabel: context.l10n.homeNavBarItemLabel,
      searchLabel: context.l10n.searchNavBarItemLabel,
      createMediaLabel: context.l10n.createMediaNavBarItemLabel,
      reelsLabel: context.l10n.reelsNavBarItemLabel,
      userProfileLabel: context.l10n.profileNavBarItemLabel,
      // Always the Figma glyph — lined, filled while the profile tab is the
      // active one. It used to swap in the user's own avatar once they had
      // one, which left this the only tab in the bar not drawn as an icon.
      userProfileAvatar:
          (navigationShell.currentIndex == 4
                  ? Assets.icons.profileFilled
                  : Assets.icons.profileLined)
              .svg(width: 24, height: 24),
    );
    // Home, Trends and the profile only: a new post and Chat are opened
    // from the tops of the pages (their + and chat buttons).
    final shown = [for (final branch in tabs) navigationBarItems[branch]];
    final selected = tabs.indexOf(navigationShell.currentIndex);
    // iOS 26/27's floating Liquid Glass capsule, icons only as before. The
    // tab pages run on underneath it (see NavBarInset).
    return _ChatSessionStarter(
      child: Padding(
        padding: EdgeInsets.only(bottom: _aboveSystemButtons(context)),
        child: LayoutBuilder(
          builder: (context, constraints) => GlassTabBar.bottom(
            barHeight: NavBarInset.capsuleHeight,
            verticalPadding: NavBarInset.capsuleGap,
            // Only as wide as its tabs need: as far apart as the five were.
            horizontalPadding: sidePadding(
              constraints.maxWidth,
              tabCount: shown.length,
            ),
            selectedIndex: selected < 0 ? 0 : selected,
            onTabSelected: (index) =>
                _open(context, navigationShell, tabs[index]),
            tabs: [
              for (final item in shown)
                GlassTab(
                  icon: item.child ?? Icon(item.icon),
                  semanticLabel: item.label,
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// GlassTabBar.bottom's own room at either side of its capsule, which then
  /// spanned the screen.
  static const double _glassSidePadding = 20;

  /// The tabs the bar had (Home, Trends, +, Chat, the profile).
  static const int _tabsBefore = 5;

  /// The room at either side of the capsule on a screen [width] wide, so
  /// that [tabCount] tabs are as wide, and their icons as far apart, as the
  /// five were across it: the capsule narrower, in the middle.
  static double sidePadding(double width, {required int tabCount}) {
    final perTab = (width - 2 * _glassSidePadding) / _tabsBefore;
    return math.max(_glassSidePadding, (width - perTab * tabCount) / 2);
  }

  /// The glass bar always keeps 20 below its capsule and, unlike the
  /// Material bar it replaced, leaves no room for the system's own bar. That
  /// is right for iOS's home indicator and Android's gesture handle, which
  /// the capsule sits just above. Android 15+ draws the app under its
  /// navigation bar, though, and the three-button one (◁ ○ □) is ~48 tall:
  /// the capsule's lower half went under the buttons. Lifted clear of them,
  /// with a small gap.
  static double _aboveSystemButtons(BuildContext context) {
    if (defaultTargetPlatform != TargetPlatform.android) return 0;
    final system = MediaQuery.viewPaddingOf(context).bottom;
    // A gesture handle's inset is well under this; button bars are 40+.
    if (system < _buttonBarMinHeight) return 0;
    return system - _glassBottomGap + _gapAboveButtons;
  }

  static const double _buttonBarMinHeight = 32;

  /// The glass's room below the capsule.
  static const double _glassBottomGap = NavBarInset.capsuleGap;

  static const double _gapAboveButtons = 6;

  /// The branches the bar's tabs open, in its order: Home, Trends, the
  /// profile. (2 is the new post's camera page, no branch of its own; 3 was
  /// Chat's tab.)
  static const tabs = [0, 1, 4];

  /// The new post's camera page (no branch of its own).
  static const createTab = 2;

  /// Opens the new post's page from anywhere under the bar (Home's and the
  /// profile's +, Trends' Post).
  static void openCreate(BuildContext context) => open(context, createTab);

  /// What [openChat] opens: the chat inbox (something lighter in tests).
  @visibleForTesting
  static WidgetBuilder chatPage = (_) => const ChatInboxPage();

  /// Opens Chat over the whole app, the bar too, from anywhere under it
  /// (Home's and the profile's chat button). Its back arrow, as
  /// Notifications', comes back here, as it was left.
  static Future<void> openChat(BuildContext context) async {
    final videoPlayer = VideoPlayerInheritedWidget.maybeOf(
      context,
    )?.videoPlayerState;
    final shell = StatefulNavigationShell.maybeOf(context);
    videoPlayer?.stopAll();
    await Navigator.of(
      context,
      rootNavigator: true,
    ).push<void>(MaterialPageRoute(builder: chatPage));
    // Back: the tab's videos play again, as when it is opened.
    switch (shell?.widget.currentIndex) {
      case 0:
        videoPlayer?.playFeed();
      case 1:
        videoPlayer?.playTimeline();
    }
  }

  /// Does what a tap on the bar's tab [index] does, from anywhere under the
  /// bar.
  static void open(BuildContext context, int index) =>
      _open(context, StatefulNavigationShell.of(context).widget, index);

  static void _open(
    BuildContext context,
    StatefulNavigationShell navigationShell,
    int index,
  ) {
    // (Always there in the app.)
    final videoPlayer = VideoPlayerInheritedWidget.maybeOf(
      context,
    )?.videoPlayerState;
    // Never enable the swipe for the feed — it swipes its own tabs now.
    HomeProvider().togglePageView(enable: false);
    if ([0, 1, 2, 3].contains(index)) {
      if (index case 0) videoPlayer?.playFeed();
      if (index case 1) videoPlayer?.playTimeline();
      if (index case 2) {
        // New post: jump to the camera page programmatically, but keep the
        // swipe DISABLED. Enabling it let a horizontal drag on New post
        // slide over to the profile/feed page. Back still returns via the
        // PopScope's animateToPage(1), so no swipe is needed here.
        HomeProvider().animateToPage(0);
      }
      // Branch 3 (Chat's, no tab now): no video — any player stopped.
      if (index case 3) videoPlayer?.stopAll();
    } else {
      videoPlayer?.stopAll();
    }
    if (index != 2) {
      navigationShell.goBranch(
        index,
        initialLocation: index == navigationShell.currentIndex,
      );
    }
    if (index == 0) {
      if (!(index == navigationShell.currentIndex)) return;
      // Back to the top; at the first post already, refreshed.
      FeedPageController().tabTappedAgain();
    } else if (index != 2 && index == navigationShell.currentIndex) {
      // Trends, Chat and the profile go back to their top too.
      TabReselect.tapped(index);
    }
  }
}

/// Starts the chat session right after login, once.
///
/// The bar is present whenever the user is signed in, so starting here
/// connects the socket and warms the conversation list, and the chat
/// buttons' badge is live before the inbox is first opened. It used to be
/// the badge's own job, but the glass bar builds each icon twice (again in
/// the lens over the selected tab, which comes and goes as the selection
/// moves): every new copy looked the user's name up and asked again.
class _ChatSessionStarter extends StatefulWidget {
  const _ChatSessionStarter({required this.child});

  final Widget child;

  @override
  State<_ChatSessionStarter> createState() => _ChatSessionStarterState();
}

class _ChatSessionStarterState extends State<_ChatSessionStarter> {
  @override
  void initState() {
    super.initState();
    final me = context.read<AppBloc>().state.user;
    if (!me.isAnonymous) {
      final repo = context.read<UserRepository>();
      unawaited(
        currentChatName(repo, me)
            .then(
              (name) => ChatSession.instance.ensureStarted(
                myUuid: me.id,
                myName: name,
                myAvatarUrl: me.hasAvatar ? me.avatarUrl : null,
              ),
            )
            // Offline at launch: the session retries on its own.
            .catchError((Object _) {}),
      );
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// [child] (Chat's icon: the chat buttons at the top of Home and the
/// profile) with a live unread-messages badge.
class ChatUnreadBadge extends StatelessWidget {
  const ChatUnreadBadge({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: ChatSession.instance.unreadTotal,
      // Badge.count stops at 999+; a tab badge reads better at 99+.
      builder: (context, count, _) => Badge(
        label: Text(count > 99 ? '99+' : '$count'),
        isLabelVisible: count > 0,
        // White pill, black number — the default red-on-white badge was the
        // only saturated colour left in the bar.
        backgroundColor: AppColors.white,
        textColor: AppColors.black,
        child: child,
      ),
    );
  }
}
