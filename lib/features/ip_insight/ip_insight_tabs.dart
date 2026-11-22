import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/service_probe.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/features/form/form.dart';
import 'package:fl_clash/providers/providers.dart';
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
import 'score_gauge.dart';
import 'settings.dart';

/// Tab 3: Concurrent batch node scanner & one-tap best AI node switcher.
class BatchScannerTab extends ConsumerStatefulWidget {
  const BatchScannerTab({super.key});

  @override
  ConsumerState<BatchScannerTab> createState() => _BatchScannerTabState();
}

class _BatchScannerTabState extends ConsumerState<BatchScannerTab> {
  String? _selectedGroupName;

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
          child: Text(
            strings.batchNoGroups,
            textAlign: TextAlign.center,
            style: AppTextStyle.body
                .of(context)
                .copyWith(color: scheme.onSurfaceVariant),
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

    final visibleResults = settings.hideLowScoreNodes
        ? scan.results
              .where(
                (r) =>
                    r.status == NodeScanStatus.scanning ||
                    r.status == NodeScanStatus.pending ||
                    (r.status == NodeScanStatus.done && (r.score ?? 0) >= 50),
              )
              .toList()
        : scan.results;

    final best = scan.bestAiNode;

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 10, 16, 24 + context.bottomInset),
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final group in groups)
              PressRegion(
                onTap: scan.scanning
                    ? null
                    : () => setState(() => _selectedGroupName = group.name),
                shape: AppShape.full,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: ShapeDecoration(
                    color: group.name == activeGroup.name
                        ? scheme.primary
                        : colors.tone,
                    shape: AppShape.full,
                  ),
                  child: Text(
                    '${group.name} (${group.all.length})',
                    style: AppTextStyle.caption1
                        .of(context, emphasized: true)
                        .copyWith(
                          color: group.name == activeGroup.name
                              ? scheme.onPrimary
                              : scheme.onSurfaceVariant,
                        ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          spacing: 10,
          children: [
            Expanded(
              child: FilledButton(
                onPressed: () {
                  final ctrl = ref.read(ipInsightBatchScanProvider.notifier);
                  if (scan.scanning) {
                    ctrl.cancel();
                  } else {
                    ctrl.scanGroup(activeGroup);
                  }
                },
                child: Text(
                  scan.scanning
                      ? '${strings.batchStop} (${scan.completed}/${scan.total})'
                      : strings.batchStart,
                ),
              ),
            ),
            if (best != null && scan.groupName != null)
              Expanded(
                child: FilledButton(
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
              ),
          ],
        ),
        const SizedBox(height: 8),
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
                '${strings.batchTitle} (${scan.completed}/${scan.total})',
            items: [
              for (final item in visibleResults)
                _BatchNodeRow(
                  item: item,
                  groupName: scan.groupName ?? activeGroup.name,
                ),
            ],
          ),
      ],
    );
  }
}

class _BatchNodeRow extends ConsumerWidget {
  const _BatchNodeRow({required this.item, required this.groupName});

  final NodeScanResult item;
  final String groupName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = IpInsightStrings.of(context);
    final scheme = context.colorScheme;
    final scoreColor = item.grade != null
        ? purityColorOf(context, item.grade!)
        : scheme.onSurfaceVariant;

    final subtitleParts = <String>[
      if (item.countryCode != null)
        '${item.countryCode!.countryFlagEmoji} ${item.countryCode}',
      if (item.networkKind != IpNetworkKind.unknown)
        strings.networkKindShort(item.networkKind),
      if (item.status == NodeScanStatus.done)
        'AI ${item.aiAvailable}/${item.aiTotal}',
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
      title: Row(
        spacing: 8,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.nodeName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.subheadline.of(context, emphasized: true),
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

/// Tab 4: AI Sticky IP Guard + Static YAML Override + Peak-Hour History Ranking.
class GuardAndHistoryTab extends ConsumerWidget {
  const GuardAndHistoryTab({super.key, required this.insight});

  final IpInsightState insight;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = IpInsightStrings.of(context);
    final scheme = context.colorScheme;
    final settings = ref.watch(ipInsightSettingsProvider);
    final history = ref.watch(ipInsightHistoryProvider);
    final rankings = buildNodeHealthRankings(history);
    final groups = ref.watch(groupsProvider);
    final activeNode = groups
            .where((g) => g.type == GroupType.Selector && (g.now ?? '').isNotEmpty)
            .firstOrNull
            ?.now ??
        'Clean-Static-Node';

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 10, 16, 24 + context.bottomInset),
      children: [
        generateSection(
          title: strings.guardSection,
          items: [
            DecorationListItem(
              title: Text(strings.guardToggle),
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
              title: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('${strings.guardThreshold}: ${settings.guardMinScore}'),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      for (final preset in const [40, 60, 75, 85])
                        PressRegion(
                          onTap: () => ref
                              .read(ipInsightSettingsProvider.notifier)
                              .update((s) => s.copyWith(guardMinScore: preset)),
                          shape: AppShape.full,
                          child: DashboardChip(
                            label: '$preset',
                            tone: settings.guardMinScore == preset
                                ? DashboardChipTone.ok
                                : DashboardChipTone.idle,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            ListItem(
              onTap: () async {
                final yaml = generateAiStaticOverrideYaml(activeNode);
                await Clipboard.setData(ClipboardData(text: yaml));
                dialogs.showBanner(
                  strings.guardYamlCopied,
                  level: BannerLevel.success,
                );
              },
              title: Text(
                strings.guardCopyYaml,
                style: TextStyle(color: scheme.primary),
              ),
              subtitle: Text('Node: $activeNode'),
            ),
          ],
        ),
        generateSection(
          title: strings.guardAlertsTitle,
          items: [
            if (insight.guardEvents.isEmpty)
              ListItem(title: Text(strings.guardNoAlerts))
            else
              for (final event in insight.guardEvents.take(8))
                ListItem(
                  title: Text(
                    event.title,
                    style: TextStyle(
                      color: event.severity == AiGuardSeverity.critical
                          ? scheme.error
                          : scheme.warning,
                    ),
                  ),
                  subtitle: Text(event.detail),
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
                ListItem(
                  title: Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '#${idx + 1} ${stat.nodeName}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyle.subheadline.of(
                                context,
                                emphasized: true,
                              ),
                            ),
                            Text(
                              '${stat.samples} 次 · AI ${(stat.avgAiRate * 100).round()}%'
                              '${stat.peakAvgScore != null ? ' · 晚高峰 ${stat.peakAvgScore!.round()}分' : ''}',
                              style: DashboardText.label(context),
                            ),
                          ],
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
                ),
          ],
        ),
        if (history.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: FilledButton(
              onPressed: () =>
                  ref.read(ipInsightHistoryProvider.notifier).clear(),
              child: Text(strings.historyClear),
            ),
          ),
      ],
    );
  }
}

/// Tab 5: BYOK API Keys (AbuseIPDB / IPQS) + Custom Probes + Cellular Data Saver.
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
    await ref.read(ipInsightSettingsProvider.notifier).update(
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
    if (name.isEmpty || (!url.startsWith('http://') && !url.startsWith('https://'))) {
      dialogs.showBanner('Please enter name and valid https:// URL', level: BannerLevel.warning);
      return;
    }
    final rule = CustomProbeRule(
      id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      url: url,
    );
    await ref.read(ipInsightSettingsProvider.notifier).update(
          (s) => s.copyWith(customProbes: [...s.customProbes, rule]),
        );
    _nameCtrl.clear();
    _urlCtrl.clear();
    await ref.read(ipInsightProvider.notifier).runCustomProbesNow();
  }

  @override
  Widget build(BuildContext context) {
    final strings = IpInsightStrings.of(context);
    final scheme = context.colorScheme;
    final settings = ref.watch(ipInsightSettingsProvider);

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 10, 16, 24 + context.bottomInset),
      children: [
        generateSection(
          title: strings.cellularSection,
          items: [
            DecorationListItem(
              title: Text(strings.cellularToggle),
              onPressed: () => ref
                  .read(ipInsightSettingsProvider.notifier)
                  .update(
                    (s) => s.copyWith(cellularDataSaver: !s.cellularDataSaver),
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
              title: 'AbuseIPDB Key',
              trailing: FormRowSecretTextField(
                controller: _abuseCtrl,
                hintText: 'Optional API Key',
                onFieldSubmitted: (_) => _saveKeys(),
              ),
            ),
            FormRow(
              title: 'IPQS Key',
              trailing: FormRowSecretTextField(
                controller: _ipqsCtrl,
                hintText: 'Optional API Key',
                onFieldSubmitted: (_) => _saveKeys(),
              ),
            ),
            ListItem(
              onTap: _saveKeys,
              title: Text(
                strings.zh ? '保存 API Key 并生效' : 'Save API Keys',
                style: TextStyle(color: scheme.primary),
              ),
            ),
          ],
        ),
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
                        children: [
                          Text(rule.name),
                          Text(
                            rule.url,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: DashboardText.label(context),
                          ),
                        ],
                      ),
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
                      child: Text(
                        strings.zh ? '删除' : 'Remove',
                        style: AppTextStyle.caption1
                            .of(context, emphasized: true)
                            .copyWith(color: scheme.error),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
        generateSection(
          title: strings.customPresetsTitle,
          items: [
            for (final preset in builtInCustomProbePresets)
              if (!settings.customProbes.any((r) => r.id == preset.id))
                ListItem(
                  onTap: () async {
                    await ref.read(ipInsightSettingsProvider.notifier).update(
                          (s) => s.copyWith(
                            customProbes: [...s.customProbes, preset],
                          ),
                        );
                    await ref
                        .read(ipInsightProvider.notifier)
                        .runCustomProbesNow();
                  },
                  title: Text('+ ${preset.name}'),
                  subtitle: Text(preset.url),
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
              onTap: _addCustomRule,
              title: Text(
                strings.zh ? '添加并立即测试' : 'Add & Test Now',
                style: TextStyle(color: scheme.primary),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
