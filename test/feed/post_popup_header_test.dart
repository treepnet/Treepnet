import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:treepnet/feed/post/widgets/post_popup_dialog.dart';
import 'package:user_repository/user_repository.dart';

import 'helpers/globe_harness.dart';

/// The long-press card's author row (a grid's post held: the profile's, a
/// place's, Trends'), on the card's own background.
void main() {
  testWidgets('its own Material: no hidden-ripple error, the tap still its', (
    tester,
  ) async {
    final users = MockUserRepository();
    when(
      () => users.travelTierOf(userId: any(named: 'userId')),
    ).thenAnswer((_) => Stream.value(0));
    var taps = 0;
    await tester.pumpWidget(
      RepositoryProvider<UserRepository>.value(
        value: users,
        child: MaterialApp(
          home: Scaffold(
            // As the card has it: a background between it and the page's
            // Material.
            body: DecoratedBox(
              decoration: const BoxDecoration(color: Color(0xFF101010)),
              child: PopupDialogHeader(block: globePost, onTap: () => taps++),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.byType(ListTile));
    await tester.pump(const Duration(milliseconds: 500));
    expect(taps, 1);
  });
}
