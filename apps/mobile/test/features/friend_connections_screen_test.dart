// Screen 04 state-transition tests (issues #26, #38, FEAT-002/
// FEAT-011): empty state carries the invite in-card; unknown-email
// invite creates nothing; consent response moves a friendship to
// awaiting; group save sends members; block confirmations and
// sheet errors keep prior state until the server confirms. The
// offline/error states are distinct (screen 04 states table): an
// offline initial load shows only the offline notice, an online
// load failure only the error card, and going offline after
// load keeps the cached list readable with actions paused.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

/// Tall phone surface so below-the-fold actions are tappable;
/// [size] is the surface actually pumped (a test naming a width
/// must pass that width here, never a preset the helper overwrites).
Future<void> _pump(
  WidgetTester tester,
  FakeEnvoyApi api, {
  Size size = const Size(390, 1600),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(api));
  await tester.pumpAndSettle();
}

/// Load the embedded brand fonts so the true-320px layout asserts
/// measure real glyph widths: the Ahem test font overstates text
/// width and manufactures a false overflow (gate #27 finding).
Future<void> _loadRealFonts() async {
  for (final entry in const {
    'assets/fonts/ClashDisplay-SemiBold.ttf': 'Clash Display',
    'assets/fonts/ClashDisplay-Bold.ttf': 'Clash Display',
    'assets/fonts/Satoshi-Regular.ttf': 'Satoshi',
    'assets/fonts/Satoshi-Medium.ttf': 'Satoshi',
    'assets/fonts/Satoshi-Bold.ttf': 'Satoshi',
  }.entries) {
    final loader = FontLoader(entry.value)..addFont(rootBundle.load(entry.key));
    await loader.load();
  }
}

const _inviteKey = ValueKey('invite-email');

ListFriendshipsResponseItem _pendingMine() => FakeEnvoyApi.friendship(
  id: 'fs-jordan',
  otherId: 'acct-jordan',
  counterpartDisplayName: 'Jordan Kim',
  myWire: 'pending',
  otherWire: 'consented',
);

ListFriendshipsResponseItem _active() => FakeEnvoyApi.friendship(
  id: 'fs-maya',
  otherId: 'acct-maya',
  counterpartDisplayName: 'Maya Lin',
  myWire: 'consented',
  otherWire: 'consented',
  status: 'active',
);

void main() {
  setUpAll(_loadRealFonts);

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

  testWidgets('populated rows render counterpart display names (#34)', (
    tester,
  ) async {
    final api = FakeEnvoyApi(friendships: [_pendingMine(), _active()]);
    await _pump(tester, api);

    // Real counterpart names, never an id-tail label.
    expect(find.text('Jordan Kim'), findsOneWidget);
    expect(find.text('Maya Lin'), findsWidgets);
    expect(find.textContaining("Jordan Kim's personal agent"), findsOneWidget);
    expect(find.textContaining("Maya Lin's personal agent"), findsWidgets);
    expect(find.textContaining('Friend maya'), findsNothing);
    expect(find.textContaining('Friend rdan'), findsNothing);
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
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Maya Lin'));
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
        '${'Maya Lin'}',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.blockFriend), findsOneWidget);

    await tester.tap(find.text(AppStrings.blockFriend));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.blockConfirmBody('Maya Lin')), findsOneWidget);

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
        '${'Maya Lin'}',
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

  // #38 (gate #27): offline initial load must not stack the
  // generic load-error card under the offline banner — exactly
  // one recovery affordance, and no empty-state claim while the
  // list is unknown.
  testWidgets('offline initial load shows only the offline notice', (
    tester,
  ) async {
    final api = FakeEnvoyApi(friendships: [_active()])
      ..listFriendshipsPersistentError = const EnvoyOfflineException();
    await _pump(tester, api);

    expect(find.text(AppStrings.friendsOfflineBanner), findsOneWidget);
    expect(find.text(AppStrings.friendsLoadError), findsNothing);
    expect(find.text(AppStrings.retryAction), findsOneWidget);
    expect(find.text(AppStrings.friendsEmptyHeading), findsNothing);
    expect(find.text('Maya Lin'), findsNothing);
    expect(tester.takeException(), isNull);

    api.listFriendshipsPersistentError = null;
    await tester.tap(find.text(AppStrings.retryAction));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.friendsOfflineBanner), findsNothing);
    expect(find.text(AppStrings.friendsLoadError), findsNothing);
    expect(find.text('Maya Lin'), findsWidgets);
  });

  // #38 regression: an online load failure keeps the single
  // error-plus-retry state and no offline banner.
  testWidgets('online load failure shows only the load error', (tester) async {
    final api = FakeEnvoyApi(friendships: [_active()])
      ..listFriendshipsPersistentError = const EnvoyApiException(
        statusCode: 500,
        code: 'internal',
        message: 'boom',
      );
    await _pump(tester, api);

    expect(find.text(AppStrings.friendsLoadError), findsOneWidget);
    expect(find.text(AppStrings.friendsOfflineBanner), findsNothing);
    expect(find.text(AppStrings.retryAction), findsOneWidget);
    expect(find.text(AppStrings.friendsEmptyHeading), findsNothing);
    expect(tester.takeException(), isNull);

    api.listFriendshipsPersistentError = null;
    await tester.tap(find.text(AppStrings.retryAction));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.friendsLoadError), findsNothing);
    expect(find.text('Maya Lin'), findsWidgets);
  });

  // #38: going offline after a successful load (here an invite
  // that fails with EnvoyOfflineException, the screen's offline
  // entry after load) keeps the cached friendships readable
  // (screen 04 offline state) with invite/consent actions
  // disabled, and no generic load-error card stacked with the
  // banner. The invite card's own scoped error is separate.
  testWidgets('offline after load keeps cached friends readable', (
    tester,
  ) async {
    final api = FakeEnvoyApi(friendships: [_pendingMine(), _active()])
      ..inviteFailures.add(const EnvoyOfflineException());
    await _pump(tester, api);

    expect(find.text(AppStrings.friendsOfflineBanner), findsNothing);
    expect(find.text('Jordan Kim'), findsOneWidget);

    await tester.enterText(find.byKey(_inviteKey), 'alex@example.com');
    await tester.tap(find.text(AppStrings.inviteAction));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.friendsOfflineBanner), findsOneWidget);
    expect(find.text(AppStrings.friendsLoadError), findsNothing);
    // Cached rows stay readable.
    expect(find.text('Jordan Kim'), findsOneWidget);
    expect(find.text('Maya Lin'), findsWidgets);
    // Invite and consent actions are paused while offline.
    final invite = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, AppStrings.inviteAction),
    );
    expect(invite.onPressed, isNull);
    final respond = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, AppStrings.respondAction),
    );
    expect(respond.onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

  // #40 (PR #39 flag): a successful banner retry after a
  // mutation-offline failure clears the offline override, so
  // recovered connectivity re-enables invite/consent actions
  // without an app restart (screen 04: no stale-offline state).
  testWidgets('reconnect after offline-after-load re-enables actions', (
    tester,
  ) async {
    final api = FakeEnvoyApi(friendships: [_pendingMine(), _active()])
      ..inviteFailures.add(const EnvoyOfflineException());
    await _pump(tester, api);

    await tester.enterText(find.byKey(_inviteKey), 'alex@example.com');
    await tester.tap(find.text(AppStrings.inviteAction));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.friendsOfflineBanner), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, AppStrings.inviteAction),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, AppStrings.respondAction),
          )
          .onPressed,
      isNull,
    );

    // Connectivity recovered: the sole banner Retry reloads.
    final bannerRetry = find.descendant(
      of: find.widgetWithText(InlineFeedback, AppStrings.friendsOfflineBanner),
      matching: find.text(AppStrings.retryAction),
    );
    expect(bannerRetry, findsOneWidget);
    await tester.tap(bannerRetry);
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.friendsOfflineBanner), findsNothing);
    expect(find.text(AppStrings.friendsLoadError), findsNothing);
    expect(find.text('Jordan Kim'), findsOneWidget);
    expect(find.text('Maya Lin'), findsWidgets);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, AppStrings.inviteAction),
          )
          .onPressed,
      isNotNull,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, AppStrings.respondAction),
          )
          .onPressed,
      isNotNull,
    );
    expect(tester.takeException(), isNull);
  });

  // #40 (PR #39 flag): a reload that fails offline after a
  // successful load preserves the prior rows with the pause
  // notice showing — no rethrow into error UI, no generic
  // load-error card — and a later successful reload clears the
  // offline state. This exercises the post-load reload path
  // itself, not only the mutation-offline override.
  testWidgets('reload while offline keeps rows visible with pause notice', (
    tester,
  ) async {
    final api = FakeEnvoyApi(friendships: [_pendingMine(), _active()])
      ..inviteFailures.add(const EnvoyOfflineException());
    await _pump(tester, api);

    await tester.enterText(find.byKey(_inviteKey), 'alex@example.com');
    await tester.tap(find.text(AppStrings.inviteAction));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.friendsOfflineBanner), findsOneWidget);

    // The reload itself now fails offline (both lists).
    api
      ..listFriendshipsPersistentError = const EnvoyOfflineException()
      ..listFriendGroupsPersistentError = const EnvoyOfflineException();
    final bannerRetry = find.descendant(
      of: find.widgetWithText(InlineFeedback, AppStrings.friendsOfflineBanner),
      matching: find.text(AppStrings.retryAction),
    );
    await tester.tap(bannerRetry);
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.friendsOfflineBanner), findsOneWidget);
    expect(find.text(AppStrings.friendsLoadError), findsNothing);
    // Prior rows stay readable; actions stay paused.
    expect(find.text('Jordan Kim'), findsOneWidget);
    expect(find.text('Maya Lin'), findsWidgets);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, AppStrings.inviteAction),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, AppStrings.respondAction),
          )
          .onPressed,
      isNull,
    );
    expect(tester.takeException(), isNull);

    // Recovery: a successful reload clears the pause.
    api
      ..listFriendshipsPersistentError = null
      ..listFriendGroupsPersistentError = null;
    await tester.tap(bannerRetry);
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.friendsOfflineBanner), findsNothing);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, AppStrings.inviteAction),
          )
          .onPressed,
      isNotNull,
    );
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, AppStrings.respondAction),
          )
          .onPressed,
      isNotNull,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('fits 320px populated without overflow', (tester) async {
    final api = FakeEnvoyApi(friendships: [_pendingMine(), _active()]);
    // True 320px width: the pumped surface is 320 wide, not the
    // helper's 390 default (#38 correcting the mislabeled test).
    await _pump(tester, api, size: const Size(320, 1600));

    expect(find.text(AppStrings.needsConsentHeading), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
