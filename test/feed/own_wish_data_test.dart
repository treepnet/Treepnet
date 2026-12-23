import 'dart:async';

import 'package:database_client/database_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
// The app reaches PowerSync through powersync_repository; the type is needed
// here to write rows.
// ignore: depend_on_referenced_packages
import 'package:powersync/powersync.dart' show PowerSyncDatabase;
import 'package:powersync_repository/powersync_repository.dart';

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

  test('no pin, region or place of the travels has it', () async {
    await makeWish();
    expect(await client.postPinsOf(userId: _me).first, isEmpty);
    expect(await client.visitedRegionCountsOf(userId: _me).first, isEmpty);
    expect(await client.visitedPointsOf(userId: _me).first, isEmpty);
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
