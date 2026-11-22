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
    final insight = ref.watch(ipInsightProvider);
    final serviceState = ref.watch(serviceStatusProvider);
    final anyToolLoading = ToolCategory.allTargets.any(serviceState.isLoading);
    final isLoading =
        insight.isEvaluating ||
        insight.isCheckingLeak ||
        insight.isCheckingLink ||
        anyToolLoading;

    final tabs = [
      strings.tabOverview,
      strings.tabLeakLink,
      strings.tabBatch,
      strings.tabGuardHistory,
      strings.tabSettings,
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
            child: switch (_tab) {
              0 => _OverviewTab(insight: insight, serviceState: serviceState),
              1 => _LeakAndLinkTab(insight: insight),
              2 => const BatchScannerTab(),
              3 => GuardAndHistoryTab(insight: insight),
              _ => const SettingsAndCustomTab(),
            },
          ),
        ],
      ),
    );
  }
}

class _SheetTabStrip extends StatelessWidget {
  const _SheetTabStrip({
    required this.tabs,
    required this.selected,
    required this.onSelect,
  });

  final List<String> tabs;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = DashboardColors.of(context);
    final scheme = context.colorScheme;
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        itemCount: tabs.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (context, index) {
          final active = index == selected;
          return PressRegion(
            onTap: () => onSelect(index),
            shape: AppShape.full,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: ShapeDecoration(
                color: active ? scheme.primary : colors.tone,
                shape: AppShape.full,
              ),
              child: Center(
                child: Text(
                  tabs[index],
                  maxLines: 1,
                  style: AppTextStyle.caption1
                      .of(context, emphasized: true)
                      .copyWith(
                        color: active
                            ? scheme.onPrimary
                            : scheme.onSurfaceVariant,
                      ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _OverviewTab extends ConsumerWidget {
  const _OverviewTab({
    required this.insight,
    required this.serviceState,
  });

  final IpInsightState insight;
  final RoutedProbeState<ServiceTarget, ServiceCheck> serviceState;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = IpInsightStrings.of(context);
    final hideIp = ref.watch(
      appSettingProvider.select((state) => state.hideIp),
    );
    final report = insight.report;

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 6, 16, 24 + context.bottomInset),
      children: [
        _HeroScoreCard(insight: insight, hideIp: hideIp),
        if (report != null) ...[
          generateSection(
            title: strings.sectionOverview,
            items: _buildProfileRows(context, strings, report, hideIp),
          ),
          generateSection(
            title: strings.sectionScoreBreakdown,
            items: _buildBreakdownRows(context, strings, report.breakdown),
          ),
        ],
        for (final category in ToolCategory.values)
          generateSection(
            title: strings.categoryLabel(category),
            items: [
              for (final target in category.targets)
                _ToolRow(
                  target: target,
                  entry: serviceState.entryOf(target),
                  onRecheck: () => ref
                      .read(serviceStatusProvider.notifier)
                      .refresh([target]),
                ),
            ],
          ),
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
      if (report.countryCode != null) report.countryCode!.countryFlagEmoji,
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
        value: Text(displayIp),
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
              ? '${strings.broadcastLabel(report.broadcastKind)} (${report.asnCountryCode} -> ${report.countryCode})'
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
      if (locationParts.isNotEmpty)
        DetailRow(
          title: strings.fieldLocation,
          value: Text(locationParts.join(' ')),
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

  List<Widget> _buildBreakdownRows(
    BuildContext context,
    IpInsightStrings strings,
    IpScoreBreakdown breakdown,
  ) {
    final scheme = context.colorScheme;
    String fmtDelta(int delta) => delta > 0 ? '+$delta' : '$delta';
    Color deltaColor(int delta) {
      if (delta > 0) return scheme.success;
      if (delta <= -15) return scheme.error;
      if (delta < 0) return scheme.warning;
      return scheme.onSurfaceVariant;
    }

    return [
      DetailRow(
        title: strings.breakdownBase,
        value: Text('${breakdown.baseScore}'),
      ),
      DetailRow(
        title: strings.breakdownNetwork,
        value: Text(
          fmtDelta(breakdown.networkAdjustment),
          style: TextStyle(color: deltaColor(breakdown.networkAdjustment)),
        ),
      ),
      DetailRow(
        title:
            '${strings.breakdownRisk} (${breakdown.weightedRiskScore.toStringAsFixed(0)}/100)',
        value: Text(
          fmtDelta(breakdown.riskPenalty),
          style: TextStyle(color: deltaColor(breakdown.riskPenalty)),
        ),
      ),
      DetailRow(
        title: strings.breakdownAnonymity,
        value: Text(
          fmtDelta(breakdown.anonymityPenalty),
          style: TextStyle(color: deltaColor(breakdown.anonymityPenalty)),
        ),
      ),
      DetailRow(
        title: strings.breakdownBroadcast,
        value: Text(
          fmtDelta(breakdown.broadcastPenalty),
          style: TextStyle(color: deltaColor(breakdown.broadcastPenalty)),
        ),
      ),
      DetailRow(
        title: strings.breakdownConsensus,
        value: Text(
          fmtDelta(breakdown.consensusBonus),
          style: TextStyle(color: deltaColor(breakdown.consensusBonus)),
        ),
      ),
    ];
  }
}

class _LeakAndLinkTab extends ConsumerWidget {
  const _LeakAndLinkTab({required this.insight});

  final IpInsightState insight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = IpInsightStrings.of(context);
    final scheme = context.colorScheme;
    final leak = insight.leakReport;
    final link = insight.linkReport;

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 10, 16, 24 + context.bottomInset),
      children: [
        Row(
          spacing: 10,
          children: [
            Expanded(
              child: FilledButton(
                onPressed: insight.isCheckingLeak
                    ? null
                    : () => ref
                          .read(ipInsightProvider.notifier)
                          .runLeakDiagnostics(),
                child: Text(
                  insight.isCheckingLeak ? strings.checking : strings.runLeakBtn,
                ),
              ),
            ),
            Expanded(
              child: FilledButton(
                onPressed: insight.isCheckingLink
                    ? null
                    : () => ref
                          .read(ipInsightProvider.notifier)
                          .runLinkDiagnostics(includeThroughput: true),
                child: Text(
                  insight.isCheckingLink ? strings.checking : strings.runLinkBtn,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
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
                title: strings.sectionLeak,
                value: Text(
                  strings.leakLevelLabel(leak.level),
                  style: TextStyle(
                    color: switch (leak.level) {
                      LeakRiskLevel.safe => scheme.success,
                      LeakRiskLevel.warning => scheme.warning,
                      LeakRiskLevel.leak => scheme.error,
                    },
                  ),
                ),
              ),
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
                value: Text(
                  [
                    if (leak.ipv4Country != null)
                      leak.ipv4Country!.countryFlagEmoji,
                    leak.ipv4 ?? '—',
                  ].join(' '),
                ),
              ),
              DetailRow(
                title: strings.ipv6ExitLabel,
                value: Text(
                  leak.ipv6 == null
                      ? '—'
                      : [
                          if (leak.ipv6Country != null)
                            leak.ipv6Country!.countryFlagEmoji,
                          leak.ipv6!,
                        ].join(' '),
                  style: TextStyle(
                    color: leak.ipv6LeakDetected
                        ? scheme.error
                        : scheme.onSurface,
                  ),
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
              for (final tip in leak.advice)
                ListItem(
                  title: Text(
                    tip,
                    style: AppTextStyle.footnote
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
            ],
          ],
        ),
        generateSection(
          title: strings.sectionLink,
          items: [
            if (link == null)
              ListItem(
                title: Text(
                  insight.isCheckingLink
                      ? strings.checking
                      : strings.runLinkBtn,
                ),
              )
            else ...[
              DetailRow(
                title: strings.sectionLink,
                value: Text(
                  strings.linkGradeLabel(link.grade),
                  style: TextStyle(
                    color: switch (link.grade) {
                      LinkQualityGrade.excellent ||
                      LinkQualityGrade.good => scheme.success,
                      LinkQualityGrade.unstable => scheme.warning,
                      LinkQualityGrade.poor => scheme.error,
                    },
                  ),
                ),
              ),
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
                  style: TextStyle(
                    color: link.natType == NatType.fullOrCone
                        ? scheme.success
                        : link.natType == NatType.symmetric
                        ? scheme.warning
                        : scheme.error,
                  ),
                ),
              ),
              _RttBarStrip(samplesMs: link.samplesMs),
            ],
          ],
        ),
      ],
    );
  }
}

class _RttBarStrip extends StatelessWidget {
  const _RttBarStrip({required this.samplesMs});

  final List<int?> samplesMs;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final colors = DashboardColors.of(context);
    final valid = samplesMs.whereType<int>().toList();
    final peak = valid.isEmpty
        ? 200
        : valid.reduce((a, b) => a > b ? a : b).clamp(80, 2000);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      child: SizedBox(
        height: 44,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          spacing: 6,
          children: [
            for (final ms in samplesMs)
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  spacing: 3,
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          height: ms == null
                              ? 6
                              : ((ms / peak) * 28).clamp(6.0, 28.0),
                          decoration: ShapeDecoration(
                            color: ms == null
                                ? scheme.error
                                : ms > 300
                                ? scheme.warning
                                : scheme.primary,
                            shape: AppShape.all(4),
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
                            fontSize: 9.5,
                            color: ms == null
                                ? scheme.error
                                : colors.thumb,
                          ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _HeroScoreCard extends StatelessWidget {
  const _HeroScoreCard({
    required this.insight,
    required this.hideIp,
  });

  final IpInsightState insight;
  final bool hideIp;

  @override
  Widget build(BuildContext context) {
    final strings = IpInsightStrings.of(context);
    final colors = DashboardColors.of(context);
    final scheme = context.colorScheme;
    final report = insight.report;

    return Container(
      margin: const EdgeInsets.only(top: 6, bottom: 6),
      padding: const EdgeInsets.all(18),
      decoration: ShapeDecoration(
        color: colors.card,
        shape: AppShape.all(DashboardCorner.mobileBlock),
        shadows: DashboardShadows.e1(context),
      ),
      child: Row(
        spacing: 16,
        children: [
          PurityScoreGauge(
            score: report?.score,
            grade: report?.grade,
            size: 82,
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
                        label: strings.networkKindShort(report.networkKind),
                      ),
                    if (report != null &&
                        report.broadcastKind != IpBroadcastKind.unknown)
                      DashboardChip(
                        label: strings.broadcastLabel(report.broadcastKind),
                        tone: report.broadcastKind == IpBroadcastKind.nativeIp
                            ? DashboardChipTone.ok
                            : DashboardChipTone.idle,
                      ),
                  ],
                ),
                Text(
                  insight.ip == null
                      ? strings.waitingOutbound
                      : hideIp
                      ? '*****'
                      : insight.ip!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.headline
                      .of(context, emphasized: true)
                      .toTabular,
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
    );
  }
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
          Text(
            status,
            style: AppTextStyle.footnote
                .of(context, emphasized: true)
                .toTabular
                .copyWith(color: color),
          ),
        ],
      ),
    );
  }
}

class _ToolRow extends StatelessWidget {
  const _ToolRow({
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

    return ListItem(
      onTap: onRecheck,
      leading: SizedBox.square(
        dimension: 24,
        child: Center(
          child: SvgPicture.asset(
            'assets/images/services/${target.icon}.svg',
            width: 18,
            height: 18,
            excludeFromSemantics: true,
            theme: SvgTheme(currentColor: scheme.onSurfaceVariant),
          ),
        ),
      ),
      title: Row(
        spacing: 8,
        children: [
          Expanded(
            child: Text(
              target.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (region != null && region.isNotEmpty)
            Text(
              '${region.countryFlagEmoji} $region',
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
          if (entry.isLoading)
            const ActivityIndicator(size: 14)
          else
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 6,
              children: [
                DecoratedBox(
                  decoration: ShapeDecoration(
                    color: statusColor,
                    shape: AppShape.circle,
                  ),
                  child: const SizedBox.square(dimension: 7),
                ),
                Text(
                  delay != null &&
                          check?.status == ServiceProbeStatus.available
                      ? '$statusText · ${delay}ms'
                      : statusText,
                  style: AppTextStyle.footnote
                      .of(context, emphasized: true)
                      .toTabular
                      .copyWith(color: statusColor),
                ),
              ],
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

class _SourceVerdictRow extends StatelessWidget {
  const _SourceVerdictRow({required this.verdict});

  final IpSourceVerdict verdict;

  @override
  Widget build(BuildContext context) {
    final strings = IpInsightStrings.of(context);
    final scheme = context.colorScheme;

    final statusColor = switch (verdict.status) {
      IpSourceProbeStatus.ok =>
        (verdict.riskScore ?? 0) >= 60
            ? scheme.error
            : (verdict.riskScore ?? 0) >= 30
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
        if (verdict.riskScore != null) 'Risk ${verdict.riskScore}',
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
      title: Row(
        spacing: 8,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  verdict.source.label,
                  style: AppTextStyle.subheadline.of(context, emphasized: true),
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
    );
  }
}
