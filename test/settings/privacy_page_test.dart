import 'package:bloc_test/bloc_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:treepnet/app/app.dart';
import 'package:treepnet/l10n/l10n.dart';
import 'package:treepnet/settings/view/privacy_page.dart';
import 'package:user_repository/user_repository.dart';

import '../feed/helpers/globe_harness.dart';

/// Settings → Privacy: the "Private account" switch sits on a rounded glass
/// card. Without a Material of its own between the two, Flutter's debug check
/// reported the switch's background and ink as hidden by the card (a crash
/// report from a dev build).
void main() {
  testWidgets('the private-account switch: no hidden-ink report, and it '
      'turns the account private', (tester) async {
    final users = MockUserRepository();
    final app = MockAppBloc();
    whenListen(
      app,
      const Stream<AppState>.empty(),
      initialState: const AppState.authenticated(User(id: 'me')),
    );
    when(
      () => users.profile(id: 'me'),
    ).thenAnswer((_) => Stream.value(const User(id: 'me')));
    when(
      () => users.updatePrivacy(
        userId: any(named: 'userId'),
        isPrivate: any(named: 'isPrivate'),
      ),
    ).thenAnswer((_) async {});

    await tester.pumpWidget(
      RepositoryProvider<UserRepository>.value(
        value: users,
        child: BlocProvider<AppBloc>.value(
          value: app,
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: PrivacyPage(),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(SwitchListTile), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byType(Switch));
    await tester.pump();
    verify(() => users.updatePrivacy(userId: 'me', isPrivate: true)).called(1);
    expect(tester.takeException(), isNull);
  });
}
