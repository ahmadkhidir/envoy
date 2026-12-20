// Screen 01: Sign In — route `/sign-in` (docs/Envoy/screens.md).
// Visual Focus: Sign-in form. Shell for Phase 0: the form's primary
// action enters Owner Sessions; authentication itself is FEAT-001.

import 'package:flutter/material.dart';

import '../../l10n/app_strings.dart';
import '../../routing/app_routes.dart';
import '../../shared/shell_scaffold.dart';
import '../../theme/envoy_tokens.dart';

class SignInScreen extends StatelessWidget {
  const SignInScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return ShellScaffold(
      title: AppStrings.signInTitle,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(AppStrings.signInHeading, style: textTheme.displayLarge),
          const SizedBox(height: EnvoySpacing.space3),
          Text(AppStrings.tagline, style: textTheme.bodyLarge),
          const SizedBox(height: EnvoySpacing.space6),
          TextField(
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(labelText: AppStrings.emailLabel),
          ),
          const SizedBox(height: EnvoySpacing.space5),
          const PrimaryDestinationButton(
            label: AppStrings.continueAction,
            route: AppRoutes.sessions,
          ),
          const SizedBox(height: EnvoySpacing.space3),
          TextButton(
            onPressed: () =>
                Navigator.of(context).pushNamed(AppRoutes.agentControls),
            child: const Text(AppStrings.agentControlsTitle),
          ),
        ],
      ),
    );
  }
}
