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
    final textTheme = Theme.of(context).textTheme;
    final async = ref.watch(agentControlsProvider);
    final data = async.value;
    if (data != null && !_formSeeded) _seedForm(data);
    final sessionExpired =
        async.error is EnvoyApiException &&
        (async.error as EnvoyApiException).isUnauthorized;
    final loadFailed = async.hasError && data == null;
    final offlineInitialLoad = loadFailed && _offline;

    return ShellScaffold(
      title: AppStrings.agentControlsTitle,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_screenMessage != null) ...[
            InlineFeedback(
              kind: InlineFeedbackKind.success,
              message: _screenMessage!,
            ),
            shellSectionGap,
          ],
          if (_offline) ...[
            InlineFeedback(
              kind: InlineFeedbackKind.warning,
              message: AppStrings.controlsOfflineBanner,
              onRetry: async.isLoading ? null : _reload,
            ),
            shellSectionGap,
          ],
          if (_fieldError != null) ...[
            InlineFeedback(
              kind: InlineFeedbackKind.error,
              message: _fieldError!,
            ),
            shellSectionGap,
          ],
          if (sessionExpired)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InlineFeedback(
                  kind: InlineFeedbackKind.error,
                  message: AppStrings.sessionExpired,
                ),
                const SizedBox(height: EnvoySpacing.space3),
                FilledButton(
                  onPressed: () => context.go(AppRoutes.signIn),
                  child: const Text(AppStrings.goToSignIn),
                ),
              ],
            )
          else if (async.isLoading && data == null)
            Padding(
              padding: const EdgeInsets.symmetric(
                vertical: EnvoySpacing.space8,
              ),
              child: Column(
                children: [
                  CircularProgressIndicator(
                    strokeWidth: EnvoyFocus.ringWidth,
                    color: colors.lagoon700,
                  ),
                  const SizedBox(height: EnvoySpacing.space3),
                  Text(AppStrings.controlsLoading, style: textTheme.bodyMedium),
                ],
              ),
            )
          else if (offlineInitialLoad)
            const SizedBox.shrink()
          else if (loadFailed)
            InlineFeedback(
              kind: InlineFeedbackKind.error,
              message: AppStrings.controlsLoadError,
              onRetry: _reload,
            )
          else if (data != null) ...[
            _policySection(data, colors),
            shellSectionGap,
            _spendSection(colors),
            shellSectionGap,
            _responseSection(colors),
            shellSectionGap,
            if (_saveError != null) ...[
              InlineFeedback(
                kind: InlineFeedbackKind.error,
                message: _saveError!,
                onRetry: _saving ? null : () => _saveControls(data),
              ),
              const SizedBox(height: EnvoySpacing.space3),
            ],
            FilledButton(
              onPressed: (_saving || _offline)
                  ? null
                  : () => _saveControls(data),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (_saving) ...[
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
                      _saving
                          ? AppStrings.savingControls
                          : AppStrings.saveControlsAction,
                      overflow: TextOverflow.ellipsis,
                      softWrap: false,
                    ),
                  ),
                ],
              ),
            ),
            shellSectionGap,
            _connectedSection(data, colors),
            shellSectionGap,
            DestinationList(
              links: const [
                (label: AppStrings.backToSessions, route: AppRoutes.sessions),
                (label: AppStrings.friendsTitle, route: AppRoutes.friends),
                (label: AppStrings.memoryTitle, route: AppRoutes.memory),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _sectionHeading(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: EnvoySpacing.space3),
      child: Text(text, style: Theme.of(context).textTheme.headlineSmall),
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionHeading(AppStrings.policyRulesHeading),
        if (data.rules.isEmpty)
          EnvoyCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppStrings.noPolicyRulesHeading,
                  style: textTheme.titleSmall,
                ),
                const SizedBox(height: EnvoySpacing.space2),
                Text(
                  AppStrings.noPolicyRulesBody,
                  style: textTheme.bodyMedium?.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          )
        else
          for (final rule in data.rules) ...[
            EnvoyCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _categoryLabel(rule.actionCategory),
                          style: textTheme.labelLarge,
                        ),
                      ),
                      StatusPill(
                        label: _effectLabel(rule.effect),
                        icon: switch (rule.effect) {
                          PolicyRuleEffect.allow => Icons.check_circle_outline,
                          PolicyRuleEffect.deny => Icons.block,
                          PolicyRuleEffect.approvalRequired =>
                            Icons.help_outline,
                        },
                        background: switch (rule.effect) {
                          PolicyRuleEffect.allow => colors.success100,
                          PolicyRuleEffect.deny => colors.danger100,
                          PolicyRuleEffect.approvalRequired =>
                            colors.warning100,
                        },
                        foreground: switch (rule.effect) {
                          PolicyRuleEffect.allow => colors.success900,
                          PolicyRuleEffect.deny => colors.danger900,
                          PolicyRuleEffect.approvalRequired =>
                            colors.warning900,
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: EnvoySpacing.space1),
                  Text(_scopeLabel(rule, data), style: textTheme.bodySmall),
                  const SizedBox(height: EnvoySpacing.space2),
                  OutlinedButton(
                    onPressed: (_saving || _offline)
                        ? null
                        : () => _startEditingRule(rule),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(
                        EnvoySpacing.controlTouchMin,
                        EnvoySpacing.controlPrimary,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(EnvoyRadii.md),
                      ),
                    ),
                    child: const Text(AppStrings.editRuleAction),
                  ),
                ],
              ),
            ),
            const SizedBox(height: EnvoySpacing.space3),
          ],
        // Deny-by-default beside every category with no rule.
        for (final category in PolicyRuleActionCategory.values)
          if (!categoriesWithRules.contains(category)) ...[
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
                    AppStrings.noRuleForCategory(_categoryLabel(category)),
                    style: textTheme.bodySmall?.copyWith(
                      color: colors.warning900,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: EnvoySpacing.space2),
          ],
        const SizedBox(height: EnvoySpacing.space3),
        EnvoyCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _editingRuleId == null
                    ? AppStrings.policyEditorHeading
                    : AppStrings.policyEditorEditHeading,
                style: textTheme.titleSmall,
              ),
              const SizedBox(height: EnvoySpacing.space3),
              Text(AppStrings.policyCategoryLegend, style: textTheme.bodySmall),
              RadioGroup<PolicyRuleActionCategory>(
                groupValue: _category,
                onChanged: (value) {
                  if (value == null || _saving || _offline) return;
                  setState(() {
                    _category = value;
                    _editorDirty = true;
                  });
                },
                child: Column(
                  children: [
                    for (final category in PolicyRuleActionCategory.values)
                      RadioListTile<PolicyRuleActionCategory>(
                        value: category,
                        enabled: !_saving && !_offline,
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text(
                          _categoryLabel(category),
                          style: textTheme.labelLarge,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: EnvoySpacing.space2),
              Text(AppStrings.policyScopeLegend, style: textTheme.bodySmall),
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
                child: Column(
                  children: [
                    RadioListTile<PolicyRuleScopeType>(
                      value: PolicyRuleScopeType.friend,
                      enabled: !_saving && !_offline,
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(
                        AppStrings.scopeFriend,
                        style: textTheme.labelLarge,
                      ),
                    ),
                    RadioListTile<PolicyRuleScopeType>(
                      value: PolicyRuleScopeType.friendGroup,
                      enabled: !_saving && !_offline,
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(
                        AppStrings.scopeFriendGroup,
                        style: textTheme.labelLarge,
                      ),
                    ),
                    RadioListTile<PolicyRuleScopeType>(
                      value: PolicyRuleScopeType.allFriends,
                      enabled: !_saving && !_offline,
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(
                        AppStrings.scopeAllFriends,
                        style: textTheme.labelLarge,
                      ),
                    ),
                  ],
                ),
              ),
              if (_scopeType == PolicyRuleScopeType.friend) ...[
                const SizedBox(height: EnvoySpacing.space2),
                if (activeFriends.isEmpty)
                  Text(
                    AppStrings.noActiveFriendsForPolicy,
                    style: textTheme.bodyMedium?.copyWith(
                      color: colors.textSecondary,
                    ),
                  )
                else
                  DropdownButtonFormField<String>(
                    key: const ValueKey('policy-scope-friend'),
                    initialValue: _scopeAccountId,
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
                    style: textTheme.bodyMedium?.copyWith(
                      color: colors.textSecondary,
                    ),
                  )
                else
                  DropdownButtonFormField<String>(
                    key: const ValueKey('policy-scope-group'),
                    initialValue: _scopeFriendGroupId,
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
              Text(AppStrings.policyEffectLegend, style: textTheme.bodySmall),
              RadioGroup<PolicyRuleEffect>(
                groupValue: _effect,
                onChanged: (value) {
                  if (value == null || _saving || _offline) return;
                  setState(() {
                    _effect = value;
                    _editorDirty = true;
                  });
                },
                child: Column(
                  children: [
                    for (final effect in PolicyRuleEffect.values)
                      RadioListTile<PolicyRuleEffect>(
                        value: effect,
                        enabled: !_saving && !_offline,
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text(
                          _effectLabel(effect),
                          style: textTheme.labelLarge,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: EnvoySpacing.space2),
              Text(
                AppStrings.narrowerScopeWinsNote,
                style: textTheme.bodySmall,
              ),
              if (_editingRuleId != null)
                TextButton(
                  onPressed: (_saving || _offline) ? null : _resetEditor,
                  child: const Text(AppStrings.cancelEditGroup),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _spendSection(EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionHeading(AppStrings.spendLimitHeading),
        EnvoyCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const ValueKey('spend-limit-amount'),
                controller: _spendAmount,
                enabled: !_saving && !_offline,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: AppStrings.spendLimitLabel,
                ),
              ),
              const SizedBox(height: EnvoySpacing.space3),
              TextField(
                key: const ValueKey('spend-limit-currency'),
                controller: _spendCurrency,
                enabled: !_saving && !_offline,
                autocorrect: false,
                textCapitalization: TextCapitalization.characters,
                maxLength: 3,
                decoration: const InputDecoration(
                  labelText: AppStrings.spendCurrencyLabel,
                  counterText: '',
                ),
              ),
              const SizedBox(height: EnvoySpacing.space2),
              Text(
                AppStrings.spendLimitHint,
                style: textTheme.bodySmall?.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _responseSection(EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionHeading(AppStrings.responseDesignHeading),
        EnvoyCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const ValueKey('response-design'),
                controller: _responseDesign,
                enabled: !_saving && !_offline,
                minLines: 3,
                maxLines: 6,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: AppStrings.responseDesignLabel,
                  hintText: AppStrings.responseDesignHint,
                ),
              ),
              const SizedBox(height: EnvoySpacing.space2),
              Text(
                AppStrings.responseDesignNote,
                style: textTheme.bodySmall?.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _connectedSection(AgentControlsData data, EnvoyColors colors) {
    final textTheme = Theme.of(context).textTheme;
    String providerLabel(ConnectedAccountProvider provider) =>
        provider == ConnectedAccountProvider.google
        ? AppStrings.providerGoogle
        : AppStrings.providerMicrosoft;
    (String, IconData, Color, Color) statusPill(
      ConnectedAccountStatus status,
    ) => switch (status) {
      ConnectedAccountStatus.connected => (
        AppStrings.connectedStatus,
        Icons.check_circle_outline,
        colors.success100,
        colors.success900,
      ),
      ConnectedAccountStatus.revoked => (
        AppStrings.revokedStatus,
        Icons.block,
        colors.danger100,
        colors.danger900,
      ),
      ConnectedAccountStatus.expired => (
        AppStrings.expiredStatus,
        Icons.schedule,
        colors.warning100,
        colors.warning900,
      ),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionHeading(AppStrings.connectedAccountsHeading),
        EnvoyCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                AppStrings.connectedAccountsBody,
                style: textTheme.bodyMedium?.copyWith(
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: EnvoySpacing.space3),
              if (data.connectedAccounts.isEmpty)
                Text(
                  AppStrings.noConnectedAccounts,
                  style: textTheme.bodyMedium,
                )
              else
                for (final account in data.connectedAccounts) ...[
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${providerLabel(account.provider)} — ${account.providerAccountLabel}',
                              style: textTheme.labelLarge,
                            ),
                            const SizedBox(height: EnvoySpacing.space1),
                            Text(
                              MaterialLocalizations.of(context)
                                  .formatMediumDate(account.connectedAt),
                              style: textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: EnvoySpacing.space2),
                      StatusPill(
                        label: statusPill(account.status).$1,
                        icon: statusPill(account.status).$2,
                        background: statusPill(account.status).$3,
                        foreground: statusPill(account.status).$4,
                      ),
                    ],
                  ),
                  if (account.status == ConnectedAccountStatus.connected)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: (_disconnectBusyId == account.id || _offline)
                            ? null
                            : () => _disconnect(account),
                        child: Text(
                          _disconnectBusyId == account.id
                              ? AppStrings.sheetBusy
                              : AppStrings.disconnectAccountAction,
                        ),
                      ),
                    ),
                  const SizedBox(height: EnvoySpacing.space2),
                ],
              if (_disconnectError != null) ...[
                InlineFeedback(
                  kind: InlineFeedbackKind.error,
                  message: _disconnectError!,
                ),
                const SizedBox(height: EnvoySpacing.space3),
              ],
              Text(AppStrings.providerChoiceLegend, style: textTheme.bodySmall),
              RadioGroup<ConnectedAccountProvider>(
                groupValue: _provider,
                onChanged: (value) {
                  if (value == null || _connecting || _offline) return;
                  setState(() => _provider = value);
                },
                child: Column(
                  children: [
                    for (final provider in ConnectedAccountProvider.values)
                      RadioListTile<ConnectedAccountProvider>(
                        value: provider,
                        enabled: !_connecting && !_offline,
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text(
                          providerLabel(provider),
                          style: textTheme.labelLarge,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: EnvoySpacing.space2),
              TextField(
                key: const ValueKey('connected-auth-code'),
                controller: _authCode,
                enabled: !_connecting && !_offline,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: AppStrings.authCodeLabel,
                  hintText: AppStrings.authCodeHint,
                  errorText: _connectFieldError,
                ),
              ),
              const SizedBox(height: EnvoySpacing.space3),
              FilledButton(
                onPressed: (_connecting || _offline) ? null : _connect,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (_connecting) ...[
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
                        _connecting
                            ? AppStrings.connectingAccount
                            : AppStrings.connectAccountAction,
                        overflow: TextOverflow.ellipsis,
                        softWrap: false,
                      ),
                    ),
                  ],
                ),
              ),
              if (_connectError != null) ...[
                const SizedBox(height: EnvoySpacing.space3),
                InlineFeedback(
                  kind: InlineFeedbackKind.error,
                  message: _connectError!,
                  onRetry: _connecting ? null : _connect,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
