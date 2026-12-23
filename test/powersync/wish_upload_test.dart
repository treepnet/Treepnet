import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
// The app reaches PowerSync through powersync_repository; the type is needed
// here to write rows.
// ignore: depend_on_referenced_packages
import 'package:powersync/powersync.dart' show PowerSyncDatabase;
import 'package:powersync_repository/powersync_repository.dart';

import '../helpers/powersync_test_db.dart';

const _me = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';

/// What the phone sends the server for a wish (the `wish_posts` table): a
/// post marked is_wish when made, its post when changed or deleted. A post
/// goes as ever, with no mark. From a real local database's upload queue,
/// to a stand-in server.
void main() {
  late PowerSyncDatabase db;
  late SyncConnector connector;
  late List<http.Request> sent;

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
    sent = [];
    connector = SyncConnector(
      db,
      env: (_) => '',
      uploadClient: MockClient((request) async {
        sent.add(request);
        return http.Response(
          '',
          request.method == 'POST' ? 201 : 204,
          request: request,
        );
      }),
    );
  });

  tearDown(AuthSession.instance.clear);

  Future<void> upload() async {
    while (await db.getNextCrudTransaction() != null) {
      await connector.uploadData(db);
    }
  }

  Map<String, dynamic> body(http.Request request) =>
      Map<String, dynamic>.from(jsonDecode(request.body) as Map);

  test('a wish made: a post marked is_wish', () async {
    await db.execute(
      'INSERT INTO wish_posts (id, user_id, caption, location_lat, '
      'location_lng) VALUES (?, ?, ?, 35.66, 139.7)',
      ['w', _me, 'one day'],
    );
    await upload();

    final made = sent.single;
    expect(made.method, 'POST');
    expect(made.url.path, '/posts');
    expect(body(made), {
      'id': 'w',
      'user_id': _me,
      'caption': 'one day',
      'location_lat': 35.66,
      'location_lng': 139.7,
      'is_wish': true,
    });
  });

  test('a wish changed or deleted: its post', () async {
    await db.execute(
      'INSERT INTO wish_posts (id, user_id, caption) VALUES (?, ?, ?)',
      ['w', _me, 'one day'],
    );
    await upload();
    sent.clear();

    await db.execute('UPDATE wish_posts SET caption = ? WHERE id = ?', [
      'soon',
      'w',
    ]);
    await db.execute('DELETE FROM wish_posts WHERE id = ?', ['w']);
    await upload();

    expect([for (final r in sent) r.method], ['PATCH', 'DELETE']);
    for (final request in sent) {
      expect(request.url.path, '/posts');
      expect(request.url.queryParameters['id'], 'eq.w');
    }
    // Changed as a post: the mark isn't sent again (it can't change).
    expect(body(sent.first), {'caption': 'soon'});
  });

  test('a post made: no mark', () async {
    await db.execute(
      'INSERT INTO posts (id, user_id, caption) VALUES (?, ?, ?)',
      ['p', _me, 'today'],
    );
    await upload();

    expect(sent.single.url.path, '/posts');
    expect(body(sent.single), {'id': 'p', 'user_id': _me, 'caption': 'today'});
  });
}
