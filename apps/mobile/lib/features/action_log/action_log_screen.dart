// Screen 09: Action Log — route `/action-log` (docs/Envoy/screens.md).
// Visual Focus: Action log entries with outcome and undo state.
// Shell shows the log's empty state; the real log is
// FEAT-008/FEAT-009.

import 'package:flutter/material.dart';

import '../../l10n/app_strings.dart';
import '../../routing/app_routes.dart';
import '../../shared/shell_scaffold.dart';

class ActionLogScreen extends StatelessWidget {
  const ActionLogScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const ShellScaffold(
      title: AppStrings.actionLogTitle,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ScreenIntro(heading: AppStrings.actionLogHeading),
          shellSectionGap,
          FocusCard(
            heading: AppStrings.actionLogEmptyHeading,
            body: AppStrings.actionLogEmptyBody,
          ),
          shellSectionGap,
          DestinationList(
            links: [
              (label: AppStrings.approvalsTitle, route: AppRoutes.approvals),
              (label: AppStrings.memoryTitle, route: AppRoutes.memory),
              (label: AppStrings.newSessionTitle, route: AppRoutes.newSession),
            ],
          ),
        ],
      ),
    );
  }
}
