import 'package:app_ui/app_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:treepnet/chat/chat.dart';
import 'package:treepnet/home/home.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:treepnet/navigation/navigation.dart';

/// The + and the chat button at the top of Home and the profile do what
/// the bottom bar's + and Chat tab do.
void main() {
  late PageController pager;

  setUp(() {
    // The app's pager: the new post's page, then the tabs.
    pager = PageController(initialPage: 1);
    HomeProvider().setPageController(pager);
  });
  tearDown(() {
    ChatSession.instance.unreadTotal.value = 0;
    pager.dispose();
  });

  Future<void> pump(WidgetTester tester) async {
    GoRoute page(String path, Widget child) => GoRoute(
      path: path,
      builder: (context, state) => Scaffold(body: child),
    );
    final router = GoRouter(
      initialLocation: '/feed',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, shell) => PageView(
            controller: pager,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              const Center(child: Text('new post')),
              shell,
            ],
          ),
          branches: [
            StatefulShellBranch(
              routes: [
                page(
                  '/feed',
                  const Row(children: [CreatePostButton(), ChatButton()]),
                ),
              ],
            ),
            StatefulShellBranch(
              routes: [page('/trends', const Text('trends'))],
            ),
            StatefulShellBranch(routes: [page('/create', const SizedBox())]),
            StatefulShellBranch(routes: [page('/chat', const Text('chats'))]),
            StatefulShellBranch(routes: [page('/me', const Text('me'))]),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
      ),
    );
    await tester.pump();
  }

  testWidgets('chat: the Chat tab', (tester) async {
    await pump(tester);
    expect(find.text('chats'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('topBarChat')));
    await tester.pumpAndSettle();
    expect(find.text('chats'), findsOneWidget);
  });

  testWidgets("+: the new post's page", (tester) async {
    await pump(tester);
    expect(pager.page, 1);
    await tester.tap(find.byKey(const ValueKey('topBarCreatePost')));
    await tester.pumpAndSettle();
    expect(pager.page, 0);
    expect(find.text('new post'), findsOneWidget);
  });

  testWidgets('the unread messages on the chat button', (tester) async {
    await pump(tester);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('topBarChat')),
        matching: find.text('3'),
      ),
      findsNothing,
    );
    ChatSession.instance.unreadTotal.value = 3;
    await tester.pump();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('topBarChat')),
        matching: find.text('3'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the +: bare, no box round it, as on Instagram', (tester) async {
    await pump(tester);
    final plus = find.descendant(
      of: find.byKey(const ValueKey('topBarCreatePost')),
      matching: find.byType(CustomPaint),
    );
    expect(
      tester.widgetList<CustomPaint>(plus).map((p) => p.painter),
      contains(isA<PlusIconPainter>()),
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('topBarCreatePost')),
        matching: find.byType(SvgPicture),
      ),
      findsNothing,
    );
  });

  testWidgets('the white pill: its word, then a +', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: WhitePillButton(label: 'Post', onTap: () => taps++),
        ),
      ),
    );
    expect(
      tester.getCenter(find.text('Post')).dx,
      lessThan(tester.getCenter(find.byIcon(Icons.add)).dx),
    );
    await tester.tap(find.text('Post'));
    expect(taps, 1);
  });
}
