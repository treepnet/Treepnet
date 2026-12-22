import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:messenger_chat/messenger_chat.dart';
import 'package:treepnet/chat/chat_theme.dart';

/// A chat whose history is set here and that sends nowhere.
class _FakeTransport implements ChatTransport {
  _FakeTransport(this.history);

  final List<ChatIncomingMessage> history;
  final _events = StreamController<ChatTransportEvent>.broadcast();

  @override
  Future<void> connect() async {}

  @override
  Future<ChatHistoryPage> loadHistory({
    required int page,
    required int size,
  }) async => ChatHistoryPage(messages: history, hasMore: false);

  @override
  Future<ChatHistoryPage?> cachedHistory() async => null;

  @override
  Future<void> send(ChatOutgoingMessage message) async {}

  @override
  Future<void> sendTyping({
    required bool isTyping,
    ChatMessageKind? kind,
  }) async {}

  @override
  Future<void> markRead({String? messageId}) async {}

  @override
  Future<void> editMessage({
    required String messageId,
    required String content,
  }) async {}

  @override
  Future<void> deleteMessage({required String messageId}) async {}

  @override
  Stream<ChatTransportEvent> get events => _events.stream;

  @override
  Future<void> dispose() async => _events.close();
}

/// A chat's field and its keyboard. On iPhone the keyboard (which has no key
/// to put it away: the field takes new lines) stayed over the thread until
/// the chat was left: a tap on the messages, or scrolling them, puts it away
/// now. And the field stood under the home indicator (Android 15+: under the
/// navigation bar).
void main() {
  setUp(() async {
    await MessengerChat.init(
      transport: _FakeTransport([
        // Enough for the thread to scroll; the peer's, on the left.
        for (var i = 0; i < 40; i++)
          ChatIncomingMessage(
            id: 'm$i',
            senderId: 'peer',
            kind: ChatMessageKind.text,
            content: 'message $i',
            sentAt: DateTime(2026, 12, 1, 12, i),
          ),
      ]),
      me: const ChatUser(id: 'me', name: 'Me'),
      features: ChatTheme.features,
      lang: ChatLanguage.english,
    );
  });

  tearDown(MessengerChat.release);

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MessengerChat(
          peer: const ChatUser(id: 'peer', name: 'Peer'),
          lang: ChatLanguage.english,
          chatAppBarStyle: ChatTheme.appBarStyle,
          chatDecoration: ChatTheme.decoration,
          messageStyle: ChatTheme.messageStyle,
          chatTextFieldStyle: ChatTheme.textFieldStyle,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// Leaves the chat; its visibility checks (every 500 ms while it is
  /// drawn) run out.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  }

  bool typing(WidgetTester tester) =>
      tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus;

  Future<void> startTyping(WidgetTester tester) async {
    await tester.tap(find.byType(EditableText));
    await tester.pump();
    expect(typing(tester), isTrue);
    expect(tester.testTextInput.isVisible, isTrue);
  }

  testWidgets('a tap on the messages puts the keyboard away', (tester) async {
    await open(tester);
    await startTyping(tester);
    // On the thread, right of the peer's messages (on the left).
    final list = tester.getRect(find.byType(ListView).first);
    await tester.tapAt(Offset(list.right - 8, list.center.dy));
    await tester.pump();
    expect(typing(tester), isFalse);
    expect(tester.testTextInput.isVisible, isFalse);
    await close(tester);
  });

  testWidgets('scrolling the messages puts it away', (tester) async {
    await open(tester);
    await startTyping(tester);
    // Back through older messages (the list is newest at the bottom).
    await tester.drag(find.byType(ListView).first, const Offset(0, 300));
    await tester.pump();
    expect(typing(tester), isFalse);
    await close(tester);
  });

  testWidgets('sending keeps it up', (tester) async {
    await open(tester);
    await startTyping(tester);
    await tester.enterText(find.byType(EditableText), 'hello');
    await tester.testTextInput.receiveAction(TextInputAction.newline);
    await tester.pump();
    expect(typing(tester), isTrue);
    await close(tester);
  });

  testWidgets('the field stands above the home indicator', (tester) async {
    // A Face ID iPhone: 440 x 956 pt at 3x, 34 pt at the bottom.
    tester.view
      ..devicePixelRatio = 3
      ..physicalSize = const Size(1320, 2868)
      ..viewPadding = const FakeViewPadding(bottom: 102)
      ..padding = const FakeViewPadding(bottom: 102);
    addTearDown(tester.view.reset);
    await open(tester);
    expect(
      tester.getRect(find.byType(EditableText)).bottom,
      lessThanOrEqualTo(956 - 34),
    );

    // The keyboard up (336 pt): the field on it, as before.
    tester.view
      ..viewInsets = const FakeViewPadding(bottom: 1008)
      ..padding = FakeViewPadding.zero;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final field = tester.getRect(find.byType(EditableText));
    expect(field.bottom, lessThanOrEqualTo(956 - 336));
    // Not lifted by the home indicator on top of the keyboard.
    expect(field.bottom, greaterThan(956 - 336 - 34));
    await close(tester);
  });
}
