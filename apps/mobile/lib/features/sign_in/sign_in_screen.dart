// Screen 01: Sign In — route `/sign-in` (docs/Envoy/screens/01-sign-in.md).
// Visual Focus: Sign-in form. Composition follows Stitch screen 01:
// brandmark header, the first-personal-agent-route illustration above
// the form, provisioning pill, and footer disclosure. Auth and
// provisioning state live in `authSessionProvider` (C-001 + C-006,
// FEAT-001; ADR-004) — this widget owns only the email draft and
// the device-offline probe.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/client/providers.dart';
import '../../l10n/app_strings.dart';
import '../../routing/app_routes.dart';
import '../../shared/shell_scaffold.dart';
import '../../theme/envoy_tokens.dart';

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final TextEditingController _emailController = TextEditingController();
  bool _deviceOffline = false;
  bool _submittedOnce = false;
  String? _validationError;

  static final RegExp _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  @override
  void initState() {
    super.initState();
    _probeConnectivity();
  }

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _probeConnectivity() async {
    final online = await ref.read(connectivityProvider).isOnline();
    if (!mounted || online) return;
    setState(() => _deviceOffline = true);
  }

  void _submit() {
    final auth = ref.read(authSessionProvider).value;
    if (auth?.status == AuthStatus.submitting) return;
    if (auth?.status == AuthStatus.signedIn && _submittedOnce) return;
    if (_deviceOffline) return;
    final email = _emailController.text.trim();
    if (!_emailPattern.hasMatch(email)) {
      setState(() => _validationError = AppStrings.invalidEmail);
      return;
    }
    setState(() {
      _validationError = null;
      _submittedOnce = true;
    });
    ref.read(authSessionProvider.notifier).signIn(email);
  }

  void _retry() {
    setState(() => _submittedOnce = true);
    ref.read(authSessionProvider.notifier).signIn(_emailController.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    final textTheme = Theme.of(context).textTheme;
    final authState =
        ref.watch(authSessionProvider).value ??
        const AuthSessionState(status: AuthStatus.signedOut);
    final submitting = authState.status == AuthStatus.submitting;
    final succeeded = _submittedOnce && authState.status == AuthStatus.signedIn;
    final offline = _deviceOffline || authState.status == AuthStatus.offline;
    final errorMessage = authState.status == AuthStatus.error
        ? authState.message
        : null;
    final pill = _pillStyle(
      colors,
      submitting: submitting,
      succeeded: succeeded,
      error: authState.status == AuthStatus.error,
      offline: offline,
    );

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(EnvoySpacing.space4),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: EnvoySizes.contentMaxWidth,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Brandmark header (Stitch 01 top row).
                  Row(
                    children: [
                      const Brandmark(size: EnvoySpacing.iconLg),
                      const SizedBox(width: EnvoySpacing.space2),
                      Expanded(
                        child: Text(
                          AppStrings.appTitle,
                          style: textTheme.headlineSmall,
                        ),
                      ),
                      Flexible(
                        fit: FlexFit.loose,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: colors.surface,
                            borderRadius: BorderRadius.circular(
                              EnvoyRadii.full,
                            ),
                            border: Border.all(color: colors.border),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: EnvoySpacing.space3,
                              vertical: EnvoySpacing.space1,
                            ),
                            child: Text(
                              AppStrings.oneAgentPerOwner,
                              style: textTheme.bodySmall,
                              softWrap: false,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: EnvoySpacing.space5),
                  // First personal agent route illustration above form.
                  Center(
                    child: EnvoyAssetImage(
                      lightAsset:
                          'assets/first-personal-agent-route/'
                          'first_personal_agent_route_light.png',
                      darkAsset:
                          'assets/first-personal-agent-route/'
                          'first_personal_agent_route_dark.png',
                      semanticLabel: AppStrings.signInIllustrationSemantics,
                      maxWidth: EnvoySizes.signInIllustrationMaxWidth,
                    ),
                  ),
                  const SizedBox(height: EnvoySpacing.space5),
                  Text(
                    AppStrings.signInHeading,
                    textAlign: TextAlign.center,
                    style: textTheme.headlineLarge,
                  ),
                  const SizedBox(height: EnvoySpacing.space3),
                  Text(
                    AppStrings.signInLead,
                    textAlign: TextAlign.center,
                    style: textTheme.bodyMedium?.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: EnvoySpacing.space4),
                  if (offline) ...[
                    InlineFeedback(
                      kind: InlineFeedbackKind.warning,
                      message: authState.status == AuthStatus.offline
                          ? (authState.message ??
                                AppStrings.signInOfflineBanner)
                          : AppStrings.signInOfflineBanner,
                    ),
                    const SizedBox(height: EnvoySpacing.space4),
                  ],
                  EnvoyCard(
                    padding: const EdgeInsets.all(EnvoySpacing.space5),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          spacing: EnvoySpacing.space2,
                          runSpacing: EnvoySpacing.space2,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              AppStrings.signInCardTitle,
                              style: textTheme.headlineSmall,
                            ),
                            StatusPill(
                              label: pill.$4,
                              icon: pill.$3,
                              background: pill.$1,
                              foreground: pill.$2,
                            ),
                          ],
                        ),
                        const SizedBox(height: EnvoySpacing.space4),
                        TextField(
                          key: const ValueKey('sign-in-email'),
                          controller: _emailController,
                          enabled: !submitting && !succeeded,
                          keyboardType: TextInputType.emailAddress,
                          autocorrect: false,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _submit(),
                          decoration: InputDecoration(
                            labelText: AppStrings.emailLabel,
                            hintText: AppStrings.emailPlaceholder,
                            errorText: _validationError,
                            prefixIcon: const Icon(
                              Icons.mail_outline,
                              size: EnvoySpacing.iconSm,
                            ),
                          ),
                        ),
                        const SizedBox(height: EnvoySpacing.space2),
                        Text(AppStrings.emailHint, style: textTheme.bodySmall),
                        const SizedBox(height: EnvoySpacing.space4),
                        if (succeeded) ...[
                          Semantics(
                            liveRegion: true,
                            child: InlineFeedback(
                              kind: InlineFeedbackKind.success,
                              message: AppStrings.signInSuccess,
                            ),
                          ),
                          const SizedBox(height: EnvoySpacing.space4),
                          FilledButton(
                            onPressed: () =>
                                context.push(AppRoutes.agentControls),
                            child: const Text(
                              AppStrings.continueToAgentControls,
                            ),
                          ),
                          const SizedBox(height: EnvoySpacing.space2),
                          TextButton(
                            onPressed: () => context.go(AppRoutes.sessions),
                            child: const Text(AppStrings.enterOwnerSessions),
                          ),
                        ] else ...[
                          FilledButton(
                            onPressed: (submitting || offline) ? null : _submit,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (submitting) ...[
                                  SizedBox(
                                    width: EnvoySpacing.iconSm,
                                    height: EnvoySpacing.iconSm,
                                    child: CircularProgressIndicator(
                                      strokeWidth: EnvoyFocus.ringWidth,
                                      color: colors.lagoon100,
                                    ),
                                  ),
                                  const SizedBox(width: EnvoySpacing.space2),
                                ],
                                Flexible(
                                  child: Text(
                                    submitting
                                        ? AppStrings.provisioningAction
                                        : AppStrings.continueAction,
                                    overflow: TextOverflow.ellipsis,
                                    softWrap: false,
                                  ),
                                ),
                                if (!submitting) ...[
                                  const SizedBox(width: EnvoySpacing.space2),
                                  const Icon(
                                    Icons.arrow_forward,
                                    size: EnvoySpacing.iconSm,
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (errorMessage != null) ...[
                            const SizedBox(height: EnvoySpacing.space4),
                            InlineFeedback(
                              kind: InlineFeedbackKind.error,
                              message: errorMessage,
                              onRetry: _retry,
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: EnvoySpacing.space5),
                  Text(
                    AppStrings.signInFooterDisclosure,
                    textAlign: TextAlign.center,
                    style: textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  (Color, Color, IconData, String) _pillStyle(
    EnvoyColors colors, {
    required bool submitting,
    required bool succeeded,
    required bool error,
    required bool offline,
  }) {
    if (submitting) {
      return (
        colors.warning100,
        colors.warning900,
        Icons.hourglass_top,
        AppStrings.provisioningWorking,
      );
    }
    if (succeeded) {
      return (
        colors.success100,
        colors.success900,
        Icons.check_circle_outline,
        AppStrings.provisioned,
      );
    }
    if (error || offline) {
      return (
        error ? colors.danger100 : colors.warning100,
        error ? colors.danger900 : colors.warning900,
        error ? Icons.error_outline : Icons.cloud_off_outlined,
        AppStrings.notProvisioned,
      );
    }
    return (
      colors.lagoon100,
      colors.lagoon900,
      Icons.shield_outlined,
      AppStrings.provisioningReady,
    );
  }
}
