import 'dart:math' as math;

import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/views/dashboard/widgets/card.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

import 'models.dart';

Color purityColorOf(BuildContext context, IpPurityGrade grade) {
  final scheme = context.colorScheme;
  return switch (grade) {
    IpPurityGrade.pristine => scheme.success,
    IpPurityGrade.clean => Color.lerp(scheme.success, scheme.primary, 0.35)!,
    IpPurityGrade.moderate => scheme.warning,
    IpPurityGrade.polluted => Color.lerp(scheme.warning, scheme.error, 0.5)!,
    IpPurityGrade.severe => scheme.error,
  };
}

DashboardChipTone purityChipToneOf(IpPurityGrade grade) {
  return switch (grade) {
    IpPurityGrade.pristine || IpPurityGrade.clean => DashboardChipTone.ok,
    IpPurityGrade.moderate ||
    IpPurityGrade.polluted ||
    IpPurityGrade.severe => DashboardChipTone.warn,
  };
}

/// Animated circular purity score ring matching FlClash's M3 Expressive style,
/// featuring a gradient sweep arc, soft inner aura, endpoint highlight, and
/// live rotating scan indicator when evaluating.
class PurityScoreGauge extends StatefulWidget {
  const PurityScoreGauge({
    super.key,
    required this.score,
    required this.grade,
    this.size = 64,
    this.strokeWidth = 6,
    this.loading = false,
  });

  final int? score;
  final IpPurityGrade? grade;
  final double size;
  final double strokeWidth;
  final bool loading;

  @override
  State<PurityScoreGauge> createState() => _PurityScoreGaugeState();
}

class _PurityScoreGaugeState extends State<PurityScoreGauge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void initState() {
    super.initState();
    if (widget.loading) {
      _spin.repeat();
    }
  }

  @override
  void didUpdateWidget(PurityScoreGauge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.loading != oldWidget.loading) {
      if (widget.loading) {
        _spin.repeat();
      } else {
        _spin.stop();
        _spin.value = 0;
      }
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = DashboardColors.of(context);
    final scheme = context.colorScheme;
    final score = widget.score;
    final grade = widget.grade;
    final size = widget.size;
    final strokeWidth = widget.strokeWidth;
    final loading = widget.loading;

    final targetScore = (score ?? 0).clamp(0, 100);
    final progress = score == null ? 0.0 : targetScore / 100.0;
    final accent = grade != null
        ? purityColorOf(context, grade)
        : scheme.primary;
    final highlight = Color.lerp(
      accent,
      scheme.brightness == Brightness.dark
          ? const Color(0xFFFFFFFF)
          : scheme.primary,
      0.26,
    )!;
    final trackColor = grade == IpPurityGrade.severe && targetScore <= 5
        ? accent.withValues(alpha: 0.24)
        : colors.tone2;
    final innerTint = grade != null
        ? accent.withValues(alpha: scheme.brightness == Brightness.dark ? 0.12 : 0.08)
        : colors.tone.withValues(alpha: 0.5);

    final figureStyle = size >= 80
        ? AppTextStyle.title1
        : size >= 60
        ? AppTextStyle.title2
        : AppTextStyle.headline;

    return TweenAnimationBuilder<double>(
      tween: Tween(end: progress),
      duration: context.motionDuration(const Duration(milliseconds: 560)),
      curve: Curves.easeOutCubic,
      builder: (context, value, _) {
        final shown = score == null ? '—' : '${(value * 100).round()}';
        final paintProgress = score != null && targetScore <= 4
            ? 0.05
            : value;
        return AnimatedBuilder(
          animation: _spin,
          builder: (context, child) {
            return SizedBox.square(
              dimension: size,
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _ScoreRingPainter(
                    progress: paintProgress,
                    trackColor: trackColor,
                    accentColor: accent,
                    highlightColor: highlight,
                    innerTint: innerTint,
                    strokeWidth: strokeWidth,
                    loading: loading && score == null,
                    spinPhase: _spin.value,
                  ),
                  child: child,
                ),
              ),
            );
          },
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  shown,
                  maxLines: 1,
                  style: DashboardText.figure(
                    context,
                    figureStyle,
                    color: score == null
                        ? scheme.onSurfaceVariant
                        : scheme.onSurface,
                  ),
                ),
                if (size >= 68)
                  Text(
                    loading ? '...' : '/100',
                    maxLines: 1,
                    style: DashboardText.label(
                      context,
                      color: grade != null
                          ? accent.withValues(alpha: 0.9)
                          : scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ScoreRingPainter extends CustomPainter {
  const _ScoreRingPainter({
    required this.progress,
    required this.trackColor,
    required this.accentColor,
    required this.highlightColor,
    required this.innerTint,
    required this.strokeWidth,
    required this.loading,
    required this.spinPhase,
  });

  final double progress;
  final Color trackColor;
  final Color accentColor;
  final Color highlightColor;
  final Color innerTint;
  final double strokeWidth;
  final bool loading;
  final double spinPhase;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    // Subtle inner aura fill
    final fillRadius = math.max(0.0, radius - strokeWidth * 0.65);
    canvas.drawCircle(
      center,
      fillRadius,
      Paint()..color = innerTint,
    );

    // Background track
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius, trackPaint);

    if (loading) {
      final start = -math.pi / 2 + spinPhase * math.pi * 2;
      const sweep = math.pi * 0.72;
      final loadPaint = Paint()
        ..shader = SweepGradient(
          startAngle: 0,
          endAngle: math.pi * 2,
          colors: [
            accentColor.withValues(alpha: 0.08),
            accentColor,
          ],
          stops: const [0.0, 0.36],
          transform: GradientRotation(start),
        ).createShader(rect)
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round;
      canvas.drawArc(rect, start, sweep, false, loadPaint);
      return;
    }

    if (progress <= 0) return;

    final clamped = progress.clamp(0.0, 1.0);
    final sweep = clamped * math.pi * 2;

    // Soft outer glow under active arc
    final glowPaint = Paint()
      ..color = accentColor.withValues(alpha: 0.22)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth + 3
      ..strokeCap = StrokeCap.round
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    canvas.drawArc(rect, -math.pi / 2, sweep, false, glowPaint);

    // Main gradient sweep arc
    final arcPaint = Paint()
      ..shader = SweepGradient(
        startAngle: 0,
        endAngle: math.pi * 2,
        colors: [highlightColor, accentColor, accentColor],
        stops: const [0.0, 0.65, 1.0],
        transform: const GradientRotation(-math.pi / 2),
      ).createShader(rect)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, -math.pi / 2, sweep, false, arcPaint);

    // Subtle crisp tip highlight
    if (clamped >= 0.08 && clamped < 0.995) {
      final tipAngle = -math.pi / 2 + sweep;
      final tip = Offset(
        center.dx + radius * math.cos(tipAngle),
        center.dy + radius * math.sin(tipAngle),
      );
      canvas.drawCircle(
        tip,
        strokeWidth * 0.26,
        Paint()..color = const Color(0xCCFFFFFF),
      );
    }
  }

  @override
  bool shouldRepaint(_ScoreRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.accentColor != accentColor ||
      oldDelegate.highlightColor != highlightColor ||
      oldDelegate.innerTint != innerTint ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.loading != loading ||
      oldDelegate.spinPhase != spinPhase;
}
