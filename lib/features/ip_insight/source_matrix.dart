import 'package:fl_clash/common/context.dart';
import 'package:fl_clash/ui/icons/icons.dart';
import 'package:fl_clash/views/dashboard/style.dart';
import 'package:fl_clash/views/dashboard/widgets/card.dart';
import 'package:fl_clash/widgets/widgets.dart';
import 'package:flutter/widgets.dart';

import 'l10n.dart';
import 'models.dart';

/// IPQuality-style horizontal multi-database risk comparison matrix.
class MultiSourceRiskMatrix extends StatelessWidget {
  const MultiSourceRiskMatrix({super.key, required this.verdicts});

  final List<IpSourceVerdict> verdicts;

  @override
  Widget build(BuildContext context) {
    final strings = IpInsightStrings.of(context);
    final scheme = context.colorScheme;
    final colors = DashboardColors.of(context);

    final headerStyle = AppTextStyle.caption1
        .of(context, emphasized: true)
        .copyWith(color: scheme.onSurfaceVariant);

    return Container(
      decoration: ShapeDecoration(
        color: colors.card,
        shape: AppShape.all(DashboardCorner.block),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Table Header
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 102,
                      child: Text(
                        strings.zh ? '测评库' : 'Source',
                        style: headerStyle,
                      ),
                    ),
                    SizedBox(
                      width: 68,
                      child: Text(
                        strings.zh ? '类型' : 'Type',
                        style: headerStyle,
                      ),
                    ),
                    SizedBox(
                      width: 54,
                      child: Text(
                        strings.zh ? '风险分' : 'Risk',
                        textAlign: TextAlign.center,
                        style: headerStyle,
                      ),
                    ),
                    SizedBox(
                      width: 44,
                      child: Text(
                        strings.zh ? '代理' : 'Prx',
                        textAlign: TextAlign.center,
                        style: headerStyle,
                      ),
                    ),
                    SizedBox(
                      width: 44,
                      child: Text(
                        'VPN',
                        textAlign: TextAlign.center,
                        style: headerStyle,
                      ),
                    ),
                    SizedBox(
                      width: 44,
                      child: Text(
                        'Tor',
                        textAlign: TextAlign.center,
                        style: headerStyle,
                      ),
                    ),
                    SizedBox(
                      width: 44,
                      child: Text(
                        strings.zh ? '滥用' : 'Abs',
                        textAlign: TextAlign.center,
                        style: headerStyle,
                      ),
                    ),
                    SizedBox(
                      width: 58,
                      child: Text(
                        strings.zh ? '原/广' : 'Orig',
                        textAlign: TextAlign.center,
                        style: headerStyle,
                      ),
                    ),
                    SizedBox(
                      width: 54,
                      child: Text(
                        strings.zh ? '延迟' : 'RTT',
                        textAlign: TextAlign.end,
                        style: headerStyle,
                      ),
                    ),
                  ],
                ),
              ),
              Container(height: 1, width: 540, color: colors.tone2),
              for (final (idx, v) in verdicts.indexed)
                Container(
                  color: idx.isOdd
                      ? colors.tone.withValues(alpha: 0.35)
                      : const Color(0x00000000),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 102,
                        child: Row(
                          spacing: 4,
                          children: [
                            Flexible(
                              child: Text(
                                v.source.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTextStyle.footnote
                                    .of(context, emphasized: true)
                                    .copyWith(color: scheme.onSurface),
                              ),
                            ),
                            if (v.source.requiresKey)
                              Text(
                                'KEY',
                                style: AppTextStyle.caption1
                                    .of(context, emphasized: true)
                                    .copyWith(color: scheme.primary),
                              ),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: 68,
                        child: Text(
                          v.succeeded
                              ? strings.networkKindShort(v.networkKind)
                              : strings.sourceStatusLabel(v.status),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyle.caption1
                              .of(context, emphasized: true)
                              .copyWith(
                                color: !v.succeeded
                                    ? scheme.warning
                                    : v.networkKind == IpNetworkKind.residential
                                    ? scheme.success
                                    : v.networkKind == IpNetworkKind.hosting
                                    ? scheme.warning
                                    : scheme.onSurfaceVariant,
                              ),
                        ),
                      ),
                      SizedBox(
                        width: 54,
                        child: Center(
                          child: _RiskNumberBadge(score: v.riskScore),
                        ),
                      ),
                      SizedBox(
                        width: 44,
                        child: Center(
                          child: _FlagDotCell(ok: v.succeeded, hit: v.isProxy),
                        ),
                      ),
                      SizedBox(
                        width: 44,
                        child: Center(
                          child: _FlagDotCell(ok: v.succeeded, hit: v.isVpn),
                        ),
                      ),
                      SizedBox(
                        width: 44,
                        child: Center(
                          child: _FlagDotCell(ok: v.succeeded, hit: v.isTor),
                        ),
                      ),
                      SizedBox(
                        width: 44,
                        child: Center(
                          child: _FlagDotCell(
                            ok: v.succeeded,
                            hit: v.isAbuser || v.isCompromised || v.isScraper,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 58,
                        child: Text(
                          !v.succeeded || v.isBroadcast == null
                              ? '—'
                              : v.isBroadcast!
                              ? (strings.zh ? '广播' : 'Bcast')
                              : (strings.zh ? '原生' : 'Native'),
                          textAlign: TextAlign.center,
                          style: AppTextStyle.caption1
                              .of(context, emphasized: true)
                              .copyWith(
                                color: !v.succeeded || v.isBroadcast == null
                                    ? scheme.onSurfaceVariant
                                    : v.isBroadcast!
                                    ? scheme.warning
                                    : scheme.success,
                              ),
                        ),
                      ),
                      SizedBox(
                        width: 54,
                        child: Text(
                          v.latencyMs != null ? '${v.latencyMs}ms' : '—',
                          textAlign: TextAlign.end,
                          style: AppTextStyle.caption1
                              .of(context)
                              .toTabular
                              .copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RiskNumberBadge extends StatelessWidget {
  const _RiskNumberBadge({required this.score});

  final int? score;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final colors = DashboardColors.of(context);
    if (score == null) {
      return Text(
        '—',
        style: AppTextStyle.caption1
            .of(context)
            .copyWith(color: scheme.onSurfaceVariant),
      );
    }
    final (bg, fg) = score! >= 60
        ? (scheme.errorContainer, scheme.onErrorContainer)
        : score! >= 30
        ? (colors.warnContainer, colors.onWarnContainer)
        : (colors.okContainer, colors.onOkContainer);
    return DecoratedBox(
      decoration: ShapeDecoration(color: bg, shape: AppShape.full),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        child: Text(
          '$score',
          style: AppTextStyle.caption1
              .of(context, emphasized: true)
              .toTabular
              .copyWith(color: fg),
        ),
      ),
    );
  }
}

class _FlagDotCell extends StatelessWidget {
  const _FlagDotCell({required this.ok, required this.hit});

  final bool ok;
  final bool hit;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    if (!ok) {
      return Text(
        '—',
        style: AppTextStyle.caption1
            .of(context)
            .copyWith(color: scheme.onSurfaceVariant),
      );
    }
    return Text(
      hit ? '!' : '✓',
      style: AppTextStyle.footnote
          .of(context, emphasized: true)
          .copyWith(color: hit ? scheme.error : scheme.success),
    );
  }
}

/// Deep AI Anti-Risk card: ChatGPT Sentinel PoW, Claude API gate, Google 送中,
/// and AI Developer API suite (OpenAI API / Anthropic API / Cursor).
class AiDeepRiskCard extends StatelessWidget {
  const AiDeepRiskCard({
    super.key,
    required this.aiRisk,
    required this.loading,
    required this.onRefresh,
  });

  final AiRiskReport? aiRisk;
  final bool loading;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final strings = IpInsightStrings.of(context);
    final scheme = context.colorScheme;
    final colors = DashboardColors.of(context);

    final cg = aiRisk?.chatGpt;
    final cl = aiRisk?.claude;
    final gg = aiRisk?.google;

    final cgColor = switch (cg?.status) {
      ChatGptRiskStatus.full => scheme.success,
      ChatGptRiskStatus.elevated ||
      ChatGptRiskStatus.authRequired => scheme.warning,
      ChatGptRiskStatus.degraded ||
      ChatGptRiskStatus.blocked ||
      ChatGptRiskStatus.unsupportedRegion => scheme.error,
      _ => scheme.onSurfaceVariant,
    };

    final clColor = cl == null
        ? scheme.onSurfaceVariant
        : cl.isAvailable
        ? scheme.success
        : cl.status == 'restricted'
        ? scheme.warning
        : scheme.error;

    final ggColor = gg == null
        ? scheme.onSurfaceVariant
        : gg.redirectedToCn
        ? scheme.error
        : scheme.success;

    return Container(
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
              GlyphIcon(AppGlyphs.sparkle, size: 15, color: scheme.primary),
              Expanded(
                child: Text(
                  strings.sectionAiDeepRisk,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.footnote
                      .of(context, emphasized: true)
                      .copyWith(color: scheme.onSurface),
                ),
              ),
              if (loading)
                const ActivityIndicator(size: 14)
              else
                PressRegion(
                  onTap: onRefresh,
                  shape: AppShape.full,
                  overlay: PressRegion.hoverOverlay,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 4,
                      children: [
                        GlyphIcon(
                          AppGlyphs.refresh,
                          size: 13,
                          color: scheme.primary,
                        ),
                        Text(
                          strings.zh ? '重测' : 'Probe',
                          style: AppTextStyle.caption1
                              .of(context, emphasized: true)
                              .copyWith(color: scheme.primary),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          // 3 core AI anti-risk tiles
          Row(
            spacing: 8,
            children: [
              Expanded(
                child: _RiskMiniTile(
                  title: strings.chatGptPowTitle,
                  value: cg != null
                      ? strings.chatGptStatusLabel(cg.status)
                      : '—',
                  sub: cg == null
                      ? (strings.zh ? '点击全检或重测' : 'Tap to probe')
                      : [
                          if (cg.powDifficulty != null)
                            'PoW ${cg.powDifficulty}',
                          if (cg.turnstileRequired) 'Turnstile',
                          if (cg.region != null) cg.region!,
                        ].join(' · '),
                  accent: cgColor,
                ),
              ),
              Expanded(
                child: _RiskMiniTile(
                  title: strings.claudeApiTitle,
                  value: cl == null
                      ? '—'
                      : cl.isAvailable
                      ? (strings.zh ? '门禁通过' : 'Allowed')
                      : cl.status == 'unsupported-region'
                      ? (strings.zh ? '地区不支持' : 'Unsupported')
                      : (strings.zh ? '风控拦截' : 'Blocked'),
                  sub: cl == null
                      ? 'api.anthropic.com'
                      : [
                          if (cl.region != null) cl.region!,
                          if (cl.httpStatus != null) 'HTTP ${cl.httpStatus}',
                          if (cl.delayMs != null && cl.delayMs! > 0)
                            '${cl.delayMs}ms',
                        ].join(' · '),
                  accent: clColor,
                ),
              ),
            ],
          ),
          // Google 送中 banner row
          DashboardBlock(
            radius: DashboardCorner.tab,
            color: gg?.redirectedToCn == true
                ? scheme.errorContainer.withValues(alpha: 0.72)
                : colors.tone.withValues(alpha: 0.72),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(
              spacing: 8,
              children: [
                GlyphIcon(
                  gg?.redirectedToCn == true
                      ? AppGlyphs.warning
                      : AppGlyphs.verified,
                  size: 16,
                  color: gg?.redirectedToCn == true
                      ? scheme.onErrorContainer
                      : ggColor,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: 2,
                    children: [
                      Text(
                        strings.googleCnTitle,
                        style: AppTextStyle.caption1
                            .of(context, emphasized: true)
                            .copyWith(
                              color: gg?.redirectedToCn == true
                                  ? scheme.onErrorContainer
                                  : scheme.onSurface,
                            ),
                      ),
                      Text(
                        gg == null
                            ? (strings.zh
                                  ? '交叉比对出口地区 vs YouTube / Gemini 识别地区'
                                  : 'Cross-checking exit country vs YouTube / Gemini')
                            : gg.redirectedToCn
                            ? '${strings.googleCnBadge} (${gg.detail ?? 'CN/HK'}) · Exit ${gg.exitCountry ?? '--'}'
                            : 'Exit ${gg.exitCountry ?? '--'} · YT ${gg.youtubeRegion ?? '--'} · Gemini ${gg.geminiRegion ?? '--'}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyle.caption1
                            .of(context)
                            .copyWith(
                              color: gg?.redirectedToCn == true
                                  ? scheme.onErrorContainer
                                  : scheme.onSurfaceVariant,
                            ),
                      ),
                    ],
                  ),
                ),
                DashboardChip(
                  label: gg == null || (!gg.redirectedToCn && !gg.hasEvidence)
                      ? '—'
                      : gg.redirectedToCn
                      ? strings.googleCnBadge
                      : strings.googleCleanBadge,
                  tone: gg == null || (!gg.redirectedToCn && !gg.hasEvidence)
                      ? DashboardChipTone.idle
                      : gg.redirectedToCn
                      ? DashboardChipTone.warn
                      : DashboardChipTone.ok,
                  dot: gg != null,
                ),
              ],
            ),
          ),
          // AI Developer Suite row
          if (aiRisk != null && aiRisk!.devServices.isNotEmpty)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final dev in aiRisk!.devServices)
                  DashboardChip(
                    label:
                        '${dev.displayName} ${dev.isAvailable ? '✓' : '×'}${dev.delayMs != null && dev.delayMs! > 0 ? ' ${dev.delayMs}ms' : ''}',
                    tone: dev.isAvailable
                        ? DashboardChipTone.ok
                        : DashboardChipTone.warn,
                    dot: true,
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _RiskMiniTile extends StatelessWidget {
  const _RiskMiniTile({
    required this.title,
    required this.value,
    required this.sub,
    required this.accent,
  });

  final String title;
  final String value;
  final String sub;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final colors = DashboardColors.of(context);
    return DashboardBlock(
      radius: DashboardCorner.tab,
      color: colors.tone.withValues(alpha: 0.72),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 3,
        children: [
          Text(
            title,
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
                .copyWith(color: accent),
          ),
          Text(
            sub.isEmpty ? '—' : sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.caption1
                .of(context)
                .toJetBrainsMono
                .copyWith(color: context.colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// Verified 5-zone DoH DNSBL & `/24` neighbor-subnet risk card.
class DnsblAndSubnetCard extends StatelessWidget {
  const DnsblAndSubnetCard({
    super.key,
    required this.report,
    required this.hideIp,
  });

  final IpInsightReport report;
  final bool hideIp;

  @override
  Widget build(BuildContext context) {
    final strings = IpInsightStrings.of(context);
    final scheme = context.colorScheme;
    final colors = DashboardColors.of(context);
    final dnsbl = report.dnsbl;
    final subnet = report.subnet24;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: ShapeDecoration(
        color: colors.card,
        shape: AppShape.all(DashboardCorner.block),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 9,
        children: [
          Row(
            spacing: 8,
            children: [
              GlyphIcon(
                (dnsbl?.hitCount ?? 0) > 0
                    ? AppGlyphs.warning
                    : dnsbl?.isClean == true
                    ? AppGlyphs.verified
                    : AppGlyphs.dns,
                size: 15,
                color: (dnsbl?.hitCount ?? 0) > 0
                    ? scheme.error
                    : dnsbl?.isClean == true
                    ? scheme.success
                    : scheme.onSurfaceVariant,
              ),
              Expanded(
                child: Text(
                  strings.sectionDnsbl,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.footnote
                      .of(context, emphasized: true)
                      .copyWith(color: scheme.onSurface),
                ),
              ),
              if (dnsbl != null && dnsbl.zones.isNotEmpty)
                DashboardChip(
                  label:
                      '${dnsbl.hitCount}/${dnsbl.queriedCount} Hit'
                      '${dnsbl.failedCount > 0 ? ' · ${dnsbl.failedCount} ?' : ''}',
                  tone: dnsbl.isClean
                      ? DashboardChipTone.ok
                      : DashboardChipTone.warn,
                  dot: true,
                ),
            ],
          ),
          if (dnsbl != null && dnsbl.zones.isNotEmpty)
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final z in dnsbl.zones)
                  DashboardChip(
                    label:
                        '${z.label} ${z.error ? '?' : (z.listed ? '⚠ ${z.returnCode ?? 'Hit'}' : '✓')}',
                    tone: z.error
                        ? DashboardChipTone.idle
                        : z.listed
                        ? DashboardChipTone.warn
                        : DashboardChipTone.ok,
                  ),
              ],
            )
          else
            Text(
              report.isIpv6
                  ? (strings.zh
                        ? 'IPv6 地址跳过 IPv4 DNSBL 反查'
                        : 'IPv4 DNSBL check skipped for IPv6 address')
                  : context.appLocalizations.ipInsightInsufficientEvidence,
              style: DashboardText.label(context),
            ),
          if (subnet != null)
            DashboardBlock(
              radius: DashboardCorner.tab,
              color: colors.tone.withValues(alpha: 0.7),
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(
                    '${strings.fieldSubnet24}: ${hideIp ? '***.***.***.0/24' : subnet}',
                    style: AppTextStyle.caption1
                        .of(context, emphasized: true)
                        .toJetBrainsMono
                        .copyWith(color: scheme.onSurface),
                  ),
                  Text(
                    strings.subnetNeighborHint,
                    style: DashboardText.label(context),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
