// Stitch DS Input Field component (components/input-field.html):
// external label in the label role, 48px minimum field height, radius
// 8, outline border, surface-variant field fill on the DS sheet,
// supporting caption, and leading icon support. All values come from
// lib/theme/ tokens (NFR-027).

import 'package:flutter/material.dart';

import '../theme/envoy_tokens.dart';

class EnvoyInputField extends StatelessWidget {
  const EnvoyInputField({
    super.key,
    required this.label,
    this.controller,
    this.hintText,
    this.supportingText,
    this.errorText,
    this.leadingIcon,
    this.fieldKey,
    this.enabled = true,
    this.readOnly = false,
    this.obscureText = false,
    this.autocorrect = true,
    this.autofocus = false,
    this.keyboardType,
    this.textInputAction,
    this.maxLines = 1,
    this.onChanged,
    this.onSubmitted,
  });

  final String label;
  final TextEditingController? controller;
  final String? hintText;
  final String? supportingText;
  final String? errorText;
  final IconData? leadingIcon;
  final Key? fieldKey;
  final bool enabled;
  final bool readOnly;
  final bool obscureText;
  final bool autocorrect;
  final bool autofocus;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final int maxLines;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  OutlineInputBorder _border(Color color, double width) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(EnvoyRadii.sm),
    borderSide: BorderSide(color: color, width: width),
  );

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: EnvoyTypography.label.copyWith(color: colors.onSurface),
        ),
        const SizedBox(height: EnvoySpacing.space2),
        Semantics(
          label: label,
          child: TextField(
            key: fieldKey,
            controller: controller,
            enabled: enabled,
            readOnly: readOnly,
            obscureText: obscureText,
            autocorrect: autocorrect,
            autofocus: autofocus,
            keyboardType: keyboardType,
            textInputAction: textInputAction,
            maxLines: maxLines,
            onChanged: onChanged,
            onSubmitted: onSubmitted,
            style: EnvoyTypography.body.copyWith(color: colors.onSurface),
            cursorColor: colors.primary,
            decoration: InputDecoration(
              hintText: hintText,
              helperText: supportingText,
              errorText: errorText,
              helperMaxLines: 2,
              errorMaxLines: 2,
              hintStyle: EnvoyTypography.body.copyWith(
                color: colors.neutral500,
              ),
              helperStyle: EnvoyTypography.caption.copyWith(
                color: colors.onSurfaceVariant,
              ),
              errorStyle: EnvoyTypography.caption.copyWith(
                color: colors.danger,
              ),
              filled: true,
              fillColor: colors.surfaceVariant,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: EnvoySpacing.space4,
                vertical: EnvoySpacing.space3,
              ),
              constraints: const BoxConstraints(
                minHeight: EnvoySpacing.controlPrimary,
              ),
              prefixIcon: leadingIcon == null
                  ? null
                  : Icon(
                      leadingIcon,
                      size: EnvoySpacing.iconSm,
                      color: colors.onSurfaceVariant,
                    ),
              prefixIconConstraints: const BoxConstraints(
                minWidth: EnvoySpacing.controlTouchMin,
                minHeight: EnvoySpacing.controlTouchMin,
              ),
              border: _border(colors.outline, EnvoyStroke.hairline),
              enabledBorder: _border(colors.outline, EnvoyStroke.hairline),
              focusedBorder: _border(colors.lagoon500, EnvoyFocus.ringWidth),
              errorBorder: _border(colors.danger, EnvoyStroke.hairline),
              focusedErrorBorder: _border(colors.danger, EnvoyFocus.ringWidth),
              disabledBorder: _border(
                colors.outline.withValues(alpha: EnvoyOpacity.disabled),
                EnvoyStroke.hairline,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
