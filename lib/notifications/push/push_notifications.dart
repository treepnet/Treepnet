import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:treepnet/notifications/push/come_back_reminder.dart';
import 'package:user_repository/user_repository.dart';

/// Thin wrapper around Firebase Cloud Messaging + local notifications.
///
/// FCM is only the transport here; the server decides what to send.
/// See `PUSH_NOTIFICATIONS_PLAN.md`.
class PushNotifications {
  PushNotifications._();

  static final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();

  /// Must match the channel id in the FCM manifest meta-data so background and
  /// foreground notifications share one channel.
  static const AndroidNotificationChannel _channel = AndroidNotificationChannel(
    'treepnet_default_channel',
    'Notifications',
    description: 'Likes, comments, follows and messages',
    importance: Importance.high,
  );

  /// The local-notifications plugin (OS display path) is ready. Does NOT need
  /// Firebase, so the OS can show notifications — including `simctl push` on
  /// the simulator and any local notification — on every flavor.
  static bool _localReady = false;

  /// Firebase Cloud Messaging (the remote-push transport) is available. Only
  /// true on a flavor that has a Firebase config (GoogleService-Info.plist /
  /// google-services.json). Real remote push needs this AND a real device.
  static bool _fcmReady = false;

  static final _taps = StreamController<Map<String, String>>.broadcast();

  /// Notifications tapped while the app was running in the background: their
  /// data (`type`, ids) plus `title`.
  static Stream<Map<String, String>> get taps => _taps.stream;

  /// The notification the app was launched from, once FCM is up.
  static final _launch = Completer<Map<String, String>?>();
  static bool _launchTaken = false;

  /// The notification the app was launched from (null if none) — handed out
  /// once.
  static Future<Map<String, String>?> takeLaunchNotification() async {
    final data = await _launch.future;
    if (_launchTaken) return null;
    _launchTaken = true;
    return data;
  }

  static Map<String, String> _tapData(RemoteMessage message) => {
    for (final MapEntry(:key, :value) in message.data.entries) key: '$value',
    if (message.notification?.title != null)
      'title': message.notification!.title!,
  };

  /// One-time setup. Two independent halves:
  ///  1. Local notifications + Android channel — no Firebase needed, so the OS
  ///     display path works on any flavor/device (and on the simulator).
  ///  2. FCM transport — only when a Firebase config exists; no-ops otherwise.
  /// Called from `bootstrap`; never throws to the caller.
  static Future<void> initialize() async {
    // 1) Local notifications (OS display path) — Firebase-independent.
    if (!_localReady) {
      const androidInit = AndroidInitializationSettings('ic_stat_notification');
      // Don't request iOS permission here — the prompt must appear in-context
      // (see `registerForUser`), never on app launch.
      const iosInit = DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      );
      // Pushes are drawn by the phone; the app's only own notification, the
      // come-back reminder, just opens the app: no tap of ours to handle here.
      await _local.initialize(
        settings: const InitializationSettings(
          android: androidInit,
          iOS: iosInit,
        ),
      );
      await _local
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.createNotificationChannel(_channel);
      _localReady = true;
      // Seen once the app is in front: clear the tray now and on each return.
      // On each return the permission is read again too: it may have been
      // turned on (or off) in the phone's settings meanwhile.
      unawaited(clearDelivered());
      unawaited(refreshPermission());
      _lifecycle ??= AppLifecycleListener(
        onResume: () {
          unawaited(clearDelivered());
          unawaited(refreshPermission());
        },
      );
      final texts = _channelTexts;
      if (texts != null) {
        await localizeChannel(name: texts.name, description: texts.description);
      }
    }

    // 2) FCM transport — remote push. No-ops without a Firebase config.
    if (!_fcmReady) {
      try {
        // Bounded so a hung Firebase init can never keep this future pending.
        await Firebase.initializeApp().timeout(const Duration(seconds: 10));
        // No background handler: every push we send is a *notification*
        // message, which the phone shows by itself, and a tap still opens the
        // app (below). A handler — even an empty one — made Android start a
        // second, hidden copy of the app for a push in the background. Add one
        // back only for data-only messages.
        _fcmReady = true;
        FirebaseMessaging.onMessageOpenedApp.listen(
          (message) => _taps.add(_tapData(message)),
        );
        final initial = await FirebaseMessaging.instance.getInitialMessage();
        if (!_launch.isCompleted) {
          _launch.complete(initial == null ? null : _tapData(initial));
        }
      } catch (error) {
        if (!_launch.isCompleted) _launch.complete(null);
        // No Firebase config for this flavor, or init timed out. Local
        // notifications still work; there's just no remote-push transport.
        if (kDebugMode) {
          // ignore: avoid_print
          print('PushNotifications: FCM disabled (no Firebase config): $error');
        }
      }
    }
  }

  static AppLifecycleListener? _lifecycle;

  /// Whether the phone lets this app show notifications: false when the user
  /// said no to the prompt or turned them off in the phone's settings, null
  /// until known. While false the bell carries a 1 and the notifications list
  /// starts with the way to the settings.
  static ValueListenable<bool?> get allowed => _allowed;
  static final _allowed = ValueNotifier<bool?>(null);

  /// [allowed]'s value, set by a test.
  @visibleForTesting
  static bool? get allowedForTest => _allowed.value;
  @visibleForTesting
  static set allowedForTest(bool? value) => _allowed.value = value;

  /// Reads the phone's notification permission into [allowed].
  static Future<void> refreshPermission() async {
    if (!_localReady) return;
    try {
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        final options = await _local
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >()
            ?.checkPermissions();
        if (options != null) {
          _allowed.value = options.isEnabled || options.isProvisionalEnabled;
        }
      } else if (defaultTargetPlatform == TargetPlatform.android) {
        final enabled = await _local
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.areNotificationsEnabled();
        if (enabled != null) _allowed.value = enabled;
      }
    } catch (_) {
      // Unknown stays as it was: no 1 on the bell for a failed read.
    }
  }

  static const _settings = MethodChannel('treepnet/settings');

  /// Opens this app's notification settings on the phone (MainActivity.kt,
  /// AppDelegate.swift). Coming back reads the permission again.
  static Future<void> openSettings() async {
    try {
      await _settings.invokeMethod<bool>('openNotificationSettings');
    } catch (_) {
      // No settings screen to open: nothing else to do.
    }
  }

  /// Removes this app's notifications from the tray: when the app comes to
  /// the front (what they said is in the app now; they stayed until swiped
  /// away, a read chat's too) and on sign-out (the next account signed in
  /// here could tap the last one's).
  ///
  /// That takes the come-back reminder too (a notification set for later):
  /// signed in, it is set again, from now — the app has just been opened.
  static Future<void> clearDelivered() => _inTurn(() async {
    if (!_localReady) return;
    try {
      await _local.cancelAll();
    } catch (_) {
      // Best effort: a tray that stays full is no reason to fail.
    }
    await _setComeBack();
  });

  /// The tray's clearing and the reminder's setting, one after another: a
  /// clearing that ran after the reminder was set would take it away.
  static Future<void> _turns = Future<void>.value();

  static Future<void> _inTurn(Future<void> Function() step) {
    final next = _turns.then((_) => step()).catchError((Object _) {});
    _turns = next;
    return next;
  }

  /// The come-back reminder's texts, in the app's language, while someone
  /// is signed in ([setComeBackReminder]); none signed out.
  static List<({String title, String body})>? _comeBackTexts;
  static ({String name, String description})? _remindersChannel;

  /// Sets the come-back reminder ([ComeBackReminder]) for the account signed
  /// in, with [texts] (one of them comes, another each time) on a channel
  /// named [channelName] — again whenever the app's language changes.
  static Future<void> setComeBackReminder({
    required String channelName,
    required String channelDescription,
    required List<({String title, String body})> texts,
  }) {
    _comeBackTexts = texts;
    _remindersChannel = (name: channelName, description: channelDescription);
    return _inTurn(_setComeBack);
  }

  /// Signed out: no reminder — the one set goes too.
  static Future<void> stopComeBackReminder() {
    _comeBackTexts = null;
    return _inTurn(() async {
      if (!_localReady) return;
      try {
        await _local.cancel(id: ComeBackReminder.id);
      } catch (_) {
        // Best effort: the clearing on sign-out takes it as well.
      }
    });
  }

  static Future<void> _setComeBack() async {
    final texts = _comeBackTexts;
    final channel = _remindersChannel;
    if (!_localReady || texts == null || texts.isEmpty || channel == null) {
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now();
      final at = ComeBackReminder.fireTimeFor(now);
      final variant = ComeBackReminder.variantFor(
        now: now,
        count: texts.length,
        lastAt: prefs.getInt(ComeBackReminder.atKey),
        lastVariant: prefs.getInt(ComeBackReminder.variantKey),
      );
      final text = texts[variant];
      await _local
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.createNotificationChannel(
            AndroidNotificationChannel(
              ComeBackReminder.channelId,
              channel.name,
              description: channel.description,
            ),
          );
      await _local.zonedSchedule(
        id: ComeBackReminder.id,
        // That moment, wherever the phone is then (its clock's 19:00 now).
        scheduledDate: tz.TZDateTime.from(at.toUtc(), tz.UTC),
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            ComeBackReminder.channelId,
            channel.name,
            channelDescription: channel.description,
          ),
          iOS: const DarwinNotificationDetails(),
        ),
        // A little late is fine (no exact-alarm permission needed).
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: text.title,
        body: text.body,
      );
      await prefs.setInt(ComeBackReminder.atKey, at.millisecondsSinceEpoch);
      await prefs.setInt(ComeBackReminder.variantKey, variant);
    } catch (_) {
      // No permission, no plugin: no reminder, nothing else fails.
    }
  }

  /// Requests the runtime notification permission (Android 13+ / iOS) and saves
  /// the device token to `profiles.push_token`. Call once the user is signed in
  /// so the prompt appears in-context, never on app launch.
  static Future<void> registerForUser(UserRepository userRepository) async {
    try {
      // In-context OS permission prompt. Uses the local-notifications plugin
      // so it works even without FCM — the OS can then display notifications
      // (incl. `simctl push` on the simulator) on any build.
      await _requestOsPermission();
      await refreshPermission();

      // [initialize] runs unawaited at start-up: a sign-in right after launch
      // used to find FCM not ready yet and skip the token for the whole run.
      await _launch.future.timeout(
        const Duration(seconds: 15),
        onTimeout: () => null,
      );
      // Remote-push token — only when a Firebase config exists for this
      // flavor.
      if (!_fcmReady) return;
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission();

      // A token can rotate; keep the stored value fresh. One listener, for
      // the user signed in now — every sign-in used to add another, never
      // removed. Attached before asking: on iOS the first token may only come
      // through it, once the APNs token is in.
      await _tokenRefresh?.cancel();
      _tokenRefresh = messaging.onTokenRefresh.listen(
        (t) => unawaited(_saveToken(userRepository, t)),
      );

      if (defaultTargetPlatform == TargetPlatform.iOS) {
        // getToken() throws until Apple has handed out the APNs token.
        for (var i = 0; i < 10; i++) {
          if (await messaging.getAPNSToken() != null) break;
          await Future<void>.delayed(const Duration(seconds: 1));
        }
      }
      final token = await messaging.getToken();
      if (token != null && token.isNotEmpty) {
        await _saveToken(userRepository, token);
      }
    } catch (_) {
      // No permission yet, no APNs token yet, offline: onTokenRefresh or the
      // next [retryPending] catches up.
    }
  }

  /// A token the server didn't get yet (offline at the time), sent again by
  /// [retryPending].
  static String? _pendingToken;

  /// Sends a token the server hasn't got yet again, e.g. when the app comes
  /// back to the foreground.
  static Future<void> retryPending(UserRepository userRepository) async {
    final token = _pendingToken;
    if (token != null) await _saveToken(userRepository, token);
  }

  static StreamSubscription<String>? _tokenRefresh;

  static ({String name, String description})? _channelTexts;

  /// Puts the channel's name and description — what Android settings show —
  /// in the app's language; they were always English. Re-creating a channel
  /// with the same id only updates its texts (the user's own choices for it
  /// stay). Before [initialize] has run, it's applied there.
  static Future<void> localizeChannel({
    required String name,
    required String description,
  }) async {
    _channelTexts = (name: name, description: description);
    if (!_localReady) return;
    await _local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(
          AndroidNotificationChannel(
            _channel.id,
            name,
            description: description,
            importance: _channel.importance,
          ),
        );
  }

  /// Requests the runtime notification permission via the local-notifications
  /// plugin (iOS + Android 13+). Independent of Firebase.
  static Future<void> _requestOsPermission() async {
    await _local
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >()
        ?.requestPermissions(alert: true, badge: true, sound: true);
    await _local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.requestNotificationsPermission();
  }

  /// Clears the stored token so a signed-out device stops receiving pushes.
  /// Call *before* `logOut()` while the user id is still valid.
  static Future<void> disableForUser(UserRepository userRepository) async {
    unawaited(stopComeBackReminder());
    await _tokenRefresh?.cancel();
    _tokenRefresh = null;
    _pendingToken = null;
    try {
      // Straight to the server: a local write would wait in the upload queue,
      // which signing out wipes, and the token stayed on the server.
      await userRepository.clearPushTokenOnServer().timeout(
        const Duration(seconds: 5),
      );
    } catch (_) {
      // Offline: FCM revokes the token itself just below.
    }
    try {
      if (_fcmReady) await FirebaseMessaging.instance.deleteToken();
    } catch (_) {
      // Best-effort; logout must not fail because of this.
    }
  }

  static Future<void> _saveToken(
    UserRepository userRepository,
    String token,
  ) async {
    _pendingToken = token;
    try {
      // Straight to the server: the phone's profile row may not be there yet
      // right after a sign-in, and a write to it was silently lost.
      await userRepository.savePushSettingsOnServer(pushToken: token);
      if (_pendingToken == token) _pendingToken = null;
    } catch (_) {
      // Kept in _pendingToken for retryPending.
    }
  }
}
