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

  test('signed out: nothing is written', () async {
    AuthSession.instance.clear();
    await client.wishlist(id: 'p');
    expect(await rows(), isEmpty);
  });
}
