// Agent activity motion panel (shared component, screens.md Shared
// Assets; branding.md Motion Direction): the native Flutter
// equivalent of the Stitch Agent Activity Motion — a route grows
// between personal-agent nodes on a 4.2-second seamless loop, a
// pointer travels toward the final node, halos pulse, then the
// scene returns to its opening state. One slow push-in read via a
// gentle scale. When the platform reports reduced motion
// (MediaQuery.disableAnimations), the opening frame is held still
// with no glide, growth, travel, or pulsing (NFR-027).
// Colours come only from lib/theme/ tokens; geometry derives from
// the spacing tokens.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/envoy_tokens.dart';

/// Loop period of the Stitch motion (agent-activity-motion asset).
const Duration _motionCycle = Duration(milliseconds: 4200);

class AgentActivityMotion extends StatefulWidget {
  const AgentActivityMotion({super.key, required this.semanticLabel});

  /// Screen-reader status naming the acting personal agent.
  final String semanticLabel;

  @override
  State<AgentActivityMotion> createState() => _AgentActivityMotionState();
}

class _AgentActivityMotionState extends State<AgentActivityMotion>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: _motionCycle);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.envoyColors;
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    if (reduceMotion) {
      _controller.stop();
      _controller.value = 0;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
    return Semantics(
      label: widget.semanticLabel,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : EnvoySizes.motionPanelMaxWidth;
          final panelWidth = math.min(width, EnvoySizes.motionPanelMaxWidth);
          final height = panelWidth * EnvoySizes.motionAspect;
          return AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              final t = reduceMotion ? 0.0 : _controller.value;
              // One slow push-in across the cycle, settling back.
              final glide =
                  1 + EnvoySizes.motionGlideRange * math.sin(t * math.pi);
              return Transform.scale(
                scale: glide,
                alignment: Alignment.center,
                child: CustomPaint(
                  size: Size(panelWidth, height),
                  painter: _RoutePainter(
                    colors: colors,
                    t: t,
                    strokeWidth: EnvoyFocus.ringWidth,
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _RoutePainter extends CustomPainter {
  _RoutePainter({
    required this.colors,
    required this.t,
    required this.strokeWidth,
  });

  final EnvoyColors colors;
  final double t;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.width / EnvoySizes.motionCanvasWidth;
    Offset point(double x, double y) => Offset(x * unit, y * unit);

    // Soft wash behind the route.
    final washPaint = Paint()..color = colors.surfaceSecondary;
    final washRect = Rect.fromLTWH(
      point(EnvoySpacing.space3, EnvoySpacing.space3).dx,
      point(EnvoySpacing.space3, EnvoySpacing.space3).dy,
      size.width - EnvoySpacing.space5,
      size.height - EnvoySpacing.space5,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(washRect, Radius.circular(EnvoyRadii.md)),
      washPaint,
    );

    // Route path: smooth curve through the three nodes.
    final start = point(52, 70);
    final mid = point(180, 44);
    final end = point(308, 70);
    final route = Path()
      ..moveTo(start.dx, start.dy)
      ..cubicTo(
        point(108, 96).dx,
        point(108, 96).dy,
        point(124, 22).dx,
        point(124, 22).dy,
        mid.dx,
        mid.dy,
      )
      ..cubicTo(
        point(236, 66).dx,
        point(236, 66).dy,
        point(252, 96).dx,
        point(252, 96).dy,
        end.dx,
        end.dy,
      );

    // Route growth in the first phase of the cycle.
    final growth = (t / EnvoySizes.motionGrowthShare).clamp(0.0, 1.0);
    final metric = route.computeMetrics().first;
    final visible = metric.extractPath(0, metric.length * growth);
    final routePaint = Paint()
      ..color = colors.lagoon500
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth * EnvoySpacing.space2 / EnvoyFocus.ringWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(visible, routePaint);

    // Node halos pulse out of phase with the cycle.
    void halo(Offset center, double radius, double phase) {
      final pulse =
          0.5 + 0.5 * math.sin((t + phase) * math.pi * EnvoySpacing.space1);
      final haloPaint = Paint()
        ..color = colors.lagoon300.withValues(
          alpha:
              EnvoySizes.motionHaloAlphaStart +
              (EnvoySizes.motionHaloAlphaEnd -
                      EnvoySizes.motionHaloAlphaStart) *
                  pulse,
        );
      canvas.drawCircle(center, radius * (1 + pulse * strokeWidth), haloPaint);
    }

    final midRadius = EnvoySpacing.space3 * unit * EnvoySizes.motionNodeScale;
    final endRadius = midRadius * EnvoySizes.motionNodeScale;
    halo(start, EnvoySpacing.space2 * unit, 0);
    halo(mid, midRadius, 0.25);
    halo(end, endRadius, 0.5);

    // Nodes: filled centres with bold outlines.
    void node(Offset center, double radius, Color fill, Color outline) {
      final outlinePaint = Paint()
        ..color = outline
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth;
      final fillPaint = Paint()..color = fill;
      canvas.drawCircle(center, radius, fillPaint);
      canvas.drawCircle(center, radius, outlinePaint);
    }

    final startRadius = EnvoySpacing.space2 * unit;
    node(start, startRadius, colors.lagoon900, colors.lagoon700);
    node(mid, midRadius, colors.lagoon700, colors.lagoon900);
    node(end, endRadius, colors.surface, colors.lagoon700);

    // Pointer travels the route toward the final node in the
    // second phase, then settles back with the loop reset.
    final travelStart = EnvoySizes.motionGrowthShare;
    final travel =
        ((t - travelStart) / (EnvoySizes.motionTravelShare - travelStart))
            .clamp(0.0, 1.0);
    if (travel > 0 && travel < 1) {
      final pos = metric.getTangentForOffset(metric.length * travel);
      if (pos != null) {
        final pointerPaint = Paint()..color = colors.lagoon700;
        canvas.drawCircle(
          pos.position,
          EnvoySpacing.space1 * unit,
          pointerPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_RoutePainter oldDelegate) =>
      oldDelegate.t != t || oldDelegate.colors != colors;
}
