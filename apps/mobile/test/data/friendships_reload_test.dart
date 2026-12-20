// #40 reload preservation (FEAT-002, C-008/C-013): after a
// successful load, a reload that fails offline keeps the prior
// AsyncData rows readable instead of rethrowing into the caller
// (PR #39 flag: Riverpod update() rethrew post-load failures).

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/data/client/envoy_api.dart';
import 'package:mobile/data/client/providers.dart';
import 'package:mobile/data/envoy_models.dart';

import '../support/fake_envoy_api.dart';

ProviderContainer _container(FakeEnvoyApi api) {
  final container = ProviderContainer(
    overrides: [
      apiProvider.overrideWithValue(api),
      sessionStoreProvider.overrideWithValue(memorySessionStore()),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('friendships reload offline preserves prior AsyncData', () async {
    final api = FakeEnvoyApi(
      friendships: [
        FakeEnvoyApi.friendship(
          id: 'fs-maya',
          otherId: 'acct-maya',
          counterpartDisplayName: 'Maya Lin',
          myWire: 'consented',
          otherWire: 'consented',
          status: 'active',
        ),
      ],
    );
    final container = _container(api);
    final loaded = await container.read(friendshipsProvider.future);
    expect(loaded.friendships, hasLength(1));

    api.listFriendshipsPersistentError = const EnvoyOfflineException();
    // Completes without throwing; prior rows stay in state.
    await container.read(friendshipsProvider.notifier).reload();

    final state = container.read(friendshipsProvider);
    expect(state, isA<AsyncData<FriendshipsData>>());
    expect(state.value!.friendships.single.id, 'fs-maya');
    expect(
      container.read(friendshipsProvider.notifier).lastReloadError,
      isA<EnvoyOfflineException>(),
    );

    // Recovery lands fresh data and clears the recorded failure.
    api.listFriendshipsPersistentError = null;
    final notifier = container.read(friendshipsProvider.notifier);
    await notifier.reload();
    expect(notifier.lastReloadError, isNull);
    expect(
      container.read(friendshipsProvider).value!.friendships,
      hasLength(1),
    );
  });

  test('friend groups reload offline preserves prior AsyncData', () async {
    final api = FakeEnvoyApi();
    final container = _container(api);
    await container.read(friendGroupsProvider.future);

    api.listFriendGroupsPersistentError = const EnvoyOfflineException();
    await container.read(friendGroupsProvider.notifier).reload();

    final state = container.read(friendGroupsProvider);
    expect(state, isA<AsyncData<List<ListFriendGroupsResponseItem>>>());
    expect(state.value, isEmpty);
    expect(
      container.read(friendGroupsProvider.notifier).lastReloadError,
      isA<EnvoyOfflineException>(),
    );
  });
}
