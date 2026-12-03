import 'dart:math' as math;

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/service_probe.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/views/dashboard/widgets/card.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'ai_guard.dart';
import 'batch_scanner.dart';
import 'history_store.dart';
import 'l10n.dart';
import 'models.dart';
import 'provider.dart';
import 'report_exporter.dart';
import 'score_gauge.dart';
import 'settings.dart';

enum _BatchSortMode { composite, purity, latency }

/// Tab 3: Concurrent batch node scanner & one-tap best AI node switcher.
class BatchScannerTab extends ConsumerStatefulWidget {
  const BatchScannerTab({super.key});

  @override
  ConsumerState<BatchScannerTab> createState() => _BatchScannerTabState();
}

class _BatchScannerTabState extends ConsumerState<BatchScannerTab> {
  String? _selectedGroupName;
  _BatchSortMode _sortMode = _BatchSortMode.composite;
  final _searchCtrl = TextEditingController();
  String _query = '';
  bool _onlyFullAi = false;
  bool _excludeCnRedir = false;
  bool _excludeHosting = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<NodeScanResult> _applySortAndFilter(
    List<NodeScanResult> source, {
    required bool hideBad,
  }) {
    final q = _query.trim().toLowerCase();
    final filtered = source.where((r) {
      if (hideBad &&
          r.status != NodeScanStatus.scanning &&
          r.status != NodeScanStatus.pending &&
          !(r.status == NodeScanStatus.done && (r.score ?? 0) >= 50)) {
        return false;
      }
      if (_onlyFullAi && r.status == NodeScanStatus.done && !r.isFullTrustAi) {
        return false;
      }
      if (_excludeCnRedir &&
          r.status == NodeScanStatus.done &&
          r.googleRedirectedToCn) {
        return false;
      }
      if (_excludeHosting &&
          r.status == NodeScanStatus.done &&
          r.networkKind == IpNetworkKind.hosting) {
        return false;
      }
      if (q.isEmpty) return true;
      return r.nodeName.toLowerCase().contains(q) ||
          (r.countryCode?.toLowerCase().contains(q) ?? false) ||
          (r.ip?.toLowerCase().contains(q) ?? false);
    }).toList();

    filtered.sort((a, b) {
      final aDone = a.status == NodeScanStatus.done;
      final bDone = b.status == NodeScanStatus.done;
      if (aDone != bDone) return aDone ? -1 : 1;
      if (!aDone) return a.status.index.compareTo(b.status.index);
      return switch (_sortMode) {
        _BatchSortMode.composite => b.compositeRank.compareTo(a.compositeRank),
        _BatchSortMode.purity => (b.score ?? -1).compareTo(a.score ?? -1),
        _BatchSortMode.latency => (a.delayMs ?? 99999).compareTo(
          b.delayMs ?? 99999,
        ),
      };
    });
    return filtered;
  }

  @override
  Widget build(BuildContext context) {
    final strings = IpInsightStrings.of(context);
    final scheme = context.colorScheme;
    final colors = DashboardColors.of(context);
    final groups = ref
        .watch(groupsProvider)
        .where((g) => g.all.isNotEmpty)
        .toList();
    final scan = ref.watch(ipInsightBatchScanProvider);
    final settings = ref.watch(ipInsightSettingsProvider);

    if (groups.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 10,
            children: [
              GlyphIcon(
                AppGlyphs.nodeGroup,
                size: 32,
                color: scheme.onSurfaceVariant,
              ),
              Text(
                strings.batchNoGroups,
                textAlign: TextAlign.center,
                style: AppTextStyle.body
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      );
    }

    final activeGroup = groups.firstWhere(
      (g) => g.name == (_selectedGroupName ?? scan.groupName),
      orElse: () => groups.firstWhere(
        (g) => g.type == GroupType.Selector,
        orElse: () => groups.first,
      ),
    );

    final visibleResults = _applySortAndFilter(
      scan.results,
      hideBad: settings.hideLowScoreNodes,
    );
    final best = scan.bestAiNode;
    final cleanCount = scan.results
        .where((r) => r.status == NodeScanStatus.done && (r.score ?? 0) >= 70)
        .length;

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 8, 16, 28 + context.bottomInset),
      children: [
        // Proxy group pills
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final group in groups)
              ElasticPress(
                enabled: !scan.scanning,
                child: PressRegion(
                  onTap: scan.scanning
                      ? null
                      : () => setState(() => _selectedGroupName = group.name),
                  shape: AppShape.full,
                  overlay: PressRegion.hoverOverlay,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    decoration: ShapeDecoration(
                      color: group.name == activeGroup.name
                          ? scheme.primary
                          : colors.card,
                      shape: AppShape.full,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 6,
                      children: [
                        Text(
                          group.name,
                          style: AppTextStyle.caption1
                              .of(context, emphasized: true)
                              .copyWith(
                                color: group.name == activeGroup.name
                                    ? scheme.onPrimary
                                    : scheme.onSurface,
                              ),
                        ),
                        Text(
                          '${group.all.length}',
                          style: AppTextStyle.caption1
                              .of(context)
                              .toTabular
                              .copyWith(
                                color: group.name == activeGroup.name
                                    ? scheme.onPrimary.withValues(alpha: 0.8)
                                    : scheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        // Primary scan CTA + progress card
        Container(
          padding: const EdgeInsets.all(14),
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
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () {
                        final ctrl = ref.read(
                          ipInsightBatchScanProvider.notifier,
                        );
                        if (scan.scanning) {
                          ctrl.cancel();
                        } else {
                          ctrl.scanGroup(activeGroup);
                        }
                      },
                      icon: GlyphIcon(
                        scan.scanning ? AppGlyphs.close : AppGlyphs.radar,
                        size: 16,
                        fill: 1,
                      ),
                      label: Text(
                        scan.scanning
                            ? '${strings.batchStop} (${scan.completed}/${scan.total})'
                            : strings.batchStart,
                      ),
                    ),
                  ),
                ],
              ),
              if (scan.total > 0) ...[
                ClipRSuperellipse(
                  borderRadius: BorderRadius.circular(4),
                  child: SizedBox(
                    height: 6,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ColoredBox(color: colors.tone2),
                        TweenAnimationBuilder<double>(
                          tween: Tween(end: scan.progress),
                          duration: const Duration(milliseconds: 280),
                          builder: (_, val, _) => FractionallySizedBox(
                            alignment: AlignmentDirectional.centerStart,
                            widthFactor: val,
                            child: ColoredBox(
                              color: scan.scanning
                                  ? scheme.primary
                                  : scheme.success,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      '${scan.completed}/${scan.total} · ≥70分: $cleanCount',
                      style: DashboardText.label(context),
                    ),
                    Text(
                      '${(scan.progress * 100).round()}%',
                      style: AppTextStyle.caption1
                          .of(context, emphasized: true)
                          .toTabular
                          .copyWith(color: scheme.primary),
                    ),
                  ],
                ),
              ] else
                Text(
                  strings.batchEmptyHint,
                  style: AppTextStyle.footnote
                      .of(context)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
            ],
          ),
        ),
        // Highlighted #1 Best AI Node Card
        if (best != null && scan.groupName != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: ShapeDecoration(
              color: Color.alphaBlend(
                scheme.success.withValues(
                  alpha: scheme.brightness == Brightness.dark ? 0.14 : 0.09,
                ),
                colors.card,
              ),
              shape: AppShape.all(DashboardCorner.block),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                Row(
                  spacing: 6,
                  children: [
                    GlyphIcon(
                      AppGlyphs.sparkle,
                      size: 16,
                      color: scheme.success,
                    ),
                    Expanded(
                      child: Text(
                        strings.batchTopPickLabel,
                        style: AppTextStyle.caption1
                            .of(context, emphasized: true)
                            .copyWith(color: scheme.success),
                      ),
                    ),
                    DashboardChip(
                      label: '${best.score} 分',
                      tone: DashboardChipTone.ok,
                      dot: true,
                    ),
                  ],
                ),
                Row(
                  spacing: 8,
                  children: [
                    if (best.countryCode != null)
                      Text(
                        best.countryCode!.countryFlagEmoji,
                        style: AppTextStyle.title3
                            .of(context)
                            .copyWith(fontFamily: FontFamily.twEmoji.value),
                      ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 2,
                        children: [
                          Text(
                            best.nodeName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyle.subheadline.of(
                              context,
                              emphasized: true,
                            ),
                          ),
                          Text(
                            [
                              if (best.networkKind != IpNetworkKind.unknown)
                                strings.networkKindShort(best.networkKind),
                              'AI ${best.aiAvailable}/${best.aiTotal}',
                              if (best.netflixStatus ==
                                  ServiceProbeStatus.available)
                                'NF Full',
                              if (best.delayMs != null) '${best.delayMs}ms',
                            ].join(' · '),
                            style: DashboardText.label(context),
                          ),
                        ],
                      ),
                    ),
                    FilledButton(
                      onPressed: () async {
                        final ok = await ref
                            .read(ipInsightBatchScanProvider.notifier)
                            .switchToNode(scan.groupName!, best.nodeName);
                        if (ok) {
                          dialogs.showBanner(
                            '${strings.batchSwitched}${best.nodeName}',
                            level: BannerLevel.success,
                          );
                        }
                      },
                      child: Text(strings.batchSwitchBest),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
        if (scan.results.isNotEmpty) ...[
          const SizedBox(height: 12),
          // Sort mode segmented control
          SegmentedControl<_BatchSortMode>(
            value: _sortMode,
            segments: [
              (_BatchSortMode.composite, strings.batchSortComposite),
              (_BatchSortMode.purity, strings.batchSortPurity),
              (_BatchSortMode.latency, strings.batchSortLatency),
            ],
            onChanged: (mode) => setState(() => _sortMode = mode),
          ),
          const SizedBox(height: 8),
          // Search box + Quick Filter Chips + Clean Export Actions
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: ShapeDecoration(
              color: colors.card,
              shape: AppShape.full,
            ),
            child: Row(
              spacing: 8,
              children: [
                GlyphIcon(
                  AppGlyphs.search,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
                Expanded(
                  child: TextFormField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _query = v),
                    decoration: InputDecoration.collapsed(
                      border: const NoInputBorder(),
                      hintText: strings.batchSearchHint,
                    ),
                  ),
                ),
                if (_query.isNotEmpty)
                  PressRegion(
                    onTap: () {
                      _searchCtrl.clear();
                      setState(() => _query = '');
                    },
                    shape: AppShape.full,
                    child: GlyphIcon(
                      AppGlyphs.close,
                      size: 15,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _BatchFilterPill(
                label: strings.batchFilterFullAi,
                selected: _onlyFullAi,
                onTap: () => setState(() => _onlyFullAi = !_onlyFullAi),
              ),
              _BatchFilterPill(
                label: strings.batchFilterNoCn,
                selected: _excludeCnRedir,
                onTap: () => setState(() => _excludeCnRedir = !_excludeCnRedir),
              ),
              _BatchFilterPill(
                label: strings.batchFilterNoIdc,
                selected: _excludeHosting,
                onTap: () => setState(() => _excludeHosting = !_excludeHosting),
              ),
            ],
          ),
          if (visibleResults.any((r) => r.status == NodeScanStatus.done)) ...[
            const SizedBox(height: 8),
            Row(
              spacing: 8,
              children: [
                Expanded(
                  child: TonalButton(
                    glyph: AppGlyphs.copy,
                    label: strings.batchExportCleanYaml,
                    onPressed: () async {
                      final doneNodes = visibleResults
                          .where((r) => r.status == NodeScanStatus.done)
                          .toList();
                      final yaml = generateCleanGroupYaml(doneNodes);
                      await Clipboard.setData(ClipboardData(text: yaml));
                      dialogs.showBanner(
                        strings.batchExportCopied,
                        level: BannerLevel.success,
                      );
                    },
                  ),
                ),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () async {
                      final cleanNames = visibleResults
                          .where((r) => r.status == NodeScanStatus.done)
                          .take(8)
                          .map((r) => r.nodeName)
                          .toList();
                      if (cleanNames.isEmpty) return;
                      await _deployAiGuardWithConflictCheck(
                        context: context,
                        ref: ref,
                        nodes: cleanNames,
                        includeLeakHardening:
                            settings.guardIncludeLeakHardening,
                      );
                    },
                    icon: const GlyphIcon(
                      AppGlyphs.verified,
                      size: 15,
                      fill: 1,
                    ),
                    label: Text(
                      strings.batchApplyCleanGuard,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
        generateSection(
          items: [
            DecorationListItem(
              title: Text(strings.batchHideBad),
              onPressed: () => ref
                  .read(ipInsightSettingsProvider.notifier)
                  .update(
                    (s) => s.copyWith(hideLowScoreNodes: !s.hideLowScoreNodes),
                  ),
              trailing: Switch(
                value: settings.hideLowScoreNodes,
                onChanged: (v) => ref
                    .read(ipInsightSettingsProvider.notifier)
                    .update((s) => s.copyWith(hideLowScoreNodes: v)),
              ),
            ),
          ],
        ),
        if (visibleResults.isNotEmpty)
          generateSection(
            title:
                '${strings.batchTitle} (${visibleResults.length}/${scan.total})',
            items: [
              for (final (idx, item) in visibleResults.indexed)
                _BatchNodeRow(
                  rank: idx + 1,
                  item: item,
                  groupName: scan.groupName ?? activeGroup.name,
                  isActive: activeGroup.now == item.nodeName,
                ),
            ],
          ),
      ],
    );
  }
}

class _BatchNodeRow extends ConsumerWidget {
  const _BatchNodeRow({
    required this.rank,
    required this.item,
    required this.groupName,
    required this.isActive,
  });

  final int rank;
  final NodeScanResult item;
  final String groupName;
  final bool isActive;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = IpInsightStrings.of(context);
    final scheme = context.colorScheme;
    final colors = DashboardColors.of(context);
    final scoreColor = item.grade != null
        ? purityColorOf(context, item.grade!)
        : scheme.onSurfaceVariant;

    final subtitleParts = <String>[
      if (item.networkKind != IpNetworkKind.unknown)
        strings.networkKindShort(item.networkKind),
      if (item.status == NodeScanStatus.done)
        'AI ${item.aiAvailable}/${item.aiTotal}',
      if (item.chatGptRiskStatus == ChatGptRiskStatus.degraded)
        'PoW ${item.powDifficulty ?? '降智'}',
      if (item.googleRedirectedToCn) strings.googleCnBadge,
      if (item.netflixStatus == ServiceProbeStatus.available) 'NF Full',
      if (item.delayMs != null) '${item.delayMs}ms',
      if (item.status == NodeScanStatus.failed) item.error ?? 'Failed',
    ];

    return ListItem(
      onTap: item.status == NodeScanStatus.done
          ? () async {
              final ok = await ref
                  .read(ipInsightBatchScanProvider.notifier)
                  .switchToNode(groupName, item.nodeName);
              if (ok) {
                dialogs.showBanner(
                  '${strings.batchSwitched}${item.nodeName}',
                  level: BannerLevel.success,
                );
              }
            }
          : null,
      leading: DecoratedBox(
        decoration: ShapeDecoration(
          color: rank <= 3 && item.status == NodeScanStatus.done
              ? scheme.primaryContainer
              : colors.tone,
          shape: AppShape.circle,
        ),
        child: SizedBox.square(
          dimension: 28,
          child: Center(
            child: Text(
              item.countryCode != null
                  ? item.countryCode!.countryFlagEmoji
                  : '$rank',
              style: AppTextStyle.caption1
                  .of(context, emphasized: true)
                  .copyWith(
                    fontFamily: item.countryCode != null
                        ? FontFamily.twEmoji.value
                        : null,
                    color: rank <= 3
                        ? scheme.onPrimaryContainer
                        : scheme.onSurfaceVariant,
                  ),
            ),
          ),
        ),
      ),
      title: Row(
        spacing: 8,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Row(
                  spacing: 6,
                  children: [
                    Flexible(
                      child: Text(
                        item.nodeName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyle.subheadline.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                    ),
                    if (isActive)
                      DashboardChip(
                        label: strings.batchActiveTag,
                        tone: DashboardChipTone.ok,
                      ),
                  ],
                ),
                if (subtitleParts.isNotEmpty)
                  Text(
                    subtitleParts.join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: DashboardText.label(context),
                  ),
              ],
            ),
          ),
          if (item.status == NodeScanStatus.scanning)
            const ActivityIndicator(size: 16)
          else if (item.status == NodeScanStatus.done && item.score != null)
            DashboardChip(
              label: '${item.score} 分',
              tone: item.score! >= 70
                  ? DashboardChipTone.ok
                  : DashboardChipTone.warn,
              dot: true,
            )
          else
            Text(
              item.status == NodeScanStatus.pending ? '…' : '×',
              style: AppTextStyle.footnote
                  .of(context, emphasized: true)
                  .copyWith(color: scoreColor),
            ),
        ],
      ),
    );
  }
}

/// Tab 4: AI Sticky IP Guard + Static YAML Override + Trend Chart & Peak-Hour Ranking.
class GuardAndHistoryTab extends ConsumerStatefulWidget {
  const GuardAndHistoryTab({super.key, required this.insight});

  final IpInsightState insight;

  @override
  ConsumerState<GuardAndHistoryTab> createState() => _GuardAndHistoryTabState();
}

class _GuardAndHistoryTabState extends ConsumerState<GuardAndHistoryTab> {
  bool _showYamlPreview = false;

  @override
  Widget build(BuildContext context) {
    final strings = IpInsightStrings.of(context);
    final scheme = context.colorScheme;
    final colors = DashboardColors.of(context);
    final settings = ref.watch(ipInsightSettingsProvider);
    final history = ref.watch(ipInsightHistoryProvider);
    final rankings = buildNodeHealthRankings(history);
    final groups = ref.watch(groupsProvider);
    final activeNode =
        groups
            .where(
              (g) => g.type == GroupType.Selector && (g.now ?? '').isNotEmpty,
            )
            .firstOrNull
            ?.now ??
        'Clean-Static-Node';
    final yamlSnippet = generateAiStaticOverrideYaml(
      activeNode,
      includeLeakHardening: settings.guardIncludeLeakHardening,
    );
    final currentProfile = ref.watch(currentProfileProvider);
    final currentScript = (ref.watch(scriptsProvider).value ?? const <Script>[])
        .get(currentProfile?.scriptId);
    final hasDeployedGuard =
        currentScript != null &&
        currentScript.id == settings.deployedGuardScriptId;

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 8, 16, 28 + context.bottomInset),
      children: [
        // Score Trend Sparkline Chart
        if (history.length >= 2) ...[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: Row(
              spacing: 6,
              children: [
                GlyphIcon(AppGlyphs.clock, size: 15, color: scheme.primary),
                Expanded(
                  child: Text(
                    strings.historyTrendTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTextStyle.footnote
                        .of(context, emphasized: true)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                ),
                DashboardChip(
                  label: '${history.length} 条',
                  tone: DashboardChipTone.idle,
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          _HistoryTrendCard(entries: history),
          const SizedBox(height: 10),
        ],
        generateSection(
          title: strings.guardSection,
          items: [
            DecorationListItem(
              title: Row(
                spacing: 8,
                children: [
                  Flexible(child: Text(strings.guardToggle)),
                  DashboardChip(
                    label: settings.guardEnabled
                        ? strings.guardActiveChip
                        : strings.guardPausedChip,
                    tone: settings.guardEnabled
                        ? DashboardChipTone.ok
                        : DashboardChipTone.idle,
                    dot: settings.guardEnabled,
                  ),
                ],
              ),
              onPressed: () => ref
                  .read(ipInsightSettingsProvider.notifier)
                  .update((s) => s.copyWith(guardEnabled: !s.guardEnabled)),
              trailing: Switch(
                value: settings.guardEnabled,
                onChanged: (v) => ref
                    .read(ipInsightSettingsProvider.notifier)
                    .update((s) => s.copyWith(guardEnabled: v)),
              ),
            ),
            ListItem(
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Text(
                    '${strings.guardThreshold}: ${settings.guardMinScore} 分',
                  ),
                  SegmentedControl<int>(
                    value:
                        const [40, 60, 75, 85].contains(settings.guardMinScore)
                        ? settings.guardMinScore
                        : 60,
                    segments: const [
                      (40, '40'),
                      (60, '60'),
                      (75, '75'),
                      (85, '85'),
                    ],
                    onChanged: (preset) => ref
                        .read(ipInsightSettingsProvider.notifier)
                        .update((s) => s.copyWith(guardMinScore: preset)),
                  ),
                ],
              ),
            ),
            DecorationListItem(
              title: Text(strings.guardLeakHardeningToggle),
              onPressed: () => ref
                  .read(ipInsightSettingsProvider.notifier)
                  .update(
                    (s) => s.copyWith(
                      guardIncludeLeakHardening: !s.guardIncludeLeakHardening,
                    ),
                  ),
              trailing: Switch(
                value: settings.guardIncludeLeakHardening,
                onChanged: (v) => ref
                    .read(ipInsightSettingsProvider.notifier)
                    .update((s) => s.copyWith(guardIncludeLeakHardening: v)),
              ),
            ),
            ListItem(
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 10,
                children: [
                  FilledButton.icon(
                    onPressed: () => _deployAiGuardWithConflictCheck(
                      context: context,
                      ref: ref,
                      nodes: [activeNode],
                      includeLeakHardening: settings.guardIncludeLeakHardening,
                    ),
                    icon: const GlyphIcon(AppGlyphs.bolt, size: 15, fill: 1),
                    label: Text(strings.guardDeployScript),
                  ),
                  Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: TonalButton(
                          glyph: AppGlyphs.copy,
                          label: strings.guardCopyYaml,
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: yamlSnippet),
                            );
                            dialogs.showBanner(
                              strings.guardYamlCopied,
                              level: BannerLevel.success,
                            );
                          },
                        ),
                      ),
                      TonalButton(
                        glyph: _showYamlPreview
                            ? AppGlyphs.chevronUp
                            : AppGlyphs.code,
                        label: _showYamlPreview
                            ? strings.guardHideYaml
                            : strings.guardPreviewYaml,
                        onPressed: () => setState(
                          () => _showYamlPreview = !_showYamlPreview,
                        ),
                      ),
                      if (hasDeployedGuard || currentScript != null)
                        TonalButton(
                          glyph: AppGlyphs.delete,
                          label: strings.guardRevertScript,
                          onPressed: () async {
                            final ok = await ref
                                .read(ipInsightProvider.notifier)
                                .revertAiGuardScript();
                            if (ok) {
                              dialogs.showBanner(
                                strings.guardScriptReverted,
                                level: BannerLevel.success,
                              );
                            }
                          },
                        ),
                    ],
                  ),
                  Text(
                    'Target Node: $activeNode'
                    '${currentScript != null ? ' · Script: ${currentScript.label}' : ''}',
                    style: DashboardText.label(context),
                  ),
                  if (_showYamlPreview)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: ShapeDecoration(
                        color: colors.tone,
                        shape: AppShape.all(12),
                      ),
                      child: Text(
                        yamlSnippet.trim(),
                        style: AppTextStyle.caption1
                            .of(context)
                            .toJetBrainsMono
                            .copyWith(color: scheme.onSurface, height: 1.4),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        generateSection(
          title: strings.guardAlertsTitle,
          items: [
            if (widget.insight.guardEvents.isEmpty)
              ListItem(
                leading: GlyphIcon(
                  AppGlyphs.checkCircle,
                  size: 18,
                  color: scheme.success,
                ),
                title: Text(strings.guardNoAlerts),
              )
            else
              for (final event in widget.insight.guardEvents.take(8))
                ListItem(
                  leading: GlyphIcon(
                    event.severity == AiGuardSeverity.critical
                        ? AppGlyphs.error
                        : AppGlyphs.warning,
                    size: 18,
                    color: event.severity == AiGuardSeverity.critical
                        ? scheme.error
                        : scheme.warning,
                  ),
                  title: Text(
                    event.title,
                    style: TextStyle(
                      color: event.severity == AiGuardSeverity.critical
                          ? scheme.error
                          : scheme.warning,
                    ),
                  ),
                  subtitle: Text(
                    ref.watch(appSettingProvider.select((s) => s.hideIp))
                        ? event.detail.replaceAll(
                            event.ip,
                            maskIpAddress(event.ip),
                          )
                        : event.detail,
                  ),
                ),
          ],
        ),
        generateSection(
          title: strings.historyRankingTitle,
          items: [
            if (rankings.isEmpty)
              ListItem(title: Text(strings.historyEmpty))
            else
              for (final (idx, stat) in rankings.take(10).indexed)
                _RankingNodeRow(rank: idx + 1, stat: stat),
          ],
        ),
        if (history.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: OutlinedButton.icon(
              onPressed: () =>
                  ref.read(ipInsightHistoryProvider.notifier).clear(),
              icon: const GlyphIcon(AppGlyphs.delete, size: 15),
              label: Text(strings.historyClear),
            ),
          ),
      ],
    );
  }
}

class _HistoryTrendCard extends StatelessWidget {
  const _HistoryTrendCard({required this.entries});

  final List<IpCheckHistoryEntry> entries;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final colors = DashboardColors.of(context);
    final recent = entries.take(20).toList().reversed.toList();
    final avg = recent.fold<int>(0, (sum, e) => sum + e.score) / recent.length;
    final peakItems = recent.where((e) => e.isPeakHour).toList();
    final peakAvg = peakItems.isEmpty
        ? null
        : peakItems.fold<int>(0, (sum, e) => sum + e.score) / peakItems.length;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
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
              DashboardChip(
                label: '均值 ${avg.round()}分',
                tone: avg >= 70 ? DashboardChipTone.ok : DashboardChipTone.warn,
              ),
              if (peakAvg != null)
                DashboardChip(
                  label: '晚高峰 ${peakAvg.round()}分',
                  tone: peakAvg >= 70
                      ? DashboardChipTone.ok
                      : DashboardChipTone.warn,
                  dot: true,
                ),
              const Spacer(),
              Text(
                '最新 ${recent.last.score}',
                style: AppTextStyle.caption1
                    .of(context, emphasized: true)
                    .toTabular
                    .copyWith(color: scheme.primary),
              ),
            ],
          ),
          SizedBox(
            height: 82,
            child: CustomPaint(
              painter: _SparklinePainter(
                entries: recent,
                lineColor: scheme.primary,
                peakDotColor: scheme.warning,
                gridColor: colors.tone2,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  const _SparklinePainter({
    required this.entries,
    required this.lineColor,
    required this.peakDotColor,
    required this.gridColor,
  });

  final List<IpCheckHistoryEntry> entries;
  final Color lineColor;
  final Color peakDotColor;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (entries.length < 2) return;
    const padX = 6.0;
    const padY = 8.0;
    final w = math.max(1.0, size.width - padX * 2);
    final h = math.max(1.0, size.height - padY * 2);

    // Reference horizontal line at score=70
    final y70 = padY + h * (1.0 - 0.70);
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1.0;
    canvas.drawLine(
      Offset(padX, y70),
      Offset(size.width - padX, y70),
      gridPaint,
    );

    final pts = <Offset>[];
    for (var i = 0; i < entries.length; i++) {
      final x = padX + (i / (entries.length - 1)) * w;
      final y = padY + h * (1.0 - (entries[i].score.clamp(0, 100) / 100.0));
      pts.add(Offset(x, y));
    }

    final path = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 0; i < pts.length - 1; i++) {
      final midX = (pts[i].dx + pts[i + 1].dx) / 2;
      path.cubicTo(
        midX,
        pts[i].dy,
        midX,
        pts[i + 1].dy,
        pts[i + 1].dx,
        pts[i + 1].dy,
      );
    }

    final fillPath = Path.from(path)
      ..lineTo(pts.last.dx, size.height)
      ..lineTo(pts.first.dx, size.height)
      ..close();

    canvas.drawPath(
      fillPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            lineColor.withValues(alpha: 0.24),
            lineColor.withValues(alpha: 0.0),
          ],
        ).createShader(Offset.zero & size),
    );

    canvas.drawPath(
      path,
      Paint()
        ..color = lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round,
    );

    for (var i = 0; i < entries.length; i++) {
      final isPeak = entries[i].isPeakHour;
      final isLast = i == entries.length - 1;
      if (isPeak || isLast) {
        canvas.drawCircle(
          pts[i],
          isLast ? 4.2 : 3.2,
          Paint()..color = isPeak ? peakDotColor : lineColor,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_SparklinePainter oldDelegate) =>
      oldDelegate.entries != entries || oldDelegate.lineColor != lineColor;
}

class _RankingNodeRow extends StatelessWidget {
  const _RankingNodeRow({required this.rank, required this.stat});

  final int rank;
  final NodeHealthSummary stat;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final colors = DashboardColors.of(context);
    final scoreColor = stat.avgScore >= 70
        ? scheme.success
        : stat.avgScore >= 50
        ? scheme.warning
        : scheme.error;
    final medalBg = switch (rank) {
      1 => colors.okContainer,
      2 => scheme.primaryContainer,
      3 => colors.warnContainer,
      _ => colors.tone,
    };
    final medalFg = switch (rank) {
      1 => colors.onOkContainer,
      2 => scheme.onPrimaryContainer,
      3 => colors.onWarnContainer,
      _ => scheme.onSurfaceVariant,
    };

    return ListItem(
      leading: DecoratedBox(
        decoration: ShapeDecoration(color: medalBg, shape: AppShape.circle),
        child: SizedBox.square(
          dimension: 28,
          child: Center(
            child: Text(
              '#$rank',
              style: AppTextStyle.caption1
                  .of(context, emphasized: true)
                  .toTabular
                  .copyWith(color: medalFg),
            ),
          ),
        ),
      ),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 5,
        children: [
          Row(
            spacing: 6,
            children: [
              if (stat.lastCountryCode != null)
                Text(
                  stat.lastCountryCode!.countryFlagEmoji,
                  style: TextStyle(fontFamily: FontFamily.twEmoji.value),
                ),
              Expanded(
                child: Text(
                  stat.nodeName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.subheadline.of(context, emphasized: true),
                ),
              ),
              DashboardChip(
                label: '${stat.avgScore.round()} 分',
                tone: stat.avgScore >= 70
                    ? DashboardChipTone.ok
                    : DashboardChipTone.warn,
              ),
            ],
          ),
          ClipRSuperellipse(
            borderRadius: BorderRadius.circular(3),
            child: SizedBox(
              height: 4,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: colors.tone2),
                  FractionallySizedBox(
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: (stat.avgScore / 100.0).clamp(0.05, 1.0),
                    child: ColoredBox(color: scoreColor),
                  ),
                ],
              ),
            ),
          ),
          Text(
            '${stat.samples} 次记录 · AI ${(stat.avgAiRate * 100).round()}%'
            '${stat.peakAvgScore != null ? ' · 晚高峰 ${stat.peakAvgScore!.round()}分' : ''}',
            style: DashboardText.label(context),
          ),
        ],
      ),
    );
  }
}

class _BatchFilterPill extends StatelessWidget {
  const _BatchFilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final colors = DashboardColors.of(context);
    return PressRegion(
      onTap: onTap,
      shape: AppShape.full,
      overlay: PressRegion.hoverOverlay,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        decoration: ShapeDecoration(
          color: selected ? scheme.primaryContainer : colors.card,
          shape: AppShape.full,
        ),
        child: Text(
          selected ? '✓ $label' : label,
          style: AppTextStyle.caption1
              .of(context, emphasized: selected)
              .copyWith(
                color: selected
                    ? scheme.onPrimaryContainer
                    : scheme.onSurfaceVariant,
              ),
        ),
      ),
    );
  }
}

enum _ScriptConflictAction { append, copyOnly, cancel }

/// Inspects whether the active profile already binds a custom user JS script.
/// If so, prompts with the 3-choice confirmation dialog:
///   1. Safe Non-Destructive Append (one-click reversible)
///   2. Copy JS Only
///   3. Cancel
Future<void> _deployAiGuardWithConflictCheck({
  required BuildContext context,
  required WidgetRef ref,
  required List<String> nodes,
  required bool includeLeakHardening,
}) async {
  final strings = IpInsightStrings.of(context);
  final ctrl = ref.read(ipInsightProvider.notifier);
  final info = await ctrl.inspectAiGuardScriptConflict();
  if (!context.mounted) return;

  if (info.conflict == AiGuardScriptConflict.noActiveProfile) {
    dialogs.showBanner(
      strings.zh ? '请先选择并启用一个订阅配置' : 'Select an active profile first',
      level: BannerLevel.warning,
    );
    return;
  }

  if (info.conflict == AiGuardScriptConflict.hasOtherUserScript) {
    if (!context.mounted) return;
    final choice = await dialogs.showCommonDialog<_ScriptConflictAction>(
      context: context,
      child: AlertDialog(
        title: strings.guardConflictTitle,
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.of(context).pop(_ScriptConflictAction.cancel),
            child: Text(strings.guardConflictCancel),
          ),
          TextButton(
            onPressed: () =>
                Navigator.of(context).pop(_ScriptConflictAction.copyOnly),
            child: Text(strings.guardConflictCopyOnly),
          ),
          TextButton(
            onPressed: () =>
                Navigator.of(context).pop(_ScriptConflictAction.append),
            child: Text(strings.guardConflictAppend),
          ),
        ],
        child: Text(
          strings.zh
              ? '当前订阅已绑定自定义脚本「${info.existingLabel ?? 'Custom'}」。\n\n选择「非破坏式安全追加」将完整保留原脚本内容并在末尾挂载托管块，随时可点击「一键撤销覆写」无损还原。'
              : 'Your active profile already uses custom script "${info.existingLabel ?? 'Custom'}".\n\nSafe Append preserves your existing code untouched and wraps it with a reversible managed block.',
        ),
      ),
    );
    if (choice == _ScriptConflictAction.copyOnly) {
      final js = generateAiStaticOverrideJs(
        nodes: nodes,
        includeLeakHardening: includeLeakHardening,
      );
      await Clipboard.setData(ClipboardData(text: js));
      dialogs.showBanner(strings.guardJsCopied, level: BannerLevel.success);
      return;
    }
    if (choice != _ScriptConflictAction.append) return;

    final ok = await ctrl.applyAiGuardScript(
      nodes: nodes,
      includeLeakHardening: includeLeakHardening,
      appendToExisting: true,
    );
    if (ok) {
      dialogs.showBanner(
        strings.guardScriptAppended,
        level: BannerLevel.success,
      );
    } else {
      dialogs.showBanner(
        strings.zh
            ? '覆写校验失败或配置已变更，未更改脚本。'
            : 'Override validation failed or the profile changed. No script was changed.',
        level: BannerLevel.warning,
      );
    }
    return;
  }

  final ok = await ctrl.applyAiGuardScript(
    nodes: nodes,
    includeLeakHardening: includeLeakHardening,
    appendToExisting: false,
  );
  if (ok) {
    dialogs.showBanner(
      info.conflict == AiGuardScriptConflict.alreadyAppended
          ? strings.guardScriptAppended
          : strings.guardScriptDeployed,
      level: BannerLevel.success,
    );
  } else {
    dialogs.showBanner(
      strings.zh
          ? '覆写校验失败或配置已变更，未更改脚本。'
          : 'Override validation failed or the profile changed. No script was changed.',
      level: BannerLevel.warning,
    );
  }
}

/// Tab 5: BYOK API Keys (AbuseIPDB / IPQS) + Custom Probes + Platform Integration.
class SettingsAndCustomTab extends ConsumerStatefulWidget {
  const SettingsAndCustomTab({super.key});

  @override
  ConsumerState<SettingsAndCustomTab> createState() =>
      _SettingsAndCustomTabState();
}

class _SettingsAndCustomTabState extends ConsumerState<SettingsAndCustomTab> {
  late final TextEditingController _abuseCtrl;
  late final TextEditingController _ipqsCtrl;
  final _nameCtrl = TextEditingController();
  final _urlCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    final s = ref.read(ipInsightSettingsProvider);
    _abuseCtrl = TextEditingController(text: s.abuseIpDbKey);
    _ipqsCtrl = TextEditingController(text: s.ipqsKey);
  }

  @override
  void dispose() {
    _abuseCtrl.dispose();
    _ipqsCtrl.dispose();
    _nameCtrl.dispose();
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveKeys() async {
    await ref
        .read(ipInsightSettingsProvider.notifier)
        .update(
          (s) => s.copyWith(
            abuseIpDbKey: _abuseCtrl.text.trim(),
            ipqsKey: _ipqsCtrl.text.trim(),
          ),
        );
    dialogs.showBanner('BYOK API Keys saved', level: BannerLevel.success);
  }

  Future<void> _addCustomRule() async {
    final name = _nameCtrl.text.trim();
    final url = _urlCtrl.text.trim();
    if (name.isEmpty ||
        (!url.startsWith('http://') && !url.startsWith('https://'))) {
      dialogs.showBanner(
        'Please enter name and valid https:// URL',
        level: BannerLevel.warning,
      );
      return;
    }
    final rule = CustomProbeRule(
      id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      url: url,
    );
    await ref
        .read(ipInsightSettingsProvider.notifier)
        .update((s) => s.copyWith(customProbes: [...s.customProbes, rule]));
    _nameCtrl.clear();
    _urlCtrl.clear();
  }

  @override
  Widget build(BuildContext context) {
    final strings = IpInsightStrings.of(context);
    final scheme = context.colorScheme;
    final colors = DashboardColors.of(context);
    final settings = ref.watch(ipInsightSettingsProvider);
    final insight = ref.watch(ipInsightProvider);
    final resultMap = {for (final r in insight.customResults) r.rule.id: r};
    final remainingPresets = [
      for (final preset in builtInCustomProbePresets)
        if (!settings.customProbes.any((r) => r.id == preset.id)) preset,
    ];

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 8, 16, 28 + context.bottomInset),
      children: [
        generateSection(
          items: [
            DecorationListItem(
              title: Text(context.appLocalizations.ipInsightNetworkDisclosure),
            ),
            DecorationListItem(
              title: Text(context.appLocalizations.ipInsightAllowDiagnostics),
              trailing: Switch(
                value: settings.diagnosticsEnabled,
                onChanged: (enabled) => ref
                    .read(ipInsightSettingsProvider.notifier)
                    .update(
                      (s) => s.copyWith(
                        diagnosticsEnabled: enabled,
                        automaticDashboardChecks:
                            enabled && s.automaticDashboardChecks,
                      ),
                    ),
              ),
            ),
            DecorationListItem(
              title: Text(context.appLocalizations.ipInsightAutomaticDashboard),
              trailing: Switch(
                value:
                    settings.diagnosticsEnabled &&
                    settings.automaticDashboardChecks,
                onChanged: !settings.diagnosticsEnabled
                    ? null
                    : (enabled) => ref
                          .read(ipInsightSettingsProvider.notifier)
                          .update(
                            (s) =>
                                s.copyWith(automaticDashboardChecks: enabled),
                          ),
              ),
            ),
          ],
        ),
        if (system.isWindows)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: ShapeDecoration(
              color: colors.card,
              shape: AppShape.all(DashboardCorner.block),
            ),
            child: Row(
              spacing: 12,
              children: [
                DecoratedBox(
                  decoration: ShapeDecoration(
                    color: colors.okContainer,
                    shape: AppShape.all(12),
                  ),
                  child: SizedBox.square(
                    dimension: 38,
                    child: Center(
                      child: GlyphIcon(
                        AppGlyphs.verified,
                        size: 20,
                        color: colors.onOkContainer,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 3,
                    children: [
                      Text(
                        strings.desktopSection,
                        style: AppTextStyle.subheadline.of(
                          context,
                          emphasized: true,
                        ),
                      ),
                      Text(
                        strings.desktopTrayHint,
                        style: DashboardText.label(context),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          )
        else
          generateSection(
            title: strings.cellularSection,
            items: [
              DecorationListItem(
                title: Text(strings.cellularToggle),
                onPressed: () => ref
                    .read(ipInsightSettingsProvider.notifier)
                    .update(
                      (s) =>
                          s.copyWith(cellularDataSaver: !s.cellularDataSaver),
                    ),
                trailing: Switch(
                  value: settings.cellularDataSaver,
                  onChanged: (v) => ref
                      .read(ipInsightSettingsProvider.notifier)
                      .update((s) => s.copyWith(cellularDataSaver: v)),
                ),
              ),
            ],
          ),
        generateSection(
          title: strings.byokSection,
          items: [
            FormRow(
              title: 'AbuseIPDB',
              leading: DashboardChip(
                label: settings.hasAbuseIpDbKey
                    ? strings.byokConfigured
                    : strings.byokNotSet,
                tone: settings.hasAbuseIpDbKey
                    ? DashboardChipTone.ok
                    : DashboardChipTone.idle,
              ),
              trailing: FormRowSecretTextField(
                controller: _abuseCtrl,
                hintText: 'API Key',
                onFieldSubmitted: (_) => _saveKeys(),
              ),
            ),
            FormRow(
              title: 'IPQS',
              leading: DashboardChip(
                label: settings.hasIpqsKey
                    ? strings.byokConfigured
                    : strings.byokNotSet,
                tone: settings.hasIpqsKey
                    ? DashboardChipTone.ok
                    : DashboardChipTone.idle,
              ),
              trailing: FormRowSecretTextField(
                controller: _ipqsCtrl,
                hintText: 'API Key',
                onFieldSubmitted: (_) => _saveKeys(),
              ),
            ),
            ListItem(
              title: FilledButton.icon(
                onPressed: _saveKeys,
                icon: const GlyphIcon(AppGlyphs.key, size: 15, fill: 1),
                label: Text(
                  strings.zh ? '保存 API Key 并重新评分' : 'Save API Keys & Recheck',
                ),
              ),
            ),
          ],
        ),
        if (remainingPresets.isNotEmpty) ...[
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              strings.customPresetsTitle,
              style: AppTextStyle.footnote
                  .of(context, emphasized: true)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final preset in remainingPresets)
                ElasticPress(
                  child: PressRegion(
                    onTap: () async {
                      await ref
                          .read(ipInsightSettingsProvider.notifier)
                          .update(
                            (s) => s.copyWith(
                              customProbes: [...s.customProbes, preset],
                            ),
                          );
                    },
                    shape: AppShape.full,
                    overlay: PressRegion.hoverOverlay,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      decoration: ShapeDecoration(
                        color: colors.card,
                        shape: AppShape.full,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 5,
                        children: [
                          GlyphIcon(
                            AppGlyphs.add,
                            size: 13,
                            color: scheme.primary,
                          ),
                          Text(
                            preset.name,
                            style: AppTextStyle.caption1
                                .of(context, emphasized: true)
                                .copyWith(color: scheme.onSurface),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
        if (settings.customProbes.isNotEmpty)
          generateSection(
            title: strings.sectionCustomProbes,
            items: [
              for (final rule in settings.customProbes)
                ListItem(
                  title: Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 2,
                          children: [
                            Text(
                              rule.name,
                              style: AppTextStyle.subheadline.of(
                                context,
                                emphasized: true,
                              ),
                            ),
                            Text(
                              rule.url,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: DashboardText.label(context),
                            ),
                          ],
                        ),
                      ),
                      if (resultMap[rule.id] case final res?)
                        DashboardChip(
                          label: res.available
                              ? '${res.latencyMs ?? '--'}ms'
                              : 'ERR',
                          tone: res.available
                              ? DashboardChipTone.ok
                              : DashboardChipTone.warn,
                          dot: true,
                        ),
                      PressRegion(
                        onTap: () => ref
                            .read(ipInsightSettingsProvider.notifier)
                            .update(
                              (s) => s.copyWith(
                                customProbes: s.customProbes
                                    .where((r) => r.id != rule.id)
                                    .toList(),
                              ),
                            ),
                        shape: AppShape.full,
                        overlay: PressRegion.hoverOverlay,
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: GlyphIcon(
                            AppGlyphs.delete,
                            size: 16,
                            color: scheme.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ListItem(
                title: TonalButton(
                  glyph: AppGlyphs.bolt,
                  label: strings.customRunAll,
                  onPressed:
                      insight.isCheckingCustom ||
                          !settings.diagnosticsEnabled ||
                          !ref.watch(ipInsightRouteReadyProvider)
                      ? null
                      : () => ref
                            .read(ipInsightProvider.notifier)
                            .runCustomProbesNow(),
                ),
              ),
            ],
          ),
        generateSection(
          title: strings.customAddTitle,
          items: [
            FormRow(
              title: strings.zh ? '名称' : 'Name',
              trailing: FormRowTextField(
                controller: _nameCtrl,
                hintText: 'e.g. Claude API',
              ),
            ),
            FormRow(
              title: 'URL',
              trailing: FormRowTextField(
                controller: _urlCtrl,
                hintText: 'https://...',
                onFieldSubmitted: (_) => _addCustomRule(),
              ),
            ),
            ListItem(
              title: FilledButton.icon(
                onPressed: _addCustomRule,
                icon: const GlyphIcon(AppGlyphs.add, size: 15, fill: 1),
                label: Text(strings.zh ? '添加并立即测试' : 'Add & Test Now'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
