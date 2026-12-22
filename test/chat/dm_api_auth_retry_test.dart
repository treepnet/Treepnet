// fake_async comes with flutter_test.
// ignore_for_file: depend_on_referenced_packages

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treepnet/chat/backend/dm_api.dart';
import 'package:treepnet/chat/chat_failures.dart';

/// The chat socket after the backend refused its token. The backend lets a
/// socket connect first and checks the token after, so "connected" doesn't
/// mean accepted: counting that as a fresh start, a refused socket tried
/// again every ~2.5 s for good, never reaching its cap or its report.
void main() {
  late List<String> reports;

  setUp(() {
    reports = [];
    ChatFailures.reset();
    ChatFailures.sink = (error, stack, kind) => reports.add(kind);
  });

  test('2 s, 4 s, 8 s, then it stops and says so once', () {
    fakeAsync((async) {
      // Each try asks for a fresh token first.
      var tries = 0;
      final api = DmApi(
        baseUrl: 'https://chat.invalid',
        myUuid: 'me',
        appName: 'test',
        apiKey: 'test',
        deviceName: 'test',
        idToken: ({forceRefresh = false}) async {
          if (forceRefresh) tries++;
          return 'token';
        },
      );
      unawaited(api.connect());
      final socket = api.socketForTest!;
      // What the backend does to a token it refuses: lets the socket
      // connect, then says no.
      void refused() => socket
        ..emitReserved('connect')
        ..emitReserved('dm.authError');
      async.flushMicrotasks();

      refused();
      async.elapse(const Duration(milliseconds: 1990));
      expect(tries, 0);
      async.elapse(const Duration(milliseconds: 20));
      expect(tries, 1);

      // Connected and refused again: no fresh start, so 4 s now.
      refused();
      async.elapse(const Duration(seconds: 3));
      expect(tries, 1);
      async.elapse(const Duration(milliseconds: 1010));
      expect(tries, 2);

      refused();
      async.elapse(const Duration(seconds: 8, milliseconds: 10));
      expect(tries, 3);
      expect(reports, isEmpty);

      // The fourth refusal: no more tries until the chat is opened again.
      refused();
      async.elapse(const Duration(minutes: 2));
      expect(tries, 3);
      expect(reports, ['chat-auth']);

      // Connected and not refused for 10 s: accepted, the count starts
      // over (a later refusal tries again after 2 s).
      socket.emitReserved('connect');
      async.elapse(const Duration(seconds: 10));
      socket.emitReserved('dm.authError');
      async.elapse(const Duration(milliseconds: 2010));
      expect(tries, 4);

      unawaited(api.dispose());
      async.flushMicrotasks();
    });
  });

  test("no token to show: it doesn't try", () {
    fakeAsync((async) {
      var asked = 0;
      final api = DmApi(
        baseUrl: 'https://chat.invalid',
        myUuid: 'me',
        appName: 'test',
        apiKey: 'test',
        deviceName: 'test',
        // Offline: none can be had.
        idToken: ({forceRefresh = false}) async {
          asked++;
          return null;
        },
      );
      unawaited(api.connect());
      final socket = api.socketForTest!;
      async.flushMicrotasks();
      socket
        ..emitReserved('connect')
        ..emitReserved('dm.authError');
      async.elapse(const Duration(seconds: 3));
      // It asked for one, got none, and goes no further: no other try.
      expect(asked, 1);
      async.elapse(const Duration(minutes: 1));
      expect(asked, 1);
      unawaited(api.dispose());
      async.flushMicrotasks();
    });
  });
}
