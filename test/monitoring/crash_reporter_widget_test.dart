import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:treepnet/monitoring/crash_reporter.dart';

/// A row too wide for its 50 pixels.
class _TooWide extends StatelessWidget {
  const _TooWide();

  @override
  Widget build(BuildContext context) => const SizedBox(
    width: 50,
    child: Row(children: [SizedBox(width: 80, height: 10)]),
  );
}

/// A widget whose build fails.
class _Broken extends StatelessWidget {
  const _Broken();

  @override
  Widget build(BuildContext context) => throw StateError('broken');
}

/// Where this file says [code] (its first line with it), as a report's
/// widget place would: `test/monitoring/…_test.dart:<line>:`.
String _placeOf(String code) {
  const file = 'test/monitoring/crash_reporter_widget_test.dart';
  final lines = _source.split('\n');
  final line = lines.indexWhere((l) => l.contains(code)) + 1;
  return '$file:$line:';
}

final _source = File(
  'test/monitoring/crash_reporter_widget_test.dart',
).readAsStringSync();

/// A Flutter error's report names its widget and where the app's code makes
/// it — an overflow's message alone says neither.
void main() {
  /// The Flutter errors [child] makes, as FlutterError.onError hears them.
  Future<List<FlutterErrorDetails>> errorsOf(
    WidgetTester tester,
    Widget child,
  ) async {
    final errors = <FlutterErrorDetails>[];
    final old = FlutterError.onError;
    FlutterError.onError = errors.add;
    try {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(child: child),
        ),
      );
    } finally {
      FlutterError.onError = old;
    }
    return errors;
  }

  testWidgets('an overflow: the row, at its line in its file', (tester) async {
    final errors = await errorsOf(tester, const _TooWide());
    expect(
      errors.single.exceptionAsString(),
      startsWith('A RenderFlex overflowed by 30 pixels on the right.'),
    );
    final widget = errorWidgetOf(errors.single);
    expect(widget, startsWith('Row ${_placeOf('child: Row(children')}'));
    expect(widget, isNot(contains('file://')));
  });

  testWidgets('a build that fails: its widget', (tester) async {
    final errors = await errorsOf(tester, const _Broken());
    expect(errors.single.exception, isA<StateError>());
    expect(
      errorWidgetOf(errors.single),
      startsWith('_Broken ${_placeOf('errorsOf(tester, const _Broken())')}'),
    );
  });

  test("a file's whole url (as on a phone): from the project's folder on", () {
    String? widgetOf(String described) => errorWidgetOf(
      FlutterErrorDetails(
        exception: Exception(),
        informationCollector: () => [
          DiagnosticsBlock(
            name: 'The relevant error-causing widget was',
            children: [ErrorDescription(described)],
          ),
        ],
      ),
    );
    const root = 'file:///Users/me/Treepnet';
    const card = 'lib/feed/new_feed/post_pin_card.dart:642:14';
    expect(widgetOf('Row Row:$root/$card'), 'Row $card');
    // Already from the project's folder on: as it is.
    expect(widgetOf('Row Row:$card'), 'Row $card');
    const header =
        'packages/instagram_blocks_ui/lib/src/post_large/post_header.dart:75:15';
    expect(
      widgetOf("Text-[<'name'>] Text:$root/$header"),
      "Text-[<'name'>] $header",
    );
    // Not as expected: as it was said.
    expect(widgetOf('Row somewhere'), 'Row somewhere');
  });

  test('an error with no widget of the app behind it: none', () {
    expect(errorWidgetOf(FlutterErrorDetails(exception: Exception())), isNull);
    expect(
      errorWidgetOf(
        FlutterErrorDetails(
          exception: Exception(),
          informationCollector: () => [ErrorDescription('no widget here')],
        ),
      ),
      isNull,
    );
  });

  test('the report: the widget on a line under the message; the same '
      'message from another widget is not a repeat', () {
    const overflow = 'A RenderFlex overflowed by 2.3 pixels.';
    const other = 'A RenderFlex overflowed by 9.1 pixels.';
    final printed = <String>[];
    final print = debugPrint;
    debugPrint = (message, {wrapWidth}) => printed.add(message ?? '');
    try {
      final error = FlutterError(overflow);
      void report(String widget) => CrashReporter.instance.report(
        error,
        null,
        kind: 'flutter',
        widget: widget,
      );
      report('Row lib/a.dart:1:2');
      report('Row lib/a.dart:1:2');
      report('Row lib/b.dart:3:4');
      CrashReporter.instance.report(FlutterError(other), null, kind: 'flutter');
    } finally {
      debugPrint = print;
    }
    expect(printed, [
      'CrashReporter[flutter]: $overflow\nWidget: Row lib/a.dart:1:2',
      'CrashReporter[flutter]: $overflow\nWidget: Row lib/b.dart:3:4',
      'CrashReporter[flutter]: $other',
    ]);
  });
}
