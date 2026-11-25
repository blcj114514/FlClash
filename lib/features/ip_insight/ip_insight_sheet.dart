import 'dart:math' as math;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/service_probe.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/routed_probe.dart';
import 'package:fl_clash/providers/service_status.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/views/dashboard/widgets/card.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:prism_ui/shapes/shapes.dart';

import 'ip_insight_tabs.dart';
import 'l10n.dart';
import 'leak_check.dart';
import 'link_health.dart';
import 'models.dart';
import 'provider.dart';
import 'report_exporter.dart';
import 'score_gauge.dart';
import 'settings.dart';

Future<void> showIpInsightSheet(BuildContext context, {int initialTab = 0}) {
  return showNestedSheet<void>(
    context,
    builder: (_) => IpInsightSheet(initialTab: initialTab),
  );
}

class IpInsightSheet extends ConsumerStatefulWidget {
  const IpInsightSheet({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  ConsumerState<IpInsightSheet> createState() => _IpInsightSheetState();
}

class _IpInsightSheetState extends ConsumerState<IpInsightSheet> {
  late int _tab = widget.initialTab.clamp(0, 4);

  Future<void> _copyReport(BuildContext context) async {
    final strings = IpInsightStrings.of(context);
    final insight = ref.read(ipInsightProvider);
    final report = insight.report;
    if (report == null) return;
    final serviceState = ref.read(serviceStatusProvider);
    final checks = <ServiceTarget, ServiceCheck?>{
      for (final target in ToolCategory.allTargets)
        target: serviceState.entryOf(target).value,
    };
    final md = exportSanitizedMarkdown(
      report: report,
      serviceChecks: checks,
      leakReport: insight.leakReport,
      linkReport: insight.linkReport,
      customResults: insight.customResults,
    );
    await Clipboard.setData(ClipboardData(text: md));
    dialogs.showBanner(strings.reportCopied, level: BannerLevel.success);
  }

  @override
  Widget build(BuildContext context) {
    final strings = IpInsightStrings.of(context);
    final scheme = context.colorScheme;
    final insight = ref.watch(ipInsightProvider);
    final batchScan = ref.watch(ipInsightBatchScanProvider);
    final serviceState = ref.watch(serviceStatusProvider);
    final anyToolLoading = ToolCategory.allTargets.any(serviceState.isLoading);
    final isLoading =
        insight.isEvaluating ||
        insight.isCheckingLeak ||
        insight.isCheckingLink ||
        anyToolLoading;

    final leakDot = switch (insight.leakReport?.level) {
      LeakRiskLevel.leak => scheme.error,
      LeakRiskLevel.warning => scheme.warning,
      _ => null,
    };
    final batchDot = batchScan.scanning ? scheme.primary : null;
    final guardDot = insight.guardEvents.isNotEmpty ? scheme.warning : null;

    final tabs = [
      _TabSpec(AppGlyphs.verified, strings.tabOverview, null),
      _TabSpec(AppGlyphs.speed, strings.tabLeakLink, leakDot),
      _TabSpec(AppGlyphs.nodeGroup, strings.tabBatch, batchDot),
      _TabSpec(AppGlyphs.clock, strings.tabGuardHistory, guardDot),
      _TabSpec(AppGlyphs.sliders, strings.tabSettings, null),
    ];

    return Scaffold(
      title: strings.sheetTitle,
      actions: [
        if (insight.report != null)
          AppBarActionButton(
            data: IconButtonData(
              glyph: AppGlyphs.copy,
              tooltip: strings.exportMarkdown,
              onPressed: () => _copyReport(context),
            ),
          ),
        AppBarActionButton(
          data: IconButtonData(
            glyph: AppGlyphs.refresh,
            tooltip: strings.recheck,
            isLoading: isLoading,
            onPressed: () =>
                ref.read(ipInsightProvider.notifier).runFullCheckup(),
          ),
        ),
      ],
      body: Column(
        children: [
          SizedBox(height: context.contentTopPadding),
          _SheetTabStrip(
            tabs: tabs,
            selected: _tab,
            onSelect: (idx) => setState(() => _tab = idx),
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: context.motionDuration(
                const Duration(milliseconds: 200),
              ),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: KeyedSubtree(
                key: ValueKey(_tab),
                child: switch (_tab) {
                  0 => _OverviewTab(
                    insight: insight,
                    serviceState: serviceState,
                    onJumpTab: (idx) => setState(() => _tab = idx),
                  ),
                  1 => _LeakAndLinkTab(insight: insight),
                  2 => const BatchScannerTab(),
                  3 => GuardAndHistoryTab(insight: insight),
                  _ => const SettingsAndCustomTab(),
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TabSpec {
  const _TabSpec(this.glyph, this.label, this.badgeColor);

  final Glyph glyph;
  final String label;
  final Color? badgeColor;
}

class _SheetTabStrip extends StatelessWidget {
  const _SheetTabStrip({
    required this.tabs,
    required this.selected,
    required this.onSelect,
  });

  final List<_TabSpec> tabs;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = DashboardColors.of(context);
    final scheme = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: colors.tone,
          shape: AppShape.full,
        ),
        child: SizedBox(
          height: 44,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.all(4),
            itemCount: tabs.length,
            separatorBuilder: (_, _) => const SizedBox(width: 4),
            itemBuilder: (context, index) {
              final tab = tabs[index];
              final active = index == selected;
              final fg = active ? scheme.onPrimary : scheme.onSurfaceVariant;
              return ElasticPress(
                child: PressRegion(
                  onTap: () => onSelect(index),
                  shape: AppShape.full,
                  overlay: PressRegion.hoverOverlay,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.symmetric(horizontal: 13),
                    decoration: ShapeDecoration(
                      color: active ? scheme.primary : const Color(0x00000000),
                      shape: AppShape.full,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 6,
                      children: [
                        GlyphIcon(tab.glyph, size: 15, color: fg),
                        Text(
                          tab.label,
                          maxLines: 1,
                          style: AppTextStyle.caption1
                              .of(context, emphasized: active)
                              .copyWith(color: fg),
                        ),
                        if (tab.badgeColor != null && !active)
                          DecoratedBox(
                            decoration: ShapeDecoration(
                              color: tab.badgeColor!,
                              shape: AppShape.circle,
                            ),
                            child: const SizedBox.square(dimension: 6),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _OverviewTab extends ConsumerWidget {
  const _OverviewTab({
    required this.insight,
    required this.serviceState,
    required this.onJumpTab,
  });

  final IpInsightState insight;
  final RoutedProbeState<ServiceTarget, ServiceCheck> serviceState;
  final ValueChanged<int> onJumpTab;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = IpInsightStrings.of(context);
    final hideIp = ref.watch(
      appSettingProvider.select((state) => state.hideIp),
    );
    final report = insight.report;

    final aiAvail = ToolCategory.ai.targets
        .where(
          (t) =>
              serviceState.entryOf(t).value?.status ==
              ServiceProbeStatus.available,
        )
        .length;

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 4, 16, 28 + context.bottomInset),
      children: [
        _HeroScoreCard(
          insight: insight,
          hideIp: hideIp,
          aiAvailable: aiAvail,
          aiTotal: ToolCategory.ai.targets.length,
          onJumpTab: onJumpTab,
        ),
        if (report != null) ...[
          const SizedBox(height: 12),
          _SectionHeader(
            glyph: AppGlyphs.sparkle,
            title: strings.sectionScoreBreakdown,
            trailing: DashboardChip(
              label: '${report.score} / 100',
              tone: purityChipToneOf(report.grade),
            ),
          ),
          const SizedBox(height: 8),
          _ScoreBreakdownCard(breakdown: report.breakdown),
          generateSection(
            title: strings.sectionOverview,
            items: _buildProfileRows(context, strings, report, hideIp),
          ),
        ],
        for (final category in ToolCategory.values) ...[
          const SizedBox(height: 14),
          _ToolCategorySection(
            category: category,
            serviceState: serviceState,
            onRecheckCategory: () => ref
                .read(serviceStatusProvider.notifier)
                .refresh(category.targets),
            onRecheckTarget: (target) => ref
                .read(serviceStatusProvider.notifier)
                .refresh([target]),
          ),
        ],
        if (insight.customResults.isNotEmpty)
          generateSection(
            title: strings.sectionCustomProbes,
            items: [
              for (final item in insight.customResults)
                _CustomProbeResultRow(result: item),
            ],
          ),
        if (report != null)
          generateSection(
            title:
                '${strings.sectionSources} (${report.succeededSourceCount}/${report.verdicts.length})',
            items: [
              for (final verdict in report.verdicts)
                _SourceVerdictRow(verdict: verdict),
            ],
          ),
      ],
    );
  }

  List<Widget> _buildProfileRows(
    BuildContext context,
    IpInsightStrings strings,
    IpInsightReport report,
    bool hideIp,
  ) {
    final scheme = context.colorScheme;
    final displayIp = hideIp ? '*****' : report.ip;
    final locationParts = [
      if (report.countryName != null) report.countryName!,
      if (report.city != null) report.city!,
    ];
    final asnLabel = [
      if (report.asn != null) 'AS${report.asn}',
      if (report.organization != null) report.organization!,
    ].join(' · ');
    final flags = strings.flagLabels(report.flags);

    return [
      DetailRow(
        title: strings.fieldIpAddress,
        copyText: hideIp ? null : report.ip,
        value: Text(
          displayIp,
          style: AppTextStyle.subheadline.of(context).toJetBrainsMono,
        ),
      ),
      DetailRow(
        title: strings.fieldIpVersion,
        value: Text(report.isIpv6 ? 'IPv6' : 'IPv4'),
      ),
      DetailRow(
        title: strings.fieldNetworkType,
        value: Text(
          strings.networkKindLabel(report.networkKind),
          style: TextStyle(
            color: report.networkKind == IpNetworkKind.residential
                ? scheme.success
                : report.networkKind == IpNetworkKind.hosting
                ? scheme.warning
                : scheme.onSurface,
          ),
        ),
      ),
      DetailRow(
        title: strings.fieldBroadcastType,
        value: Text(
          report.asnCountryCode != null &&
                  report.countryCode != null &&
                  report.asnCountryCode != report.countryCode
              ? '${strings.broadcastLabel(report.broadcastKind)} (${report.asnCountryCode} → ${report.countryCode})'
              : strings.broadcastLabel(report.broadcastKind),
          style: TextStyle(
            color: report.broadcastKind == IpBroadcastKind.nativeIp
                ? scheme.success
                : report.broadcastKind == IpBroadcastKind.broadcast
                ? scheme.warning
                : scheme.onSurfaceVariant,
          ),
        ),
      ),
      if (report.countryCode != null || locationParts.isNotEmpty)
        DetailRow(
          title: strings.fieldLocation,
          value: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 5,
            children: [
              if (report.countryCode != null)
                Text(
                  report.countryCode!.countryFlagEmoji,
                  style: TextStyle(fontFamily: FontFamily.twEmoji.value),
                ),
              Flexible(
                child: Text(
                  locationParts.isNotEmpty
                      ? locationParts.join(' · ')
                      : report.countryCode!,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      if (asnLabel.isNotEmpty)
        DetailRow(
          title: strings.fieldAsn,
          copyText: asnLabel,
          value: Text(asnLabel),
        ),
      DetailRow(
        title: strings.fieldRiskFlags,
        value: Text(
          flags.isEmpty ? strings.noRiskFlags : flags.join(' · '),
          style: TextStyle(
            color: flags.isEmpty ? scheme.success : scheme.error,
          ),
        ),
      ),
    ];
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.glyph,
    required this.title,
    this.trailing,
  });

  final Glyph glyph;
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        spacing: 7,
        children: [
          GlyphIcon(glyph, size: 15, color: scheme.primary),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyle.footnote
                  .of(context, emphasized: true)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class _HeroScoreCard extends StatelessWidget {
  const _HeroScoreCard({
    required this.insight,
    required this.hideIp,
    required this.aiAvailable,
    required this.aiTotal,
    required this.onJumpTab,
  });

  final IpInsightState insight;
  final bool hideIp;
  final int aiAvailable;
  final int aiTotal;
  final ValueChanged<int> onJumpTab;

  @override
  Widget build(BuildContext context) {
    final strings = IpInsightStrings.of(context);
    final colors = DashboardColors.of(context);
    final scheme = context.colorScheme;
    final report = insight.report;
    final leak = insight.leakReport;
    final link = insight.linkReport;

    final accent = report != null
        ? purityColorOf(context, report.grade)
        : scheme.primary;
    final cardSurface = Color.alphaBlend(
      accent.withValues(
        alpha: scheme.brightness == Brightness.dark ? 0.08 : 0.04,
      ),
      colors.card,
    );
    final decoColor = Color.alphaBlend(
      accent.withValues(
        alpha: scheme.brightness == Brightness.dark ? 0.14 : 0.09,
      ),
      colors.card,
    );

    final displayIp = insight.ip == null
        ? strings.waitingOutbound
        : hideIp
        ? '*****'
        : insight.ip!;

    return Container(
      margin: const EdgeInsets.only(top: 4),
      decoration: ShapeDecoration(
        color: cardSurface,
        shape: AppShape.all(DashboardCorner.mobileBlock + 2),
        shadows: DashboardShadows.e1(context),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: ClipPath(
              clipper: ShapeBorderClipper(
                shape: AppShape.all(DashboardCorner.mobileBlock + 2),
                textDirection: Directionality.of(context),
              ),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  PositionedDirectional(
                    end: -52,
                    top: -64,
                    child: ShapeBadge(
                      shape: MaterialShapes.cookie12Sided,
                      color: decoColor,
                      size: 196,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 14,
              children: [
                Row(
                  spacing: 16,
                  children: [
                    PurityScoreGauge(
                      score: report?.score,
                      grade: report?.grade,
                      size: 86,
                      strokeWidth: 7,
                      loading: insight.isEvaluating,
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 6,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              if (report != null)
                                DashboardChip(
                                  label: strings.gradeLabel(report.grade),
                                  tone: purityChipToneOf(report.grade),
                                  dot: true,
                                )
                              else
                                DashboardChip(
                                  label: insight.isEvaluating
                                      ? strings.checking
                                      : strings.waitingOutbound,
                                ),
                              if (report != null)
                                DashboardChip(
                                  label: strings.networkKindShort(
                                    report.networkKind,
                                  ),
                                ),
                              if (report != null &&
                                  report.broadcastKind !=
                                      IpBroadcastKind.unknown)
                                DashboardChip(
                                  label: strings.broadcastLabel(
                                    report.broadcastKind,
                                  ),
                                  tone:
                                      report.broadcastKind ==
                                          IpBroadcastKind.nativeIp
                                      ? DashboardChipTone.ok
                                      : DashboardChipTone.idle,
                                ),
                            ],
                          ),
                          PressRegion(
                            onTap: !hideIp && insight.ip != null
                                ? () async {
                                    await Clipboard.setData(
                                      ClipboardData(text: insight.ip!),
                                    );
                                    dialogs.showBanner(
                                      strings.ipCopied,
                                      level: BannerLevel.success,
                                    );
                                  }
                                : null,
                            shape: AppShape.xs,
                            overlay: PressRegion.hoverOverlay,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 6,
                              children: [
                                if (report?.countryCode != null)
                                  Text(
                                    report!.countryCode!.countryFlagEmoji,
                                    style: AppTextStyle.headline
                                        .of(context)
                                        .copyWith(
                                          fontFamily: FontFamily.twEmoji.value,
                                        ),
                                  ),
                                Flexible(
                                  child: Text(
                                    displayIp,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTextStyle.headline
                                        .of(context, emphasized: true)
                                        .toJetBrainsMono
                                        .toTabular,
                                  ),
                                ),
                                if (!hideIp && insight.ip != null)
                                  GlyphIcon(
                                    AppGlyphs.copy,
                                    size: 14,
                                    color: scheme.onSurfaceVariant,
                                  ),
                              ],
                            ),
                          ),
                          Text(
                            report != null
                                ? strings.gradeHint(report.grade)
                                : insight.error ?? strings.cardDescription,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyle.footnote
                                .of(context)
                                .copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                // Compact 3-column live KPI summary strip
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: _HeroKpiChip(
                        label: strings.sourcesSummary,
                        value: report != null
                            ? '${report.succeededSourceCount}/${report.verdicts.length}'
                            : '—',
                        accent: report != null
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                    Expanded(
                      child: _HeroKpiChip(
                        label: strings.aiReadiness,
                        value: '$aiAvailable/$aiTotal',
                        accent: aiAvailable == aiTotal
                            ? scheme.success
                            : aiAvailable > 0
                            ? scheme.warning
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                    Expanded(
                      child: _HeroKpiChip(
                        label: link?.avgMs != null
                            ? strings.kpiLatency
                            : strings.kpiPrivacy,
                        value: link?.avgMs != null
                            ? '${link!.avgMs}ms'
                            : leak != null
                            ? strings.leakLevelLabel(leak.level)
                            : '—',
                        accent: leak?.level == LeakRiskLevel.leak
                            ? scheme.error
                            : link?.avgMs != null || leak != null
                            ? scheme.success
                            : scheme.onSurfaceVariant,
                        onTap: () => onJumpTab(1),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroKpiChip extends StatelessWidget {
  const _HeroKpiChip({
    required this.label,
    required this.value,
    required this.accent,
    this.onTap,
  });

  final String label;
  final String value;
  final Color accent;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = DashboardColors.of(context);
    return DashboardBlock(
      radius: DashboardCorner.tab,
      color: colors.tone.withValues(alpha: 0.78),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 2,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: DashboardText.label(context),
          ),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.subheadline
                .of(context, emphasized: true)
                .toTabular
                .copyWith(color: accent),
          ),
        ],
      ),
    );
  }
}

class _ScoreBreakdownCard extends StatelessWidget {
  const _ScoreBreakdownCard({required this.breakdown});

  final IpScoreBreakdown breakdown;

  @override
  Widget build(BuildContext context) {
    final strings = IpInsightStrings.of(context);
    final colors = DashboardColors.of(context);
    final scheme = context.colorScheme;

    final factors = [
      (
        strings.breakdownBase,
        breakdown.baseScore,
        100,
        scheme.primary,
        false,
      ),
      (
        strings.breakdownNetwork,
        breakdown.networkAdjustment,
        24,
        breakdown.networkAdjustment < 0 ? scheme.warning : scheme.success,
        true,
      ),
      (
        '${strings.breakdownRisk} (${breakdown.weightedRiskScore.toStringAsFixed(0)}/100)',
        breakdown.riskPenalty,
        48,
        breakdown.riskPenalty <= -15
            ? scheme.error
            : breakdown.riskPenalty < 0
            ? scheme.warning
            : scheme.success,
        true,
      ),
      (
        strings.breakdownAnonymity,
        breakdown.anonymityPenalty,
        40,
        breakdown.anonymityPenalty < 0 ? scheme.error : scheme.success,
        true,
      ),
      (
        strings.breakdownBroadcast,
        breakdown.broadcastPenalty,
        12,
        breakdown.broadcastPenalty < 0 ? scheme.warning : scheme.success,
        true,
      ),
      (
        strings.breakdownConsensus,
        breakdown.consensusBonus,
        6,
        breakdown.consensusBonus > 0 ? scheme.success : scheme.onSurfaceVariant,
        true,
      ),
    ];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: ShapeDecoration(
        color: colors.card,
        shape: AppShape.all(DashboardCorner.block),
      ),
      child: Column(
        spacing: 10,
        children: [
          for (final (label, val, maxSpan, color, signed) in factors)
            Row(
              spacing: 10,
              children: [
                Expanded(
                  flex: 5,
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.footnote
                        .of(context)
                        .copyWith(color: scheme.onSurface),
                  ),
                ),
                Expanded(
                  flex: 4,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: SizedBox(
                      height: 6,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ColoredBox(color: colors.tone2),
                          FractionallySizedBox(
                            alignment: AlignmentDirectional.centerStart,
                            widthFactor: (val.abs() / maxSpan).clamp(0.0, 1.0),
                            child: ColoredBox(color: color),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  width: 38,
                  child: Text(
                    signed
                        ? (val > 0 ? '+$val' : '$val')
                        : '$val',
                    textAlign: TextAlign.end,
                    style: AppTextStyle.footnote
                        .of(context, emphasized: true)
                        .toTabular
                        .copyWith(
                          color: val == 0 ? scheme.onSurfaceVariant : color,
                        ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _ToolCategorySection extends StatelessWidget {
  const _ToolCategorySection({
    required this.category,
    required this.serviceState,
    required this.onRecheckCategory,
    required this.onRecheckTarget,
  });

  final ToolCategory category;
  final RoutedProbeState<ServiceTarget, ServiceCheck> serviceState;
  final VoidCallback onRecheckCategory;
  final ValueChanged<ServiceTarget> onRecheckTarget;

  @override
  Widget build(BuildContext context) {
    final strings = IpInsightStrings.of(context);
    final targets = category.targets;
    var avail = 0;
    var checked = 0;
    for (final t in targets) {
      final v = serviceState.entryOf(t).value;
      if (v != null) {
        checked++;
        if (v.status == ServiceProbeStatus.available) avail++;
      }
    }
    final isLoading = targets.any(serviceState.isLoading);
    final glyph = switch (category) {
      ToolCategory.ai => AppGlyphs.sparkle,
      ToolCategory.streaming => AppGlyphs.radar,
      ToolCategory.general => AppGlyphs.tools,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        _SectionHeader(
          glyph: glyph,
          title: strings.categoryLabel(category),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              DashboardChip(
                label: checked == 0 ? '—/${targets.length}' : '$avail/${targets.length}',
                tone: checked == 0
                    ? DashboardChipTone.idle
                    : avail == targets.length
                    ? DashboardChipTone.ok
                    : DashboardChipTone.warn,
                dot: checked > 0,
              ),
              if (isLoading)
                const SizedBox.square(
                  dimension: 24,
                  child: Center(child: ActivityIndicator(size: 14)),
                )
              else
                Tooltip(
                  message: strings.recheckCategory,
                  child: PressRegion(
                    onTap: onRecheckCategory,
                    shape: AppShape.full,
                    overlay: PressRegion.hoverOverlay,
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: GlyphIcon(
                        AppGlyphs.refresh,
                        size: 14,
                        color: context.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Column(
          spacing: 8,
          children: [
            for (var i = 0; i < targets.length; i += 2)
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: _ToolTile(
                      target: targets[i],
                      entry: serviceState.entryOf(targets[i]),
                      onRecheck: () => onRecheckTarget(targets[i]),
                    ),
                  ),
                  if (i + 1 < targets.length)
                    Expanded(
                      child: _ToolTile(
                        target: targets[i + 1],
                        entry: serviceState.entryOf(targets[i + 1]),
                        onRecheck: () => onRecheckTarget(targets[i + 1]),
                      ),
                    )
                  else
                    const Expanded(child: SizedBox.shrink()),
                ],
              ),
          ],
        ),
      ],
    );
  }
}

class _ToolTile extends StatelessWidget {
  const _ToolTile({
    required this.target,
    required this.entry,
    required this.onRecheck,
  });

  final ServiceTarget target;
  final ProbeEntry<ServiceCheck> entry;
  final VoidCallback onRecheck;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final colors = DashboardColors.of(context);
    final check = entry.value;
    final statusColor = switch (check?.status) {
      ServiceProbeStatus.available => scheme.success,
      ServiceProbeStatus.originalsOnly ||
      ServiceProbeStatus.restricted ||
      ServiceProbeStatus.unsupportedRegion ||
      ServiceProbeStatus.disallowedIsp ||
      ServiceProbeStatus.blocked ||
      ServiceProbeStatus.comingSoon => scheme.warning,
      ServiceProbeStatus.unavailable ||
      ServiceProbeStatus.timeout ||
      ServiceProbeStatus.failed => scheme.error,
      null => scheme.onSurfaceVariant,
    };

    final statusText = _toolStatusLabel(context, check, entry.phase);
    final region = check?.region;
    final delay = check?.delay;

    return DashboardBlock(
      radius: DashboardCorner.tab + 2,
      color: colors.card,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      onTap: onRecheck,
      semanticLabel: '${target.label} $statusText',
      child: Row(
        spacing: 9,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              DecoratedBox(
                decoration: ShapeDecoration(
                  color: colors.tone,
                  shape: AppShape.all(11),
                ),
                child: SizedBox.square(
                  dimension: 34,
                  child: Center(
                    child: SvgPicture.asset(
                      'assets/images/services/${target.icon}.svg',
                      width: 18,
                      height: 18,
                      excludeFromSemantics: true,
                      theme: SvgTheme(currentColor: scheme.onSurface),
                    ),
                  ),
                ),
              ),
              Positioned(
                right: -2,
                bottom: -2,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: colors.card,
                    shape: AppShape.circle,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: DecoratedBox(
                      decoration: ShapeDecoration(
                        color: entry.isLoading ? scheme.primary : statusColor,
                        shape: AppShape.circle,
                      ),
                      child: const SizedBox.square(dimension: 7),
                    ),
                  ),
                ),
              ),
            ],
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              spacing: 2,
              children: [
                Row(
                  spacing: 4,
                  children: [
                    Expanded(
                      child: Text(
                        target.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyle.footnote
                            .of(context, emphasized: true)
                            .copyWith(color: scheme.onSurface),
                      ),
                    ),
                    if (region != null && region.isNotEmpty)
                      Text(
                        region.countryFlagEmoji,
                        style: AppTextStyle.caption1
                            .of(context)
                            .copyWith(fontFamily: FontFamily.twEmoji.value),
                      ),
                  ],
                ),
                if (entry.isLoading)
                  const SizedBox(
                    height: 14,
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: ActivityIndicator(size: 12),
                    ),
                  )
                else
                  Text(
                    delay != null &&
                            check?.status == ServiceProbeStatus.available
                        ? '$statusText · ${delay}ms'
                        : region != null && region.isNotEmpty
                        ? '$statusText · $region'
                        : statusText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.caption1
                        .of(context, emphasized: true)
                        .toTabular
                        .copyWith(color: statusColor),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _toolStatusLabel(
    BuildContext context,
    ServiceCheck? check,
    ProbePhase phase,
  ) {
    final l10n = context.appLocalizations;
    if (phase == ProbePhase.probing && check == null) {
      return l10n.loading;
    }
    if (check == null) {
      return phase == ProbePhase.failed
          ? l10n.serviceFailed
          : l10n.servicePending;
    }
    return switch (check.status) {
      ServiceProbeStatus.available => l10n.serviceAvailable,
      ServiceProbeStatus.unavailable => l10n.serviceUnavailable,
      ServiceProbeStatus.restricted => l10n.serviceRestricted,
      ServiceProbeStatus.disallowedIsp => l10n.serviceDisallowedIsp,
      ServiceProbeStatus.blocked => l10n.serviceBlocked,
      ServiceProbeStatus.unsupportedRegion => l10n.serviceUnsupportedRegion,
      ServiceProbeStatus.originalsOnly => l10n.serviceOriginalsOnly,
      ServiceProbeStatus.comingSoon => l10n.serviceComingSoon,
      ServiceProbeStatus.timeout => l10n.timeout,
      ServiceProbeStatus.failed => l10n.serviceFailed,
    };
  }
}

class _LeakAndLinkTab extends ConsumerWidget {
  const _LeakAndLinkTab({required this.insight});

  final IpInsightState insight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = IpInsightStrings.of(context);
    final scheme = context.colorScheme;
    final colors = DashboardColors.of(context);
    final leak = insight.leakReport;
    final link = insight.linkReport;
    final busyBoth = insight.isCheckingLeak || insight.isCheckingLink;

    final leakColor = switch (leak?.level) {
      LeakRiskLevel.safe => scheme.success,
      LeakRiskLevel.warning => scheme.warning,
      LeakRiskLevel.leak => scheme.error,
      null => scheme.onSurfaceVariant,
    };
    final linkColor = switch (link?.grade) {
      LinkQualityGrade.excellent || LinkQualityGrade.good => scheme.success,
      LinkQualityGrade.unstable => scheme.warning,
      LinkQualityGrade.poor => scheme.error,
      null => scheme.onSurfaceVariant,
    };
    final natColor = switch (link?.natType) {
      NatType.fullOrCone => scheme.success,
      NatType.symmetric => scheme.warning,
      NatType.udpBlocked => scheme.error,
      _ => scheme.onSurfaceVariant,
    };

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 8, 16, 28 + context.bottomInset),
      children: [
        // 2x2 Diagnostic KPI Grid
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: _DiagKpiCard(
                glyph: AppGlyphs.verified,
                title: strings.kpiPrivacy,
                value: leak != null ? strings.leakLevelLabel(leak.level) : '—',
                sub: leak?.cfColo != null
                    ? 'CF ${leak!.cfColo}'
                    : strings.dnsLeakLabel,
                accent: leakColor,
              ),
            ),
            Expanded(
              child: _DiagKpiCard(
                glyph: AppGlyphs.speed,
                title: strings.kpiLatency,
                value: link?.avgMs != null ? '${link!.avgMs} ms' : '—',
                sub: link?.jitterMs != null
                    ? '±${link!.jitterMs!.toStringAsFixed(1)} ms · ${strings.linkGradeLabel(link.grade)}'
                    : strings.jitterLossLabel,
                accent: linkColor,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: _DiagKpiCard(
                glyph: AppGlyphs.cloudDownload,
                title: strings.kpiSpeed,
                value: link?.downloadMbps != null
                    ? '${link!.downloadMbps} Mbps'
                    : '—',
                sub: link != null
                    ? '丢包 ${link.lossPercent.toStringAsFixed(0)}% · TTFB ${link.ttfbMs ?? '--'}ms'
                    : strings.throughputLabel,
                accent: (link?.lossPercent ?? 0) > 0
                    ? scheme.error
                    : scheme.primary,
              ),
            ),
            Expanded(
              child: _DiagKpiCard(
                glyph: AppGlyphs.dns,
                title: strings.kpiNat,
                value: link != null ? strings.natTypeLabelOf(link.natType) : '—',
                sub: 'RFC 5389 STUN',
                accent: natColor,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        // Action Bar
        Row(
          spacing: 8,
          children: [
            Expanded(
              flex: 5,
              child: FilledButton.icon(
                onPressed: busyBoth
                    ? null
                    : () {
                        final ctrl = ref.read(ipInsightProvider.notifier);
                        ctrl.runLeakDiagnostics();
                        ctrl.runLinkDiagnostics(includeThroughput: true);
                      },
                icon: const GlyphIcon(AppGlyphs.bolt, size: 16),
                label: Text(
                  busyBoth ? strings.checking : strings.runBothDiagBtn,
                ),
              ),
            ),
            Expanded(
              flex: 4,
              child: TonalButton(
                label: strings.runLeakBtn,
                glyph: AppGlyphs.verified,
                onPressed: insight.isCheckingLeak
                    ? null
                    : () => ref
                          .read(ipInsightProvider.notifier)
                          .runLeakDiagnostics(),
              ),
            ),
            Expanded(
              flex: 4,
              child: TonalButton(
                label: strings.runLinkBtn,
                glyph: AppGlyphs.speed,
                onPressed: insight.isCheckingLink
                    ? null
                    : () => ref
                          .read(ipInsightProvider.notifier)
                          .runLinkDiagnostics(includeThroughput: true),
              ),
            ),
          ],
        ),
        if (link != null && link.samplesMs.isNotEmpty) ...[
          const SizedBox(height: 14),
          _SectionHeader(
            glyph: AppGlyphs.speed,
            title: strings.sectionRttChart,
            trailing: DashboardChip(
              label: strings.linkGradeLabel(link.grade),
              tone:
                  link.grade == LinkQualityGrade.excellent ||
                      link.grade == LinkQualityGrade.good
                  ? DashboardChipTone.ok
                  : DashboardChipTone.warn,
              dot: true,
            ),
          ),
          const SizedBox(height: 8),
          _RttChartCard(link: link),
        ],
        generateSection(
          title: strings.sectionLeak,
          items: [
            if (leak == null)
              ListItem(
                title: Text(
                  insight.isCheckingLeak
                      ? strings.checking
                      : strings.runLeakBtn,
                ),
              )
            else ...[
              DetailRow(
                title: strings.dnsLeakLabel,
                value: Text(
                  leak.dnsGeo ?? leak.dnsIp ?? '—',
                  style: TextStyle(
                    color: leak.dnsLeakDetected ? scheme.error : scheme.success,
                  ),
                ),
              ),
              DetailRow(
                title: strings.ipv4ExitLabel,
                copyText: leak.ipv4,
                value: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 5,
                  children: [
                    if (leak.ipv4Country != null)
                      Text(
                        leak.ipv4Country!.countryFlagEmoji,
                        style: TextStyle(fontFamily: FontFamily.twEmoji.value),
                      ),
                    Text(
                      leak.ipv4 ?? '—',
                      style: AppTextStyle.subheadline.of(context).toJetBrainsMono,
                    ),
                  ],
                ),
              ),
              DetailRow(
                title: strings.ipv6ExitLabel,
                copyText: leak.ipv6,
                value: leak.ipv6 == null
                    ? const Text('—')
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 5,
                        children: [
                          if (leak.ipv6Country != null)
                            Text(
                              leak.ipv6Country!.countryFlagEmoji,
                              style: TextStyle(
                                fontFamily: FontFamily.twEmoji.value,
                              ),
                            ),
                          Flexible(
                            child: Text(
                              leak.ipv6!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyle.footnote
                                  .of(context)
                                  .toJetBrainsMono
                                  .copyWith(
                                    color: leak.ipv6LeakDetected
                                        ? scheme.error
                                        : scheme.onSurface,
                                  ),
                            ),
                          ),
                        ],
                      ),
              ),
              DetailRow(
                title: strings.cfEdgeLabel,
                value: Text(
                  [
                    if (leak.cfColo != null) leak.cfColo!,
                    if (leak.cfLoc != null) leak.cfLoc!,
                    if (leak.cfTls != null) leak.cfTls!,
                  ].join(' · '),
                ),
              ),
            ],
          ],
        ),
        if (leak != null && leak.advice.isNotEmpty) ...[
          const SizedBox(height: 10),
          for (final tip in leak.advice)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: ShapeDecoration(
                  color: switch (leak.level) {
                    LeakRiskLevel.safe => colors.okContainer,
                    LeakRiskLevel.warning => colors.warnContainer,
                    LeakRiskLevel.leak => scheme.errorContainer,
                  },
                  shape: AppShape.all(DashboardCorner.tab),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 10,
                  children: [
                    GlyphIcon(
                      leak.level == LeakRiskLevel.safe
                          ? AppGlyphs.checkCircle
                          : AppGlyphs.warning,
                      size: 16,
                      color: switch (leak.level) {
                        LeakRiskLevel.safe => colors.onOkContainer,
                        LeakRiskLevel.warning => colors.onWarnContainer,
                        LeakRiskLevel.leak => scheme.onErrorContainer,
                      },
                    ),
                    Expanded(
                      child: Text(
                        tip,
                        style: AppTextStyle.footnote
                            .of(context)
                            .copyWith(
                              color: switch (leak.level) {
                                LeakRiskLevel.safe => colors.onOkContainer,
                                LeakRiskLevel.warning => colors.onWarnContainer,
                                LeakRiskLevel.leak => scheme.onErrorContainer,
                              },
                            ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
        if (link != null)
          generateSection(
            title: strings.sectionLink,
            items: [
              DetailRow(
                title: strings.rttAvgLabel,
                value: Text(
                  link.avgMs == null
                      ? '—'
                      : '${link.avgMs} ms (${link.minMs}–${link.maxMs} ms)',
                ),
              ),
              DetailRow(
                title: strings.jitterLossLabel,
                value: Text(
                  '${link.jitterMs?.toStringAsFixed(1) ?? '--'} ms · ${link.lossPercent.toStringAsFixed(0)}%',
                  style: TextStyle(
                    color: link.lossPercent > 0 ? scheme.error : scheme.success,
                  ),
                ),
              ),
              DetailRow(
                title: strings.throughputLabel,
                value: Text(
                  link.downloadMbps != null
                      ? '${link.downloadMbps} Mbps · TTFB ${link.ttfbMs ?? '--'}ms'
                      : '—',
                ),
              ),
              DetailRow(
                title: strings.natTypeLabel,
                value: Text(
                  strings.natTypeLabelOf(link.natType),
                  style: TextStyle(color: natColor),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

class _DiagKpiCard extends StatelessWidget {
  const _DiagKpiCard({
    required this.glyph,
    required this.title,
    required this.value,
    required this.sub,
    required this.accent,
  });

  final Glyph glyph;
  final String title;
  final String value;
  final String sub;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final colors = DashboardColors.of(context);
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: ShapeDecoration(
        color: colors.card,
        shape: AppShape.all(DashboardCorner.block),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 5,
        children: [
          Row(
            spacing: 6,
            children: [
              GlyphIcon(glyph, size: 14, color: accent),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DashboardText.label(context),
                ),
              ),
            ],
          ),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.headline
                .of(context, emphasized: true)
                .toTabular
                .copyWith(color: accent),
          ),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: DashboardText.label(context),
          ),
        ],
      ),
    );
  }
}

class _RttChartCard extends StatelessWidget {
  const _RttChartCard({required this.link});

  final LinkHealthReport link;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final colors = DashboardColors.of(context);
    final samples = link.samplesMs;
    final valid = samples.whereType<int>().toList();
    final peak = valid.isEmpty
        ? 200
        : math.max(80, valid.reduce(math.max) + 25).clamp(80, 2000);
    final avgRatio = link.avgMs == null
        ? null
        : (link.avgMs! / peak).clamp(0.08, 0.95);

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      decoration: ShapeDecoration(
        color: colors.card,
        shape: AppShape.all(DashboardCorner.block),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Row(
            spacing: 8,
            children: [
              if (link.minMs != null)
                _MiniStatTag('Min ${link.minMs}ms', scheme.success),
              if (link.avgMs != null)
                _MiniStatTag('Avg ${link.avgMs}ms', scheme.primary),
              if (link.maxMs != null)
                _MiniStatTag('Max ${link.maxMs}ms', scheme.warning),
              if (link.jitterMs != null)
                _MiniStatTag(
                  '±${link.jitterMs!.toStringAsFixed(1)}ms',
                  scheme.onSurfaceVariant,
                ),
            ],
          ),
          SizedBox(
            height: 86,
            child: Stack(
              children: [
                if (avgRatio != null)
                  Positioned.fill(
                    bottom: 18,
                    child: CustomPaint(
                      painter: _DashedLinePainter(
                        yRatio: 1.0 - avgRatio,
                        color: scheme.primary.withValues(alpha: 0.42),
                      ),
                    ),
                  ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: 8,
                  children: [
                    for (final ms in samples)
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          spacing: 4,
                          children: [
                            Expanded(
                              child: Align(
                                alignment: Alignment.bottomCenter,
                                child: FractionallySizedBox(
                                  heightFactor: ms == null
                                      ? 0.14
                                      : (ms / peak).clamp(0.14, 1.0),
                                  child: Container(
                                    decoration: ShapeDecoration(
                                      color: ms == null
                                          ? scheme.error
                                          : ms < 120
                                          ? scheme.success
                                          : ms < 260
                                          ? scheme.primary
                                          : ms < 420
                                          ? scheme.warning
                                          : scheme.error,
                                      shape: AppShape.all(6),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Text(
                              ms == null ? '×' : '$ms',
                              maxLines: 1,
                              style: AppTextStyle.caption1
                                  .of(context)
                                  .toTabular
                                  .copyWith(
                                    fontSize: 10,
                                    color: ms == null
                                        ? scheme.error
                                        : scheme.onSurfaceVariant,
                                  ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniStatTag extends StatelessWidget {
  const _MiniStatTag(this.label, this.color);

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final colors = DashboardColors.of(context);
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: colors.tone,
        shape: AppShape.full,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Text(
          label,
          style: AppTextStyle.caption1
              .of(context, emphasized: true)
              .toTabular
              .copyWith(color: color),
        ),
      ),
    );
  }
}

class _DashedLinePainter extends CustomPainter {
  const _DashedLinePainter({required this.yRatio, required this.color});

  final double yRatio;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height * yRatio.clamp(0.0, 1.0);
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.2;
    const dash = 4.0;
    const gap = 4.0;
    var x = 0.0;
    while (x < size.width) {
      canvas.drawLine(
        Offset(x, y),
        Offset(math.min(x + dash, size.width), y),
        paint,
      );
      x += dash + gap;
    }
  }

  @override
  bool shouldRepaint(_DashedLinePainter oldDelegate) =>
      oldDelegate.yRatio != yRatio || oldDelegate.color != color;
}

class _CustomProbeResultRow extends StatelessWidget {
  const _CustomProbeResultRow({required this.result});

  final CustomProbeResult result;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final color = result.available ? scheme.success : scheme.error;
    final status = result.available
        ? 'HTTP ${result.statusCode} · ${result.latencyMs ?? '--'}ms'
        : (result.statusCode != null
              ? 'HTTP ${result.statusCode}'
              : 'Failed');
    return ListItem(
      title: Row(
        spacing: 8,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  result.rule.name,
                  style: AppTextStyle.subheadline.of(context, emphasized: true),
                ),
                Text(
                  result.rule.url,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: DashboardText.label(context),
                ),
              ],
            ),
          ),
          DashboardChip(
            label: status,
            tone: result.available
                ? DashboardChipTone.ok
                : DashboardChipTone.warn,
            dot: true,
          ),
        ],
      ),
      trailing: DecoratedBox(
        decoration: ShapeDecoration(color: color, shape: AppShape.circle),
        child: const SizedBox.square(dimension: 0),
      ),
    );
  }
}

class _SourceVerdictRow extends StatelessWidget {
  const _SourceVerdictRow({required this.verdict});

  final IpSourceVerdict verdict;

  @override
  Widget build(BuildContext context) {
    final strings = IpInsightStrings.of(context);
    final scheme = context.colorScheme;
    final colors = DashboardColors.of(context);

    final risk = verdict.riskScore;
    final statusColor = switch (verdict.status) {
      IpSourceProbeStatus.ok =>
        (risk ?? 0) >= 60
            ? scheme.error
            : (risk ?? 0) >= 30
            ? scheme.warning
            : scheme.success,
      IpSourceProbeStatus.rateLimited ||
      IpSourceProbeStatus.timeout => scheme.warning,
      IpSourceProbeStatus.failed => scheme.error,
    };

    final summaryParts = <String>[
      if (verdict.succeeded) ...[
        if (verdict.networkKind != IpNetworkKind.unknown)
          strings.networkKindShort(verdict.networkKind),
        if (risk != null) 'Risk $risk',
        if (verdict.isBroadcast == true)
          strings.broadcastLabel(IpBroadcastKind.broadcast)
        else if (verdict.isBroadcast == false)
          strings.broadcastLabel(IpBroadcastKind.nativeIp),
        if (verdict.isAbuser) 'Abuser',
        if (verdict.isTor) 'Tor',
        if (verdict.isVpn) 'VPN',
        if (verdict.isProxy) 'Proxy',
      ] else
        strings.sourceStatusLabel(verdict.status),
    ];

    return ListItem(
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      spacing: 6,
                      children: [
                        Text(
                          verdict.source.label,
                          style: AppTextStyle.subheadline.of(
                            context,
                            emphasized: true,
                          ),
                        ),
                        if (verdict.source.requiresKey)
                          _MiniStatTag('BYOK', scheme.primary),
                      ],
                    ),
                    Text(
                      verdict.source.domain,
                      style: DashboardText.label(context),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    summaryParts.isEmpty
                        ? strings.sourceStatusLabel(verdict.status)
                        : summaryParts.join(' · '),
                    style: AppTextStyle.footnote
                        .of(context, emphasized: true)
                        .toTabular
                        .copyWith(color: statusColor),
                  ),
                  if (verdict.latencyMs != null)
                    Text(
                      '${verdict.latencyMs} ms',
                      style: DashboardText.label(context),
                    ),
                ],
              ),
            ],
          ),
          if (verdict.succeeded && risk != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: SizedBox(
                height: 4,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(color: colors.tone2),
                    FractionallySizedBox(
                      alignment: AlignmentDirectional.centerStart,
                      widthFactor: (risk / 100.0).clamp(0.03, 1.0),
                      child: ColoredBox(color: statusColor),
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
