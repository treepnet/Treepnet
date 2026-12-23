import 'package:app_ui/app_ui.dart';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:treepnet/app/app.dart';
import 'package:treepnet/chat/chat.dart';
import 'package:treepnet/home/home.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:treepnet/navigation/navigation.dart';

class _MockAppBloc extends MockBloc<AppEvent, AppState> implements AppBloc {}

/// The bottom bar has Home, Trends and the profile only; the + at the top
/// of Home and the profile opens the new post's page, the chat button Chat,
/// over the app, whose back arrow comes back where it was opened.
void main() {
  late PageController pager;
  late _MockAppBloc app;
  late WidgetBuilder realChatPage;

  setUp(() {
    // The app's pager: the new post's page, then the tabs.
    pager = PageController(initialPage: 1);
    HomeProvider().setPageController(pager);
    // Signed out: the bar starts no chat session.
    app = _MockAppBloc();
    whenListen(
      app,
      const Stream<AppState>.empty(),
      initialState: const AppState.unauthenticated(),
    );
    realChatPage = BottomNavBar.chatPage;
    BottomNavBar.chatPage = (context) => Scaffold(
      body: Center(
        child: TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('chats: back'),
        ),
      ),
    );
  });
  tearDown(() {
    BottomNavBar.chatPage = realChatPage;
    ChatSession.instance.unreadTotal.value = 0;
    pager.dispose();
  });

  late StatefulNavigationShell shown;

  Future<void> pump(WidgetTester tester) async {
    const buttons = Row(children: [CreatePostButton(), ChatButton()]);
    GoRoute page(String path, Widget child) => GoRoute(
      path: path,
      builder: (context, state) => Scaffold(body: child),
    );
    final router = GoRouter(
      initialLocation: '/feed',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, shell) {
            shown = shell;
            return PageView(
              controller: pager,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                const Center(child: Text('new post')),
                Scaffold(
                  body: shell,
                  bottomNavigationBar: BottomNavBar(navigationShell: shell),
                ),
              ],
            );
          },
          branches: [
            StatefulShellBranch(
              routes: [
                page('/feed', const Column(children: [Text('feed'), buttons])),
              ],
            ),
            StatefulShellBranch(
              routes: [page('/trends', const Text('trends'))],
            ),
            StatefulShellBranch(routes: [page('/create', const SizedBox())]),
            StatefulShellBranch(
              routes: [page('/chat', const Text('chat tab'))],
            ),
            StatefulShellBranch(
              routes: [
                page('/me', const Column(children: [Text('me'), buttons])),
              ],
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      BlocProvider<AppBloc>.value(
        value: app,
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
        ),
      ),
    );
    await tester.pump();
  }

  Finder visible(String text) => find.text(text).hitTestable();

  group('the bottom bar', () {
    testWidgets('Home, Trends and the profile only', (tester) async {
      await pump(tester);
      final bar = tester.widget<GlassTabBar>(find.byType(GlassTabBar));
      expect(bar.tabs.map((tab) => tab.semanticLabel), [
        'Home',
        'Search',
        'Profile',
      ]);
      expect(bar.selectedIndex, 0);
    });

    testWidgets('only as wide as three tabs, as far apart as the five were', (
      tester,
    ) async {
      await pump(tester);
      final bar = tester.widget<GlassTabBar>(find.byType(GlassTabBar));
      final width = tester.getSize(find.byType(GlassTabBar)).width;
      // The five's: the screen less the glass's own 20 a side, each a fifth.
      final fiveTabs = (width - 2 * 20) / 5;
      final threeTabs = (width - 2 * bar.horizontalPadding) / 3;
      expect(threeTabs, closeTo(fiveTabs, 0.01));
      // In the middle: the capsule three fifths of the five's.
      expect(width - 2 * bar.horizontalPadding, closeTo(fiveTabs * 3, 0.01));
      // A narrow screen never goes under the glass's own room.
      expect(BottomNavBar.sidePadding(30, tabCount: 3), 20);
    });

    testWidgets('its tabs open Home, Trends and the profile', (tester) async {
      await pump(tester);
      GlassTabBar bar() => tester.widget<GlassTabBar>(find.byType(GlassTabBar));
      bar().onTabSelected(2);
      await tester.pumpAndSettle();
      expect(shown.currentIndex, 4);
      expect(visible('me'), findsOneWidget);
      expect(bar().selectedIndex, 2);
      bar().onTabSelected(1);
      await tester.pumpAndSettle();
      expect(shown.currentIndex, 1);
      expect(bar().selectedIndex, 1);
      bar().onTabSelected(0);
      await tester.pumpAndSettle();
      expect(shown.currentIndex, 0);
      expect(visible('feed'), findsOneWidget);
    });
  });

  testWidgets('chat on Home: Chat over the app and its bar; back, Home as '
      'it was', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('topBarChat')));
    await tester.pumpAndSettle();
    expect(visible('chats: back'), findsOneWidget);
    // Over everything, the bar too; not the Chat branch.
    expect(find.byType(GlassTabBar).hitTestable(), findsNothing);
    expect(shown.currentIndex, 0);

    await tester.tap(find.text('chats: back'));
    await tester.pumpAndSettle();
    expect(find.text('chats: back'), findsNothing);
    expect(visible('feed'), findsOneWidget);
    expect(shown.currentIndex, 0);
  });

  testWidgets('chat on the profile: back on the profile', (tester) async {
    await pump(tester);
    tester.widget<GlassTabBar>(find.byType(GlassTabBar)).onTabSelected(2);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('topBarChat')).hitTestable());
    await tester.pumpAndSettle();
    expect(visible('chats: back'), findsOneWidget);

    await tester.tap(find.text('chats: back'));
    await tester.pumpAndSettle();
    expect(visible('me'), findsOneWidget);
    expect(shown.currentIndex, 4);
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
    Finder count() => find.descendant(
      of: find.byKey(const ValueKey('topBarChat')),
      matching: find.text('3'),
    );
    expect(count(), findsNothing);
    ChatSession.instance.unreadTotal.value = 3;
    await tester.pump();
    expect(count(), findsOneWidget);
  });

  testWidgets('the +: bare, no box round it, as on Instagram', (tester) async {
    await pump(tester);
    final plus = find.byKey(const ValueKey('topBarCreatePost'));
    expect(
      tester
          .widgetList<CustomPaint>(
            find.descendant(of: plus, matching: find.byType(CustomPaint)),
          )
          .map((p) => p.painter),
      contains(isA<PlusIconPainter>()),
    );
    expect(
      find.descendant(of: plus, matching: find.byType(SvgPicture)),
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

  group("the inbox's header", () {
    Widget tabs() => ChatInboxTabs(currentTab: 1, onChanged: (_) {});

    testWidgets('opened over a page: the back arrow, as Notifications has, '
        'on the left; it goes back', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => Scaffold(body: SafeArea(child: tabs())),
                ),
              ),
              child: const Text('home'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('home'));
      await tester.pumpAndSettle();
      final back = find.byKey(const ValueKey('chatInboxBack'));
      expect(back, findsOneWidget);
      expect(
        find.descendant(of: back, matching: find.byIcon(Icons.arrow_back)),
        findsOneWidget,
      );
      // Where an app bar's back arrow is: 16 in.
      expect(
        tester.getTopLeft(find.byIcon(Icons.arrow_back)).dx,
        closeTo(16, 0.5),
      );
      // The tabs still in the middle.
      final screen = tester.getSize(find.byType(Scaffold).last);
      final chats = tester.getCenter(find.text('Chats'));
      final type = tester.getCenter(find.text('Type'));
      expect((chats.dx + type.dx) / 2, closeTo(screen.width / 2, 40));

      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
      expect(back, findsNothing);
    });

    testWidgets('a page of its own (nothing under it): no arrow', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: Scaffold(body: tabs()),
        ),
      );
      expect(find.byKey(const ValueKey('chatInboxBack')), findsNothing);
    });
  });
}
