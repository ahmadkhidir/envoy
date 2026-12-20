// Screen 05: Friend Thread — route `/threads/:id`
// (docs/Envoy/screens.md). Visual Focus: Thread messages with the
// acting personal agent named on every agent message. Shell shows
// the message stream's empty state; negotiation is
// FEAT-004/FEAT-005/FEAT-011.

import 'package:flutter/material.dart';

import '../../l10n/app_strings.dart';
import '../../routing/app_routes.dart';
import '../../shared/shell_scaffold.dart';

class FriendThreadScreen extends StatelessWidget {
  const FriendThreadScreen({super.key, required this.threadId});

  final String threadId;

  @override
  Widget build(BuildContext context) {
    final isNew = threadId == AppRoutes.newSegment;
    return ShellScaffold(
      title: AppStrings.threadTitle,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ScreenIntro(
            heading: isNew ? AppStrings.newThreadTitle : AppStrings.threadTitle,
          ),
          shellSectionGap,
          const FocusCard(
            heading: AppStrings.threadEmptyHeading,
            body: AppStrings.threadEmptyBody,
          ),
          shellSectionGap,
          DestinationList(
            links: [
              (label: AppStrings.approvalsTitle, route: AppRoutes.approvals),
              (label: AppStrings.friendsTitle, route: AppRoutes.friends),
              (label: AppStrings.newSessionTitle, route: AppRoutes.newSession),
              (label: AppStrings.actionLogTitle, route: AppRoutes.actionLog),
            ],
          ),
        ],
      ),
    );
  }
}
