// Screen 04 state-transition tests (issues #26, #38, #61, FEAT-002/
// FEAT-004/FEAT-011): empty state carries the illustration and the
// invite action opens the Stitch invite sheet; unknown-email invite
// creates nothing; consent response moves a friendship to active;
// group save sends members; block confirmations and sheet errors
// keep prior state until the server confirms; the friend-thread
// cards open join confirmation and record only the acting owner's
// C-028 decision. The offline/error states are distinct (screen 04
// states table): an offline initial load shows only the offline
// notice, an online load failure only the error card, and going
// offline after load keeps the cached list readable with actions
// paused.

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
const _inviteActionKey = ValueKey('invite-friend');
const _inviteSubmitKey = ValueKey('invite-submit');

Future<void> _openInviteSheet(WidgetTester tester) async {
  await tester.tap(find.byKey(_inviteActionKey));
  await tester.pumpAndSettle();
}

Future<void> _submitInvite(WidgetTester tester, String email) async {
  await tester.enterText(find.byKey(_inviteKey), email);
  await tester.tap(find.byKey(_inviteSubmitKey));
  await tester.pumpAndSettle();
}

Future<void> _closeInviteSheet(WidgetTester tester) async {
  await tester.tap(find.byTooltip(AppStrings.closeAction));
  await tester.pumpAndSettle();
}

bool _inviteEnabled(WidgetTester tester) =>
    tester.widget<EnvoyButton>(find.byKey(_inviteActionKey)).onPressed != null;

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

FriendThread _thread({
  String id = 'thread-1',
  String purpose = 'Saturday Marin Headlands hike',
  FriendThreadStatus status = FriendThreadStatus.pending,
  FriendThreadNegotiationStatus negotiation =
      FriendThreadNegotiationStatus.proposed,
}) => FriendThread(
  id: id,
  purpose: purpose,
  status: status,
  negotiationStatus: negotiation,
  createdAt: DateTime.utc(2026, 12, 20),
  updatedAt: DateTime.utc(2026, 12, 20),
);

void main() {
  setUpAll(_loadRealFonts);

  testWidgets('empty state shows illustration and one invite action', (
    tester,
  ) async {
    final api = FakeEnvoyApi();
    await _pump(tester, api);

    expect(find.byType(EnvoyAssetImage), findsOneWidget);
    expect(find.text(AppStrings.friendsEmptyHeading), findsOneWidget);
    expect(find.byKey(_inviteActionKey), findsOneWidget);
    expect(find.text(AppStrings.inviteAction), findsOneWidget);
    expect(find.text(AppStrings.friendThreadsEmptyHeading), findsOneWidget);
    expect(find.text(AppStrings.groupsEmptyHeading), findsOneWidget);
    expect(find.text(AppStrings.noEligibleMembers), findsOneWidget);
    // No consenting mutual friends: the create-group form and entry stay out.
    expect(find.byKey(const ValueKey('create-group')), findsNothing);
    expect(find.byKey(const ValueKey('group-name')), findsNothing);
    expect(find.byType(CheckboxListTile), findsNothing);

    await _openInviteSheet(tester);
    expect(find.byKey(_inviteKey), findsOneWidget);
    expect(find.text(AppStrings.inviteHeading), findsOneWidget);
    await _closeInviteSheet(tester);
    expect(find.byKey(_inviteKey), findsNothing);
  });

  testWidgets('no consenting mutual friends hides the group form', (
    tester,
  ) async {
    final api = FakeEnvoyApi(friendships: [_pendingMine()]);
    await _pump(tester, api);

    expect(find.text(AppStrings.noEligibleMembers), findsOneWidget);
    expect(find.byKey(const ValueKey('create-group')), findsNothing);
    expect(find.byKey(const ValueKey('group-name')), findsNothing);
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

    await _openInviteSheet(tester);
    await _submitInvite(tester, 'nobody@example.com');

    expect(find.text(AppStrings.inviteNoAccount), findsOneWidget);
    expect(api.friendships, isEmpty);
    expect(find.text(AppStrings.friendsEmptyHeading), findsOneWidget);
    await _closeInviteSheet(tester);
    expect(find.byKey(_inviteKey), findsNothing);
  });

  testWidgets('successful invite lands in awaiting-consent notice', (
    tester,
  ) async {
    final api = FakeEnvoyApi();
    await _pump(tester, api);

    await _openInviteSheet(tester);
    await _submitInvite(tester, 'alex@example.com');

    expect(find.byKey(_inviteKey), findsNothing);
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
    // The other side had already consented, so this activates and
    // the connected row's caption owns the consent state.
    expect(
      find.text(AppStrings.mutualConsentCaption('Jordan Kim')),
      findsOneWidget,
    );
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
    expect(find.byKey(const ValueKey('group-name')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('create-group')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('group-name')), findsOneWidget);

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
    expect(find.byKey(const ValueKey('group-name')), findsNothing);
  });

  testWidgets('existing group opens edit form and saves changes', (
    tester,
  ) async {
    final api = FakeEnvoyApi(
      friendships: [_active()],
      groups: [
        ListFriendGroupsResponseItem(
          id: 'group-1',
          ownerAccountId: 'me-1',
          name: 'Close Friends',
          createdAt: DateTime.utc(2026, 12, 20),
          updatedAt: DateTime.utc(2026, 12, 20),
          memberAccountIds: const ['acct-maya'],
        ),
      ],
    );
    await _pump(tester, api);

    expect(find.byKey(const ValueKey('group-name')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('group-group-1')));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.editGroupHeading), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('group-name')),
      'Weekend Crew',
    );
    await tester.tap(find.text(AppStrings.saveGroupAction));
    await tester.pumpAndSettle();

    expect(api.lastUpdateGroup?.$1, 'group-1');
    expect(api.lastUpdateGroup?.$2.name, 'Weekend Crew');
    expect(find.byKey(const ValueKey('group-name')), findsNothing);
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

  testWidgets('withdraw sheet confirm sends C-011 withdrawn', (tester) async {
    final api = FakeEnvoyApi(friendships: [_active()]);
    await _pump(tester, api);

    await tester.tap(
      find.byTooltip('${AppStrings.manageFriendSemantics} Maya Lin'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.withdrawAgentConsent));
    await tester.pumpAndSettle();
    expect(
      find.text(AppStrings.withdrawConfirmBody('Maya Lin')),
      findsOneWidget,
    );
    await tester.tap(find.text(AppStrings.confirmWithdraw));
    await tester.pumpAndSettle();

    expect(api.consentResponses, [
      ('fs-maya', FriendshipAccountAConsentStatus.withdrawn),
    ]);
    expect(find.text(AppStrings.consentWithdrawn), findsOneWidget);
    expect(find.text(AppStrings.pillWithdrawn), findsOneWidget);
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
    expect(find.textContaining(AppStrings.pillMutualConsent), findsWidgets);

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

    await _openInviteSheet(tester);
    await _submitInvite(tester, 'alex@example.com');
    expect(find.text(AppStrings.inviteGenericError), findsOneWidget);
    await _closeInviteSheet(tester);

    expect(find.text(AppStrings.friendsOfflineBanner), findsOneWidget);
    expect(find.text(AppStrings.friendsLoadError), findsNothing);
    // Cached rows stay readable.
    expect(find.text('Jordan Kim'), findsOneWidget);
    expect(find.text('Maya Lin'), findsWidgets);
    // Invite and consent actions are paused while offline.
    expect(_inviteEnabled(tester), isFalse);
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

    await _openInviteSheet(tester);
    await _submitInvite(tester, 'alex@example.com');
    await _closeInviteSheet(tester);

    expect(find.text(AppStrings.friendsOfflineBanner), findsOneWidget);
    expect(_inviteEnabled(tester), isFalse);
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
      of: find.widgetWithText(
        EnvoyFeedbackStrip,
        AppStrings.friendsOfflineBanner,
      ),
      matching: find.text(AppStrings.retryAction),
    );
    expect(bannerRetry, findsOneWidget);
    await tester.tap(bannerRetry);
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.friendsOfflineBanner), findsNothing);
    expect(find.text(AppStrings.friendsLoadError), findsNothing);
    expect(find.text('Jordan Kim'), findsOneWidget);
    expect(find.text('Maya Lin'), findsWidgets);
    expect(_inviteEnabled(tester), isTrue);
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

    await _openInviteSheet(tester);
    await _submitInvite(tester, 'alex@example.com');
    await _closeInviteSheet(tester);
    expect(find.text(AppStrings.friendsOfflineBanner), findsOneWidget);

    // The reload itself now fails offline (both lists).
    api
      ..listFriendshipsPersistentError = const EnvoyOfflineException()
      ..listFriendGroupsPersistentError = const EnvoyOfflineException();
    final bannerRetry = find.descendant(
      of: find.widgetWithText(
        EnvoyFeedbackStrip,
        AppStrings.friendsOfflineBanner,
      ),
      matching: find.text(AppStrings.retryAction),
    );
    await tester.tap(bannerRetry);
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.friendsOfflineBanner), findsOneWidget);
    expect(find.text(AppStrings.friendsLoadError), findsNothing);
    // Prior rows stay readable; actions stay paused.
    expect(find.text('Jordan Kim'), findsOneWidget);
    expect(find.text('Maya Lin'), findsWidgets);
    expect(_inviteEnabled(tester), isFalse);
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
    expect(_inviteEnabled(tester), isTrue);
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

  // ---- Friend threads (C-024/C-028, FEAT-004, issue #61) ------------

  testWidgets('friend thread card confirms joining via C-028', (tester) async {
    final api = FakeEnvoyApi(friendships: [_active()])
      ..friendThreads = [_thread()];
    await _pump(tester, api, size: const Size(390, 2400));

    expect(find.text(AppStrings.friendThreadsHeading), findsOneWidget);
    expect(find.text('Saturday Marin Headlands hike'), findsOneWidget);
    expect(find.text(AppStrings.threadInvitedPill), findsOneWidget);
    expect(find.text(AppStrings.threadProposedLabel), findsOneWidget);

    await tester.tap(find.text(AppStrings.reviewJoiningAction));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.threadJoinHeading), findsOneWidget);
    expect(find.text(AppStrings.threadJoinPurposeLabel), findsOneWidget);
    expect(find.text(AppStrings.threadJoinSelfAgent), findsOneWidget);

    await tester.tap(find.text(AppStrings.confirmThreadJoinAction));
    await tester.pumpAndSettle();

    expect(api.joiningDecisions, [
      ('thread-1', ThreadParticipantJoiningStatus.confirmed),
    ]);
    expect(find.text(AppStrings.threadJoinHeading), findsNothing);
    expect(find.text(AppStrings.threadJoined), findsOneWidget);
    expect(find.text(AppStrings.threadJoinedPill), findsOneWidget);
    expect(find.text(AppStrings.openFriendThreadAction), findsOneWidget);
    expect(find.text(AppStrings.reviewJoiningAction), findsNothing);
  });

  testWidgets('friend thread card declines joining via C-028', (tester) async {
    final api = FakeEnvoyApi(friendships: [_active()])
      ..friendThreads = [_thread()];
    await _pump(tester, api, size: const Size(390, 2400));

    await tester.tap(find.text(AppStrings.reviewJoiningAction));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.declineThreadJoinAction));
    await tester.pumpAndSettle();

    expect(api.joiningDecisions, [
      ('thread-1', ThreadParticipantJoiningStatus.declined),
    ]);
    expect(find.text(AppStrings.threadDeclined), findsOneWidget);
    expect(find.text(AppStrings.threadDeclinedPill), findsOneWidget);
    expect(find.text(AppStrings.reviewJoiningAction), findsNothing);
  });

  testWidgets('join confirmation failure stays unjoined and retries', (
    tester,
  ) async {
    final api = FakeEnvoyApi(friendships: [_active()])
      ..friendThreads = [_thread()]
      ..threadFailures.add(
        const EnvoyApiException(
          statusCode: 500,
          code: 'internal',
          message: 'boom',
        ),
      );
    await _pump(tester, api, size: const Size(390, 2400));

    await tester.tap(find.text(AppStrings.reviewJoiningAction));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.confirmThreadJoinAction));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.threadJoinError), findsOneWidget);
    expect(find.text(AppStrings.openFriendThreadAction), findsNothing);

    await tester.tap(find.text(AppStrings.retryAction));
    await tester.pumpAndSettle();

    expect(api.joiningDecisions, [
      ('thread-1', ThreadParticipantJoiningStatus.confirmed),
      ('thread-1', ThreadParticipantJoiningStatus.confirmed),
    ]);
    expect(find.text(AppStrings.threadJoined), findsOneWidget);
    expect(find.text(AppStrings.openFriendThreadAction), findsOneWidget);
  });

  testWidgets('join confirmation offline disables confirm until reconnect', (
    tester,
  ) async {
    final api = FakeEnvoyApi(friendships: [_active()])
      ..friendThreads = [_thread()]
      ..threadFailures.add(const EnvoyOfflineException());
    await _pump(tester, api, size: const Size(390, 2400));

    await tester.tap(find.text(AppStrings.reviewJoiningAction));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppStrings.confirmThreadJoinAction));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.threadJoinOffline), findsWidgets);
    expect(find.text(AppStrings.threadJoinedPill), findsNothing);
    final confirm = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, AppStrings.confirmThreadJoinAction),
    );
    expect(confirm.onPressed, isNull);

    await tester.tap(find.byTooltip(AppStrings.cancelJoiningAction));
    await tester.pumpAndSettle();
    expect(find.text(AppStrings.reviewJoiningAction), findsOneWidget);
    expect(find.text(AppStrings.openFriendThreadAction), findsNothing);
  });

  testWidgets('joined friend thread card opens the thread route', (
    tester,
  ) async {
    final api = FakeEnvoyApi(friendships: [_active()])
      ..friendThreads = [
        _thread(
          id: 'thread-42',
          purpose: 'Friday dinner at Flour + Water',
          status: FriendThreadStatus.active,
          negotiation: FriendThreadNegotiationStatus.needsApproval,
        ),
      ];
    await _pump(tester, api, size: const Size(390, 2400));

    expect(find.text(AppStrings.threadJoinedPill), findsOneWidget);
    expect(find.text(AppStrings.threadNeedsApprovalLabel), findsOneWidget);
    await tester.tap(find.text(AppStrings.openFriendThreadAction));
    await tester.pumpAndSettle();

    expect(find.text('Friday dinner at Flour + Water'), findsOneWidget);
    expect(find.text(AppStrings.threadTakeOverAction), findsOneWidget);
    expect(find.byKey(const ValueKey('thread-report')), findsOneWidget);
  });

  testWidgets('friend threads load failure offers retry then empty prompt', (
    tester,
  ) async {
    final api = FakeEnvoyApi(friendships: [_active()])
      ..listFriendThreadsPersistentError = const EnvoyApiException(
        statusCode: 500,
        code: 'internal',
        message: 'boom',
      );
    await _pump(tester, api, size: const Size(390, 2200));

    expect(find.text(AppStrings.friendThreadsLoadError), findsOneWidget);
    expect(find.text(AppStrings.friendThreadsEmptyHeading), findsNothing);

    api.listFriendThreadsPersistentError = null;
    await tester.tap(find.text(AppStrings.retryAction));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.friendThreadsLoadError), findsNothing);
    expect(find.text(AppStrings.friendThreadsEmptyHeading), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('join sheet lists live participants from C-026', (tester) async {
    final api = FakeEnvoyApi(friendships: [_active()])
      ..friendThreads = [_thread()]
      ..threadParticipants['thread-1'] = [
        FakeEnvoyApi.threadParticipant(
          threadId: 'thread-1',
          accountId: 'me-1',
          joiningStatus: 'invited',
        ),
        FakeEnvoyApi.threadParticipant(
          threadId: 'thread-1',
          accountId: 'acct-maya',
          personalAgentId: 'agent-maya',
          joiningStatus: 'invited',
        ),
      ];
    await _pump(tester, api, size: const Size(390, 2400));

    await tester.tap(find.text(AppStrings.reviewJoiningAction));
    await tester.pumpAndSettle();

    expect(find.text(AppStrings.threadJoinAgentsCount(2)), findsOneWidget);
    expect(find.text(AppStrings.threadJoinSelfAgent), findsOneWidget);
    expect(find.text(AppStrings.friendAgentName('Maya Lin')), findsOneWidget);
    // Participants are read from C-026 when the sheet opens.
    expect(
      api.calls.where((c) => c == 'listThreadParticipants:thread-1').length,
      greaterThanOrEqualTo(2),
    );
  });

  testWidgets('fits 320px populated without overflow', (tester) async {
    final api = FakeEnvoyApi(friendships: [_pendingMine(), _active()])
      ..friendThreads = [_thread()];
    // True 320px width: the pumped surface is 320 wide, not the
    // helper's 390 default (#38 correcting the mislabeled test).
    await _pump(tester, api, size: const Size(320, 1600));

    expect(find.text(AppStrings.needsConsentHeading), findsOneWidget);
    expect(tester.takeException(), isNull);

    final createGroup = find.byKey(const ValueKey('create-group'));
    await tester.ensureVisible(createGroup);
    await tester.pumpAndSettle();
    await tester.tap(createGroup);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('group-name')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
