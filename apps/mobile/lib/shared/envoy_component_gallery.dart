// Design-system gallery: renders every Stitch DS component sheet
// (button, card, input-field, join-confirmation, modal, typography)
// plus the shared app shell in the current light or dark theme, as
// the app-side proof beside the Stitch component sheets.
// All values come from lib/theme/ tokens (NFR-027).

import 'package:flutter/material.dart';

import '../theme/envoy_tokens.dart';
import 'envoy_app_shell.dart';
import 'envoy_button.dart';
import 'envoy_card.dart';
import 'envoy_input_field.dart';
import 'envoy_pill.dart';

class EnvoyComponentGallery extends StatelessWidget {
  const EnvoyComponentGallery({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    return Material(
      color: colors.surface,
      child: SafeArea(
        child: SingleChildScrollView(
          key: const ValueKey('envoy-component-gallery-scroll'),
          padding: const EdgeInsets.all(EnvoySpacing.space4),
          child: Column(
            key: const ValueKey('envoy-component-gallery-content'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _GalleryHeading('Envoy design system'),
              const SizedBox(height: EnvoySpacing.space5),
              const _SectionLabel('Typography'),
              const SizedBox(height: EnvoySpacing.space2),
              const _TypographySheet(),
              const SizedBox(height: EnvoySpacing.space5),
              const _SectionLabel('Buttons'),
              const SizedBox(height: EnvoySpacing.space2),
              const _ButtonsSheet(),
              const SizedBox(height: EnvoySpacing.space5),
              const _SectionLabel('Cards'),
              const SizedBox(height: EnvoySpacing.space2),
              const _CardsSheet(),
              const SizedBox(height: EnvoySpacing.space5),
              const _SectionLabel('Input fields'),
              const SizedBox(height: EnvoySpacing.space2),
              const _InputFieldsSheet(),
              const SizedBox(height: EnvoySpacing.space5),
              const _SectionLabel('Pills'),
              const SizedBox(height: EnvoySpacing.space2),
              const _PillsSheet(),
              const SizedBox(height: EnvoySpacing.space5),
              const _SectionLabel('Join confirmation sheet'),
              const SizedBox(height: EnvoySpacing.space2),
              const _JoinConfirmationPreview(),
              const SizedBox(height: EnvoySpacing.space5),
              const _SectionLabel('Modal'),
              const SizedBox(height: EnvoySpacing.space2),
              const _ModalPreview(),
              const SizedBox(height: EnvoySpacing.space5),
              const _SectionLabel('App shell'),
              const SizedBox(height: EnvoySpacing.space2),
              const _ShellPreview(),
            ],
          ),
        ),
      ),
    );
  }
}

class _GalleryHeading extends StatelessWidget {
  const _GalleryHeading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    return Text(
      text,
      style: EnvoyTypography.display.copyWith(color: colors.onSurface),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    return Text(
      text,
      style: EnvoyTypography.label.copyWith(color: colors.onSurfaceVariant),
    );
  }
}

class _ComponentCaption extends StatelessWidget {
  const _ComponentCaption(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    return Text(
      text,
      style: EnvoyTypography.caption.copyWith(color: colors.onSurfaceVariant),
    );
  }
}

class _TypographySheet extends StatelessWidget {
  const _TypographySheet();

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    return Container(
      padding: const EdgeInsets.all(EnvoySpacing.space5),
      decoration: BoxDecoration(
        color: colors.surfaceVariant,
        borderRadius: BorderRadius.circular(EnvoyRadii.md),
        border: Border.all(color: colors.outline, width: EnvoyStroke.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Owner sessions',
            style: EnvoyTypography.display.copyWith(color: colors.onSurface),
          ),
          const SizedBox(height: EnvoySpacing.space4),
          Text(
            'Pending approvals',
            style: EnvoyTypography.title.copyWith(color: colors.onSurface),
          ),
          const SizedBox(height: EnvoySpacing.space4),
          Text(
            'Friday dinner with Maya & Sam',
            style: EnvoyTypography.heading.copyWith(color: colors.onSurface),
          ),
          const SizedBox(height: EnvoySpacing.space3),
          Text(
            'Your personal agent checked Maya\'s and Sam\'s availability for '
            'Friday at 7:30 PM and proposed two spots near Mission Dolores.',
            style: EnvoyTypography.body.copyWith(color: colors.onSurface),
          ),
          const SizedBox(height: EnvoySpacing.space4),
          Wrap(
            spacing: EnvoySpacing.space4,
            runSpacing: EnvoySpacing.space2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const EnvoyPill(
                label: 'Maya\'s Personal Agent',
                tone: EnvoyPillTone.primary,
              ),
              Text(
                'Disclosed agent message · 2m ago',
                style: EnvoyTypography.caption.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ButtonsSheet extends StatelessWidget {
  const _ButtonsSheet();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: EnvoySpacing.space4,
          runSpacing: EnvoySpacing.space4,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const _ComponentCaption('Primary'),
                const SizedBox(height: EnvoySpacing.space1),
                EnvoyButton(label: 'Confirm joining', onPressed: () {}),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const _ComponentCaption('Secondary'),
                const SizedBox(height: EnvoySpacing.space1),
                EnvoyButton(
                  label: 'Not now',
                  variant: EnvoyButtonVariant.secondary,
                  onPressed: () {},
                ),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const _ComponentCaption('Tertiary'),
                const SizedBox(height: EnvoySpacing.space1),
                EnvoyButton(
                  label: 'View action log',
                  variant: EnvoyButtonVariant.tertiary,
                  onPressed: () {},
                ),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const _ComponentCaption('Destructive'),
                const SizedBox(height: EnvoySpacing.space1),
                EnvoyButton(
                  label: 'Revoke access',
                  variant: EnvoyButtonVariant.destructive,
                  onPressed: () {},
                ),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const _ComponentCaption('Disabled'),
                const SizedBox(height: EnvoySpacing.space1),
                const EnvoyButton(label: 'Awaiting consent'),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const _ComponentCaption('With icon'),
                const SizedBox(height: EnvoySpacing.space1),
                EnvoyButton(
                  label: 'New session',
                  icon: Icons.add,
                  onPressed: () {},
                ),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const _ComponentCaption('Icon'),
                const SizedBox(height: EnvoySpacing.space1),
                EnvoyIconButton(
                  icon: Icons.close,
                  semanticLabel: 'Close dialog',
                  onPressed: () {},
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}

class _CardsSheet extends StatelessWidget {
  const _CardsSheet();

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EnvoyCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Calendar hold created',
                          style: EnvoyTypography.heading.copyWith(
                            color: colors.onSurface,
                          ),
                        ),
                        const SizedBox(height: EnvoySpacing.space1),
                        Text(
                          'Your Personal Agent · 10:24 AM',
                          style: EnvoyTypography.caption.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: EnvoySpacing.space2),
                  const EnvoyPill(
                    label: 'Completed',
                    icon: Icons.check_circle_outline,
                    tone: EnvoyPillTone.success,
                  ),
                ],
              ),
              const SizedBox(height: EnvoySpacing.space3),
              Text(
                'Tentative hold for Friday dinner at 7:30 PM with Maya and Sam.',
                style: EnvoyTypography.body.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: EnvoySpacing.space4),
        EnvoyCard(
          variant: EnvoyCardVariant.action,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const EnvoyPill(
                label: 'Approval required',
                icon: Icons.shield_outlined,
                tone: EnvoyPillTone.warning,
              ),
              const SizedBox(height: EnvoySpacing.space2),
              Text(
                'Reserve table (\$40 deposit)',
                style: EnvoyTypography.heading.copyWith(
                  color: colors.onSurface,
                ),
              ),
              const SizedBox(height: EnvoySpacing.space1),
              Text(
                'Exceeds \$25 auto-spend rule',
                style: EnvoyTypography.caption.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: EnvoySpacing.space3),
              Text(
                'Your Personal Agent requests approval to pay a \$40 '
                'refundable deposit for 3 guests.',
                style: EnvoyTypography.body.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: EnvoySpacing.space4),
              Row(
                children: [
                  Expanded(
                    child: EnvoyButton(
                      label: 'Decline',
                      variant: EnvoyButtonVariant.secondary,
                      onPressed: () {},
                    ),
                  ),
                  const SizedBox(width: EnvoySpacing.space3),
                  Expanded(
                    child: EnvoyButton(label: 'Approve \$40', onPressed: () {}),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: EnvoySpacing.space4),
        EnvoyCard(
          variant: EnvoyCardVariant.interactive,
          onTap: () {},
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Weekend hike logistics',
                      style: EnvoyTypography.heading.copyWith(
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right,
                    size: EnvoySpacing.iconSm,
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ),
              const SizedBox(height: EnvoySpacing.space2),
              Text(
                '2 friend agents coordinating trailhead time and carpool.',
                style: EnvoyTypography.body.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: EnvoySpacing.space4),
        EnvoyCard(
          variant: EnvoyCardVariant.interactive,
          highlighted: true,
          onTap: () {},
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Review proposed friend thread',
                      style: EnvoyTypography.heading.copyWith(
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.north_east,
                    size: EnvoySpacing.iconSm,
                    color: colors.onPrimaryContainer,
                  ),
                ],
              ),
              const SizedBox(height: EnvoySpacing.space2),
              Text(
                'Tap to confirm your personal agent joining this thread.',
                style: EnvoyTypography.body.copyWith(
                  color: colors.onPrimaryContainer,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _InputFieldsSheet extends StatelessWidget {
  const _InputFieldsSheet();

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        EnvoyInputField(
          label: 'Spend limit per action',
          hintText: 'e.g. \$25.00',
          supportingText:
              'Actions above this limit always pause for your approval.',
        ),
        SizedBox(height: EnvoySpacing.space5),
        EnvoyInputField(
          label: 'Email',
          hintText: 'you@example.com',
          leadingIcon: Icons.mail_outline,
          supportingText:
              'We\'ll send a verification link to confirm your account.',
          keyboardType: TextInputType.emailAddress,
        ),
      ],
    );
  }
}

class _PillsSheet extends StatelessWidget {
  const _PillsSheet();

  @override
  Widget build(BuildContext context) {
    return const Wrap(
      spacing: EnvoySpacing.space2,
      runSpacing: EnvoySpacing.space2,
      children: [
        EnvoyPill(
          label: 'Agent thread consent',
          icon: Icons.people_outline,
          tone: EnvoyPillTone.primary,
        ),
        EnvoyPill(label: 'Your Agent', tone: EnvoyPillTone.primarySolid),
        EnvoyPill(
          label: 'Completed',
          icon: Icons.check_circle_outline,
          tone: EnvoyPillTone.success,
        ),
        EnvoyPill(
          label: 'Approval required',
          icon: Icons.shield_outlined,
          tone: EnvoyPillTone.warning,
        ),
        EnvoyPill(
          label: 'Blocked',
          icon: Icons.block,
          tone: EnvoyPillTone.danger,
        ),
        EnvoyPill(label: 'Session only', tone: EnvoyPillTone.neutral),
      ],
    );
  }
}

class _JoinConfirmationPreview extends StatelessWidget {
  const _JoinConfirmationPreview();

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    final shadows = context.envoyShadows;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: EnvoySizes.modalMaxWidth),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(EnvoyRadii.lg),
              topRight: Radius.circular(EnvoyRadii.lg),
              bottomLeft: Radius.circular(EnvoyRadii.md),
              bottomRight: Radius.circular(EnvoyRadii.md),
            ),
            boxShadow: shadows.shadow3.boxShadows,
          ),
          child: Container(
            padding: const EdgeInsets.all(EnvoySpacing.space5),
            decoration: BoxDecoration(
              color: colors.surfaceVariant,
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(EnvoyRadii.lg),
                topRight: Radius.circular(EnvoyRadii.lg),
                bottomLeft: Radius.circular(EnvoyRadii.md),
                bottomRight: Radius.circular(EnvoyRadii.md),
              ),
              border: Border.all(
                color: colors.outline,
                width: EnvoyStroke.hairline,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: EnvoySizes.sheetHandleWidth,
                    height: EnvoySpacing.space1,
                    decoration: BoxDecoration(
                      color: colors.neutral300,
                      borderRadius: BorderRadius.circular(EnvoyRadii.full),
                    ),
                  ),
                ),
                const SizedBox(height: EnvoySpacing.space4),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const EnvoyPill(
                            label: 'Agent thread consent',
                            icon: Icons.people_outline,
                            tone: EnvoyPillTone.primary,
                          ),
                          const SizedBox(height: EnvoySpacing.space2),
                          Text(
                            'Let your agent join this thread?',
                            style: EnvoyTypography.title.copyWith(
                              color: colors.onSurface,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: EnvoySpacing.space3),
                    const EnvoyIconButton(
                      icon: Icons.close,
                      semanticLabel: 'Cancel joining',
                    ),
                  ],
                ),
                const SizedBox(height: EnvoySpacing.space4),
                _SheetInfoBox(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Thread purpose',
                        style: EnvoyTypography.caption.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: EnvoySpacing.space1),
                      Text(
                        'Settle a time and spot for Friday dinner near '
                        'Mission Dolores.',
                        style: EnvoyTypography.body.copyWith(
                          color: colors.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: EnvoySpacing.space3),
                _SheetInfoBox(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Invited personal agents',
                        style: EnvoyTypography.caption.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: EnvoySpacing.space2),
                      _ParticipantRow(
                        initial: 'Y',
                        name: 'Your Personal Agent',
                        status: 'Joining now',
                        solid: true,
                      ),
                      const SizedBox(height: EnvoySpacing.space2),
                      _ParticipantRow(
                        initial: 'M',
                        name: 'Maya\'s Personal Agent',
                        status: 'Invited',
                        solid: false,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: EnvoySpacing.space4),
                Row(
                  children: [
                    Expanded(
                      child: EnvoyButton(
                        label: 'Cancel joining',
                        variant: EnvoyButtonVariant.secondary,
                        onPressed: () {},
                      ),
                    ),
                    const SizedBox(width: EnvoySpacing.space3),
                    Expanded(
                      child: EnvoyButton(
                        label: 'Confirm joining',
                        onPressed: () {},
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SheetInfoBox extends StatelessWidget {
  const _SheetInfoBox({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    return Container(
      padding: const EdgeInsets.all(EnvoySpacing.space4),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(EnvoyRadii.md),
      ),
      child: child,
    );
  }
}

class _ParticipantRow extends StatelessWidget {
  const _ParticipantRow({
    required this.initial,
    required this.name,
    required this.status,
    required this.solid,
  });

  final String initial;
  final String name;
  final String status;
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    final background = solid ? colors.primary : colors.primaryContainer;
    final foreground = solid ? colors.onPrimary : colors.onPrimaryContainer;
    return Row(
      children: [
        Container(
          width: EnvoySizes.avatarSm,
          height: EnvoySizes.avatarSm,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: background, shape: BoxShape.circle),
          child: Text(
            initial,
            style: EnvoyTypography.caption.copyWith(color: foreground),
          ),
        ),
        const SizedBox(width: EnvoySpacing.space2),
        Expanded(
          child: Text(
            name,
            style: EnvoyTypography.label.copyWith(color: colors.onSurface),
          ),
        ),
        Text(
          status,
          style: EnvoyTypography.caption.copyWith(
            color: solid ? colors.primary : colors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _ModalPreview extends StatelessWidget {
  const _ModalPreview();

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    final shadows = context.envoyShadows;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: EnvoySizes.modalMaxWidth),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(EnvoyRadii.lg),
            boxShadow: shadows.shadow3.boxShadows,
          ),
          child: Container(
            padding: const EdgeInsets.all(EnvoySpacing.space5),
            decoration: BoxDecoration(
              color: colors.surfaceVariant,
              borderRadius: BorderRadius.circular(EnvoyRadii.lg),
              border: Border.all(
                color: colors.outline,
                width: EnvoyStroke.hairline,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Withdraw agent consent?',
                  style: EnvoyTypography.title.copyWith(
                    color: colors.onSurface,
                  ),
                ),
                const SizedBox(height: EnvoySpacing.space4),
                Text(
                  'Your personal agent will immediately stop exchanging '
                  'messages with this friend\'s agent.',
                  style: EnvoyTypography.body.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: EnvoySpacing.space4),
                Row(
                  children: [
                    Expanded(
                      child: EnvoyButton(
                        label: 'Keep active',
                        variant: EnvoyButtonVariant.secondary,
                        onPressed: () {},
                      ),
                    ),
                    const SizedBox(width: EnvoySpacing.space3),
                    Expanded(
                      child: EnvoyButton(
                        label: 'Withdraw',
                        variant: EnvoyButtonVariant.destructive,
                        onPressed: () {},
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ShellPreview extends StatelessWidget {
  const _ShellPreview();

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    return ClipRRect(
      borderRadius: BorderRadius.circular(EnvoyRadii.md),
      child: Container(
        height: EnvoySizes.motionPanelMaxWidth * 2,
        decoration: BoxDecoration(
          border: Border.all(
            color: colors.outline,
            width: EnvoyStroke.hairline,
          ),
          borderRadius: BorderRadius.circular(EnvoyRadii.md),
        ),
        child: EnvoyAppShell(
          title: 'Owner sessions',
          activeTab: EnvoyShellTab.sessions,
          onTabSelected: (_) {},
          fabLabel: 'New session',
          fabIcon: Icons.add,
          onFabPressed: () {},
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(EnvoySpacing.space4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Resume a private session with your personal agent or '
                  'start a fresh goal.',
                  style: EnvoyTypography.body.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: EnvoySpacing.space4),
                EnvoyCard(
                  variant: EnvoyCardVariant.interactive,
                  onTap: () {},
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Friday dinner near Mission Dolores',
                        style: EnvoyTypography.heading.copyWith(
                          color: colors.onSurface,
                        ),
                      ),
                      const SizedBox(height: EnvoySpacing.space1),
                      Text(
                        'Updated 12m ago · Proposed friend thread',
                        style: EnvoyTypography.caption.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: EnvoySpacing.space2),
                      Text(
                        'Elena\'s Personal Agent drafted a 7:30 PM '
                        'invitation for Maya\'s and Samira\'s agents.',
                        style: EnvoyTypography.body.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: EnvoySpacing.space2),
                      const EnvoyPill(
                        label: 'Ready to confirm',
                        tone: EnvoyPillTone.primary,
                      ),
                    ],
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
