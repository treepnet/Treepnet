import 'dart:async';
import 'dart:convert';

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

const _me = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const _other = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';

String _image({String url = 'https://p/1.jpg', String? thumb}) => jsonEncode([
  {'id': 'm', 'type': '__image_media__', 'url': url, 'thumb_url': ?thumb},
]);

String _video({String? firstFrame}) => jsonEncode([
  {
    'id': 'm',
    'type': '__video_media__',
    'url': 'https://p/v.mp4',
    'first_frame_url': ?firstFrame,
  },
]);

/// The profile globe's photos on their pins (postPinsOf): the same posts,
/// in the same order, as the globe's pins (visitedPointsOf), each with its
/// small picture — on a real local database, with the client's own SQL.
void main() {
  late PowerSyncDatabase db;
  late PowerSyncDatabaseClient client;
  var minute = 0;

  Future<void> post(
    String id, {
    String user = _me,
    String? media,
    double? lat = 41.3,
    double? lng = 69.2,
    String? name,
  }) => db.execute(
    'INSERT INTO posts (id, user_id, created_at, media, location_lat, '
    'location_lng, location_name) VALUES (?, ?, ?, ?, ?, ?, ?)',
    [
      id,
      user,
      // Each one newer than the last.
      DateTime.utc(2026, 1, 1, 0, minute++).toIso8601String(),
      media,
      lat,
      lng,
      name,
    ],
  );

  setUp(() async {
    minute = 0;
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
    final repo = _MockPowerSyncRepository();
    when(repo.db).thenReturn(db);
    client = PowerSyncDatabaseClient(powerSyncRepository: repo);
  });

  tearDown(AuthSession.instance.clear);

  Future<Map<String, String?>> thumbsOf(String user) async => {
    for (final pin in await client.postPinsOf(userId: user).first)
      pin.postId!: pin.thumb,
  };

  test("each post's small picture, or none", () async {
    await post('thumb', media: _image(thumb: 'https://p/1-t.jpg'));
    await post('no-thumb', media: _image(thumb: ''));
    await post('no-thumb-key', media: _image(url: 'https://p/2.jpg'));
    await post('video', media: _video(firstFrame: 'https://p/v.jpg'));
    await post('video-no-frame', media: _video(firstFrame: ''));
    await post('empty', media: '[]');
    // Bad media: a pin with no picture, not a failed query.
    await post('bad', media: 'not json');
    await post('null');
    // Your own upload not finished: its file on this phone.
    await post('mine-uploading', media: _image(url: 'file:///a/1.jpg'));
    expect(await thumbsOf(_me), {
      'thumb': 'https://p/1-t.jpg',
      'no-thumb': 'https://p/1.jpg',
      'no-thumb-key': 'https://p/2.jpg',
      'video': 'https://p/v.jpg',
      'video-no-frame': null,
      'empty': null,
      'bad': null,
      'null': null,
      'mine-uploading': 'file:///a/1.jpg',
    });
  });

  test('how many photos each post has (1 when it cannot be told)', () async {
    await post('one', media: _image());
    await post(
      'three',
      media: jsonEncode([
        for (var i = 1; i <= 3; i++)
          {'id': 'm$i', 'type': '__image_media__', 'url': 'https://p/$i.jpg'},
      ]),
    );
    await post('empty', media: '[]');
    await post('bad', media: 'not json');
    await post('null');
    expect(
      {
        for (final pin in await client.postPinsOf(userId: _me).first)
          pin.postId!: pin.photos,
      },
      {'one': 1, 'three': 3, 'empty': 1, 'bad': 1, 'null': 1},
    );
  });

  test("someone else's upload not finished: a pin without a picture", () async {
    await post('ready', user: _other, media: _image());
    await post(
      'uploading',
      user: _other,
      media: _image(url: 'file:///b.jpg'),
    );
    expect(await thumbsOf(_other), {
      'ready': 'https://p/1.jpg',
      'uploading': null,
    });
  });

  test("the globe's pins: the same posts, order and numbers", () async {
    await post('a', lat: 41.311081, lng: 69.240562, name: 'Home');
    await post('no-place', lat: null, lng: null);
    await post('b', lat: 19.0760, lng: 72.8777);
    await post('c', lat: -33.8688, lng: 151.2093, name: 'Sydney');
    final pins = await client.postPinsOf(userId: _me).first;
    expect(pins.map((pin) => pin.postId), ['c', 'b', 'a']);
    final points = await client.visitedPointsOf(userId: _me).first;
    expect([
      for (final pin in pins) (lat: pin.lat, lng: pin.lng, name: pin.name),
    ], points);
  });

  test('only what may be shown: none of a private account not followed, '
      'nor of a block', () async {
    await post('theirs', user: _other, media: _image());
    await db.execute(
      "INSERT INTO profiles (id, is_private) VALUES ('$_other', 1)",
    );
    expect(await client.postPinsOf(userId: _other).first, isEmpty);
    await db.execute(
      'INSERT INTO subscriptions (id, subscriber_id, subscribed_to_id, status) '
      "VALUES ('s1', '$_me', '$_other', 'accepted')",
    );
    expect(await client.postPinsOf(userId: _other).first, hasLength(1));
    await db.execute(
      'INSERT INTO blocked_users (id, blocker_id, blocked_id) '
      "VALUES ('b1', '$_other', '$_me')",
    );
    expect(await client.postPinsOf(userId: _other).first, isEmpty);
  });

  test('live: a new post comes first', () async {
    await post('old', media: _image());
    final seen = StreamController<List<String?>>();
    final sub = client
        .postPinsOf(userId: _me)
        .listen((pins) => seen.add([for (final pin in pins) pin.postId]));
    addTearDown(sub.cancel);
    final next = StreamIterator(seen.stream);
    Future<List<String?>> answer() async {
      expect(
        await next.moveNext().timeout(const Duration(seconds: 10)),
        isTrue,
      );
      return next.current;
    }

    expect(await answer(), ['old']);
    await post('new', media: _image());
    var ids = await answer();
    // The same answer again, if anything else ran it first.
    while (ids.length < 2) {
      ids = await answer();
    }
    expect(ids, ['new', 'old']);
  });
}
