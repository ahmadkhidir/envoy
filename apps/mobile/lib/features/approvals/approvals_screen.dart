// Screen 08: Approvals — route `/approvals` (docs/Envoy/screens.md).
// Visual Focus: Pending approval request list. Shell shows the
// list's empty state; decisions are FEAT-007/FEAT-008.

import 'package:flutter/material.dart';

import '../../l10n/app_strings.dart';
import '../../routing/app_routes.dart';
import '../../shared/shell_scaffold.dart';

class ApprovalsScreen extends StatelessWidget {
  const ApprovalsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const ShellScaffold(
      title: AppStrings.approvalsTitle,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ScreenIntro(heading: AppStrings.approvalsHeading),
          shellSectionGap,
          FocusCard(
            heading: AppStrings.approvalsEmptyHeading,
            body: AppStrings.approvalsEmptyBody,
          ),
          shellSectionGap,
          DestinationList(
            links: [
              (label: AppStrings.actionLogTitle, route: AppRoutes.actionLog),
              (label: AppStrings.newThreadTitle, route: AppRoutes.newThread),
            ],
          ),
        ],
      ),
    );
  }
}
