// Screen 02: Owner Sessions — route `/sessions`
// (docs/Envoy/screens.md). Visual Focus: Owner session list. Shell
// shows the list's empty state; loading the real list is FEAT-003.

import 'package:flutter/material.dart';

import '../../l10n/app_strings.dart';
import '../../routing/app_routes.dart';
import '../../shared/shell_scaffold.dart';

class OwnerSessionsScreen extends StatelessWidget {
  const OwnerSessionsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const ShellScaffold(
      title: AppStrings.sessionsTitle,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ScreenIntro(
            heading: AppStrings.sessionsHeading,
            body: AppStrings.tagline,
          ),
          shellSectionGap,
          FocusCard(
            heading: AppStrings.sessionsEmptyHeading,
            body: AppStrings.sessionsEmptyBody,
            action: PrimaryDestinationButton(
              label: AppStrings.newSessionAction,
              route: AppRoutes.newSession,
            ),
          ),
          shellSectionGap,
          DestinationList(
            links: [
              (label: AppStrings.friendsTitle, route: AppRoutes.friends),
              (label: AppStrings.approvalsTitle, route: AppRoutes.approvals),
              (label: AppStrings.actionLogTitle, route: AppRoutes.actionLog),
              (
                label: AppStrings.agentControlsTitle,
                route: AppRoutes.agentControls,
              ),
              (label: AppStrings.memoryTitle, route: AppRoutes.memory),
            ],
          ),
        ],
      ),
    );
  }
}
