import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/service_probe.dart';
import 'package:fl_clash/features/ip_insight/ip_insight.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/routed_probe.dart';
import 'package:fl_clash/providers/service_status.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/layout.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/shapes/shapes.dart';

import 'card.dart';

typedef _CategoryStats = ({int available, int checked, int total});

@immutable
class _CardServiceSummary {
  const _CardServiceSummary({
    required this.ai,
    required this.streaming,
    required this.general,
    required this.aiLoading,
  });

  final _CategoryStats ai;
  final _CategoryStats streaming;
  final _CategoryStats general;
  final bool aiLoading;

  @override
  bool operator ==(Object other) =>
      other is _CardServiceSummary &&
      other.ai == ai &&
      other.streaming == streaming &&
      other.general == general &&
      other.aiLoading == aiLoading;

  @override
  int get hashCode => Object.hash(ai, streaming, general, aiLoading);
}

_CategoryStats _computeCategoryStats(
  RoutedProbeState<ServiceTarget, ServiceCheck> state,
  ToolCategory category,
) {
  var available = 0;
  var checked = 0;
  for (final target in category.targets) {
    final check = state.entryOf(target).value;
    if (check != null) {
      checked++;
      if (check.status == ServiceProbeStatus.available) {
        available++;
      }
    }
  }
  return (
    available: available,
    checked: checked,
    total: category.targets.length,
  );
}

_CardServiceSummary _selectCardServiceSummary(
  RoutedProbeState<ServiceTarget, ServiceCheck> state,
) {
  return _CardServiceSummary(
    ai: _computeCategoryStats(state, ToolCategory.ai),
    streaming: _computeCategoryStats(state, ToolCategory.streaming),
    general: _computeCategoryStats(state, ToolCategory.general),
    aiLoading: ToolCategory.ai.targets.any(state.isLoading),
  );
}

/// Native FlClash Dashboard widget presenting multi-source IP quality score,
/// IP attributes (Residential/Business/IDC, Native/Broadcast), Leak/Link status,
/// AI Guard status, and grouped AI/Streaming/General tool unlock summaries.
class IpInsightCard extends ConsumerWidget {
  const IpInsightCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final density = DashboardDensityScope.of(context);
    final mobile = !density.isDesktop;
    final compact = density.isCompact;
    final strings = IpInsightStrings.of(context);
    final colors = DashboardColors.of(context);
    final scheme = context.colorScheme;
    final insight = ref.watch(ipInsightProvider);
    final enabled = ref.watch(
      ipInsightSettingsProvider.select(
        (settings) => settings.diagnosticsEnabled,
      ),
    );
    final routeReady = ref.watch(ipInsightRouteReadyProvider);
    final serviceSummary = ref.watch(
      serviceStatusProvider.select(_selectCardServiceSummary),
    );
    final hideIp = ref.watch(
      appSettingProvider.select((state) => state.hideIp),
    );
    final report = insight.report;

    final loading =
        insight.isEvaluating ||
        insight.isCheckingLeak ||
        insight.isCheckingLink ||
        serviceSummary.aiLoading;

    final chip = report != null && report.hasScore
        ? DashboardChip(
            label: strings.gradeLabel(report.grade),
            tone: purityChipToneOf(report.grade),
            dot: true,
          )
        : insight.isEvaluating
        ? DashboardChip(label: strings.checking)
        : null;

    Future<void> openSheet({int initialTab = 0}) =>
        showIpInsightSheet(context, initialTab: initialTab);

    final accentColor = report != null && report.hasScore
        ? purityColorOf(context, report.grade)
        : scheme.primary;
    final decoTint = Color.alphaBlend(
      accentColor.withValues(
        alpha: scheme.brightness == Brightness.dark ? 0.09 : 0.06,
      ),
      colors.card,
    );

    final body = _IpInsightSummary(
      insight: insight,
      serviceSummary: serviceSummary,
      hideIp: hideIp,
      compact: compact,
      mobile: mobile,
      onOpenTab: (tab) => openSheet(initialTab: tab),
    );

    final content = Padding(
      padding: dashboardCardPadding(density),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: mobile ? MainAxisSize.min : MainAxisSize.max,
        children: [
          DashboardCardHeader(
            glyph: AppGlyphs.verified,
            title: strings.cardTitle,
            chevron: mobile,
            trailing: [
              ?chip,
              if (!mobile)
                Transform.translate(
                  offset: const Offset(8, 0),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      DashboardIconButton(
                        glyph: AppGlyphs.nodeGroup,
                        tooltip: strings.openBatchQuick,
                        onPressed: () => openSheet(initialTab: 2),
                      ),
                      if (loading)
                        const SizedBox.square(
                          dimension: 32,
                          child: Center(child: ActivityIndicator(size: 16)),
                        )
                      else
                        DashboardIconButton(
                          glyph: AppGlyphs.bolt,
                          tooltip: strings.runCheckup,
                          onPressed: !enabled
                              ? () => openSheet(initialTab: 4)
                              : !routeReady
                              ? () => openSheet(initialTab: 0)
                              : () => ref
                                    .read(ipInsightProvider.notifier)
                                    .runFullCheckup(),
                        ),
                      DashboardIconButton(
                        glyph: AppGlyphs.chevronForward,
                        tooltip: strings.sheetTitle,
                        onPressed: () => openSheet(initialTab: 0),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          SizedBox(height: mobile ? 12 : (compact ? 6 : 10)),
          if (mobile) body else Expanded(child: body),
        ],
      ),
    );

    return DashboardCard(
      padding: EdgeInsets.zero,
      semanticLabel: strings.cardTitle,
      onTap: mobile ? () => openSheet(initialTab: 0) : null,
      child: Stack(
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: ClipPath(
                clipper: ShapeBorderClipper(
                  shape: AppShape.all(dashboardCardRadius(density)),
                  textDirection: Directionality.of(context),
                ),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    PositionedDirectional(
                      end: compact ? -42 : -48,
                      top: compact ? -54 : -60,
                      child: ShapeBadge(
                        shape: MaterialShapes.cookie12Sided,
                        color: decoTint,
                        size: compact ? 156 : 188,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          content,
        ],
      ),
    );
  }
}

class _IpInsightSummary extends StatelessWidget {
  const _IpInsightSummary({
    required this.insight,
    required this.serviceSummary,
    required this.hideIp,
    required this.compact,
    required this.mobile,
    required this.onOpenTab,
  });

  final IpInsightState insight;
  final _CardServiceSummary serviceSummary;
  final bool hideIp;
  final bool compact;
  final bool mobile;
  final ValueChanged<int> onOpenTab;

  @override
  Widget build(BuildContext context) {
    final strings = IpInsightStrings.of(context);
    final scheme = context.colorScheme;
    final colors = DashboardColors.of(context);
    final report = insight.report;
    final leak = insight.leakReport;
    final link = insight.linkReport;
    final gaugeSize = mobile ? 68.0 : (compact ? 52.0 : 60.0);

    final aiStats = serviceSummary.ai;
    final mediaStats = serviceSummary.streaming;
    final generalStats = serviceSummary.general;

    final summaryRow = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      spacing: compact ? 10 : 12,
      children: [
        PurityScoreGauge(
          score: report?.estimatedScore,
          grade: report?.estimatedGrade,
          size: gaugeSize,
          strokeWidth: compact ? 5 : 6,
          loading: insight.isEvaluating,
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            spacing: compact ? 3 : 5,
            children: [
              // Primary exit identity line (Flag + IP/ASN)
              if (report != null)
                Row(
                  spacing: 5,
                  children: [
                    if (report.countryCode != null)
                      Text(
                        report.countryCode!.countryFlagEmoji,
                        style: AppTextStyle.subheadline
                            .of(context)
                            .copyWith(fontFamily: FontFamily.twEmoji.value),
                      ),
                    Expanded(
                      child: Text(
                        _headlineOf(strings, report),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyle.subheadline
                            .of(context, emphasized: true)
                            .toTabular
                            .copyWith(color: scheme.onSurface),
                      ),
                    ),
                  ],
                )
              else if (insight.isEvaluating)
                SkeletonText(
                  width: 118,
                  style: AppTextStyle.subheadline.of(context),
                ),
              // Single-line semantic attribute pills (clipped cleanly so height stays tight)
              if (report != null)
                SizedBox(
                  height: 22,
                  child: ClipRect(
                    child: Wrap(
                      spacing: 5,
                      runSpacing: 22,
                      children: [
                        _MiniAttributePill(
                          label: strings.networkKindShort(report.networkKind),
                          bg: report.networkKind == IpNetworkKind.residential
                              ? colors.okContainer
                              : report.networkKind == IpNetworkKind.hosting
                              ? colors.warnContainer
                              : colors.tone,
                          fg: report.networkKind == IpNetworkKind.residential
                              ? colors.onOkContainer
                              : report.networkKind == IpNetworkKind.hosting
                              ? colors.onWarnContainer
                              : scheme.onSurfaceVariant,
                        ),
                        if (report.googleRedirectedToCn)
                          _MiniAttributePill(
                            label: strings.googleCnBadge,
                            bg: scheme.errorContainer,
                            fg: scheme.onErrorContainer,
                          )
                        else if (insight.aiRisk?.chatGpt.isDegraded == true)
                          _MiniAttributePill(
                            label:
                                'PoW ${insight.aiRisk!.chatGpt.powDifficulty ?? '降智'}',
                            bg: colors.warnContainer,
                            fg: colors.onWarnContainer,
                          )
                        else if (report.broadcastKind !=
                            IpBroadcastKind.unknown)
                          _MiniAttributePill(
                            label: strings.broadcastLabel(report.broadcastKind),
                            bg: report.broadcastKind == IpBroadcastKind.nativeIp
                                ? colors.okContainer
                                : colors.warnContainer,
                            fg: report.broadcastKind == IpBroadcastKind.nativeIp
                                ? colors.onOkContainer
                                : colors.onWarnContainer,
                          ),
                        if (leak != null)
                          _MiniAttributePill(
                            label: strings.leakLevelLabel(leak.level),
                            bg: switch (leak.level) {
                              LeakRiskLevel.safe => colors.okContainer,
                              LeakRiskLevel.warning => colors.warnContainer,
                              LeakRiskLevel.leak => scheme.errorContainer,
                            },
                            fg: switch (leak.level) {
                              LeakRiskLevel.safe => colors.onOkContainer,
                              LeakRiskLevel.warning => colors.onWarnContainer,
                              LeakRiskLevel.leak => scheme.onErrorContainer,
                            },
                          )
                        else if (link?.avgMs != null)
                          _MiniAttributePill(
                            label:
                                '${link!.avgMs}ms · ${link.lossPercent.toStringAsFixed(0)}%',
                            bg: link.lossPercent > 0
                                ? scheme.errorContainer
                                : scheme.primaryContainer,
                            fg: link.lossPercent > 0
                                ? scheme.onErrorContainer
                                : scheme.onPrimaryContainer,
                          ),
                      ],
                    ),
                  ),
                ),
              if (!compact || report == null)
                Text(
                  _metaLineOf(strings, report, link),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DashboardText.label(context),
                ),
            ],
          ),
        ),
      ],
    );

    final interactiveSummary = mobile
        ? summaryRow
        : Tooltip(
            message: strings.tapForDetails,
            child: PressRegion(
              onTap: () => onOpenTab(0),
              shape: AppShape.all(DashboardCorner.tab),
              overlay: PressRegion.hoverOverlay,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
                child: summaryRow,
              ),
            ),
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: mobile ? MainAxisSize.min : MainAxisSize.max,
      children: [
        interactiveSummary,
        if (mobile) const SizedBox(height: 12) else const Spacer(),
        Row(
          spacing: compact ? 6 : 8,
          children: [
            Expanded(
              child: _ToolCategoryPill(
                label: strings.aiReadiness,
                available: aiStats.available,
                total: aiStats.total,
                checked: aiStats.checked,
                compact: compact,
                onTap: mobile ? null : () => onOpenTab(0),
              ),
            ),
            Expanded(
              child: _ToolCategoryPill(
                label: strings.streamingReadiness,
                available: mediaStats.available,
                total: mediaStats.total,
                checked: mediaStats.checked,
                compact: compact,
                onTap: mobile ? null : () => onOpenTab(0),
              ),
            ),
            Expanded(
              child: _ToolCategoryPill(
                label: strings.generalReadiness,
                available: generalStats.available,
                total: generalStats.total,
                checked: generalStats.checked,
                compact: compact,
                onTap: mobile
                    ? null
                    : () => onOpenTab(
                        insight.leakReport != null || insight.linkReport != null
                            ? 1
                            : 0,
                      ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  String _headlineOf(IpInsightStrings strings, IpInsightReport report) {
    final ipText = hideIp ? '*****' : report.ip;
    final parts = <String>[
      if (report.countryCode != null) report.countryCode!,
      ipText,
    ];
    return parts.join(' · ');
  }

  String _metaLineOf(
    IpInsightStrings strings,
    IpInsightReport? report,
    LinkHealthReport? link,
  ) {
    if (report == null) {
      return insight.isEvaluating ? strings.checking : strings.cardDescription;
    }
    final parts = <String>[
      if (report.asn != null) 'AS${report.asn}',
      '${report.succeededSourceCount}/${report.verdicts.length} ${strings.sourcesSummary}',
      if (link?.avgMs != null) '${link!.avgMs}ms',
      report.fromCache ? strings.cachedTag : strings.liveTag,
    ];
    return parts.join(' · ');
  }
}

class _MiniAttributePill extends StatelessWidget {
  const _MiniAttributePill({
    required this.label,
    required this.bg,
    required this.fg,
  });

  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: ShapeDecoration(color: bg, shape: AppShape.full),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Text(
          label,
          maxLines: 1,
          style: AppTextStyle.caption1
              .of(context, emphasized: true)
              .toTabular
              .copyWith(color: fg, height: 1.15),
        ),
      ),
    );
  }
}

class _ToolCategoryPill extends StatelessWidget {
  const _ToolCategoryPill({
    required this.label,
    required this.available,
    required this.total,
    required this.checked,
    required this.compact,
    this.onTap,
  });

  final String label;
  final int available;
  final int total;
  final int checked;
  final bool compact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final colors = DashboardColors.of(context);
    final dotColor = checked == 0
        ? scheme.onSurfaceVariant
        : available == total
        ? scheme.success
        : available > 0
        ? scheme.warning
        : scheme.error;
    final ratio = checked == 0 || total == 0
        ? 0.0
        : (available / total).clamp(0.0, 1.0);

    return DashboardBlock(
      radius: DashboardCorner.tab,
      padding: EdgeInsets.symmetric(horizontal: 8, vertical: compact ? 5 : 6),
      onTap: onTap,
      semanticLabel: '$label $available/$total',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 5,
            children: [
              DecoratedBox(
                decoration: ShapeDecoration(
                  color: dotColor,
                  shape: AppShape.circle,
                ),
                child: const SizedBox.square(dimension: 6),
              ),
              Flexible(
                child: Text(
                  checked == 0 ? '$label —' : '$label $available/$total',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.caption1
                      .of(context, emphasized: true)
                      .toTabular
                      .copyWith(color: scheme.onSurface),
                ),
              ),
            ],
          ),
          ClipRSuperellipse(
            borderRadius: BorderRadius.circular(2),
            child: SizedBox(
              height: 2.5,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: colors.tone2),
                  FractionallySizedBox(
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: ratio,
                    child: ColoredBox(color: dotColor),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
