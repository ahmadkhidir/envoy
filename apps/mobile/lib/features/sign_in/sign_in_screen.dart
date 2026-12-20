// Screen 01: Sign In — route `/sign-in` (docs/Envoy/screens/01-sign-in.md).
// Visual Focus: Sign-in form. Composition translates Stitch screen 01
// look-first on the #66 DS primitives: brandmark + heading + "1 agent
// per owner" header pill, the first-personal-agent-route illustration
// centred above the heading and lead, a surface-variant card
// (neutral-100, outline/80 border, shadow-sm) carrying the title,
// provisioning status pill, DS input fields, helper caption, primary
// Continue button with trailing arrow, error feedback strip, and the
// Stitch footer disclosure with the two declared exit links. Real
// Firebase Auth (email/password and Google via firebase_auth +
// google_sign_in, ADR-005): the Firebase ID token is exchanged on
// C-001, then C-006 provisions exactly one agent (FEAT-001). When
// this build has no Firebase project configuration, the form shows
// the setup-error state and both actions stay disabled — never a
// fake success. Auth state lives in `authSessionProvider` (ADR-004);
// this widget owns only the credential drafts and the device-offline
// probe.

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
  final TextEditingController _passwordController = TextEditingController();
  bool _deviceOffline = false;
  bool _submittedOnce = false;
  bool _lastWasGoogle = false;
  String? _validationError;
  String? _passwordValidationError;

  static final RegExp _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  @override
  void initState() {
    super.initState();
    _probeConnectivity();
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _probeConnectivity() async {
    final online = await ref.read(connectivityProvider).isOnline();
    if (!mounted || online) return;
    setState(() => _deviceOffline = true);
  }

  bool get _firebaseReady => ref.read(tokenProviderProvider).isConfigured;

  void _submitEmail() {
    final auth = ref.read(authSessionProvider).value;
    if (auth?.status == AuthStatus.submitting) return;
    if (auth?.status == AuthStatus.signedIn && _submittedOnce) return;
    if (_deviceOffline || !_firebaseReady) return;
    final email = _emailController.text.trim();
    if (!_emailPattern.hasMatch(email)) {
      setState(() => _validationError = AppStrings.invalidEmail);
      return;
    }
    if (_passwordController.text.isEmpty) {
      setState(() {
        _passwordValidationError = AppStrings.passwordHint;
        _validationError = null;
      });
      return;
    }
    setState(() {
      _validationError = null;
      _passwordValidationError = null;
      _submittedOnce = true;
      _lastWasGoogle = false;
    });
    ref
        .read(authSessionProvider.notifier)
        .signInWithEmail(email, _passwordController.text);
  }

  void _submitGoogle() {
    final auth = ref.read(authSessionProvider).value;
    if (auth?.status == AuthStatus.submitting) return;
    if (auth?.status == AuthStatus.signedIn && _submittedOnce) return;
    if (_deviceOffline || !_firebaseReady) return;
    setState(() {
      _validationError = null;
      _passwordValidationError = null;
      _submittedOnce = true;
      _lastWasGoogle = true;
    });
    ref.read(authSessionProvider.notifier).signInWithGoogle();
  }

  void _retry() {
    setState(() => _submittedOnce = true);
    if (_lastWasGoogle) {
      ref.read(authSessionProvider.notifier).signInWithGoogle();
    } else {
      ref
          .read(authSessionProvider.notifier)
          .signInWithEmail(
            _emailController.text.trim(),
            _passwordController.text,
          );
    }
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
    final setupError =
        authState.status == AuthStatus.setupError || !_firebaseReady;
    final errorMessage = authState.status == AuthStatus.error
        ? authState.message
        : null;
    final pill = _pillStyle(
      submitting: submitting,
      succeeded: succeeded,
      error: authState.status == AuthStatus.error || setupError,
      offline: offline,
    );

    return Scaffold(
      backgroundColor: colors.surface,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: EnvoySizes.contentMaxWidth,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: EnvoySpacing.space4,
                        vertical: EnvoySpacing.space6,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _header(colors, textTheme),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: EnvoySpacing.space5,
                            ),
                            child: _mainContent(
                              colors,
                              textTheme,
                              submitting: submitting,
                              succeeded: succeeded,
                              offline: offline,
                              setupError: setupError,
                              errorMessage: errorMessage,
                              authMessage: authState.message,
                              offlineMessage:
                                  authState.status == AuthStatus.offline
                                  ? authState.message
                                  : null,
                              pill: pill,
                            ),
                          ),
                          _footer(colors, showLinks: !succeeded),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _header(EnvoyColors colors, TextTheme textTheme) {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: EnvoySpacing.space2,
      runSpacing: EnvoySpacing.space2,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Brandmark(size: EnvoySpacing.iconLg),
            const SizedBox(width: EnvoySpacing.space2),
            Text(AppStrings.appTitle, style: textTheme.headlineSmall),
          ],
        ),
        const EnvoyPill(
          label: AppStrings.oneAgentPerOwner,
          tone: EnvoyPillTone.neutral,
        ),
      ],
    );
  }

  Widget _mainContent(
    EnvoyColors colors,
    TextTheme textTheme, {
    required bool submitting,
    required bool succeeded,
    required bool offline,
    required bool setupError,
    required String? errorMessage,
    required String? authMessage,
    required String? offlineMessage,
    required (EnvoyPillTone, IconData, String) pill,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Column(
          children: [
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
            const SizedBox(height: EnvoySpacing.space3),
            Text(
              AppStrings.signInHeading,
              textAlign: TextAlign.center,
              style: textTheme.headlineLarge,
            ),
            const SizedBox(height: EnvoySpacing.space3),
            Text(
              AppStrings.signInLead,
              textAlign: TextAlign.center,
              style: EnvoyTypography.body.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
        const SizedBox(height: EnvoySpacing.space5),
        EnvoyCard(
          padding: const EdgeInsets.all(EnvoySpacing.space5),
          borderColor: colors.outline,
          borderOpacity: EnvoyOpacity.borderStrong,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: EnvoySpacing.space2,
                runSpacing: EnvoySpacing.space2,
                children: [
                  Text(
                    AppStrings.signInCardTitle,
                    style: textTheme.headlineSmall,
                  ),
                  EnvoyPill(label: pill.$3, tone: pill.$1, icon: pill.$2),
                ],
              ),
              const SizedBox(height: EnvoySpacing.space4),
              if (setupError) ...[
                EnvoyFeedbackStrip(
                  kind: EnvoyFeedbackKind.error,
                  message: authMessage ?? AppStrings.firebaseSetupRequired,
                ),
                const SizedBox(height: EnvoySpacing.space4),
              ],
              if (offline) ...[
                EnvoyFeedbackStrip(
                  kind: EnvoyFeedbackKind.warning,
                  message: offlineMessage ?? AppStrings.signInOfflineBanner,
                ),
                const SizedBox(height: EnvoySpacing.space4),
              ],
              EnvoyInputField(
                fieldKey: const ValueKey('sign-in-email'),
                label: AppStrings.emailLabel,
                controller: _emailController,
                hintText: AppStrings.emailPlaceholder,
                supportingText: AppStrings.emailHint,
                errorText: _validationError,
                leadingIcon: Icons.mail_outline,
                enabled: !submitting && !succeeded && !setupError,
                autocorrect: false,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: EnvoySpacing.space4),
              EnvoyInputField(
                fieldKey: const ValueKey('sign-in-password'),
                label: AppStrings.passwordLabel,
                controller: _passwordController,
                hintText: AppStrings.passwordPlaceholder,
                errorText: _passwordValidationError,
                leadingIcon: Icons.lock_outline,
                enabled: !submitting && !succeeded && !setupError,
                autocorrect: false,
                obscureText: true,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submitEmail(),
              ),
              const SizedBox(height: EnvoySpacing.space4),
              if (succeeded) ...[
                EnvoyFeedbackStrip(
                  kind: EnvoyFeedbackKind.success,
                  message: AppStrings.signInSuccess,
                ),
                const SizedBox(height: EnvoySpacing.space4),
                EnvoyButton(
                  label: AppStrings.continueToAgentControls,
                  expand: true,
                  onPressed: () => context.push(AppRoutes.agentControls),
                ),
                const SizedBox(height: EnvoySpacing.space2),
                EnvoyButton(
                  variant: EnvoyButtonVariant.tertiary,
                  label: AppStrings.enterOwnerSessions,
                  expand: true,
                  onPressed: () => context.go(AppRoutes.sessions),
                ),
              ] else ...[
                EnvoyButton(
                  label: submitting
                      ? AppStrings.provisioningAction
                      : AppStrings.continueAction,
                  expand: true,
                  loading: submitting,
                  trailingIcon: submitting ? null : Icons.arrow_forward,
                  onPressed: (submitting || offline || setupError)
                      ? null
                      : _submitEmail,
                ),
                const SizedBox(height: EnvoySpacing.space4),
                EnvoyButton(
                  variant: EnvoyButtonVariant.secondary,
                  label: AppStrings.continueWithGoogle,
                  icon: Icons.account_circle_outlined,
                  expand: true,
                  onPressed: (submitting || offline || setupError)
                      ? null
                      : _submitGoogle,
                ),
                if (setupError) ...[
                  const SizedBox(height: EnvoySpacing.space3),
                  Text(
                    AppStrings.firebaseSetupBody,
                    style: EnvoyTypography.caption.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
                if (errorMessage != null) ...[
                  const SizedBox(height: EnvoySpacing.space4),
                  EnvoyFeedbackStrip(
                    kind: EnvoyFeedbackKind.error,
                    message: errorMessage,
                    onRetry: _retry,
                  ),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _footer(EnvoyColors colors, {required bool showLinks}) {
    return Column(
      children: [
        Text(
          AppStrings.signInFooterDisclosure,
          textAlign: TextAlign.center,
          style: EnvoyTypography.caption.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        if (showLinks) ...[
          const SizedBox(height: EnvoySpacing.space3),
          LayoutBuilder(
            builder: (context, constraints) {
              final showSeparator =
                  constraints.maxWidth >= EnvoySpacing.space8 * 7;
              return Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: EnvoySpacing.space2,
                runSpacing: 0,
                children: [
                  _FooterLink(
                    label: AppStrings.enterOwnerSessions,
                    onPressed: () => context.go(AppRoutes.sessions),
                  ),
                  if (showSeparator)
                    ExcludeSemantics(
                      child: Text(
                        '·',
                        style: EnvoyTypography.caption.copyWith(
                          color: colors.outline,
                        ),
                      ),
                    ),
                  _FooterLink(
                    label: AppStrings.previewAgentControls,
                    onPressed: () => context.push(AppRoutes.agentControls),
                  ),
                ],
              );
            },
          ),
        ],
      ],
    );
  }

  (EnvoyPillTone, IconData, String) _pillStyle({
    required bool submitting,
    required bool succeeded,
    required bool error,
    required bool offline,
  }) {
    if (submitting) {
      return (
        EnvoyPillTone.warning,
        Icons.hourglass_top,
        AppStrings.provisioningWorking,
      );
    }
    if (succeeded) {
      return (
        EnvoyPillTone.success,
        Icons.check_circle_outline,
        AppStrings.provisioned,
      );
    }
    if (error || offline) {
      return (
        error ? EnvoyPillTone.danger : EnvoyPillTone.warning,
        error ? Icons.error_outline : Icons.cloud_off_outlined,
        AppStrings.notProvisioned,
      );
    }
    return (
      EnvoyPillTone.primary,
      Icons.shield_outlined,
      AppStrings.provisioningReady,
    );
  }
}

class _FooterLink extends StatelessWidget {
  const _FooterLink({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: colors.primary,
        minimumSize: const Size(
          EnvoySpacing.controlTouchMin,
          EnvoySpacing.controlTouchMin,
        ),
        padding: const EdgeInsets.symmetric(horizontal: EnvoySpacing.space2),
        textStyle: EnvoyTypography.label.copyWith(color: colors.primary),
      ),
      child: Text(label),
    );
  }
}
