// Stitch screen 01/04 inline feedback strip: tinted surface with a
// 300-series border, icon, message, and optional underlined retry
// action (screens 01 and 04 error/offline/warning states). All values
// come from lib/theme/ tokens (NFR-027).

import 'package:flutter/material.dart';

import '../l10n/app_strings.dart';
import '../theme/envoy_tokens.dart';

enum EnvoyFeedbackKind { error, warning, success, info }

class EnvoyFeedbackStrip extends StatelessWidget {
  const EnvoyFeedbackStrip({
    super.key,
    required this.kind,
    required this.message,
    this.onRetry,
  });

  final EnvoyFeedbackKind kind;
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    final (Color bg, Color fg, Color border, IconData icon) = switch (kind) {
      EnvoyFeedbackKind.error => (
        colors.danger100,
        colors.danger900,
        colors.danger300,
        Icons.error_outline,
      ),
      EnvoyFeedbackKind.warning => (
        colors.warning100,
        colors.warning900,
        colors.warning300,
        Icons.cloud_off_outlined,
      ),
      EnvoyFeedbackKind.success => (
        colors.success100,
        colors.success900,
        colors.success300,
        Icons.check_circle_outline,
      ),
      EnvoyFeedbackKind.info => (
        colors.lagoon100,
        colors.lagoon900,
        colors.lagoon300,
        Icons.info_outline,
      ),
    };
    return Semantics(
      liveRegion: true,
      container: true,
      label: message,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(EnvoyRadii.sm),
          border: Border.all(color: border, width: EnvoyStroke.hairline),
        ),
        child: Padding(
          padding: const EdgeInsets.all(EnvoySpacing.space3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: EnvoySpacing.iconSm, color: fg),
              const SizedBox(width: EnvoySpacing.space2),
              Expanded(
                child: Text(
                  message,
                  style: EnvoyTypography.caption.copyWith(color: fg),
                ),
              ),
              if (onRetry != null) ...[
                const SizedBox(width: EnvoySpacing.space2),
                TextButton(
                  onPressed: onRetry,
                  style: TextButton.styleFrom(
                    foregroundColor: fg,
                    minimumSize: const Size(
                      EnvoySpacing.controlTouchMin,
                      EnvoySpacing.controlTouchMin,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: EnvoySpacing.space2,
                    ),
                    textStyle: EnvoyTypography.label.copyWith(
                      color: fg,
                      decoration: TextDecoration.underline,
                      decorationColor: fg,
                    ),
                  ),
                  child: const Text(AppStrings.retryAction),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
