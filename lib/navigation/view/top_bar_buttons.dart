import 'dart:async';

import 'package:app_ui/app_ui.dart';
import 'package:flutter/material.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:treepnet/navigation/view/bottom_nav_bar.dart';

/// The + at the top of Home and of the user's own profile (as on
/// Instagram's): the new post's page, as the bottom bar's + opens it.
class CreatePostButton extends StatelessWidget {
  const CreatePostButton({this.faded = false, super.key});

  /// Fades when pressed (the profile's buttons), rather than shrinking
  /// (Home's).
  final bool faded;

  @override
  Widget build(BuildContext context) => _TopBarButton(
    key: const ValueKey('topBarCreatePost'),
    label: context.l10n.newPostText,
    faded: faded,
    onTap: () => BottomNavBar.openCreate(context),
    // A bare +, no box round it, as on Instagram's profile.
    icon: CustomPaint(
      size: const Size.square(AppSize.iconSizeMedium),
      painter: PlusIconPainter(color: context.adaptiveColor),
    ),
  );
}

/// A bare + in the app's line icons' stroke (2, round ends), as wide as the
/// settings icon's lines.
class PlusIconPainter extends CustomPainter {
  const PlusIconPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // In a 24 box: from 4 to 20 either way, as the settings icon's lines.
    final unit = size.width / 24;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2 * unit
      ..strokeCap = StrokeCap.round;
    final middle = size.center(Offset.zero);
    canvas
      ..drawLine(
        Offset(4 * unit, middle.dy),
        Offset(20 * unit, middle.dy),
        paint,
      )
      ..drawLine(
        Offset(middle.dx, 4 * unit),
        Offset(middle.dx, 20 * unit),
        paint,
      );
  }

  @override
  bool shouldRepaint(PlusIconPainter oldDelegate) => color != oldDelegate.color;
}

/// The paper plane at the top of Home and of the user's own profile, its
/// unread count on it as on the bottom bar's: Chat, as the bar's Chat tab
/// opens it.
class ChatButton extends StatelessWidget {
  const ChatButton({this.faded = false, super.key});

  /// Fades when pressed (the profile's buttons), rather than shrinking
  /// (Home's).
  final bool faded;

  @override
  Widget build(BuildContext context) => _TopBarButton(
    key: const ValueKey('topBarChat'),
    label: context.l10n.chatsTabText,
    faded: faded,
    onTap: () => unawaited(BottomNavBar.openChat(context)),
    icon: Assets.icons.navChatLined.svg(
      width: AppSize.iconSizeMedium,
      height: AppSize.iconSizeMedium,
      colorFilter: ColorFilter.mode(context.adaptiveColor, BlendMode.srcIn),
    ),
    badged: true,
  );
}

class _TopBarButton extends StatelessWidget {
  const _TopBarButton({
    required this.label,
    required this.faded,
    required this.onTap,
    required this.icon,
    this.badged = false,
    super.key,
  });

  final String label;
  final bool faded;
  final VoidCallback onTap;
  final Widget icon;

  /// With the unread messages' count on it.
  final bool badged;

  @override
  Widget build(BuildContext context) {
    final child = Semantics(
      button: true,
      label: label,
      child: badged ? ChatUnreadBadge(child: icon) : icon,
    );
    return faded
        ? Tappable.faded(onTap: onTap, child: child)
        : Tappable.scaled(onTap: onTap, child: child);
  }
}

/// A white pill floating over a page, above the bottom bar: [label], then a
/// + (the story tray's Share, Trends' Post).
class WhitePillButton extends StatelessWidget {
  const WhitePillButton({required this.label, required this.onTap, super.key});

  final String label;
  final VoidCallback onTap;

  /// About how tall it is, for the room a page leaves for it.
  static const double height = 44;

  @override
  Widget build(BuildContext context) {
    return Tappable.scaled(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.sm + AppSpacing.xxs,
        ),
        decoration: BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(AppSpacing.lg),
          boxShadow: const [
            BoxShadow(
              color: Color(0x66000000),
              blurRadius: 16,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: context.bodyLarge?.copyWith(
                color: AppColors.black,
                fontWeight: AppFontWeight.semiBold,
              ),
            ),
            const Gap.h(AppSpacing.sm),
            const Icon(Icons.add, color: AppColors.black, size: 20),
          ],
        ),
      ),
    );
  }
}
