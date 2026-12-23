import 'dart:async';

import 'package:database_client/database_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
// The app reaches PowerSync through powersync_repository; the type is needed
// here to write rows.
// ignore: depend_on_referenced_packages
import 'package:powersync/powersync.dart' show PowerSyncDatabase;
import 'package:powersync_repository/powersync_repository.dart';
import 'package:shared/shared.dart' show Post;

import '../helpers/powersync_test_db.dart';

class _MockPowerSyncRepository extends Mock implements PowerSyncRepository {}

class _MockPostgrest extends Mock implements PostgrestClient {}

/// An RPC's answer, as PostgREST's builder (a Future) gives it.
class _Answer<T> extends Fake implements PostgrestFilterBuilder<T> {
  _Answer(this._value);

  final T _value;

  @override
  Future<R> then<R>(FutureOr<R> Function(T) onValue, {Function? onError}) =>
      Future<T>.value(_value).then(onValue, onError: onError);
}

const _me = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const _other = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';

/// The wishlist on the phone: a post goes on it and comes off with one row
/// at most, and its count moves the moment the button does, until the
/// server's catches up — on a real local database, with the client's SQL.
void main() {
  late PowerSyncDatabase db;
  late PowerSyncDatabaseClient client;
  late _MockPowerSyncRepository repo;

  setUp(() async {
    AuthSession.instance.update(
      AuthTokens(
        idToken: 'id',
        accessToken: 'id',
        refreshToken: null,
        idTokenExpiry: DateTime.utc(2100),
        claims: const {'sub': _me},
      ),
    );
    db = await openTestPowerSyncDb();
    repo = _MockPowerSyncRepository();
    when(repo.db).thenReturn(db);
    client = PowerSyncDatabaseClient(powerSyncRepository: repo);
    await db.execute(
      'INSERT INTO posts (id, user_id, created_at, location_lat, '
      'location_lng) VALUES (?, ?, ?, 55.75, 37.62)',
      ['p', _other, '2026-01-01T00:00:00Z'],
    );
    await db.execute(
      'INSERT INTO post_stats (id, user_id, likes_count, comments_count, '
      'wishlists_count) VALUES (?, ?, 0, 0, 4)',
      ['p', _other],
    );
  });

  tearDown(AuthSession.instance.clear);

  Future<PostStats> stats() async =>
      (await client.postStatsOf(postIds: ['p']).first)['p']!;

  Future<List<Map<String, Object?>>> rows() =>
      db.getAll('SELECT user_id, post_id FROM wishlists');

  Future<void> serverCount(int count) => db.execute(
    'UPDATE post_stats SET wishlists_count = ? WHERE id = ?',
    [count, 'p'],
  );

  test('on and off: one row at most, the count moving at once', () async {
    expect((await stats()).wishlists, 4);
    expect((await stats()).isWishlisted, isFalse);

    await client.wishlist(id: 'p');
    expect(await rows(), [
      {'user_id': _me, 'post_id': 'p'},
    ]);
    // The server still says 4: shown with the user's add.
    expect((await stats()).isWishlisted, isTrue);
    expect((await stats()).wishlists, 5);

    // Asked for again (as the button showed it): still one.
    await client.wishlist(id: 'p', wished: true);
    expect(await rows(), hasLength(1));
    expect((await stats()).wishlists, 5);

    // The server counted it: its number from now on.
    await serverCount(5);
    expect((await stats()).wishlists, 5);

    await client.wishlist(id: 'p');
    expect(await rows(), isEmpty);
    expect((await stats()).isWishlisted, isFalse);
    expect((await stats()).wishlists, 4);
  });

  test('taken off when it is not on: nothing happens', () async {
    await client.wishlist(id: 'p', wished: false);
    expect(await rows(), isEmpty);
    expect((await stats()).wishlists, 4);
  });

  // Only a post with a place gets the button: the posts read from the
  // phone carry it (the feed's own and followed ones had none, so the Home
  // card showed no button).
  group('the posts read from the phone have their place', () {
    setUp(() async {
      await db.execute(
        'UPDATE posts SET location = ?, media = ? WHERE id = ?',
        ['Moscow, Russia', '[]', 'p'],
      );
    });

    test("the feed's", () async {
      // The server is out of reach: the page is the phone's posts.
      when(repo.postgrest).thenThrow(Exception('offline'));
      final page = await client
          .getPage(offset: 0, limit: 10)
          .then<List<Post>>((posts) => posts)
          .catchError((Object e) => (e as PostsPageIncomplete).posts);
      expect(page.single.location, 'Moscow, Russia');
    });

    test("the archive's", () async {
      await db.execute(
        'INSERT INTO archived_posts (id, user_id, post_id, created_at) '
        'VALUES (uuid(), ?, ?, ?)',
        [_me, 'p', '2026-01-02T00:00:00Z'],
      );
      final posts = await client.getArchivedPosts(offset: 0, limit: 10);
      expect(posts.single.location, 'Moscow, Russia');
    });
  });

  // The globe's wishlist comes from the server: the posts on it are mostly
  // other people's, not on the phone.
  group('the wishlist globe', () {
    late _MockPostgrest postgrest;
    late List<Object?> asked;
    // What the server answers: its regions, or (offline) an error.
    late Map<String, int> serverRegions;
    late bool offline;
    // How many posts the server has on the wishlist (each the same spot).
    late int serverPosts;

    /// Real time for the database's live query to answer (it waits a little
    /// before each).
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }

    setUp(() {
      postgrest = _MockPostgrest();
      asked = [];
      serverRegions = {'RU-MOS': 1};
      offline = false;
      serverPosts = 1;
      when(repo.postgrest).thenReturn(postgrest);
      when(
        () => postgrest.rpc<List<dynamic>>(
          'wishlist_globe',
          params: any(named: 'params'),
        ),
      ).thenAnswer((call) {
        asked.add((call.namedArguments[#params] as Map)['p_user']);
        if (offline) throw Exception('offline');
        return _Answer<List<dynamic>>([
          {
            'regions': serverRegions,
            'points': [
              for (var i = 0; i < serverPosts; i++)
                {
                  'post_id': i == 0 ? 'p' : 'p$i',
                  'user_id': _other,
                  'lat': 55.75,
                  'lng': 37.62,
                  'name': 'Red Square',
                  'region': 'RU-MOS',
                  'thumb': null,
                  'photos': 2,
                },
            ],
          },
        ]);
      });
    });

    test("the user's own: asked again when their wishlist changes", () async {
      final answers = <TravelMap>[];
      final sub = client.wishlistGlobeOf(userId: _me).listen(answers.add);
      addTearDown(sub.cancel);
      await settle();
      expect(asked, [_me]);
      expect(answers.single.regions, {'RU-MOS': 1});
      expect(answers.single.pins.single, (
        postId: 'p',
        lat: 55.75,
        lng: 37.62,
        name: 'Red Square',
        thumb: null,
        photos: 2,
      ));

      await client.wishlist(id: 'p');
      await settle();
      expect(asked, [_me, _me]);

      // Something else changing asks nothing.
      await serverCount(9);
      await settle();
      expect(asked, [_me, _me]);
    });

    test("someone else's: asked once", () async {
      final answers = <TravelMap>[];
      final sub = client.wishlistGlobeOf(userId: _other).listen(answers.add);
      addTearDown(sub.cancel);
      await settle();
      expect(asked, [_other]);
      expect(answers, hasLength(1));
    });

    test('not an id: nothing asked', () async {
      expect(await client.wishlistGlobeOf(userId: 'nope').toList(), isEmpty);
      expect(asked, isEmpty);
    });

    group("Home's, once", () {
      test('kept: not asked again; after a refresh it is, the one kept '
          'shown meanwhile; an answer no different is the one kept', () async {
        expect(client.wishlistGlobeKept(userId: _other), isNull);
        final first = await client.wishlistGlobeOnce(userId: _other);
        expect(asked, [_other]);
        expect(first.regions, {'RU-MOS': 1});
        expect(client.wishlistGlobeKept(userId: _other), same(first));
        expect(await client.wishlistGlobeOnce(userId: _other), same(first));
        expect(asked, [_other]);

        client.refreshWishlistGlobes();
        expect(client.wishlistGlobeKept(userId: _other), same(first));
        expect(await client.wishlistGlobeOnce(userId: _other), same(first));
        expect(asked, [_other, _other]);
      });

      test('changed: the new one, kept', () async {
        final first = await client.wishlistGlobeOnce(userId: _other);
        serverRegions = {'RU-MOS': 2};
        client.refreshWishlistGlobes();
        final second = await client.wishlistGlobeOnce(userId: _other);
        expect(second, isNot(same(first)));
        expect(second.regions, {'RU-MOS': 2});
        expect(client.wishlistGlobeKept(userId: _other), same(second));
      });

      test('two at once: asked once', () async {
        final both = await Future.wait([
          client.wishlistGlobeOnce(userId: _other),
          client.wishlistGlobeOnce(userId: _other),
        ]);
        expect(asked, [_other]);
        expect(both.first, same(both.last));
      });

      test("the user's own: never kept", () async {
        await client.wishlistGlobeOnce(userId: _me);
        await client.wishlistGlobeOnce(userId: _me);
        expect(asked, [_me, _me]);
        expect(client.wishlistGlobeKept(userId: _me), isNull);
      });

      test('offline: the one kept; with none, the error', () async {
        offline = true;
        await expectLater(
          client.wishlistGlobeOnce(userId: _other),
          throwsException,
        );
        offline = false;
        final first = await client.wishlistGlobeOnce(userId: _other);
        offline = true;
        client.refreshWishlistGlobes();
        expect(await client.wishlistGlobeOnce(userId: _other), same(first));
      });

      test('how many on it: at once, then as it is asked for anew '
          '(their profile refreshed)', () async {
        final counts = <int>[];
        final sub = client.wishlistCountOf(userId: _other).listen(counts.add);
        addTearDown(sub.cancel);
        await settle();
        expect(counts, [1]);
        // Their profile's globe asks again; the count follows.
        serverPosts = 3;
        final globe = client.wishlistGlobeOf(userId: _other).listen((_) {});
        addTearDown(globe.cancel);
        await settle();
        expect(counts, [1, 3]);
        // Another's answers aren't theirs.
        final mine = client.wishlistGlobeOf(userId: _me).listen((_) {});
        addTearDown(mine.cancel);
        serverPosts = 5;
        await settle();
        expect(counts, [1, 3]);
      });

      test('how many on it: from the one kept, not asked again', () async {
        await client.wishlistGlobeOnce(userId: _other);
        final counts = <int>[];
        final sub = client.wishlistCountOf(userId: _other).listen(counts.add);
        addTearDown(sub.cancel);
        await settle();
        expect(counts, [1]);
        expect(asked, [_other]);
      });

      test('another account: none kept', () async {
        await client.wishlistGlobeOnce(userId: _other);
        client.forgetServerSnapshots();
        expect(client.wishlistGlobeKept(userId: _other), isNull);
        await client.wishlistGlobeOnce(userId: _other);
        expect(asked, [_other, _other]);
      });
    });
  });

  test('signed out: nothing is written', () async {
    AuthSession.instance.clear();
    await client.wishlist(id: 'p');
    expect(await rows(), isEmpty);
  });
}
