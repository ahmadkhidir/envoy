// Screen 07: Memory — route `/memory` (docs/Envoy/screens.md).
// Visual Focus: Confirmed memory list. Shell shows the list's
// empty state; viewing and correcting memory is FEAT-010.

import 'package:flutter/material.dart';

import '../../l10n/app_strings.dart';
import '../../routing/app_routes.dart';
import '../../shared/shell_scaffold.dart';

class MemoryScreen extends StatelessWidget {
  const MemoryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const ShellScaffold(
      title: AppStrings.memoryTitle,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ScreenIntro(heading: AppStrings.memoryHeading),
          shellSectionGap,
          FocusCard(
            heading: AppStrings.memoryEmptyHeading,
            body: AppStrings.memoryEmptyBody,
          ),
          shellSectionGap,
          DestinationList(
            links: [
              (
                label: AppStrings.agentControlsTitle,
                route: AppRoutes.agentControls,
              ),
              (label: AppStrings.newSessionTitle, route: AppRoutes.newSession),
            ],
          ),
        ],
      ),
    );
  }
}
