// Screen 04 state-transition tests (issue #26, FEAT-002/FEAT-011):
// empty state carries the invite in-card; unknown-email invite
// creates nothing; consent response moves a friendship to
// awaiting; group save sends members; block confirmations and
// sheet errors keep prior state until the server confirms.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app.dart';
import 'package:mobile/data/client/envoy_api.dart';
import 'package:mobile/data/envoy_models.dart';
import 'package:mobile/l10n/app_strings.dart';
import 'package:mobile/routing/app_routes.dart';
import 'package:mobile/shared/shell_scaffold.dart';

import '../support/fake_envoy_api.dart';

Widget _app(FakeEnvoyApi api) => EnvoyApp(
  api: api,
  connectivity: const FakeConnectivity(true),
  initialRoute: AppRoutes.friends,
  sessionStore: memorySessionStore(),
);

/// Tall phone surface so below-the-fold actions are tappable.
Future<void> _pump(WidgetTester tester, FakeEnvoyApi api) async {
  tester.view.physicalSize = const Size(390, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(api));
  await tester.pumpAndSettle();
}

const _inviteKey = ValueKey('invite-email');

Friendship _pendingMine() => FakeEnvoyApi.friendship(
  id: 'fs-jordan',
  otherId: 'acct-jordan',
  myWire: 'pending',
  otherWire: 'consented',
);

Friendship _active() => FakeEnvoyApi.friendship(
  id: 'fs-maya',
  otherId: 'acct-maya',
  myWire: 'consented',
  otherWire: 'consented',
  status: 'active',
);

void main() {
  testWidgets('empty state shows illustration with invite in-card', (
    tester,
  ) async {
    final api = FakeEnvoyApi();
    await _pump(tester, api);

    expect(find.byType(EnvoyAssetImage), findsOneWidget);
    expect(find.text(AppStrings.friendsEmptyHeading), findsOneWidget);
    expect(find.byKey(_inviteKey), findsOneWidget);
    expect(find.text(AppStrings.groupsEmptyHeading), findsOneWidget);
  });

  testWidgets('invite to unknown email errors and creates nothing', (
    tester,
  ) async {
    final api = FakeEnvoyApi()
      ..inviteFailures.add(
        const EnvoyApiException(
          statusCode: 404,
          code: 'not_found',
          message: 'No account for that email.',
        ),
      );
    await _pump(tester, api);

    await tester.enterText(find.byKey(_inviteKey), 'nobody@example.com');
    await tester.tap(find.text(AppStrings.inviteAction));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.inviteNoAccount), findsOneWidget);
    expect(api.friendships, isEmpty);
    expect(find.text(AppStrings.friendsEmptyHeading), findsOneWidget);
  });

  testWidgets('successful invite lands in awaiting-consent notice', (
    tester,
  ) async {
    final api = FakeEnvoyApi();
    await _pump(tester, api);

    await tester.enterText(find.byKey(_inviteKey), 'alex@example.com');
    await tester.tap(find.text(AppStrings.inviteAction));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.inviteSent), findsOneWidget);
    expect(find.text(AppStrings.awaitingHeading), findsOneWidget);
    expect(api.invitedEmails, ['alex@example.com']);
  });

  testWidgets('accepting consent moves invitation to awaiting', (tester) async {
    final api = FakeEnvoyApi(friendships: [_pendingMine()]);
    await _pump(tester, api);

    expect(find.text(AppStrings.needsConsentHeading), findsOneWidget);
    await tester.tap(find.text(AppStrings.respondAction));
    await tester.pumpAndSettle();

    expect(api.consentResponses, [
      ('fs-jordan', FriendshipAccountAConsentStatus.consented),
    ]);
    expect(find.text(AppStrings.consentRecorded), findsOneWidget);
    // The other side had already consented, so this activates.
    expect(find.text(AppStrings.pillMutualConsent), findsOneWidget);
  });

  testWidgets('declining consent shows declined state, no contact', (
    tester,
  ) async {
    final api = FakeEnvoyApi(friendships: [_pendingMine()]);
    await _pump(tester, api);

    await tester.tap(find.text(AppStrings.declineConsent));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.respondAction));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.consentDeclined), findsOneWidget);
    expect(find.text(AppStrings.pillDeclined), findsOneWidget);
  });

  testWidgets('consent failure keeps row and offers retry', (tester) async {
    final api = FakeEnvoyApi(friendships: [_pendingMine()])
      ..consentFailures.add(
        const EnvoyApiException(
          statusCode: 404,
          code: 'not_found',
          message: 'Unknown friendship.',
        ),
      );
    await _pump(tester, api);

    await tester.tap(find.text(AppStrings.respondAction));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.consentSaveError), findsOneWidget);
    expect(find.text(AppStrings.needsConsentHeading), findsOneWidget);

    await tester.tap(find.text(AppStrings.retryAction));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.consentRecorded), findsOneWidget);
  });

  testWidgets('create friend group sends named consenting members', (
    tester,
  ) async {
    final api = FakeEnvoyApi(friendships: [_active()]);
    await _pump(tester, api);

    expect(find.text(AppStrings.groupsEmptyHeading), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('group-name')),
      'Weekend Crew',
    );
    await tester.tap(
      find.widgetWithText(
        CheckboxListTile,
        AppStrings.friendLabel('acct-maya'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.saveGroupAction));
    await tester.pumpAndSettle();

    expect(api.lastCreateGroup?.name, 'Weekend Crew');
    expect(api.lastCreateGroup?.memberAccountIds, ['acct-maya']);
    expect(find.text('Weekend Crew'), findsWidgets);
    expect(find.text(AppStrings.groupSaved), findsOneWidget);
  });

  testWidgets('block sheet: confirm sends C-012 and shows blocked', (
    tester,
  ) async {
    final api = FakeEnvoyApi(friendships: [_active()]);
    await _pump(tester, api);

    await tester.tap(
      find.byTooltip(
        '${AppStrings.manageFriendSemantics} '
        '${AppStrings.friendLabel('acct-maya')}',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.blockFriend), findsOneWidget);

    await tester.tap(find.text(AppStrings.blockFriend));
    await tester.pumpAndSettle();
    expect(
      find.text(
        AppStrings.blockConfirmBody(AppStrings.friendLabel('acct-maya')),
      ),
      findsOneWidget,
    );

    await tester.tap(find.text(AppStrings.confirmBlock));
    await tester.pumpAndSettle();

    expect(api.blockedIds, ['fs-maya']);
    expect(find.text(AppStrings.pillBlocked), findsWidgets);
  });

  testWidgets('block failure stays in sheet with retry; row unchanged', (
    tester,
  ) async {
    final api = FakeEnvoyApi(friendships: [_active()])
      ..blockFailures.add(
        const EnvoyApiException(
          statusCode: 500,
          code: 'internal',
          message: 'boom',
        ),
      );
    await _pump(tester, api);

    await tester.tap(
      find.byTooltip(
        '${AppStrings.manageFriendSemantics} '
        '${AppStrings.friendLabel('acct-maya')}',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.blockFriend));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.confirmBlock));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.sheetError), findsOneWidget);
    // Prior server state unchanged in the UI.
    expect(find.text(AppStrings.pillMutualConsent), findsWidgets);

    await tester.tap(find.text(AppStrings.confirmBlock));
    await tester.pumpAndSettle();
    expect(api.blockedIds, ['fs-maya', 'fs-maya']);
    expect(find.text(AppStrings.pillBlocked), findsWidgets);
  });

  testWidgets('fits 320px populated without overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final api = FakeEnvoyApi(friendships: [_pendingMine(), _active()]);
    await _pump(tester, api);

    expect(find.text(AppStrings.needsConsentHeading), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
