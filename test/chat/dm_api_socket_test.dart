import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:treepnet/chat/backend/dm_api.dart';

/// The chat's live connection after signing out and into another account
/// in one app run: socket_io_client used to hand the second account the
/// first one's socket, which asked for the first account's token (none, by
/// then), so the chat was refused until the app was killed.
void main() {
  test('another account: a socket of its own, asking that account', () async {
    final asked = <String>[];
    DmApi apiFor(String uuid) => DmApi(
      // Never reached: nothing here needs the server.
      baseUrl: 'https://chat.invalid',
      myUuid: uuid,
      appName: 'test',
      apiKey: 'test',
      deviceName: 'test',
      idToken: ({forceRefresh = false}) async {
        asked.add(uuid);
        return 'token-$uuid';
      },
    );

    final first = apiFor('first');
    unawaited(first.connect());
    final firstSocket = first.socketForTest!;
    // Signing out closes it.
    await first.dispose();

    final second = apiFor('second');
    unawaited(second.connect());
    final secondSocket = second.socketForTest!;
    expect(identical(secondSocket, firstSocket), isFalse);
    expect(identical(secondSocket.io, firstSocket.io), isFalse);

    // Its handshake carries the second account's token.
    final sent = Completer<Object?>();
    (secondSocket.auth as Function)(sent.complete);
    expect(await sent.future, {'token': 'token-second'});
    expect(asked, ['second']);
    await second.dispose();
  });
}
