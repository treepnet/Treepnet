import 'dart:async';

import 'package:database_client/database_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
// The app reaches PowerSync through powersync_repository; the type is needed
// here to write rows.
// ignore: depend_on_referenced_packages
import 'package:powersync/powersync.dart' show PowerSyncDatabase;
import 'package:powersync_repository/powersync_repository.dart';
import 'package:shared/shared.dart'
    show Post, PostConverter, PostConverterExtension, PostLargeBlock;
import 'package:user_repository/user_repository.dart' show User;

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
const _stranger = 'cccccccc-cccc-4ccc-8ccc-cccccccccccc';

const _media =
    '[{"media_id":"m1","type":"__image_media__","url":"https://m/w.jpg",'
    '"thumb_url":"https://m/w_t.jpg"},{"media_id":"m2",'
    '"type":"__image_media__","url":"https://m/w2.jpg"}]';

/// A wish of one's own (Plus's Wishlist) on the phone: made as a post is,
/// kept apart from the posts — no list, pin or count of posts has it — and
/// on its maker's wishlist globe at once, before the server has it. On a
/// real local database, with the client's SQL.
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
  });

  tearDown(AuthSession.instance.clear);

  Future<void> makeWish({String id = 'w'}) => client.createPost(
    id: id,
    caption: 'one day',
    media: _media,
    location: 'Tokyo',
    locationCountry: 'JP',
    locationRegion: 'JP-13',
    locationName: 'Shibuya',
    locationLat: 35.66,
    locationLng: 139.7,
    isWish: true,
  );

  test('made as a wish: in wish_posts, not among the posts', () async {
    final made = await client.createPost(
      id: 'w',
      caption: 'one day',
      media: _media,
      locationRegion: 'JP-13',
      locationLat: 35.66,
      locationLng: 139.7,
      isWish: true,
    );
    expect(made?.id, 'w');
    expect(await db.getAll('SELECT id, user_id FROM wish_posts'), [
      {'id': 'w', 'user_id': _me},
    ]);
    expect(await db.getAll('SELECT id FROM posts'), isEmpty);

    // A post, as ever: among the posts.
    await client.createPost(id: 'p', caption: '', media: _media);
    expect(await db.getAll('SELECT id FROM posts'), [
      {'id': 'p'},
    ]);
    expect(await db.getAll('SELECT id FROM wish_posts'), hasLength(1));
  });

  test('a wish stays one as a block, back, and through JSON', () {
    final post = Post(
      id: 'w',
      createdAt: DateTime.utc(2026),
      author: const User(id: _me),
      caption: '',
      isWish: true,
    );
    final block = post.toPostLargeBlock;
    expect(block.isWish, isTrue);
    expect(block.copyWith(caption: 'x').isWish, isTrue);
    expect(block.toPost.isWish, isTrue);
    expect(post.copyWith(caption: 'x').isWish, isTrue);
    expect(post.toJson()['is_wish'], isTrue);
    final json = block.toJson();
    expect(PostLargeBlock.fromJson(json).isWish, isTrue);
    // From before the mark: a post.
    expect(PostLargeBlock.fromJson({...json}..remove('is_wish')).isWish, false);
    expect(block, isNot(post.copyWith(isWish: false).toPostLargeBlock));
    // The server's mark, and the phone's.
    for (final mark in [true, 1]) {
      expect(
        Post.fromJson({
          'id': 'w',
          'created_at': '2026-01-01T00:00:00Z',
          'caption': '',
          'is_wish': mark,
        }, media: const []).isWish,
        isTrue,
      );
    }
  });

  test('no pin, region or place of the travels has it', () async {
    await makeWish();
    expect(await client.postPinsOf(userId: _me).first, isEmpty);
    expect(await client.visitedRegionCountsOf(userId: _me).first, isEmpty);
    expect(await client.visitedPointsOf(userId: _me).first, isEmpty);
  });

  // Home shows the user's own wishes and those of the people they follow,
  // marked, among their posts; nothing else lists them.
  group('on Home', () {
    Future<void> put(
      String table,
      String id,
      String user,
      String at, {
      double lat = 35.66,
    }) => db.execute(
      'INSERT INTO $table (id, user_id, created_at, caption, media, '
      'location, location_region, location_name, location_lat, '
      'location_lng) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [id, user, at, '', _media, 'Tokyo', 'JP-13', 'Shibuya', lat, 139.7],
    );

    setUp(() async {
      for (final (id, name) in [
        (_me, 'me'),
        (_other, 'other'),
        (_stranger, 'stranger'),
      ]) {
        await db.execute('INSERT INTO profiles (id, username) VALUES (?, ?)', [
          id,
          name,
        ]);
      }
      await db.execute(
        'INSERT INTO subscriptions (id, subscriber_id, subscribed_to_id, '
        "status) VALUES (uuid(), ?, ?, 'accepted')",
        [_me, _other],
      );
      await put('posts', 'p1', _me, '2026-01-01T00:00:00Z');
      await put('wish_posts', 'w1', _me, '2026-01-02T00:00:00Z');
      await put('posts', 'p2', _other, '2026-01-03T00:00:00Z');
      await put('wish_posts', 'w2', _other, '2026-01-04T00:00:00Z');
      // Someone public the user doesn't follow (opened once, say).
      await put('wish_posts', 'w3', _stranger, '2026-01-05T00:00:00Z');
      // The server out of reach: the pages are the phone's.
      when(repo.postgrest).thenThrow(Exception('offline'));
    });

    Future<List<Post>> page(PostOrder order, {int offset = 0}) => client
        .getPage(offset: offset, limit: 10, order: order)
        .catchError((Object e) => (e as PostsPageIncomplete).posts);

    test('the feed: their own and followed wishes in their place, '
        'marked', () async {
      Future<int?> at(String id) =>
          client.feedPositionOf(postId: id, order: PostOrder.feed);
      expect(await at('w2'), 0);
      expect(await at('p2'), 1);
      expect(await at('w1'), 2);
      expect(await at('p1'), 3);
      expect(await at('w3'), isNull);

      // Past the first (whose page waits for the first sync).
      final posts = await page(PostOrder.feed, offset: 1);
      expect(
        [for (final p in posts) (p.id, p.isWish)],
        [('p2', false), ('w1', true), ('p1', false)],
      );
      expect(posts[1].author.username, 'me');
    });

    test("Newest and Trends (the phone's, offline): no wish", () async {
      for (final order in [PostOrder.newest, PostOrder.trending]) {
        final posts = await page(order);
        expect(posts.map((p) => p.id), unorderedEquals(['p1', 'p2']));
        expect(posts.any((p) => p.isWish), isFalse);
      }
    });

    test('a wish opens by its id, marked; a post as ever', () async {
      final wish = await client.getPostBy(id: 'w2');
      expect(wish?.isWish, isTrue);
      expect(wish?.author.username, 'other');
      expect(wish?.location, 'Tokyo');
      expect((await client.getPostBy(id: 'p2'))?.isWish, isFalse);
    });

    test("a wish's counts know whose it is", () async {
      await db.execute(
        'INSERT INTO post_stats (id, user_id, likes_count, comments_count, '
        'wishlists_count) VALUES (?, ?, 3, 1, 2)',
        ['w2', _other],
      );
      await db.execute(
        'INSERT INTO profile_stats (id, places_count) VALUES (?, 7)',
        [_other],
      );
      await db.execute(
        'UPDATE profiles SET referral_tier = 2, '
        "referral_tier_expires_at = '2100-01-01T00:00:00Z' WHERE id = ?",
        [_other],
      );
      final stats = (await client.postStatsOf(postIds: ['w2']).first)['w2']!;
      expect(stats.likes, 3);
      expect(stats.wishlists, 2);
      expect(stats.isAuthorFollowed, isTrue);
      expect(stats.authorPlaces, 7);
      expect(stats.authorTier, 2);
    });

    test('deleted: a wish as a post is', () async {
      final removed = client.postRemovals.first;
      expect(await client.deletePost(id: 'w1'), 'w1');
      expect(await db.getAll('SELECT id FROM wish_posts ORDER BY id'), [
        {'id': 'w2'},
        {'id': 'w3'},
      ]);
      expect((await removed).postId, 'w1');
      expect(await client.deletePost(id: 'p1'), 'p1');
      expect(await db.getAll('SELECT id FROM posts'), [
        {'id': 'p2'},
      ]);
      expect(await client.deletePost(id: 'nothing'), isNull);
    });

    test("a wish's pin, from the phone; none for a post", () async {
      expect(await client.wishPinOf(postId: 'w2'), (
        postId: 'w2',
        lat: 35.66,
        lng: 139.7,
        name: 'Shibuya',
        thumb: 'https://m/w_t.jpg',
        photos: 2,
      ));
      expect(await client.wishPinOf(postId: 'p2'), isNull);
    });
  });

  group('the wishlist globe', () {
    late _MockPostgrest postgrest;
    late List<Object?> asked;

    /// What the server has: none of the user's wishes at first.
    late List<Map<String, Object?>> serverPoints;

    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }

    setUp(() {
      postgrest = _MockPostgrest();
      asked = [];
      serverPoints = [
        {
          'post_id': 'p',
          'user_id': _other,
          'lat': 55.75,
          'lng': 37.62,
          'name': 'Red Square',
          'region': 'RU-MOS',
          'thumb': null,
          'photos': 1,
        },
      ];
      when(repo.postgrest).thenReturn(postgrest);
      when(
        () => postgrest.rpc<List<dynamic>>(
          'wishlist_globe',
          params: any(named: 'params'),
        ),
      ).thenAnswer((call) {
        asked.add((call.namedArguments[#params] as Map)['p_user']);
        final regions = <String, int>{};
        for (final p in serverPoints) {
          final region = p['region']! as String;
          regions[region] = (regions[region] ?? 0) + 1;
        }
        return _Answer<List<dynamic>>([
          {'regions': regions, 'points': List.of(serverPoints)},
        ]);
      });
    });

    const shibuya = (
      postId: 'w',
      lat: 35.66,
      lng: 139.7,
      name: 'Shibuya',
      thumb: 'https://m/w_t.jpg',
      photos: 2,
    );

    test("the user's own wish: at once, first; once the server has it, "
        'not twice', () async {
      final answers = <TravelMap>[];
      final sub = client.wishlistGlobeOf(userId: _me).listen(answers.add);
      addTearDown(sub.cancel);
      await settle();
      expect(answers.last.pins.map((p) => p.postId), ['p']);

      await makeWish();
      await settle();
      // Asked again, and the server hasn't got it yet: from the phone.
      expect(asked, [_me, _me]);
      expect(answers.last.pins.first, shibuya);
      expect(answers.last.pins.map((p) => p.postId), ['w', 'p']);
      expect(answers.last.regions, {'RU-MOS': 1, 'JP-13': 1});

      // The server has it now (its copy comes down, server-stamped).
      serverPoints.insert(0, {
        'post_id': 'w',
        'user_id': _me,
        'lat': 35.66,
        'lng': 139.7,
        'name': 'Shibuya',
        'region': 'JP-13',
        'thumb': 'https://m/w_t.jpg',
        'photos': 2,
      });
      await db.execute('UPDATE wish_posts SET created_at = ? WHERE id = ?', [
        '2026-12-23 05:00:00.000Z',
        'w',
      ]);
      await settle();
      expect(answers.last.pins.map((p) => p.postId), ['w', 'p']);
      expect(answers.last.regions, {'RU-MOS': 1, 'JP-13': 1});
    });

    test("the user's own wish deleted here: gone at once, though the server "
        'still has it; its region counted no more', () async {
      await makeWish();
      serverPoints.insert(0, {
        'post_id': 'w',
        'user_id': _me,
        'lat': 35.66,
        'lng': 139.7,
        'name': 'Shibuya',
        'region': 'JP-13',
        'thumb': 'https://m/w_t.jpg',
        'photos': 2,
      });
      final answers = <TravelMap>[];
      final sub = client.wishlistGlobeOf(userId: _me).listen(answers.add);
      addTearDown(sub.cancel);
      await settle();
      expect(answers.last.pins.map((p) => p.postId), ['w', 'p']);
      expect(answers.last.regions, {'RU-MOS': 1, 'JP-13': 1});

      // The delete on its way up: asked again, the server still has it.
      await client.deletePost(id: 'w');
      await settle();
      expect(asked, [_me, _me]);
      expect(answers.last.pins.map((p) => p.postId), ['p']);
      expect(answers.last.regions, {'RU-MOS': 1});
    });

    test(
      "someone else's wishes on the phone: the server's word alone",
      () async {
        await db.execute(
          'INSERT INTO wish_posts (id, user_id, created_at, location_lat, '
          'location_lng, location_region) VALUES (?, ?, ?, 1, 2, ?)',
          ['theirs', _other, '2026-01-01T00:00:00Z', 'RU-MOS'],
        );
        final answers = <TravelMap>[];
        final sub = client.wishlistGlobeOf(userId: _other).listen(answers.add);
        addTearDown(sub.cancel);
        await settle();
        expect(asked, [_other]);
        expect(answers.single.pins.map((p) => p.postId), ['p']);
        expect(answers.single.regions, {'RU-MOS': 1});
      },
    );
  });
}
