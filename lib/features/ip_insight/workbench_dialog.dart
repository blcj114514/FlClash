import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/service_probe.dart';
import 'package:fl_clash/providers/config.dart';
import 'package:fl_clash/providers/service_status.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/views/dashboard/widgets/card.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'ip_insight_sheet.dart';
import 'ip_insight_tabs.dart';
import 'l10n.dart';
import 'leak_check.dart';
import 'models.dart';
import 'provider.dart';
import 'report_exporter.dart';
import 'score_gauge.dart';

/// Opens the dual-pane desktop workbench.
Future<void> showIpInsightWorkbench(
  BuildContext context, {
  int initialTab = 0,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'IP Insight Workbench',
    barrierColor: const Color(0x8A000000),
    transitionDuration: const Duration(milliseconds: 220),
    transitionBuilder: (context, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
    pageBuilder: (context, _, _) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1060, maxHeight: 760),
            child: DefaultTextStyle(
              style: AppTextStyle.body
                  .of(context)
                  .copyWith(color: context.colorScheme.onSurface),
              child: _IpInsightWorkbenchDialog(initialTab: initialTab),
            ),
          ),
        ),
      );
    },
  );
}

class _IpInsightWorkbenchDialog extends ConsumerStatefulWidget {
  const _IpInsightWorkbenchDialog({required this.initialTab});

  final int initialTab;

  @override
  ConsumerState<_IpInsightWorkbenchDialog> createState() =>
      _IpInsightWorkbenchDialogState();
}

class _IpInsightWorkbenchDialogState
    extends ConsumerState<_IpInsightWorkbenchDialog> {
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
      aiRisk: insight.aiRisk,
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
    final colors = DashboardColors.of(context);
    final insight = ref.watch(ipInsightProvider);
    final batchScan = ref.watch(ipInsightBatchScanProvider);
    final serviceState = ref.watch(serviceStatusProvider);
    final settings = ref.watch(ipInsightSettingsProvider);
    final routeReady = ref.watch(ipInsightRouteReadyProvider);
    final hideIp = ref.watch(appSettingProvider.select((s) => s.hideIp));
    final report = insight.report;
    final aiRisk = insight.aiRisk;

    final anyToolLoading = ToolCategory.allTargets.any(serviceState.isLoading);
    final isLoading =
        insight.isEvaluating ||
        insight.isCheckingAiRisk ||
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

    final navItems = [
      (AppGlyphs.verified, strings.tabOverview, null as Color?),
      (AppGlyphs.speed, strings.tabLeakLink, leakDot),
      (AppGlyphs.nodeGroup, strings.tabBatch, batchDot),
      (AppGlyphs.clock, strings.tabGuardHistory, guardDot),
      (AppGlyphs.sliders, strings.tabSettings, null),
    ];

    final displayIp = insight.ip == null
        ? strings.waitingOutbound
        : hideIp
        ? maskIpAddress(insight.ip!)
        : insight.ip!;

    return DecoratedBox(
      decoration: ShapeDecoration(
        color: scheme.surfaceContainerLow,
        shape: AppShape.all(24),
        shadows: DashboardShadows.e1(context),
      ),
      child: ClipRSuperellipse(
        borderRadius: BorderRadius.circular(24),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 292,
              color: colors.card,
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  Row(
                    spacing: 8,
                    children: [
                      GlyphIcon(
                        AppGlyphs.verified,
                        size: 18,
                        color: scheme.primary,
                      ),
                      Expanded(
                        child: Text(
                          strings.sheetTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyle.headline.of(
                            context,
                            emphasized: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  // Compact Sidebar Hero Score Tile
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: ShapeDecoration(
                      color: colors.tone.withValues(alpha: 0.72),
                      shape: AppShape.all(18),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 10,
                      children: [
                        Row(
                          spacing: 12,
                          children: [
                            PurityScoreGauge(
                              score: report?.estimatedScore,
                              grade: report?.estimatedGrade,
                              size: 68,
                              strokeWidth: 6,
                              loading: insight.isEvaluating,
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                spacing: 4,
                                children: [
                                  if (report != null && report.hasScore)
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
                                  Text(
                                    displayIp,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTextStyle.footnote
                                        .of(context, emphasized: true)
                                        .toJetBrainsMono,
                                  ),
                                  if (report != null)
                                    Text(
                                      [
                                        if (report.countryCode != null)
                                          report.countryCode!,
                                        strings.networkKindShort(
                                          report.networkKind,
                                        ),
                                        if (report.fromCache)
                                          strings.cachedTag
                                        else
                                          strings.liveTag,
                                      ].join(' · '),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: DashboardText.label(context),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (report != null &&
                            (report.googleRedirectedToCn ||
                                aiRisk?.chatGpt.isDegraded == true ||
                                (report.dnsbl?.hitCount ?? 0) > 0))
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              if (report.googleRedirectedToCn)
                                DashboardChip(
                                  label: strings.googleCnBadge,
                                  tone: DashboardChipTone.warn,
                                  dot: true,
                                ),
                              if (aiRisk?.chatGpt.isDegraded == true)
                                DashboardChip(
                                  label:
                                      'PoW ${aiRisk!.chatGpt.powDifficulty ?? 'Low'}',
                                  tone: DashboardChipTone.warn,
                                  dot: true,
                                ),
                              if ((report.dnsbl?.hitCount ?? 0) > 0)
                                DashboardChip(
                                  label: 'DNSBL ${report.dnsbl!.hitCount}',
                                  tone: DashboardChipTone.warn,
                                  dot: true,
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
                  // Vertical Navigation Rail
                  Expanded(
                    child: PrismListView(
                      itemCount: navItems.length,
                      gap: 4,
                      itemBuilder: (context, idx) {
                        final (glyph, label, dotColor) = navItems[idx];
                        final active = idx == _tab;
                        final fg = active
                            ? scheme.onPrimaryContainer
                            : scheme.onSurfaceVariant;
                        return PressRegion(
                          onTap: () => setState(() => _tab = idx),
                          shape: AppShape.all(14),
                          overlay: PressRegion.hoverOverlay,
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 11,
                            ),
                            decoration: ShapeDecoration(
                              color: active
                                  ? scheme.primaryContainer
                                  : const Color(0x00000000),
                              shape: AppShape.all(14),
                            ),
                            child: Row(
                              spacing: 10,
                              children: [
                                GlyphIcon(glyph, size: 17, color: fg),
                                Expanded(
                                  child: Text(
                                    label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTextStyle.subheadline
                                        .of(context, emphasized: active)
                                        .copyWith(color: fg),
                                  ),
                                ),
                                if (dotColor != null)
                                  DecoratedBox(
                                    decoration: ShapeDecoration(
                                      color: dotColor,
                                      shape: AppShape.circle,
                                    ),
                                    child: const SizedBox.square(dimension: 7),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  // Geek Matrix vs Compact Toggle
                  SegmentedControl<bool>(
                    value: settings.geekViewMode,
                    segments: [
                      (false, strings.compactViewLabel),
                      (true, strings.geekViewLabel),
                    ],
                    onChanged: (geek) => ref
                        .read(ipInsightSettingsProvider.notifier)
                        .update((s) => s.copyWith(geekViewMode: geek)),
                  ),
                  // Bottom Action Buttons
                  FilledButton.icon(
                    onPressed: !settings.diagnosticsEnabled
                        ? () => setState(() => _tab = 4)
                        : isLoading || !routeReady
                        ? null
                        : () => ref
                              .read(ipInsightProvider.notifier)
                              .runFullCheckup(),
                    icon: isLoading
                        ? const ActivityIndicator(size: 14)
                        : const GlyphIcon(AppGlyphs.bolt, size: 16, fill: 1),
                    label: Text(
                      isLoading ? strings.checking : strings.runCheckup,
                    ),
                  ),
                  if (report != null)
                    TonalButton(
                      glyph: AppGlyphs.copy,
                      label: strings.exportMarkdown,
                      onPressed: () => _copyReport(context),
                    ),
                ],
              ),
            ),
            // Vertical divider
            Container(width: 1, color: colors.tone2),
            // Right Expanded Detail Pane
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    height: 56,
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLow,
                      border: Border(
                        bottom: BorderSide(color: colors.tone2, width: 1),
                      ),
                    ),
                    child: Row(
                      spacing: 10,
                      children: [
                        GlyphIcon(
                          navItems[_tab].$1,
                          size: 18,
                          color: scheme.primary,
                        ),
                        Expanded(
                          child: Text(
                            navItems[_tab].$2,
                            style: AppTextStyle.headline.of(
                              context,
                              emphasized: true,
                            ),
                          ),
                        ),
                        PressRegion(
                          onTap: () => Navigator.of(context).pop(),
                          shape: AppShape.full,
                          overlay: PressRegion.hoverOverlay,
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: GlyphIcon(
                              AppGlyphs.close,
                              size: 18,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      child: KeyedSubtree(
                        key: ValueKey(_tab),
                        child: switch (_tab) {
                          0 => IpInsightOverviewContent(
                            insight: insight,
                            serviceState: serviceState,
                            onJumpTab: (idx) => setState(() => _tab = idx),
                          ),
                          1 => IpInsightLeakLinkContent(insight: insight),
                          2 => const BatchScannerTab(),
                          3 => GuardAndHistoryTab(insight: insight),
                          _ => const SettingsAndCustomTab(),
                        },
                      ),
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
