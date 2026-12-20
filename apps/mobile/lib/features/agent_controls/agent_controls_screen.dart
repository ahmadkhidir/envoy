// Screen 06: Agent Controls — route `/agent-controls`
// (docs/Envoy/screens.md). Visual Focus: Owner controls form. Shell
// states the deny-by-default rule beside the form region; the real
// form is FEAT-006.

import 'package:flutter/material.dart';

import '../../l10n/app_strings.dart';
import '../../routing/app_routes.dart';
import '../../shared/shell_scaffold.dart';

class AgentControlsScreen extends StatelessWidget {
  const AgentControlsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const ShellScaffold(
      title: AppStrings.agentControlsTitle,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ScreenIntro(heading: AppStrings.agentControlsHeading),
          shellSectionGap,
          FocusCard(
            heading: AppStrings.agentControlsHeading,
            body: AppStrings.agentControlsBody,
          ),
          shellSectionGap,
          DestinationList(
            links: [
              (label: AppStrings.backToSessions, route: AppRoutes.sessions),
              (label: AppStrings.friendsTitle, route: AppRoutes.friends),
              (label: AppStrings.memoryTitle, route: AppRoutes.memory),
            ],
          ),
        ],
      ),
    );
  }
}
