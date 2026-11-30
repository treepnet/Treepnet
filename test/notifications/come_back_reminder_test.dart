import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:treepnet/notifications/push/come_back_reminder.dart';
import 'package:treepnet/notifications/push/push_notifications.dart';

const _texts = [
  (title: 'One', body: 'First'),
  (title: 'Two', body: 'Second'),
  (title: 'Three', body: 'Third'),
];

/// The reminder when the app hasn't been opened for three days: on the
/// fourth at 19:00, once, its text another each time — set by the phone
/// itself (the notifications plugin, its Android side faked here).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('when and which', () {
    test('three days after the day it was opened, at 19:00', () {
      expect(
        ComeBackReminder.fireTimeFor(DateTime(2026, 12, 7, 10, 30)),
        DateTime(2026, 12, 10, 19),
      );
      expect(
        ComeBackReminder.fireTimeFor(DateTime(2026, 12, 7, 23, 59)),
        DateTime(2026, 12, 10, 19),
      );
      // Across a month and a year.
      expect(
        ComeBackReminder.fireTimeFor(DateTime(2026, 1, 30, 8)),
        DateTime(2026, 2, 2, 19),
      );
      expect(
        ComeBackReminder.fireTimeFor(DateTime(2026, 12, 30, 8)),
        DateTime(2027, 1, 2, 19),
      );
    });

    test('the first text first; the same until it came; then the next', () {
      final now = DateTime(2026, 12, 7, 12);
      final later = now.add(const Duration(days: 1)).millisecondsSinceEpoch;
      final earlier = now
          .subtract(const Duration(hours: 1))
          .millisecondsSinceEpoch;
      expect(ComeBackReminder.variantFor(now: now, count: 3), 0);
      // Set before and not come yet (opened again before it): the same one.
      expect(
        ComeBackReminder.variantFor(
          now: now,
          count: 3,
          lastAt: later,
          lastVariant: 1,
        ),
        1,
      );
      // It came: another one, round the three.
      expect(
        ComeBackReminder.variantFor(
          now: now,
          count: 3,
          lastAt: earlier,
          lastVariant: 1,
        ),
        2,
      );
      expect(
        ComeBackReminder.variantFor(
          now: now,
          count: 3,
          lastAt: earlier,
          lastVariant: 2,
        ),
        0,
      );
    });
  });

  group('set by the app', () {
    const channel = MethodChannel('dexterous.com/flutter/local_notifications');
    final calls = <MethodCall>[];

    setUpAll(() async {
      FlutterLocalNotificationsPlatform.instance =
          AndroidFlutterLocalNotificationsPlugin();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return switch (call.method) {
              'initialize' || 'areNotificationsEnabled' => true,
              _ => null,
            };
          });
      SharedPreferences.setMockInitialValues({});
      await PushNotifications.initialize();
      await PushNotifications.clearDelivered();
    });

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      calls.clear();
    });

    List<MethodCall> scheduled() =>
        calls.where((call) => call.method == 'zonedSchedule').toList();

    Future<void> signIn() => PushNotifications.setComeBackReminder(
      channelName: 'Reminders',
      channelDescription: 'About',
      texts: _texts,
    );

    test(
      'signed in: set for the fourth day at 19:00, on its channel',
      () async {
        final opened = DateTime.now();
        await signIn();
        final set = scheduled().single.arguments as Map<Object?, Object?>;
        expect(set['id'], ComeBackReminder.id);
        expect(set['title'], 'One');
        expect(set['body'], 'First');
        // That moment wherever the phone is (Android's and iOS's own zone id).
      expect(set['timeZoneName'], 'Etc/UTC');
        expect(
          DateTime.parse(set['scheduledDateTimeISO8601']! as String),
          ComeBackReminder.fireTimeFor(opened).toUtc(),
        );
        final channels = calls
            .where((call) => call.method == 'createNotificationChannel')
            .map((call) => (call.arguments as Map<Object?, Object?>)['id']);
        expect(channels, contains(ComeBackReminder.channelId));
        // No exact alarm (no extra permission): a little late is fine.
        final specifics = set['platformSpecifics']! as Map<Object?, Object?>;
        expect(specifics['scheduleMode'], 'inexactAllowWhileIdle');
      },
    );

    test('opened again (the tray cleared): set again, from now', () async {
      await signIn();
      calls.clear();
      await PushNotifications.clearDelivered();
      expect(calls.map((call) => call.method), [
        'cancelAll',
        'createNotificationChannel',
        'zonedSchedule',
      ]);
      // It hadn't come: the same text.
      expect((scheduled().single.arguments as Map)['title'], 'One');
    });

    test('opened after it came: the next text', () async {
      final past = DateTime.now().subtract(const Duration(hours: 1));
      SharedPreferences.setMockInitialValues({
        ComeBackReminder.atKey: past.millisecondsSinceEpoch,
        ComeBackReminder.variantKey: 0,
      });
      await signIn();
      expect((scheduled().single.arguments as Map)['title'], 'Two');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt(ComeBackReminder.variantKey), 1);
    });

    test('signed out: it goes, and the tray clearing sets none', () async {
      await signIn();
      calls.clear();
      await PushNotifications.stopComeBackReminder();
      final cancelled = calls.single;
      expect(cancelled.method, 'cancel');
      expect(
        (cancelled.arguments as Map<Object?, Object?>)['id'],
        ComeBackReminder.id,
      );
      calls.clear();
      await PushNotifications.clearDelivered();
      expect(calls.map((call) => call.method), ['cancelAll']);
    });
  });
}
