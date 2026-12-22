import 'dart:async';
import 'dart:developer';
import 'dart:io';

import 'package:app_ui/app_ui.dart';
import 'package:firebase_authentication_client/firebase_authentication_client.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:messenger_chat/messenger_chat.dart';
import 'package:path_provider/path_provider.dart';
import 'package:persistent_storage/persistent_storage.dart';
import 'package:powersync_repository/powersync_repository.dart';
import 'package:shared/shared.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:token_storage/token_storage.dart';
import 'package:treepnet/app/features/app_features.dart';
import 'package:treepnet/app/services/fresh_install.dart';
import 'package:treepnet/app/services/media_upload_queue.dart';
import 'package:treepnet/feed/feed_mode.dart';
import 'package:treepnet/map/geo_regions.dart';
import 'package:treepnet/monitoring/crash_reporter.dart';
import 'package:treepnet/navigation/view/nav_bar_inset.dart';
import 'package:treepnet/notifications/push/push_notifications.dart';

typedef AppBuilder =
    FutureOr<Widget> Function(
      PowerSyncRepository,
      SharedPreferences,
      MediaUploadQueue,
    );

/// A startup stage in the device log — debug builds only (release builds
/// printed them for everyone). The last one seen is where a hung start
/// stopped.
void bootLog(String stage) {
  if (kDebugMode) debugPrint('TREEP_BOOT: $stage');
}

class AppBlocObserver extends BlocObserver {
  const AppBlocObserver();

  @override
  void onError(BlocBase<dynamic> bloc, Object error, StackTrace stackTrace) {
    log('onError ${bloc.runtimeType}', error: error, stackTrace: stackTrace);
    // Augment, don't replace: keep the existing console log, and also report
    // the bloc error to Treepnet's crash logger (fire-and-forget, no throw).
    CrashReporter.instance.report(error, stackTrace, kind: 'bloc');
    super.onError(bloc, error, stackTrace);
  }
}

Future<void> bootstrap(
  AppBuilder builder, {
  required AppFlavor appFlavor,
}) async {
  FlutterError.onError = (details) {
    // The widget behind it and where our code makes it (debug builds), as
    // Flutter's own report would say: an overflow alone says neither.
    final widget = errorWidgetOf(details);
    logE(
      widget == null
          ? details.exceptionAsString()
          : '${details.exceptionAsString()}\nWidget: $widget',
      stackTrace: details.stack,
    );
    CrashReporter.instance.report(
      details.exception,
      details.stack,
      kind: 'flutter',
      widget: widget,
    );
  };

  Bloc.observer = const AppBlocObserver();

  await runZonedGuarded(
    () async {
      // Startup diagnostics (debug builds): each stage prints before it runs;
      // the LAST "TREEP_BOOT" line in the device log (Xcode / Console.app) is
      // the stage that hung.
      void boot(String stage) => bootLog(stage);

      boot('0 ensureInitialized');
      WidgetsFlutterBinding.ensureInitialized();

      // Crash logger: gather app/device context and flush any offline-queued
      // reports. Off the critical path (unawaited) so it can never delay the
      // first frame; the error hooks above already work without it.
      unawaited(CrashReporter.instance.init(env: appFlavor.flavor.name));

      final powerSyncRepository = PowerSyncRepository(env: appFlavor.getEnv);
      // Before the database is opened (that creates its file): a fresh
      // install has none ([FreshInstall]).
      final hadDatabase = FreshInstall.databaseExisted(
        await powerSyncRepository.getDatabasePath(),
      );

      // Four steps that don't depend on one another, started together: the
      // splash lasts the longest of them, not their sum (it waited for each in
      // turn, 100-500 ms apiece on a low-end Android phone).
      boot('1 startup steps (start, together)');
      final (settings, _, _, sharedPreferences) = await (
        _settingsStorage().then((storage) {
          boot('2 hydrated storage (ok)');
          return storage;
        }),
        powerSyncRepository.initialize().then(
          (_) => boot('4 powersync.initialize (ok)'),
        ),
        // Must be up before the auth client (built in `builder`) touches
        // FirebaseAuth, and before push — both come after this. Bounded and
        // never failing, so a hang can't freeze the splash; it no-ops if a
        // flavor has no Firebase config.
        _initFirebase(boot),
        SharedPreferences.getInstance().then((preferences) {
          boot('8 sharedPreferences (ok)');
          return preferences;
        }),
      ).wait;
      HydratedBloc.storage = settings;
      // The feed picked before, before the first frame.
      FeedModeStore.restore(sharedPreferences);
      // The features the server last switched off, before the first frame.
      AppFeatures.restore(sharedPreferences);

      // Firebase Cloud Messaging (push). Push is NOT needed to render the first
      // screen, so keep it OFF the startup critical path: a slow or hanging
      // Firebase init on a real device can then never freeze the splash. It
      // no-ops on a flavor with no Firebase config and swallows its own errors.
      boot('5 push.initialize (non-blocking, off critical path)');
      unawaited(
        PushNotifications.initialize().then(
          (_) => boot('6 push.initialize (ok, background)'),
        ),
      );

      // A fresh install doesn't open a session left by an earlier one (iOS
      // keeps it in the Keychain past an uninstall). Before the session is
      // restored (in builder).
      await FreshInstall.check(
        preferences: sharedPreferences,
        hadDatabase: hadDatabase,
        clearOldSession: () async {
          await FirebaseAuthenticationClient.signOutLeftoverSession();
          await MessengerChat.wipeSession();
        },
      );

      // Uploads ask the backend for a per-file link as the signed-in user.
      MediaStorage.instance.idToken = AuthSession.instance.idToken;

      final mediaUploadQueue = MediaUploadQueue(
        db: powerSyncRepository.db(),
        sharedPreferences: sharedPreferences,
      )..start();

      SystemUiOverlayTheme.setPortraitOrientation();

      boot('9 builder + runApp (start)');
      await LiquidGlassSetup.initialize();
      runApp(
        LiquidGlassSetup.wrap(
          await builder(
            powerSyncRepository,
            sharedPreferences,
            mediaUploadQueue,
          ),
        ),
      );
      boot('10 runApp (done)');

      // The world map data (profile globe, onboarding, place picker) loads in
      // a background isolate; start it once the first screen is up, so it's
      // ready before any of those opens.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Future<void>.delayed(
          const Duration(seconds: 2),
          () => unawaited(GeoRegions.instance.load()),
        );
      });
    },
    (error, stack) {
      bootLog('ERROR $error');
      logE(error.toString(), stackTrace: stack);
      CrashReporter.instance.report(error, stack, kind: 'zone');
    },
  );
}

/// Starts Firebase, at most 10 s; never throws (logged when skipped).
Future<void> _initFirebase(void Function(String stage) boot) async {
  boot('4b firebase.initializeApp (start)');
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp().timeout(const Duration(seconds: 10));
    }
    boot('4b firebase.initializeApp (ok)');
  } catch (error) {
    boot('4b firebase.initializeApp SKIPPED: $error');
  }
}

/// Where the app keeps its saved settings — the language and the theme, the
/// only blocs that still persist their state.
///
/// They used to live in the temporary folder, which the OS (or "Clear cache")
/// may wipe, next to the state of every post, comment and story ever shown,
/// which piled up forever and was all read on each start. Now they live in
/// the app-support folder: the two settings are carried over once and the old
/// store is deleted.
Future<Storage> _settingsStorage() async {
  if (kIsWeb) {
    return HydratedStorage.build(
      storageDirectory: HydratedStorageDirectory.web,
    );
  }
  const keep = ['LocaleBloc', 'ThemeModeBloc'];
  final carried = <String, dynamic>{};
  final oldDir = (await getTemporaryDirectory()).path;
  if (File('$oldDir/hydrated_box.hive').existsSync()) {
    try {
      final old = await HydratedStorage.build(
        storageDirectory: HydratedStorageDirectory(oldDir),
      );
      for (final key in keep) {
        final value = old.read(key);
        if (value != null) carried[key] = value;
      }
      await old.close();
    } catch (_) {
      // Unreadable: the settings fall back to their defaults.
    }
    for (final name in ['hydrated_box.hive', 'hydrated_box.lock']) {
      try {
        File('$oldDir/$name').deleteSync();
      } catch (_) {}
    }
  }
  final storage = await HydratedStorage.build(
    storageDirectory: HydratedStorageDirectory(
      (await getApplicationSupportDirectory()).path,
    ),
  );
  for (final MapEntry(:key, :value) in carried.entries) {
    if (storage.read(key) == null) await storage.write(key, value);
  }
  return storage;
}
