/// The reminder that comes when the app hasn't been opened for three days:
/// on the fourth day (the day it was last opened counting as the first) at
/// 19:00, once. Each time the app is opened it is set again, from that day,
/// so someone who keeps coming back never sees it.
///
/// It is a notification the phone itself shows at that time (nothing from
/// the server, no request): see PushNotifications, which sets it.
///
/// Its text is one of a few, a different one each time one comes.
abstract final class ComeBackReminder {
  /// The notification's id (the app's only notification of its own).
  static const int id = 7300;

  /// Days after the day the app was last opened.
  static const int days = 3;

  /// The hour (on the phone's clock) it comes at.
  static const int hour = 19;

  /// The Android channel it goes on: a channel of its own, so the phone's
  /// settings can turn reminders off without turning off the pushes.
  static const String channelId = 'treepnet_reminders';

  /// When it comes, set at the time stored (ms since epoch), and which text
  /// it shows: the next one shows another text once this one has come.
  static const String atKey = 'come_back_reminder_at';
  static const String variantKey = 'come_back_reminder_variant';

  /// When the reminder comes for the app opened [now].
  static DateTime fireTimeFor(DateTime now) =>
      DateTime(now.year, now.month, now.day + days, hour);

  /// Which of [count] texts the reminder set [now] shows: the one set last
  /// time ([lastVariant], for [lastAt]) while that one hasn't come yet; once
  /// its time has passed (it came), the next one.
  static int variantFor({
    required DateTime now,
    required int count,
    int? lastAt,
    int? lastVariant,
  }) {
    if (count <= 0 || lastAt == null || lastVariant == null) return 0;
    final last = lastVariant % count;
    return now.millisecondsSinceEpoch >= lastAt ? (last + 1) % count : last;
  }
}
