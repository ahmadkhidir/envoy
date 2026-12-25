// Screen 06: Agent Controls — route `/agent-controls`
// (docs/Envoy/screens/06-agent-controls.md). Visual Focus: Owner
// controls form owns the screen; missing permission defaults to
// deny is stated beside every category with no rule. REAL form
// region wired to C-032..C-036 (policy by category x
// relationship/group, response design) and C-005 (spend limit),
// with conflict/missing-permission errors surfaced; connected
// accounts wired to C-044..C-046 (system-browser authorization code +
// PKCE via flutter_appauth, code sent to C-045, tokens never on
// device; missing provider configuration renders an explicit setup
// error — never fake success; disconnect revokes via C-046). Server
// state in `agentControlsProvider`
// (ADR-004); this widget owns the editor draft and field state.
// Failed saves keep unsaved edits in the form (screen 06 error
// state); offline keeps cached controls readable, saves disabled.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../data/client/envoy_api.dart';
import '../../data/client/providers.dart';
import '../../data/envoy_models.dart';
import '../../l10n/app_strings.dart';
import '../../routing/app_routes.dart';
import '../../shared/shell_scaffold.dart';
import '../../theme/envoy_tokens.dart';
import 'oauth_authorizer.dart';
import 'oauth_providers.dart';

class AgentControlsScreen extends ConsumerStatefulWidget {
  const AgentControlsScreen({super.key});

  @override
  ConsumerState<AgentControlsScreen> createState() =>
      _AgentControlsScreenState();
}

class _AgentControlsScreenState extends ConsumerState<AgentControlsScreen> {
  bool _offlineOverride = false;
  bool _saving = false;
  String? _saveError;
  String? _fieldError;
  String? _screenMessage;

  // Policy editor draft. The editor stays closed until the owner adds
  // or edits a rule, so saved rules are never presented as an in-progress
  // edit (FEAT-006, screen 06 hero form).
  bool _editorOpen = false;
  PolicyRuleActionCategory _category = PolicyRuleActionCategory.messaging;
  PolicyRuleScopeType _scopeType = PolicyRuleScopeType.allFriends;
  PolicyRuleEffect _effect = PolicyRuleEffect.approvalRequired;
  String? _scopeAccountId;
  String? _scopeFriendGroupId;
  String? _editingRuleId;
  bool _editorDirty = false;

  final TextEditingController _spendAmount = TextEditingController();
  final TextEditingController _spendCurrency = TextEditingController();
  final TextEditingController _responseDesign = TextEditingController();
  bool _formSeeded = false;

  // Connected accounts. OAuth authorization runs in the system
  // browser through [oauthAuthorizerProvider]; only the returned
  // authorization code is sent to C-045 (never stored on device).
  ConnectedAccountProvider _provider = ConnectedAccountProvider.google;
  bool _connecting = false;
  String? _connectError;
  String? _connectNotice;
  bool _connectSetupError = false;
  String? _disconnectBusyId;
  String? _disconnectError;

  bool get _offline =>
      _offlineOverride ||
      ref.read(agentControlsProvider).error is EnvoyOfflineException;

  @override
  void dispose() {
    _spendAmount.dispose();
    _spendCurrency.dispose();
    _responseDesign.dispose();
    super.dispose();
  }

  /// Seed the spend/design fields from server state once per load;
  /// later rebuilds never clobber the owner's in-progress edits.
  void _seedForm(AgentControlsData data) {
    final account = data.account;
    _spendAmount.text = account.spendLimitMinor == null
        ? ''
        : AppStrings.formatAmount(
            account.spendLimitMinor!,
            null,
          ).replaceAll(RegExp(r'[^0-9.]'), '');
    _spendCurrency.text = account.spendCurrency ?? '';
    _responseDesign.text = data.responseDesign?.instructionText ?? '';
    _formSeeded = true;
  }

  Future<void> _reload() async {
    await ref.read(agentControlsProvider.notifier).reload();
    if (!mounted) return;
    final error = ref.read(agentControlsProvider.notifier).lastReloadError;
    setState(() => _offlineOverride = error is EnvoyOfflineException);
  }

  void _startAddingRule() {
    setState(() {
      _editorOpen = true;
      _editingRuleId = null;
      _category = PolicyRuleActionCategory.messaging;
      _scopeType = PolicyRuleScopeType.allFriends;
      _effect = PolicyRuleEffect.approvalRequired;
      _scopeAccountId = null;
      _scopeFriendGroupId = null;
      // Opening a new rule is an explicit draft to save.
      _editorDirty = true;
      _saveError = null;
      _fieldError = null;
      _screenMessage = null;
    });
  }

  void _startEditingRule(PolicyRule rule) {
    setState(() {
      _editorOpen = true;
      _editingRuleId = rule.id;
      _category = rule.actionCategory;
      _scopeType = rule.scopeType;
      _scopeAccountId = rule.scopeAccountId;
      _scopeFriendGroupId = rule.scopeFriendGroupId;
      _effect = rule.effect;
      _editorDirty = false;
      _saveError = null;
      _fieldError = null;
      _screenMessage = null;
    });
  }

  void _clearEditorDraft() {
    _editorOpen = false;
    _editingRuleId = null;
    _category = PolicyRuleActionCategory.messaging;
    _scopeType = PolicyRuleScopeType.allFriends;
    _effect = PolicyRuleEffect.approvalRequired;
    _scopeAccountId = null;
    _scopeFriendGroupId = null;
    _editorDirty = false;
  }

  void _resetEditor() {
    setState(() {
      _clearEditorDraft();
      _fieldError = null;
      _saveError = null;
    });
  }

  int? _parseSpendMinor(String raw) {
    final value = double.tryParse(raw.trim().replaceAll(',', ''));
    if (value == null || value < 0) return null;
    return (value * 100).round();
  }

  Future<void> _saveControls(AgentControlsData data) async {
    if (_saving || _offline) return;

    // Validation first: scope picker and spend fields.
    if (_editorOpen) {
      if (_scopeType == PolicyRuleScopeType.friend && _scopeAccountId == null) {
        setState(() => _fieldError = AppStrings.policyScopeRequired);
        return;
      }
      if (_scopeType == PolicyRuleScopeType.friendGroup &&
          _scopeFriendGroupId == null) {
        setState(() => _fieldError = AppStrings.policyScopeRequired);
        return;
      }
    }

    final spendRaw = _spendAmount.text.trim();
    final currency = _spendCurrency.text.trim().toUpperCase();
    int? spendMinor;
    if (spendRaw.isNotEmpty) {
      spendMinor = _parseSpendMinor(spendRaw);
      if (spendMinor == null) {
        setState(() => _fieldError = AppStrings.spendInvalid);
        return;
      }
      if (currency.length != 3) {
        setState(() => _fieldError = AppStrings.spendCurrencyRequired);
        return;
      }
    }
    final spendDirty =
        spendMinor != data.account.spendLimitMinor ||
        (spendMinor != null && currency != data.account.spendCurrency);
    final designText = _responseDesign.text.trim();
    final designDirty =
        designText != (data.responseDesign?.instructionText ?? '');
    final ruleDirty = _editorOpen && _editorDirty;

    if (!ruleDirty && !spendDirty && !designDirty) {
      setState(() => _screenMessage = AppStrings.controlsSaved);
      return;
    }

    setState(() {
      _saving = true;
      _saveError = null;
      _fieldError = null;
      _screenMessage = null;
    });
    final notifier = ref.read(agentControlsProvider.notifier);
    try {
      if (ruleDirty) {
        if (_editingRuleId == null) {
          await notifier.createRule(
            CreatePolicyRuleRequest(
              actionCategory: _category,
              scopeType: _scopeType,
              scopeAccountId: _scopeType == PolicyRuleScopeType.friend
                  ? _scopeAccountId
                  : null,
              scopeFriendGroupId: _scopeType == PolicyRuleScopeType.friendGroup
                  ? _scopeFriendGroupId
                  : null,
              effect: _effect,
            ),
          );
        } else {
          await notifier.updateRule(
            _editingRuleId!,
            UpdatePolicyRuleRequest(
              actionCategory: _category,
              scopeType: _scopeType,
              scopeAccountId: _scopeType == PolicyRuleScopeType.friend
                  ? _scopeAccountId
                  : null,
              scopeFriendGroupId: _scopeType == PolicyRuleScopeType.friendGroup
                  ? _scopeFriendGroupId
                  : null,
              effect: _effect,
            ),
          );
        }
      }
      if (spendDirty && spendMinor != null) {
        await notifier.saveSpendLimit(spendMinor, currency);
      }
      if (designDirty) {
        await notifier.saveResponseDesign(designText);
      }
      if (!mounted) return;
      setState(() {
        _saving = false;
        _offlineOverride = false;
        _clearEditorDraft();
        _screenMessage = AppStrings.controlsSaved;
      });
    } on EnvoyOfflineException {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _offlineOverride = true;
        _saveError = AppStrings.controlsSaveError;
      });
    } on EnvoyApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = switch (error.statusCode) {
          409 => '${AppStrings.controlsConflict} ${error.message}',
          403 => AppStrings.controlsForbidden,
          _ => AppStrings.controlsSaveError,
        };
      });
    }
  }

  String _providerLabel(ConnectedAccountProvider provider) =>
      provider == ConnectedAccountProvider.google
      ? AppStrings.providerGoogle
      : AppStrings.providerMicrosoft;

  /// C-045 failures that name missing provider configuration are a
  /// setup problem, not a transient retry: render them as the
  /// explicit setup-error state and never report a connection.
  bool _isSetupFailure(EnvoyApiException error, String message) {
    final text = '${error.code} ${message.toLowerCase()}';
    return text.contains('not_configured') ||
        text.contains('not configured') ||
        text.contains('setup') ||
        text.contains('providerconfig') ||
        text.contains('missing') ||
        text.contains('envoy_google_oauth') ||
        text.contains('envoy_microsoft_oauth') ||
        text.contains('oauth_client');
  }

  Future<void> _connect() async {
    if (_connecting || _offline) return;
    final provider = _provider;
    final providerLabel = _providerLabel(provider);
    setState(() {
      _connecting = true;
      _connectError = null;
      _connectNotice = null;
      _connectSetupError = false;
      _screenMessage = null;
    });
    try {
      final authorization = await ref
          .read(oauthAuthorizerProvider)
          .authorize(provider);
      if (authorization == null) {
        if (!mounted) return;
        setState(() {
          _connecting = false;
          _connectNotice = AppStrings.oauthCancelled;
        });
        return;
      }
      await ref
          .read(agentControlsProvider.notifier)
          .connectAccount(
            provider,
            authorization.authorizationCode,
            authorization.codeVerifier,
            authorization.redirectUri,
          );
      if (!mounted) return;
      setState(() {
        _connecting = false;
        _offlineOverride = false;
        _screenMessage = AppStrings.connectDone;
      });
    } on OAuthProviderNotConfiguredException catch (error) {
      if (!mounted) return;
      setState(() {
        _connecting = false;
        _connectSetupError = true;
        _connectError = AppStrings.oauthSetupError(
          providerLabel,
          error.missingVariables.join(', '),
        );
      });
    } on OAuthAuthorizationException {
      if (!mounted) return;
      setState(() {
        _connecting = false;
        _connectError = AppStrings.oauthLaunchError;
      });
    } on EnvoyOfflineException {
      if (!mounted) return;
      setState(() {
        _connecting = false;
        _offlineOverride = true;
        _connectError = AppStrings.connectError;
      });
    } on EnvoyApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _connecting = false;
        final message = error.message.trim();
        if (_isSetupFailure(error, message)) {
          _connectSetupError = true;
          _connectError = AppStrings.oauthServerSetupError(
            providerLabel,
            message.isEmpty ? AppStrings.oauthSetupNamedConfig : message,
          );
        } else {
          _connectError = message.isEmpty
              ? AppStrings.connectError
              : '${AppStrings.connectError} $message';
        }
      });
    }
  }

  Future<void> _disconnect(ListConnectedAccountsResponseItem account) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text(AppStrings.disconnectConfirmTitle),
        content: Text(AppStrings.disconnectConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text(AppStrings.keepConnectedAction),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text(AppStrings.disconnectAccountAction),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _disconnectBusyId = account.id;
      _disconnectError = null;
    });
    try {
      await ref
          .read(agentControlsProvider.notifier)
          .disconnectAccount(account.id);
      if (!mounted) return;
      setState(() {
        _disconnectBusyId = null;
        _offlineOverride = false;
        _screenMessage = AppStrings.disconnectDone;
      });
    } on EnvoyOfflineException {
      if (!mounted) return;
      setState(() {
        _disconnectBusyId = null;
        _offlineOverride = true;
        _disconnectError = AppStrings.disconnectError;
      });
    } on EnvoyApiException {
      if (!mounted) return;
      setState(() {
        _disconnectBusyId = null;
        _disconnectError = AppStrings.disconnectError;
      });
    }
  }

  String _categoryLabel(PolicyRuleActionCategory category) =>
      switch (category) {
        PolicyRuleActionCategory.messaging => AppStrings.categoryMessaging,
        PolicyRuleActionCategory.scheduling => AppStrings.categoryScheduling,
        PolicyRuleActionCategory.dataSharing => AppStrings.categoryDataSharing,
        PolicyRuleActionCategory.purchases => AppStrings.categoryPurchases,
      };

  String _effectLabel(PolicyRuleEffect effect) => switch (effect) {
    PolicyRuleEffect.allow => AppStrings.effectAllow,
    PolicyRuleEffect.deny => AppStrings.effectDeny,
    PolicyRuleEffect.approvalRequired => AppStrings.effectApprovalRequired,
  };

  String _scopeLabel(PolicyRule rule, AgentControlsData data) {
    switch (rule.scopeType) {
      case PolicyRuleScopeType.allFriends:
        return AppStrings.scopeAllFriends;
      case PolicyRuleScopeType.friendGroup:
        final groups = ref.read(friendGroupsProvider).value ?? const [];
        for (final g in groups) {
          if (g.id == rule.scopeFriendGroupId) return g.name;
        }
        return AppStrings.scopeFriendGroup;
      case PolicyRuleScopeType.friend:
        final friendships = ref.read(friendshipsProvider).value;
        final myId = friendships?.myAccountId;
        for (final f in friendships?.friendships ?? const []) {
          final other = f.accountAId == myId ? f.accountBId : f.accountAId;
          if (other == rule.scopeAccountId) {
            return f.counterpartDisplayName;
          }
        }
        return AppStrings.scopeFriend;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    final async = ref.watch(agentControlsProvider);
    final data = async.value;
    if (data != null && !_formSeeded) _seedForm(data);
    final sessionExpired =
        async.error is EnvoyApiException &&
        (async.error as EnvoyApiException).isUnauthorized;
    final loadFailed = async.hasError && data == null;
    final offlineInitialLoad = loadFailed && _offline;

    return EnvoyAppShell(
      title: AppStrings.agentControlsTitle,
      activeTab: EnvoyShellTab.controls,
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          EnvoySpacing.space4,
          EnvoySpacing.space5,
          EnvoySpacing.space4,
          EnvoySpacing.space6,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _introRow(colors),
            const SizedBox(height: EnvoySpacing.space5),
            _defaultDenyNotice(colors),
            const SizedBox(height: EnvoySpacing.space5),
            if (_screenMessage != null) ...[
              EnvoyFeedbackStrip(
                kind: EnvoyFeedbackKind.success,
                message: _screenMessage!,
              ),
              const SizedBox(height: EnvoySpacing.space4),
            ],
            if (_offline) ...[
              EnvoyFeedbackStrip(
                kind: EnvoyFeedbackKind.warning,
                message: AppStrings.controlsOfflineBanner,
                onRetry: async.isLoading ? null : _reload,
              ),
              const SizedBox(height: EnvoySpacing.space4),
            ],
            if (_fieldError != null) ...[
              EnvoyFeedbackStrip(
                kind: EnvoyFeedbackKind.error,
                message: _fieldError!,
              ),
              const SizedBox(height: EnvoySpacing.space4),
            ],
            if (sessionExpired)
              _sessionExpired()
            else if (async.isLoading && data == null)
              _initialLoading(colors)
            else if (offlineInitialLoad)
              const SizedBox.shrink()
            else if (loadFailed)
              EnvoyFeedbackStrip(
                kind: EnvoyFeedbackKind.error,
                message: AppStrings.controlsLoadError,
                onRetry: _reload,
              )
            else if (data != null) ...[
              _policySection(data, colors),
              const SizedBox(height: EnvoySpacing.space5),
              _limitsAndResponseSection(colors),
              const SizedBox(height: EnvoySpacing.space5),
              _connectedSection(data, colors),
              const SizedBox(height: EnvoySpacing.space5),
              if (_saveError != null) ...[
                EnvoyFeedbackStrip(
                  kind: EnvoyFeedbackKind.error,
                  message: _saveError!,
                  onRetry: _saving ? null : () => _saveControls(data),
                ),
                const SizedBox(height: EnvoySpacing.space3),
              ],
              EnvoyButton(
                label: _saving
                    ? AppStrings.savingControls
                    : AppStrings.saveControlsAction,
                icon: Icons.save_outlined,
                expand: true,
                loading: _saving,
                onPressed: (_saving || _offline)
                    ? null
                    : () => _saveControls(data),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _introRow(EnvoyColors colors) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Text(
            AppStrings.controlsIntro,
            style: EnvoyTypography.body.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: EnvoySpacing.space2),
        EnvoyButton(
          variant: EnvoyButtonVariant.secondary,
          label: AppStrings.memoryTitle,
          icon: Icons.psychology_outlined,
          onPressed: _offline ? null : () => context.push(AppRoutes.memory),
        ),
      ],
    );
  }

  Widget _defaultDenyNotice(EnvoyColors colors) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.primaryContainer.withValues(
          alpha: EnvoyOpacity.borderSubtle,
        ),
        borderRadius: BorderRadius.circular(EnvoyRadii.md),
        border: Border.all(
          color: colors.lagoon300,
          width: EnvoyStroke.hairline,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: EnvoySpacing.space4,
          vertical: EnvoySpacing.space3,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.shield_outlined,
              size: EnvoySpacing.iconSm,
              color: colors.onPrimaryContainer,
            ),
            const SizedBox(width: EnvoySpacing.space3),
            Expanded(
              child: Text(
                AppStrings.controlsDefaultDenyNotice,
                style: EnvoyTypography.caption.copyWith(
                  color: colors.onPrimaryContainer,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sessionExpired() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const EnvoyFeedbackStrip(
          kind: EnvoyFeedbackKind.error,
          message: AppStrings.sessionExpired,
        ),
        const SizedBox(height: EnvoySpacing.space3),
        EnvoyButton(
          label: AppStrings.goToSignIn,
          expand: true,
          onPressed: () => context.go(AppRoutes.signIn),
        ),
      ],
    );
  }

  Widget _skeletonBar(
    EnvoyColors colors, {
    required double widthFactor,
    required double height,
  }) {
    return Align(
      alignment: Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: widthFactor,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.outline.withValues(alpha: EnvoyOpacity.focusRing),
            borderRadius: BorderRadius.circular(EnvoyRadii.full),
          ),
          child: SizedBox(height: height),
        ),
      ),
    );
  }

  Widget _skeletonField(EnvoyColors colors) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(EnvoyRadii.sm),
        border: Border.all(
          color: colors.outline.withValues(alpha: EnvoyOpacity.borderStrong),
          width: EnvoyStroke.hairline,
        ),
      ),
      child: const SizedBox(height: EnvoySpacing.controlPrimary),
    );
  }

  /// Composed loading holding state over the owner-controls form region
  /// (screens/06-agent-controls.md loading row; issues #114/#127):
  /// form-shaped section and field skeletons with the progress status
  /// attached to the region instead of a bare centered spinner.
  Widget _initialLoading(EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          label: AppStrings.controlsLoading,
          child: Row(
            children: [
              SizedBox(
                width: EnvoySpacing.iconSm,
                height: EnvoySpacing.iconSm,
                child: CircularProgressIndicator(
                  strokeWidth: EnvoyFocus.ringWidth,
                  color: colors.primary,
                ),
              ),
              const SizedBox(width: EnvoySpacing.space2),
              Expanded(
                child: Text(
                  AppStrings.controlsLoading,
                  style: EnvoyTypography.caption.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: EnvoySpacing.space4),
        Text(AppStrings.policyRulesHeading, style: textTheme.headlineSmall),
        const SizedBox(height: EnvoySpacing.space3),
        for (var i = 0; i < 2; i++) ...[
          EnvoyCard(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _skeletonBar(
                        colors,
                        widthFactor: 0.45,
                        height: EnvoySpacing.space3,
                      ),
                      const SizedBox(height: EnvoySpacing.space2),
                      _skeletonBar(
                        colors,
                        widthFactor: 0.65,
                        height: EnvoySpacing.space2,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: EnvoySpacing.space3),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.outline.withValues(
                      alpha: EnvoyOpacity.focusRing,
                    ),
                    borderRadius: BorderRadius.circular(EnvoyRadii.full),
                  ),
                  child: const SizedBox(
                    width: EnvoySpacing.space8,
                    height: EnvoySpacing.space4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: EnvoySpacing.space2),
        ],
        const SizedBox(height: EnvoySpacing.space3),
        _skeletonBar(colors, widthFactor: 0.55, height: EnvoySpacing.space3),
        const SizedBox(height: EnvoySpacing.space4),
        _skeletonBar(colors, widthFactor: 0.35, height: EnvoySpacing.space2),
        const SizedBox(height: EnvoySpacing.space2),
        _skeletonField(colors),
        const SizedBox(height: EnvoySpacing.space3),
        _skeletonBar(colors, widthFactor: 0.3, height: EnvoySpacing.space2),
        const SizedBox(height: EnvoySpacing.space2),
        _skeletonField(colors),
        const SizedBox(height: EnvoySpacing.space4),
        _skeletonBar(colors, widthFactor: 0.5, height: EnvoySpacing.space3),
        const SizedBox(height: EnvoySpacing.space3),
        EnvoyCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _skeletonBar(
                colors,
                widthFactor: 0.4,
                height: EnvoySpacing.space3,
              ),
              const SizedBox(height: EnvoySpacing.space2),
              _skeletonBar(
                colors,
                widthFactor: 0.7,
                height: EnvoySpacing.space2,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _policySection(AgentControlsData data, EnvoyColors colors) {
    final categoriesWithRules = {for (final r in data.rules) r.actionCategory};
    final missingCategories = PolicyRuleActionCategory.values
        .where((category) => !categoriesWithRules.contains(category))
        .toList();
    final addingRule = _editorOpen && _editingRuleId == null;
    final children = <Widget>[
      Row(
        children: [
          Expanded(
            child: Text(
              AppStrings.policyRulesHeading,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
          if (!_editorOpen) ...[
            const SizedBox(width: EnvoySpacing.space2),
            EnvoyButton(
              variant: EnvoyButtonVariant.secondary,
              label: AppStrings.addRuleAction,
              icon: Icons.add,
              onPressed: (_saving || _offline) ? null : _startAddingRule,
            ),
          ],
        ],
      ),
      const SizedBox(height: EnvoySpacing.space3),
    ];
    if (addingRule) {
      children.add(_policyEditor(colors));
      children.add(const SizedBox(height: EnvoySpacing.space4));
    }
    if (data.rules.isEmpty && !addingRule) {
      children.add(
        Text(
          AppStrings.noPolicyRulesHeading,
          style: EnvoyTypography.label.copyWith(color: colors.onSurfaceVariant),
        ),
      );
      children.add(const SizedBox(height: EnvoySpacing.space3));
    }
    for (final rule in data.rules) {
      if (_editorOpen && _editingRuleId == rule.id) {
        children.add(_policyEditor(colors));
      } else {
        children.add(_ruleCard(rule, data, colors));
      }
      children.add(const SizedBox(height: EnvoySpacing.space3));
    }
    if (missingCategories.isNotEmpty) {
      children.add(_missingRuleRows(missingCategories, colors));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    );
  }

  Widget _ruleCard(
    PolicyRule rule,
    AgentControlsData data,
    EnvoyColors colors,
  ) {
    final canEdit = !_saving && !_offline && !_editorOpen;
    return EnvoyCard(
      variant: EnvoyCardVariant.interactive,
      semanticLabel: AppStrings.editRuleAction,
      borderColor: colors.outline,
      borderOpacity: EnvoyOpacity.borderStrong,
      onTap: canEdit ? () => _startEditingRule(rule) : null,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _categoryLabel(rule.actionCategory),
                  style: EnvoyTypography.label.copyWith(
                    color: colors.onSurface,
                  ),
                ),
                const SizedBox(height: EnvoySpacing.space1),
                Text(
                  AppStrings.policyScopeCaption(_scopeLabel(rule, data)),
                  style: EnvoyTypography.caption.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: EnvoySpacing.space3),
          EnvoyPill(
            label: _effectLabel(rule.effect),
            tone: switch (rule.effect) {
              PolicyRuleEffect.allow => EnvoyPillTone.success,
              PolicyRuleEffect.deny => EnvoyPillTone.danger,
              PolicyRuleEffect.approvalRequired => EnvoyPillTone.warning,
            },
          ),
        ],
      ),
    );
  }

  /// Deny-by-default stated once concisely beside each category with no
  /// saved rule (docs/Envoy/screens/06-agent-controls.md Design note).
  Widget _missingRuleRows(
    List<PolicyRuleActionCategory> missing,
    EnvoyColors colors,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < missing.length; i++) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.shield_outlined,
                size: EnvoySpacing.iconSm,
                color: colors.warning700,
              ),
              const SizedBox(width: EnvoySpacing.space2),
              Expanded(
                child: Text(
                  AppStrings.noRuleForCategory(_categoryLabel(missing[i])),
                  style: EnvoyTypography.caption.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          if (i < missing.length - 1)
            const SizedBox(height: EnvoySpacing.space2),
        ],
      ],
    );
  }

  Widget _policyEditor(EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
    final friendships = ref.watch(friendshipsProvider).value;
    final groups = ref.watch(friendGroupsProvider).value ?? const [];
    final myId = friendships?.myAccountId;
    final activeFriends = (friendships?.friendships ?? const [])
        .where((f) => f.status == FriendshipStatus.active)
        .toList();
    String friendIdOf(ListFriendshipsResponseItem f) =>
        f.accountAId == myId ? f.accountBId : f.accountAId;

    return EnvoyCard(
      borderColor: colors.lagoon500,
      borderOpacity: 1,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _editingRuleId == null
                      ? AppStrings.policyEditorHeading
                      : AppStrings.policyEditorEditHeading,
                  style: textTheme.headlineSmall,
                ),
              ),
              const SizedBox(width: EnvoySpacing.space2),
              EnvoyButton(
                variant: EnvoyButtonVariant.tertiary,
                label: AppStrings.cancelRuleEditAction,
                onPressed: _saving ? null : _resetEditor,
              ),
            ],
          ),
          const SizedBox(height: EnvoySpacing.space3),
          Text(
            AppStrings.policyCategoryLegend,
            style: EnvoyTypography.label.copyWith(color: colors.onSurface),
          ),
          RadioGroup<PolicyRuleActionCategory>(
            groupValue: _category,
            onChanged: (value) {
              if (value == null || _saving || _offline) return;
              setState(() {
                _category = value;
                _editorDirty = true;
              });
            },
            child: Wrap(
              spacing: EnvoySpacing.space2,
              runSpacing: EnvoySpacing.space2,
              children: [
                for (final category in PolicyRuleActionCategory.values)
                  _OptionPill<PolicyRuleActionCategory>(
                    value: category,
                    label: _categoryLabel(category),
                    selected: _category == category,
                    enabled: !_saving && !_offline,
                    onTap: () => setState(() {
                      _category = category;
                      _editorDirty = true;
                    }),
                  ),
              ],
            ),
          ),
          const SizedBox(height: EnvoySpacing.space2),
          Text(
            AppStrings.policyScopeLegend,
            style: EnvoyTypography.label.copyWith(color: colors.onSurface),
          ),
          RadioGroup<PolicyRuleScopeType>(
            groupValue: _scopeType,
            onChanged: (value) {
              if (value == null || _saving || _offline) return;
              setState(() {
                _scopeType = value;
                _editorDirty = true;
                if (value != PolicyRuleScopeType.friend) {
                  _scopeAccountId = null;
                }
                if (value != PolicyRuleScopeType.friendGroup) {
                  _scopeFriendGroupId = null;
                }
              });
            },
            child: Wrap(
              spacing: EnvoySpacing.space2,
              runSpacing: EnvoySpacing.space2,
              children: [
                for (final scope in PolicyRuleScopeType.values)
                  _OptionPill<PolicyRuleScopeType>(
                    value: scope,
                    label: switch (scope) {
                      PolicyRuleScopeType.friend => AppStrings.scopeFriend,
                      PolicyRuleScopeType.friendGroup =>
                        AppStrings.scopeFriendGroup,
                      PolicyRuleScopeType.allFriends =>
                        AppStrings.scopeAllFriends,
                    },
                    selected: _scopeType == scope,
                    enabled: !_saving && !_offline,
                    onTap: () => setState(() {
                      _scopeType = scope;
                      _editorDirty = true;
                      if (scope != PolicyRuleScopeType.friend) {
                        _scopeAccountId = null;
                      }
                      if (scope != PolicyRuleScopeType.friendGroup) {
                        _scopeFriendGroupId = null;
                      }
                    }),
                  ),
              ],
            ),
          ),
          if (_scopeType == PolicyRuleScopeType.friend) ...[
            const SizedBox(height: EnvoySpacing.space2),
            if (activeFriends.isEmpty)
              Text(
                AppStrings.noActiveFriendsForPolicy,
                style: EnvoyTypography.body.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              )
            else
              DropdownButtonFormField<String>(
                key: const ValueKey('policy-scope-friend'),
                initialValue: _scopeAccountId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: AppStrings.policyScopeFriendHint,
                ),
                items: [
                  for (final f in activeFriends)
                    DropdownMenuItem(
                      value: friendIdOf(f),
                      child: Text(f.counterpartDisplayName),
                    ),
                ],
                onChanged: (_saving || _offline)
                    ? null
                    : (value) => setState(() {
                        _scopeAccountId = value;
                        _editorDirty = true;
                        _fieldError = null;
                      }),
              ),
          ],
          if (_scopeType == PolicyRuleScopeType.friendGroup) ...[
            const SizedBox(height: EnvoySpacing.space2),
            if (groups.isEmpty)
              Text(
                AppStrings.noFriendGroupsForPolicy,
                style: EnvoyTypography.body.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              )
            else
              DropdownButtonFormField<String>(
                key: const ValueKey('policy-scope-group'),
                initialValue: _scopeFriendGroupId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: AppStrings.policyScopeGroupHint,
                ),
                items: [
                  for (final g in groups)
                    DropdownMenuItem(value: g.id, child: Text(g.name)),
                ],
                onChanged: (_saving || _offline)
                    ? null
                    : (value) => setState(() {
                        _scopeFriendGroupId = value;
                        _editorDirty = true;
                        _fieldError = null;
                      }),
              ),
          ],
          const SizedBox(height: EnvoySpacing.space3),
          Text(
            AppStrings.policyEffectLegend,
            style: EnvoyTypography.label.copyWith(color: colors.onSurface),
          ),
          RadioGroup<PolicyRuleEffect>(
            groupValue: _effect,
            onChanged: (value) {
              if (value == null || _saving || _offline) return;
              setState(() {
                _effect = value;
                _editorDirty = true;
              });
            },
            child: Wrap(
              spacing: EnvoySpacing.space2,
              runSpacing: EnvoySpacing.space2,
              children: [
                for (final effect in PolicyRuleEffect.values)
                  _OptionPill<PolicyRuleEffect>(
                    value: effect,
                    label: _effectLabel(effect),
                    selected: _effect == effect,
                    enabled: !_saving && !_offline,
                    onTap: () => setState(() {
                      _effect = effect;
                      _editorDirty = true;
                    }),
                  ),
              ],
            ),
          ),
          const SizedBox(height: EnvoySpacing.space2),
          Text(
            AppStrings.narrowerScopeWinsNote,
            style: EnvoyTypography.caption.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _limitsAndResponseSection(EnvoyColors colors) {
    final amountField = EnvoyInputField(
      label: AppStrings.spendLimitLabel,
      fieldKey: const ValueKey('spend-limit-amount'),
      controller: _spendAmount,
      enabled: !_saving && !_offline,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      autocorrect: false,
      hintText: AppStrings.spendAmountHint,
    );
    final currencyField = EnvoyInputField(
      label: AppStrings.spendCurrencyLabel,
      fieldKey: const ValueKey('spend-limit-currency'),
      controller: _spendCurrency,
      enabled: !_saving && !_offline,
      autocorrect: false,
      hintText: AppStrings.currencyHint,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          AppStrings.limitsAndResponseHeading,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: EnvoySpacing.space4),
        Text(
          AppStrings.spendLimitHeading,
          style: EnvoyTypography.label.copyWith(color: colors.onSurface),
        ),
        const SizedBox(height: EnvoySpacing.space2),
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth < EnvoySizes.motionPanelMaxWidth) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  amountField,
                  const SizedBox(height: EnvoySpacing.space3),
                  currencyField,
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 2, child: amountField),
                const SizedBox(width: EnvoySpacing.space3),
                Expanded(child: currencyField),
              ],
            );
          },
        ),
        const SizedBox(height: EnvoySpacing.space2),
        Text(
          AppStrings.spendLimitHint,
          style: EnvoyTypography.caption.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: EnvoySpacing.space4),
        EnvoyInputField(
          label: AppStrings.responseDesignLabel,
          fieldKey: const ValueKey('response-design'),
          controller: _responseDesign,
          enabled: !_saving && !_offline,
          autocorrect: false,
          hintText: AppStrings.responseDesignHint,
          maxLines: 3,
        ),
        const SizedBox(height: EnvoySpacing.space2),
        Text(
          AppStrings.responseDesignNote,
          style: EnvoyTypography.caption.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _connectedSection(AgentControlsData data, EnvoyColors colors) {
    String providerLabel(ConnectedAccountProvider provider) =>
        _providerLabel(provider);
    (String, EnvoyPillTone) statusPill(ConnectedAccountStatus status) =>
        switch (status) {
          ConnectedAccountStatus.connected => (
            AppStrings.connectedStatus,
            EnvoyPillTone.success,
          ),
          ConnectedAccountStatus.revoked => (
            AppStrings.revokedStatus,
            EnvoyPillTone.danger,
          ),
          ConnectedAccountStatus.expired => (
            AppStrings.expiredStatus,
            EnvoyPillTone.warning,
          ),
        };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final heading = Text(
              AppStrings.connectedAccountsHeading,
              style: Theme.of(context).textTheme.headlineSmall,
            );
            final tag = Text(
              AppStrings.connectedAccountsTag,
              style: EnvoyTypography.caption.copyWith(
                color: colors.onSurfaceVariant,
              ),
            );
            if (constraints.maxWidth < EnvoySizes.motionPanelMaxWidth) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  heading,
                  const SizedBox(height: EnvoySpacing.space1),
                  tag,
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: heading),
                const SizedBox(width: EnvoySpacing.space2),
                tag,
              ],
            );
          },
        ),
        const SizedBox(height: EnvoySpacing.space4),
        if (data.connectedAccounts.isEmpty) ...[
          Text(
            AppStrings.noConnectedAccounts,
            style: EnvoyTypography.body.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: EnvoySpacing.space4),
        ] else ...[
          for (var i = 0; i < data.connectedAccounts.length; i++) ...[
            _connectedAccountRow(
              data.connectedAccounts[i],
              colors,
              providerLabel,
              statusPill,
            ),
            if (i < data.connectedAccounts.length - 1)
              const SizedBox(height: EnvoySpacing.space2),
          ],
          const SizedBox(height: EnvoySpacing.space4),
        ],
        if (_disconnectError != null) ...[
          EnvoyFeedbackStrip(
            kind: EnvoyFeedbackKind.error,
            message: _disconnectError!,
          ),
          const SizedBox(height: EnvoySpacing.space3),
        ],
        Text(
          AppStrings.providerChoiceLegend,
          style: EnvoyTypography.label.copyWith(color: colors.onSurface),
        ),
        const SizedBox(height: EnvoySpacing.space2),
        RadioGroup<ConnectedAccountProvider>(
          groupValue: _provider,
          onChanged: (value) {
            if (value == null || _connecting || _offline) return;
            setState(() {
              _provider = value;
              _connectError = null;
              _connectNotice = null;
              _connectSetupError = false;
            });
          },
          child: Row(
            children: [
              for (final provider in ConnectedAccountProvider.values) ...[
                if (provider != ConnectedAccountProvider.values.first)
                  const SizedBox(width: EnvoySpacing.space2),
                Expanded(
                  child: _OptionPill<ConnectedAccountProvider>(
                    value: provider,
                    label: providerLabel(provider),
                    selected: _provider == provider,
                    enabled: !_connecting && !_offline,
                    onTap: () => setState(() {
                      _provider = provider;
                      _connectError = null;
                      _connectNotice = null;
                      _connectSetupError = false;
                    }),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: EnvoySpacing.space3),
        EnvoyButton(
          variant: EnvoyButtonVariant.secondary,
          label: _connecting
              ? AppStrings.connectingAccount
              : AppStrings.connectAccountAction,
          expand: true,
          loading: _connecting,
          onPressed: (_connecting || _offline) ? null : _connect,
        ),
        if (_connectNotice != null) ...[
          const SizedBox(height: EnvoySpacing.space3),
          EnvoyFeedbackStrip(
            kind: EnvoyFeedbackKind.info,
            message: _connectNotice!,
          ),
        ],
        if (_connectError != null) ...[
          const SizedBox(height: EnvoySpacing.space3),
          EnvoyFeedbackStrip(
            kind: EnvoyFeedbackKind.error,
            message: _connectError!,
            onRetry: (_connecting || _connectSetupError) ? null : _connect,
          ),
        ],
      ],
    );
  }

  Widget _connectedAccountRow(
    ListConnectedAccountsResponseItem account,
    EnvoyColors colors,
    String Function(ConnectedAccountProvider) providerLabel,
    (String, EnvoyPillTone) Function(ConnectedAccountStatus) statusPill,
  ) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(EnvoyRadii.sm),
        border: Border.all(
          color: colors.outline.withValues(alpha: EnvoyOpacity.borderStrong),
          width: EnvoyStroke.hairline,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(EnvoySpacing.space3),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    providerLabel(account.provider),
                    style: EnvoyTypography.label.copyWith(
                      color: colors.onSurface,
                    ),
                  ),
                  const SizedBox(height: EnvoySpacing.space1),
                  Text(
                    AppStrings.connectedAccountCaption(
                      account.providerAccountLabel,
                      statusPill(account.status).$1,
                    ),
                    style: EnvoyTypography.caption.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (account.status == ConnectedAccountStatus.connected) ...[
              const SizedBox(width: EnvoySpacing.space2),
              OutlinedButton(
                onPressed: (_disconnectBusyId == account.id || _offline)
                    ? null
                    : () => _disconnect(account),
                style: OutlinedButton.styleFrom(
                  backgroundColor: colors.surfaceVariant,
                  foregroundColor: colors.danger,
                  side: BorderSide(
                    color: colors.outline,
                    width: EnvoyStroke.hairline,
                  ),
                  minimumSize: const Size(
                    EnvoySpacing.controlTouchMin,
                    EnvoySpacing.controlTouchMin,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: EnvoySpacing.space3,
                    vertical: EnvoySpacing.space1,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(EnvoyRadii.sm),
                  ),
                  textStyle: EnvoyTypography.caption,
                ),
                child: Text(
                  _disconnectBusyId == account.id
                      ? AppStrings.sheetBusy
                      : AppStrings.disconnectAccountAction,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Compact Stitch option pill: a visible 44px radio option on the
/// surface fill with an outline border and a primary-container tint
/// plus lagoon-500 border when selected (NFR-027, branding.md
/// Accessibility: visible radio options for a few choices).
class _OptionPill<T> extends StatelessWidget {
  const _OptionPill({
    required this.value,
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final T value;
  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    final radius = BorderRadius.circular(EnvoyRadii.sm);
    final borderColor = !enabled
        ? colors.outline.withValues(alpha: EnvoyOpacity.disabled)
        : selected
        ? colors.lagoon500
        : colors.outline;
    final background = selected
        ? colors.primaryContainer.withValues(alpha: EnvoyOpacity.borderSubtle)
        : colors.surface;
    return Material(
      color: background,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: borderColor, width: EnvoyStroke.hairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: radius,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: EnvoySpacing.controlTouchMin,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: EnvoySpacing.space2,
              vertical: EnvoySpacing.space2,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Radio<T>(
                  value: value,
                  enabled: enabled,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                ),
                const SizedBox(width: EnvoySpacing.space1),
                Flexible(
                  child: Text(
                    label,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: EnvoyTypography.label.copyWith(
                      color: enabled ? colors.onSurface : colors.neutral500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
