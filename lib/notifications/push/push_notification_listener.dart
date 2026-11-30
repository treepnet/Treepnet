import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:treepnet/app/app.dart';
import 'package:treepnet/chat/chat_session.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:treepnet/notifications/push/push_navigation.dart';
import 'package:treepnet/notifications/push/push_notifications.dart';
import 'package:user_repository/user_repository.dart';

/// Registers this device for push once the user is authenticated: it requests
/// the notification permission in-context and saves the FCM token to the
/// profile. Then it opens what a tapped notification is about (also the one
/// the app was launched from), and keeps the app language on the profile and
/// the chat backend so pushes come in it. Renders nothing.
///
/// Handles both cases: a fresh sign-in (the `unauthenticated → authenticated`
/// transition) *and* a cold start where the session is already restored (so no
/// transition ever fires) — the latter is covered by the initState check.
/// It sits above the router for the whole run, so signing out resets it: a
/// later sign-in (the same account or another) registers again — it used to
/// stay "registered", and pushes stopped until the app was restarted.
class PushNotificationListener extends StatefulWidget {
  const PushNotificationListener({super.key});

  @override
  State<PushNotificationListener> createState() =>
      _PushNotificationListenerState();
}

class _PushNotificationListenerState extends State<PushNotificationListener> {
  /// The user this device is registered for; null while signed out.
  String? _registeredFor;
  bool get _registered => _registeredFor != null;
  StreamSubscription<Map<String, String>>? _taps;

  /// The language last written to the profile this run.
  String? _syncedLang;

  /// The language being written now, so one write is in flight at a time.
  String? _syncingLang;

  /// The language the come-back reminder was last set in, for this user.
  String? _reminderLang;

  /// Back in the foreground: a token or language the server didn't get
  /// (offline at the time) goes again.
  late final AppLifecycleListener _lifecycle;

  void _onResume() {
    if (!mounted || !_registered) return;
    unawaited(PushNotifications.retryPending(context.read<UserRepository>()));
    _syncLanguage();
  }

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _onResume);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (context.read<AppBloc>().state.status == AppStatus.authenticated) {
        _register();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Also runs when the user switches the app language.
    if (_registered) _syncLanguage();
  }

  void _register() {
    if (!mounted) return;
    final userId = context.read<AppBloc>().state.user.id;
    if (_registeredFor == userId) return;
    _registeredFor = userId;
    _syncedLang = null;
    _reminderLang = null;
    unawaited(
      PushNotifications.registerForUser(context.read<UserRepository>()),
    );
    _syncLanguage();
    _taps ??= PushNotifications.taps.listen(_open);
    unawaited(
      PushNotifications.takeLaunchNotification().then((data) {
        if (data != null) _open(data);
      }),
    );
  }

  /// After a frame, so a cold start's first screen is in place underneath.
  void _open(Map<String, String> data) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(openFromNotification(data));
    });
  }

  void _syncLanguage() {
    final lang = Localizations.localeOf(context).languageCode == 'ru'
        ? 'ru'
        : 'en';
    ChatSession.instance.setLanguage(lang);
    final l10n = context.l10n;
    if (lang != _reminderLang) {
      _reminderLang = lang;
      // Three days unopened: a reminder on the fourth (see ComeBackReminder),
      // in the app's language.
      unawaited(
        PushNotifications.setComeBackReminder(
          channelName: l10n.comeBackReminderChannelName,
          channelDescription: l10n.comeBackReminderChannelDescription,
          texts: [
            (
              title: l10n.comeBackReminderTitle1,
              body: l10n.comeBackReminderBody1,
            ),
            (
              title: l10n.comeBackReminderTitle2,
              body: l10n.comeBackReminderBody2,
            ),
            (
              title: l10n.comeBackReminderTitle3,
              body: l10n.comeBackReminderBody3,
            ),
          ],
        ),
      );
    }
    if (lang == _syncedLang || lang == _syncingLang) return;
    _syncingLang = lang;
    unawaited(
      PushNotifications.localizeChannel(
        name: l10n.notificationsText,
        description: l10n.notificationChannelDescriptionText,
      ).catchError((Object _) {}),
    );
    // Straight to the server (the phone's profile row may not be there yet
    // after a sign-in), and only counted as saved once it is: a failed write
    // used to be marked done and never tried again.
    final userId = _registeredFor;
    unawaited(
      context
          .read<UserRepository>()
          .savePushSettingsOnServer(lang: lang)
          .then((_) {
            if (_registeredFor == userId) _syncedLang = lang;
          })
          .catchError((Object _) {})
          .whenComplete(() {
            if (_syncingLang == lang) _syncingLang = null;
          }),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    unawaited(_taps?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<AppBloc, AppState>(
      listenWhen: (previous, current) =>
          (previous.status == AppStatus.authenticated) !=
              (current.status == AppStatus.authenticated) ||
          previous.user.id != current.user.id,
      listener: (context, state) {
        if (state.status == AppStatus.authenticated) {
          _register();
        } else {
          // Signed out: the next sign-in registers its own token again.
          _registeredFor = null;
          _syncedLang = null;
          _syncingLang = null;
          _reminderLang = null;
          // No reminder to come back to an account no longer signed in.
          unawaited(PushNotifications.stopComeBackReminder());
        }
      },
      child: const SizedBox.shrink(),
    );
  }
}
