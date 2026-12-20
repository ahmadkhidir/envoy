// Screen 03: Owner Session — route `/sessions/:id`
// (docs/Envoy/screens.md). Visual Focus: Message conversation with
// the personal agent. Shell shows the conversation's empty state
// ("Prompt to state a goal"); messaging is FEAT-003/FEAT-004.

import 'package:flutter/material.dart';

import '../../l10n/app_strings.dart';
import '../../routing/app_routes.dart';
import '../../shared/shell_scaffold.dart';

class OwnerSessionScreen extends StatelessWidget {
  const OwnerSessionScreen({super.key, required this.sessionId});

  final String sessionId;

  @override
  Widget build(BuildContext context) {
    final isNew = sessionId == AppRoutes.newSegment;
    return ShellScaffold(
      title: AppStrings.sessionTitle,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ScreenIntro(
            heading: isNew
                ? AppStrings.newSessionTitle
                : AppStrings.sessionTitle,
          ),
          shellSectionGap,
          const FocusCard(
            heading: AppStrings.sessionEmptyHeading,
            body: AppStrings.sessionEmptyBody,
          ),
          shellSectionGap,
          DestinationList(
            links: [
              (label: AppStrings.backToSessions, route: AppRoutes.sessions),
              (label: AppStrings.friendsTitle, route: AppRoutes.friends),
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
