import 'dart:async';

import 'package:app_ui/app_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:treepnet/app/app.dart';
import 'package:treepnet/feed/feed_mode.dart';
import 'package:treepnet/feed/widgets/top_bar_tab.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:treepnet/navigation/view/top_bar_buttons.dart';
import 'package:treepnet/notifications/push/push_notifications.dart';
import 'package:treepnet/notifications/view/notifications_page.dart';
import 'package:user_repository/user_repository.dart';

/// The feed's header from the design: two centered tabs — `Posts` and
/// `Stories` — with the active one underlined; on the right the notification
/// bell, then the chat button; on the left the + (a new post, as on
/// Instagram's profile) and, on Posts only, the switch between the usual
/// feed and the new one. While stories are switched off there is nothing to
/// switch between, so the app's name stands in the middle in their place.
class FeedTopBar extends StatelessWidget {
  const FeedTopBar({
    required this.currentTab,
    required this.onTabChanged,
    this.showStories = true,
    this.feedMode = FeedMode.classic,
    this.onFeedModeChanged,
    super.key,
  });

  /// 0 = Posts, 1 = Stories.
  final int currentTab;

  final ValueSetter<int> onTabChanged;

  /// Whether the tabs are there (not while stories are switched off: the
  /// app's name instead).
  final bool showStories;

  /// The feed the Posts tab shows, and where a pick on the switch goes.
  final FeedMode feedMode;
  final ValueSetter<FeedMode>? onFeedModeChanged;

  /// Both sides the same width, so the tabs stay in the middle: room for two
  /// icons (the + alone on the left; the bell and chat on the right), more
  /// with the switch beside the +.
  static const double _side = 78;
  static const double _sideWithSwitch =
      AppSpacing.md +
      AppSize.iconSizeMedium +
      AppSpacing.md +
      FeedModeSwitch._width;

  @override
  Widget build(BuildContext context) {
    final withSwitch = currentTab == 0 && onFeedModeChanged != null;
    final side = withSwitch ? _sideWithSwitch : _side;
    return SafeArea(
      bottom: false,
      child: Container(
        height: 52,
        decoration: const BoxDecoration(
          border: Border(
            bottom: BorderSide(color: AppColors.borderOutline, width: 1),
          ),
        ),
        child: Row(
          children: [
            SizedBox(
              width: side,
              child: Padding(
                padding: const EdgeInsets.only(left: AppSpacing.md),
                child: Row(
                  children: [
                    const CreatePostButton(),
                    if (withSwitch) ...[
                      const Gap.h(AppSpacing.md),
                      FeedModeSwitch(
                        mode: feedMode,
                        onChanged: onFeedModeChanged!,
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Expanded(
              // A narrow phone shrinks the tabs a little rather than let them
              // run under the switch or the bell.
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: showStories
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TopBarTab(
                              label: context.l10n.postsText,
                              isActive: currentTab == 0,
                              onTap: () => onTabChanged(0),
                            ),
                            const Gap.h(AppSpacing.xlg),
                            TopBarTab(
                              label: context.l10n.storiesText,
                              isActive: currentTab == 1,
                              onTap: () => onTabChanged(1),
                            ),
                          ],
                        )
                      : const _Wordmark(),
                ),
              ),
            ),
            SizedBox(
              width: side,
              child: Padding(
                padding: const EdgeInsets.only(right: AppSpacing.md),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Tappable.scaled(
                      onTap: () {
                        // Clear the badge on open. The watermark lives on
                        // the profile row, which the count query joins, so
                        // the badge drops without any extra refresh
                        // plumbing.
                        unawaited(
                          context.read<UserRepository>().markNotificationsSeen(
                            userId: context.read<AppBloc>().state.user.id,
                          ),
                        );
                        Navigator.of(context).push<void>(
                          MaterialPageRoute(
                            builder: (_) => const NotificationsPage(),
                          ),
                        );
                      },
                      child: const _BellIcon(),
                    ),
                    const Gap.h(AppSpacing.md),
                    const ChatButton(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The switch at the feed's top left: the new feed (the profile's globe) or
/// the usual one (the profile's grid). A small Liquid Glass bar, as the
/// bottom bar: the picked side sits on the liquid pill, its icon filled; the
/// other side's icon is lined.
class FeedModeSwitch extends StatelessWidget {
  const FeedModeSwitch({
    required this.mode,
    required this.onChanged,
    super.key,
  });

  final FeedMode mode;
  final ValueSetter<FeedMode> onChanged;

  /// The old switch's size, so the tabs beside it stay where they were.
  static const double _width = 66;
  static const double _height = 30;

  static const _modes = [FeedMode.globe, FeedMode.classic];

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // Its own layer: the pill's animation repaints the switch alone, not the
    // feed's header around it.
    return RepaintBoundary(
      child: SizedBox(
        width: _width,
        height: _height,
        child: GlassTabBar.inline(
          selectedIndex: _modes.indexOf(mode),
          onTabSelected: (index) {
            final picked = _modes[index];
            // The glass bar reports a tap on the side already picked too;
            // that one must not set the feed again.
            if (picked != mode) onChanged(picked);
          },
          barHeight: _height,
          iconSize: 16,
          spacing: 0,
          tabPadding: EdgeInsets.zero,
          tabs: [
            GlassTab(
              icon: _icon(Assets.icons.globusLined),
              activeIcon: _icon(Assets.icons.globusFilled),
              semanticLabel: l10n.feedModeNewText,
            ),
            GlassTab(
              icon: _icon(Assets.icons.postsLined),
              activeIcon: _icon(Assets.icons.postsFilled),
              semanticLabel: l10n.feedModeClassicText,
            ),
          ],
        ),
      ),
    );
  }

  static Widget _icon(SvgGenImage icon) => icon.svg(
    width: 16,
    height: 16,
    colorFilter: const ColorFilter.mode(AppColors.white, BlendMode.srcIn),
  );
}

/// The bell with a live unread count, styled like the chat badge in the bottom
/// bar so the two read as the same thing.
///
/// The stream is captured once in [initState]: rebuilding the top bar on every
/// tab change would otherwise re-subscribe on each build.
class _BellIcon extends StatefulWidget {
  const _BellIcon();

  @override
  State<_BellIcon> createState() => _BellIconState();
}

class _BellIconState extends State<_BellIcon> {
  late final Stream<int> _unread;

  @override
  void initState() {
    super.initState();
    final userId = context.read<AppBloc>().state.user.id;
    _unread = context.read<UserRepository>().unreadNotificationsCount(
      userId: userId,
    );
  }

  @override
  Widget build(BuildContext context) {
    final icon = Assets.icons.notificationLined.svg(
      width: AppSize.iconSizeMedium,
      height: AppSize.iconSizeMedium,
      colorFilter: ColorFilter.mode(context.adaptiveColor, BlendMode.srcIn),
    );

    // Notifications turned off on the phone count as one: the list then
    // starts with the way to turn them on, and the 1 goes once they are.
    return ValueListenableBuilder<bool?>(
      valueListenable: PushNotifications.allowed,
      builder: (context, allowed, _) => StreamBuilder<int>(
        stream: _unread,
        builder: (context, snapshot) {
          final count = (snapshot.data ?? 0) + (allowed == false ? 1 : 0);
          return Badge.count(
            count: count,
            isLabelVisible: count > 0,
            backgroundColor: AppColors.white,
            textColor: AppColors.black,
            child: icon,
          );
        },
      ),
    );
  }
}

/// The app's name, in its own lettering, where the tabs stood.
class _Wordmark extends StatelessWidget {
  const _Wordmark();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: const Text(
        'Treepnet',
        style: TextStyle(
          fontFamily: FontFamily.lobster,
          package: 'app_ui',
          fontSize: 30,
          height: 1,
          color: AppColors.white,
        ),
      ),
    );
  }
}
