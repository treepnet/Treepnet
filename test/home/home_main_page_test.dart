import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treepnet/home/view/home_page.dart';

/// Stands for the app's tabs: counts its disposals and keeps a ticker going.
class _Tabs extends StatefulWidget {
  const _Tabs({required this.onDispose});

  final VoidCallback onDispose;

  @override
  State<_Tabs> createState() => _TabsState();
}

class _TabsState extends State<_Tabs> with SingleTickerProviderStateMixin {
  late final Ticker spin = createTicker((_) {})..start();

  @override
  void dispose() {
    widget.onDispose();
    spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

/// The home pager as HomeView builds it: the camera, then the app.
class _Pager extends StatefulWidget {
  const _Pager({required this.controller, required this.onDispose});

  final PageController controller;
  final VoidCallback onDispose;

  @override
  State<_Pager> createState() => _PagerState();
}

class _PagerState extends State<_Pager> {
  int page = 1;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(() {
      final now = (widget.controller.page ?? 1).round();
      if (now != page) setState(() => page = now);
    });
  }

  @override
  Widget build(BuildContext context) => PageView.builder(
    itemCount: 2,
    controller: widget.controller,
    physics: const NeverScrollableScrollPhysics(),
    itemBuilder: (context, index) => index == 0
        ? const Scaffold(body: SizedBox())
        : HomeMainPage(
            shown: page == 1,
            child: _Tabs(onDispose: widget.onDispose),
          ),
  );
}

void main() {
  testWidgets('the app is kept behind the New post camera, its animations '
      'stopped until it is back', (tester) async {
    var disposed = 0;
    final controller = PageController(initialPage: 1);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: _Pager(controller: controller, onDispose: () => disposed++),
      ),
    );
    final tabs = tester.state<_TabsState>(find.byType(_Tabs));
    expect(tabs.spin.isTicking, isTrue);

    controller.jumpToPage(0);
    await tester.pump();
    await tester.pump();
    // Still the same tabs (the feed the controller holds is alive), at rest.
    expect(disposed, 0);
    expect(
      tester.state<_TabsState>(find.byType(_Tabs, skipOffstage: false)),
      same(tabs),
    );
    expect(tabs.spin.isTicking, isFalse);

    controller.jumpToPage(1);
    await tester.pump();
    await tester.pump();
    expect(disposed, 0);
    expect(tester.state<_TabsState>(find.byType(_Tabs)), same(tabs));
    expect(tabs.spin.isTicking, isTrue);
  });
}
