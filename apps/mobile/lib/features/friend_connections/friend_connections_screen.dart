// Screen 04: Friend Connections — route `/friends`
// (docs/Envoy/screens.md). Visual Focus: Friendship and consent
// list. Shell shows the list's empty state; consent flows are
// FEAT-002/FEAT-011.

import 'package:flutter/material.dart';

import '../../l10n/app_strings.dart';
import '../../routing/app_routes.dart';
import '../../shared/shell_scaffold.dart';

class FriendConnectionsScreen extends StatelessWidget {
  const FriendConnectionsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const ShellScaffold(
      title: AppStrings.friendsTitle,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ScreenIntro(heading: AppStrings.friendsHeading),
          shellSectionGap,
          FocusCard(
            heading: AppStrings.friendsEmptyHeading,
            body: AppStrings.friendsEmptyBody,
          ),
          shellSectionGap,
          DestinationList(
            links: [
              (label: AppStrings.newSessionTitle, route: AppRoutes.newSession),
              (label: AppStrings.newThreadTitle, route: AppRoutes.newThread),
              (
                label: AppStrings.agentControlsTitle,
                route: AppRoutes.agentControls,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
