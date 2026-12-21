// Screen 06: Agent Controls — route `/agent-controls`
// (docs/Envoy/screens/06-agent-controls.md). Visual Focus: Owner
// controls form owns the screen; missing permission defaults to
// deny is stated beside every category with no rule. REAL form
// region wired to C-032..C-036 (policy by category x
// relationship/group, response design) and C-005 (spend limit),
// with conflict/missing-permission errors surfaced; connected
// accounts wired to C-044..C-046 (connect via C-045; the server
// endpoint lands in Phase 4, failures surface contract errors —
// never fake success). Server state in `agentControlsProvider`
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

  // Policy editor draft.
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

  // Connected accounts.
  ConnectedAccountProvider _provider = ConnectedAccountProvider.google;
  final TextEditingController _authCode = TextEditingController();
  bool _connecting = false;
  String? _connectError;
  String? _connectFieldError;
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
    _authCode.dispose();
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

  void _startEditingRule(PolicyRule rule) {
    setState(() {
      _editingRuleId = rule.id;
      _category = rule.actionCategory;
      _scopeType = rule.scopeType;
      _scopeAccountId = rule.scopeAccountId;
      _scopeFriendGroupId = rule.scopeFriendGroupId;
      _effect = rule.effect;
      _editorDirty = true;
      _saveError = null;
      _fieldError = null;
      _screenMessage = null;
    });
  }

  void _resetEditor() {
    setState(() {
      _editingRuleId = null;
      _category = PolicyRuleActionCategory.messaging;
      _scopeType = PolicyRuleScopeType.allFriends;
      _effect = PolicyRuleEffect.approvalRequired;
      _scopeAccountId = null;
      _scopeFriendGroupId = null;
      _editorDirty = false;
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
    if (_scopeType == PolicyRuleScopeType.friend &&
        (_scopeAccountId == null || _editorDirty)) {
      if (_scopeAccountId == null) {
        setState(() => _fieldError = AppStrings.policyScopeRequired);
        return;
      }
    }
    if (_scopeType == PolicyRuleScopeType.friendGroup &&
        _scopeFriendGroupId == null) {
      setState(() => _fieldError = AppStrings.policyScopeRequired);
      return;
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
    final ruleDirty = _editorDirty;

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
        _editorDirty = false;
        _editingRuleId = null;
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

  Future<void> _connect() async {
    if (_connecting || _offline) return;
    final code = _authCode.text.trim();
    if (code.isEmpty) {
      setState(() => _connectFieldError = AppStrings.authCodeRequired);
      return;
    }
    setState(() {
      _connecting = true;
      _connectError = null;
      _connectFieldError = null;
      _screenMessage = null;
    });
    try {
      await ref
          .read(agentControlsProvider.notifier)
          .connectAccount(_provider, code);
      if (!mounted) return;
      setState(() {
        _connecting = false;
        _offlineOverride = false;
        _screenMessage = AppStrings.connectDone;
      });
      _authCode.clear();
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
        // Surface the contract error; never fake success while
        // the C-045 server endpoint is pending (Phase 4).
        _connectError = error.message.isEmpty
            ? AppStrings.connectError
            : '${AppStrings.connectError} ${error.message}';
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

  Widget _initialLoading(EnvoyColors colors) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: EnvoySpacing.space8),
      child: Column(
        children: [
          CircularProgressIndicator(
            strokeWidth: EnvoyFocus.ringWidth,
            color: colors.primary,
          ),
          const SizedBox(height: EnvoySpacing.space3),
          Text(
            AppStrings.controlsLoading,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(String title, {String? trailing}) {
    final colors = context.envoyColors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.headlineSmall),
        ),
        if (trailing != null) ...[
          const SizedBox(width: EnvoySpacing.space2),
          Text(
            trailing,
            style: EnvoyTypography.caption.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }

  Widget _policySection(AgentControlsData data, EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
    final friendships = ref.watch(friendshipsProvider).value;
    final groups = ref.watch(friendGroupsProvider).value ?? const [];
    final myId = friendships?.myAccountId;
    final activeFriends = (friendships?.friendships ?? const [])
        .where((f) => f.status == FriendshipStatus.active)
        .toList();
    String friendIdOf(ListFriendshipsResponseItem f) =>
        f.accountAId == myId ? f.accountBId : f.accountAId;

    final categoriesWithRules = {for (final r in data.rules) r.actionCategory};
    final missingCategories = PolicyRuleActionCategory.values
        .where((category) => !categoriesWithRules.contains(category))
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionHeader(
          AppStrings.policyRulesHeading,
          trailing: AppStrings.policyRulesTapHint,
        ),
        const SizedBox(height: EnvoySpacing.space3),
        if (data.rules.isEmpty) ...[
          EnvoyCard(
            borderColor: colors.outline,
            borderOpacity: EnvoyOpacity.borderStrong,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppStrings.noPolicyRulesHeading,
                  style: EnvoyTypography.label.copyWith(
                    color: colors.onSurface,
                  ),
                ),
                const SizedBox(height: EnvoySpacing.space2),
                Text(
                  AppStrings.noPolicyRulesBody,
                  style: EnvoyTypography.body.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: EnvoySpacing.space3),
        ],
        for (final rule in data.rules) ...[
          EnvoyCard(
            variant: EnvoyCardVariant.interactive,
            semanticLabel: AppStrings.editRuleAction,
            borderColor: colors.outline,
            borderOpacity: EnvoyOpacity.borderStrong,
            onTap: (_saving || _offline) ? null : () => _startEditingRule(rule),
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
          ),
          const SizedBox(height: EnvoySpacing.space3),
        ],
        // Deny-by-default stated beside every category with no rule.
        if (missingCategories.isNotEmpty) ...[
          EnvoyCard(
            borderColor: colors.outline,
            borderOpacity: EnvoyOpacity.borderStrong,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < missingCategories.length; i++) ...[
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
                          AppStrings.noRuleForCategory(
                            _categoryLabel(missingCategories[i]),
                          ),
                          style: EnvoyTypography.caption.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (i < missingCategories.length - 1)
                    const SizedBox(height: EnvoySpacing.space2),
                ],
              ],
            ),
          ),
          const SizedBox(height: EnvoySpacing.space3),
        ],
        EnvoyCard(
          borderColor: colors.outline,
          borderOpacity: EnvoyOpacity.borderStrong,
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
                  EnvoyPill(
                    label: AppStrings.policyEditingPill(
                      _categoryLabel(_category),
                    ),
                    tone: EnvoyPillTone.primary,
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
              if (_editingRuleId != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: EnvoyButton(
                    variant: EnvoyButtonVariant.tertiary,
                    label: AppStrings.cancelEditGroup,
                    onPressed: (_saving || _offline) ? null : _resetEditor,
                  ),
                ),
            ],
          ),
        ),
      ],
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
    return EnvoyCard(
      borderColor: colors.outline,
      borderOpacity: EnvoyOpacity.borderStrong,
      child: Column(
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
          Text(
            AppStrings.responseDesignHeading,
            style: EnvoyTypography.label.copyWith(color: colors.onSurface),
          ),
          const SizedBox(height: EnvoySpacing.space2),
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
      ),
    );
  }

  Widget _connectedSection(AgentControlsData data, EnvoyColors colors) {
    String providerLabel(ConnectedAccountProvider provider) =>
        provider == ConnectedAccountProvider.google
        ? AppStrings.providerGoogle
        : AppStrings.providerMicrosoft;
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

    return EnvoyCard(
      borderColor: colors.outline,
      borderOpacity: EnvoyOpacity.borderStrong,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  AppStrings.connectedAccountsHeading,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
              const SizedBox(width: EnvoySpacing.space2),
              Text(
                AppStrings.connectedAccountsCaption,
                style: EnvoyTypography.caption.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: EnvoySpacing.space3),
          Text(
            AppStrings.connectedAccountsBody,
            style: EnvoyTypography.caption.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: EnvoySpacing.space4),
          if (data.connectedAccounts.isEmpty)
            Text(
              AppStrings.noConnectedAccounts,
              style: EnvoyTypography.body.copyWith(
                color: colors.onSurfaceVariant,
              ),
            )
          else
            for (final account in data.connectedAccounts) ...[
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(EnvoyRadii.sm),
                  border: Border.all(
                    color: colors.outline.withValues(
                      alpha: EnvoyOpacity.borderStrong,
                    ),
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
                      if (account.status ==
                          ConnectedAccountStatus.connected) ...[
                        const SizedBox(width: EnvoySpacing.space2),
                        OutlinedButton(
                          onPressed:
                              (_disconnectBusyId == account.id || _offline)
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
                              borderRadius: BorderRadius.circular(
                                EnvoyRadii.sm,
                              ),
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
              ),
              const SizedBox(height: EnvoySpacing.space2),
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
              setState(() => _provider = value);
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
                      onTap: () => setState(() => _provider = provider),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: EnvoySpacing.space3),
          EnvoyInputField(
            label: AppStrings.authCodeLabel,
            fieldKey: const ValueKey('connected-auth-code'),
            controller: _authCode,
            enabled: !_connecting && !_offline,
            autocorrect: false,
            hintText: AppStrings.authCodeHint,
            errorText: _connectFieldError,
            maxLines: 2,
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
          if (_connectError != null) ...[
            const SizedBox(height: EnvoySpacing.space3),
            EnvoyFeedbackStrip(
              kind: EnvoyFeedbackKind.error,
              message: _connectError!,
              onRetry: _connecting ? null : _connect,
            ),
          ],
        ],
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
