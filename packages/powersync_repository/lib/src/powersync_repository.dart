import 'dart:async';
import 'dart:io';
import 'package:env/env.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:postgrest/postgrest.dart';
import 'package:powersync/powersync.dart';
import 'package:sqlite3/sqlite3.dart' as raw_sqlite;
import 'package:powersync_repository/src/fresh_token_client.dart';
import 'package:powersync_repository/src/sync_scope.dart';
import 'package:powersync_repository/src/upload_errors.dart';
import 'package:shared/shared.dart' as shared;
import 'package:token_storage/token_storage.dart';

/// Env value signature that can be used to get an environment value, base
/// on provided [Env].
typedef EnvValue = String Function(Env env);

/// A local change the server refused for good (see [isPermanentUploadError]).
/// It is dropped — retrying can't make it succeed — so the app is told, to
/// report it and tell the user. Carries no row content: only where it was and
/// why.
class RejectedUpload {
  /// Creates a [RejectedUpload].
  const RejectedUpload({
    required this.table,
    required this.op,
    required this.code,
    required this.message,
    required this.dropped,
  });

  /// The table the refused change was for.
  final String table;

  /// `put`, `patch` or `delete`.
  final String op;

  /// The Postgres error code, e.g. `23505` or `42501`.
  final String code;

  /// The server's message, with any quoted values removed.
  final String message;

  /// How many local changes were dropped with it (its whole transaction).
  final int dropped;

  @override
  String toString() =>
      'Server rejected a synced change: $op on $table ($code: $message); '
      '$dropped change(s) dropped';
}

final _rejectedUploads = StreamController<RejectedUpload>.broadcast();
final _stuckUploads = StreamController<StuckUpload>.broadcast();

/// The upload queue's failures in a row, across reconnects.
final _uploadAttempts = UploadAttempts();

/// Postgres messages can quote the offending value. Keep identifiers
/// (constraint, column and type names) and drop anything else in quotes, so a
/// report never carries user content.
String _withoutValues(String message) => message.replaceAllMapped(
  RegExp('"([^"]*)"'),
  (m) => RegExp(r'^[a-z_][a-z0-9_.]*$').hasMatch(m[1]!) ? m[0]! : '"…"',
);

/// Self-hosted PostgREST, served over HTTPS by Caddy on the OCI ARM server:
/// reads come from PowerSync, writes and RPCs go here, authorised with the
/// user's ID token.
// TODO(treepnet): move to env alongside the other endpoints.
const _postgrestUrl = 'https://api.treepnet.com';

/// The upload queue's connection, shared by every upload: one kept-open
/// connection, and a call that doesn't answer within
/// [FreshTokenClient.timeout] fails (the queue retries it later).
///
/// Uploads went out through a new client each: a fresh TCP + TLS handshake
/// for every like, follow and 45-second presence beat, and no time limit, so
/// one request stuck on a stalled network held every change behind it.
final _uploadHttpClient = FreshTokenClient();

/// The phone's table of wishes: posts marked is_wish on the server
/// (migration 049), which the server sends apart from `posts`.
const wishPostsTable = 'wish_posts';

class SyncConnector extends PowerSyncBackendConnector {
  /// {@macro sync_connector}
  SyncConnector(this.db, {required this.env, http.Client? uploadClient})
    : _uploadClient = uploadClient ?? _uploadHttpClient;

  /// What uploads go out through ([_uploadHttpClient]; a test's own).
  final http.Client _uploadClient;

  /// PowerSync main database.
  final PowerSyncDatabase db;

  /// Environment values.
  final EnvValue env;

  Future<void>? _refreshFuture;

  /// The user's ID token, to authenticate against the PowerSync instance.
  @override
  Future<PowerSyncCredentials?> fetchCredentials() async {
    // Wait for a pending token refresh, if any.
    await _refreshFuture;

    var tokens = AuthSession.instance.current;
    if (tokens == null) {
      // Not logged in.
      return null;
    }

    // Refresh proactively if the id token is expired/near expiry.
    if (!tokens.isIdTokenValid) {
      await AuthSession.instance.refresh();
      tokens = AuthSession.instance.current;
      if (tokens == null) return null;
    }
    // The app opened before it had a token (offline) and none came yet:
    // PowerSync tries again shortly, and so fetches it once the connection is
    // back.
    if (tokens.idToken.isEmpty) throw StateError('No ID token yet');

    // The ID token (aud == the Firebase project) is validated by PowerSync
    // against Google's public keys.
    return PowerSyncCredentials(
      endpoint: env(Env.powerSyncUrl),
      token: tokens.idToken,
      userId: tokens.userId,
      expiresAt: tokens.idTokenExpiry,
    );
  }

  @override
  void invalidateCredentials() {
    // Trigger a silent token refresh when PowerSync reports an auth failure.
    // Timeout to avoid blocking on long retries; errors surface as expired
    // tokens on the next fetch.
    _refreshFuture = AuthSession.instance
        .refresh()
        .timeout(5.seconds)
        .then((_) => null, onError: (Object _) => null);
  }

  // Upload pending changes to PostgREST.
  @override
  Future<void> uploadData(PowerSyncDatabase database) async {
    // This function is called whenever there is data to upload, whether the
    // device is online or offline.
    // If this call throws an error, it is retried periodically.
    final transaction = await database.getNextCrudTransaction();
    if (transaction == null) {
      return;
    }

    // Upload writes to the self-hosted PostgREST. The Firebase ID token
    // authorises the request, fetched first if it expired or the app opened
    // before it had one. Without a token the upload is retried later: sent
    // unauthenticated, the server would refuse it as a row-level-security
    // violation and the changes would be dropped.
    final token = await AuthSession.instance.idToken();
    if (token == null) throw StateError('No ID token yet');
    // The client puts the current token on each request; this one stays for
    // a request sent just after signing out. Ended with the transaction
    // (below): each one started a JSON isolate that never ended — one more
    // for every like, save, comment or post, until the app quit.
    final rest = PostgrestClient(
      _postgrestUrl,
      headers: {'Authorization': 'Bearer $token'},
      httpClient: _uploadClient,
      // postgrest 2.7+ retries failed reads on its own; PowerSync already
      // retries uploads, so keep one attempt per request.
      retryEnabled: false,
    );
    CrudEntry? lastOp;
    try {
      // Note: If transactional consistency is important, use database functions
      // or edge functions to process the entire transaction in a single call.
      for (final op in transaction.crud) {
        lastOp = op;

        // A wish is a post marked so on the server (`wish_posts`, see the
        // schema): made as one, and changed or deleted as its post.
        final wish = op.table == wishPostsTable;
        final table = rest.from(wish ? 'posts' : op.table);
        if (op.op == UpdateType.put) {
          final data = Map<String, dynamic>.of(op.opData!);
          data['id'] = op.id;
          if (wish) data['is_wish'] = true;
          await table.upsert(data);
        } else if (op.op == UpdateType.patch) {
          await table.update(op.opData!).eq('id', op.id);
        } else if (op.op == UpdateType.delete) {
          await table.delete().eq('id', op.id);
        }
      }

      // All operations successful.
      _uploadAttempts.done();
      await transaction.complete();
    } on PostgrestException catch (e) {
      final attempt = _uploadAttempts.failed(transaction.transactionId);
      if (isPermanentUploadError(e) ||
          _uploadAttempts.givesUp(e.code, attempt)) {
        /// Instead of blocking the queue with these errors,
        /// discard the (rest of the) transaction.
        ///
        /// These errors typically indicate a bug in the application, so the
        /// app is told ([PowerSyncRepository.rejectedUploads]): it reports
        /// the drop and tells the user, instead of the change silently
        /// vanishing on the next sync.
        shared.logE('Data upload error - discarding $lastOp', error: e);
        _uploadAttempts.done();
        _rejectedUploads.add(
          RejectedUpload(
            table: lastOp?.table ?? '?',
            op: lastOp?.op.name ?? '?',
            code: e.code ?? '?',
            message: _withoutValues(e.message),
            dropped: transaction.crud.length,
          ),
        );
        await transaction.complete();
      } else {
        /// Error may be retryable - e.g. network error or temporary server
        /// error. Throwing an error here causes this call to be retried after
        /// a delay.
        _reportIfStuck(lastOp, e.code ?? '?', attempt);
        rethrow;
      }
    } catch (e) {
      // Off the network (no connection, the time limit): retried, never
      // dropped, but a queue stuck this long is worth knowing about.
      final attempt = _uploadAttempts.failed(transaction.transactionId);
      _reportIfStuck(lastOp, e.runtimeType.toString(), attempt);
      rethrow;
    } finally {
      // Its isolate only: the connection ([_uploadClient]) is shared.
      await rest.dispose();
    }
  }

  void _reportIfStuck(CrudEntry? op, String error, int attempt) {
    if (attempt != _uploadAttempts.stuckAfter) return;
    _stuckUploads.add(
      StuckUpload(
        table: op?.table ?? '?',
        op: op?.op.name ?? '?',
        error: error,
        attempts: attempt,
      ),
    );
  }
}

/// {@template power_sync_repository}
/// A package that manages connection to the PowerSync cloud service and
/// database.
///
/// The [PowerSyncRepository] class is responsible for managing the local
/// database and the connection to PowerSync and PostgREST.
/// {@endtemplate}
class PowerSyncRepository {
  /// Initializes a new instance of the [PowerSyncRepository] class.
  PowerSyncRepository({required this.env});

  /// Environment values.
  final EnvValue env;

  bool _isInitialized = false;

  late final PowerSyncDatabase _db;

  /// Initializes the local database and opens a new instance of the database.
  Future<void> initialize() async {
    if (!_isInitialized) {
      await _openDatabase();
      _isInitialized = true;
    }
  }

  /// Returns the PowerSync database instance.
  PowerSyncDatabase db() {
    if (!_isInitialized) {
      throw Exception(
        'PowerSyncDatabase not initialized. Call initialize() first.',
      );
    }
    return _db;
  }

  /// Local changes the server refused for good and that were dropped — one
  /// event per dropped transaction. See [RejectedUpload].
  Stream<RejectedUpload> get rejectedUploads => _rejectedUploads.stream;

  /// The upload queue failing on the same change for a while (nothing is
  /// dropped; everything after it waits). See [StuckUpload].
  Stream<StuckUpload> get stuckUploads => _stuckUploads.stream;

  /// Set when the phone's database couldn't be opened at start and was built
  /// anew, losing what hadn't been uploaded. See [DatabaseWipe].
  DatabaseWipe? get databaseWipe => _databaseWipe;
  DatabaseWipe? _databaseWipe;

  /// Keeps [userId]'s profile on the phone while it is open: their card and
  /// counts, and — if the account is public — their posts, stories,
  /// highlights and map. Someone the user follows already syncs.
  SyncScope profileScope(String userId) => SyncScope.open(
    db(),
    [
      ('profile', {'user_id': userId}),
      ('profile_card', {'user_id': userId}),
    ],
    ttl: const Duration(hours: 1),
  );

  /// What a chat thread's header shows of [userId]: their card and, for the
  /// story ring, their public stories (`profile_stories`). Not [profileScope]:
  /// that synced their whole profile — every post, highlight and pin — for a
  /// name, an avatar and a ring. The card alone without [withStories]
  /// (stories switched off in the app: no ring).
  SyncScope chatPeerScope(String userId, {bool withStories = true}) =>
      SyncScope.open(
        db(),
        [
          ('profile_card', {'user_id': userId}),
          if (withStories) ('profile_stories', {'user_id': userId}),
        ],
        ttl: const Duration(hours: 1),
      );

  /// Keeps a post, its counts and its comments on the phone while they are
  /// open. [ownerId] is the post's author; the server only matches it if it
  /// really is, and only for a post the user may see.
  SyncScope postScope({required String postId, required String ownerId}) =>
      SyncScope.open(
        db(),
        [
          ('post', {'post_id': postId, 'owner_id': ownerId}),
        ],
        ttl: const Duration(minutes: 30),
      );

  /// How many local changes haven't been uploaded to the server yet. Signing
  /// out wipes them along with the local database.
  Future<int> pendingUploads() async =>
      (await db().getUploadQueueStats()).count;

  /// Checks if a user is logged in.
  bool isLoggedIn() {
    return AuthSession.instance.isAuthenticated;
  }

  /// Returns the relative directory of the local database.
  Future<String> getDatabasePath() async {
    final dir = await getApplicationSupportDirectory();
    return join(dir.path, 'flutter-instagram-offline-first.db');
  }

  /// Returns a PostgREST client pointed at the self-hosted PostgREST,
  /// authorised with the current ID token. Used for RPC calls and any
  /// direct writes outside the PowerSync upload path. The token is checked
  /// (and refreshed if needed) per request — see [FreshTokenClient].
  PostgrestClient postgrest() => _rest;

  /// One client for every [postgrest] call. A new one each time started a
  /// JSON isolate that never ended: one more for each server call (each
  /// globe of the new feed and Trends asks for its map), until the app quit.
  late final _rest = PostgrestClient(
    _postgrestUrl,
    httpClient: _restHttpClient,
    // postgrest 2.7+ retries failed reads (GET) up to 3 times by default: the
    // sign-up username check would take ~1 minute to fail on a bad network
    // instead of its 15 s timeout. Callers handle failures themselves.
    retryEnabled: false,
  );

  /// One shared connection for every [postgrest] call.
  final _restHttpClient = FreshTokenClient();

  /// The sync client written in Rust: the only one that speaks sync streams
  /// (sync-config.yaml), which is what keeps the phone to its own data and
  /// the people it follows. Default from powersync 1.17, which needs a newer
  /// Dart than this app builds with.
  // ignore: experimental_member_use
  static const _syncOptions = SyncOptions(
    syncImplementation: SyncClientImplementation.rust,
  );

  /// Opens the local database and connects to PowerSync if the user is
  /// logged in (via the [AuthSession]).
  Future<void> _openDatabase() async {
    _db = await _openResilient(await getDatabasePath());

    SyncConnector? currentConnector;
    // Whose data the sync connection is for; null while signed out.
    String? connectedUserId;

    if (isLoggedIn()) {
      connectedUserId = AuthSession.instance.current?.userId;
      currentConnector = SyncConnector(_db, env: env);
      unawaited(
        _db
            .connect(connector: currentConnector, options: _syncOptions)
            .catchError((Object e) {
              shared.logE('PowerSync startup connection failed', error: e);
            }),
      );
    }

    // Connect/disconnect PowerSync as the user signs in and out. A refreshed
    // token for the same user needs nothing: PowerSync asks fetchCredentials
    // for a new one itself before the old one expires. Reconnecting on every
    // session update restarted the sync each hour, on PowerSync's own
    // refreshes, and two or three times at startup.
    AuthSession.instance.changes.listen((tokens) async {
      if (tokens != null) {
        if (tokens.userId == connectedUserId) return;
        connectedUserId = tokens.userId;
        try {
          currentConnector = SyncConnector(_db, env: env);
          await _db.connect(
            connector: currentConnector!,
            options: _syncOptions,
          );
        } catch (e, stack) {
          shared.logE(
            'PowerSyncRepository connection failed',
            error: e,
            stackTrace: stack,
          );
        }
      } else {
        connectedUserId = null;
        currentConnector = null;
        await _db.disconnect();
      }
    });
  }

  /// Opens the PowerSync database, recovering from an old on-disk DB the new
  /// build cannot open.
  ///
  /// The database path is stable across releases, so after a store update the
  /// PREVIOUS version's local `.db` is reused. If its on-disk/native format or a
  /// resumed sync checkpoint is incompatible with the new build, `initialize()`
  /// throws — and because boot awaits this unguarded, that would abort startup
  /// and leave the app broken (nothing loads, posts don't open) until the user
  /// manually deletes and reinstalls. Instead, clear the local DB once and
  /// re-open; PowerSync re-downloads everything from the server. This turns the
  /// "delete + reinstall" workaround into an automatic, invisible recovery.
  Future<PowerSyncDatabase> _openResilient(String path) async {
    var db = PowerSyncDatabase(schema: shared.schema, path: path);
    try {
      await db.initialize();
      return db;
    } catch (e, stackTrace) {
      shared.logE(
        'PowerSync open failed; clearing the local DB and retrying once',
        error: e,
        stackTrace: stackTrace,
      );
      try {
        await db.close();
      } catch (_) {
        // The half-open handle may already be unusable; ignore.
      }
      // Said nowhere before: the app now reports it, with what is lost.
      _databaseWipe = DatabaseWipe(
        error: e.runtimeType.toString(),
        pendingChanges: _pendingChangesIn(path),
      );
      await _deleteDatabaseFiles(path);
      db = PowerSyncDatabase(schema: shared.schema, path: path);
      await db.initialize();
      return db;
    }
  }

  /// How many changes in the database at [path] haven't been uploaded, if it
  /// opens at all (read-only, past whatever stopped PowerSync opening it).
  int? _pendingChangesIn(String path) {
    try {
      final db = raw_sqlite.sqlite3.open(
        path,
        mode: raw_sqlite.OpenMode.readOnly,
      );
      try {
        return db.select('SELECT count(*) AS n FROM ps_crud').first['n'] as int;
      } finally {
        db.dispose();
      }
    } catch (_) {
      return null;
    }
  }

  /// Deletes the SQLite database and its sidecar files so a clean one is built.
  Future<void> _deleteDatabaseFiles(String path) async {
    for (final suffix in const ['', '-wal', '-shm', '-journal']) {
      final file = File('$path$suffix');
      try {
        if (file.existsSync()) await file.delete();
      } catch (_) {
        // Best-effort; a locked sidecar shouldn't stop the fresh open.
      }
    }
  }
}
