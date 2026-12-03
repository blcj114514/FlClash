import 'dart:io';

import 'package:fl_clash/common/service_probe.dart';

import 'leak_check.dart';
import 'link_health.dart';
import 'models.dart';
import 'settings.dart';

/// Masks the tail of an IPv4 or IPv6 address for safe sharing.
String maskIpAddress(String ip) {
  if (ip.contains(':')) {
    final bytes = InternetAddress.tryParse(ip)?.rawAddress;
    if (bytes == null || bytes.length != 16 || ip.contains('.')) {
      return '***:***';
    }
    final prefix = [
      for (final i in [0, 2])
        ((bytes[i] << 8) | bytes[i + 1]).toRadixString(16),
    ].join(':');
    return '$prefix:*:*:*:*:*:*';
  }
  final parts = ip.split('.');
  if (parts.length == 4) {
    return '${parts[0]}.${parts[1]}.*.*';
  }
  return '***';
}

/// Generates a clean, desensitized Markdown report (including multi-source risk
/// matrix, ChatGPT PoW degradation, Google 送中, DNSBL, and dual-channel leak
/// status) ready to paste into chats or forums.
String exportSanitizedMarkdown({
  required IpInsightReport report,
  required Map<ServiceTarget, ServiceCheck?> serviceChecks,
  AiRiskReport? aiRisk,
  LeakCheckReport? leakReport,
  LinkHealthReport? linkReport,
  List<CustomProbeResult> customResults = const [],
  String? nodeName,
  bool maskIp = true,
}) {
  final shownIp = maskIp ? maskIpAddress(report.ip) : report.ip;
  final buf = StringBuffer()
    ..writeln('# FlClash IP 深度体检报告')
    ..writeln()
    ..writeln(
      report.hasScore
          ? '- **估算评分**：`${report.score} / 100` (${report.grade.name})'
          : '- **估算评分**：证据不足',
    )
    ..writeln('- 结果反映本次探测，不代表账号资格、登录或模型可用性。')
    ..writeln('- **出口节点**：${nodeName ?? '当前路由'}')
    ..writeln(
      '- **出口 IP**：`$shownIp` (${report.isIpv6 ? 'IPv6' : 'IPv4'}${!maskIp && report.subnet24 != null ? ' · ${report.subnet24}' : ''})',
    )
    ..writeln(
      '- **IP 属性**：${report.networkKind.name} · ${report.broadcastKind.name}',
    )
    ..writeln(
      '- **归属地 / ASN**：${[report.countryCode, report.city, if (report.asn != null) 'AS${report.asn}', report.organization].whereType<String>().join(' · ')}',
    )
    ..writeln('- **检测时间**：${report.checkedAt.toIso8601String()}')
    ..writeln();

  if (aiRisk != null) {
    final cg = aiRisk.chatGpt;
    final cl = aiRisk.claude;
    final gg = aiRisk.google;
    buf
      ..writeln('## AI 深度防风控与送中检测')
      ..writeln(
        '- **ChatGPT 隐性降智 (Sentinel PoW)**：`${cg.status.name}`'
        '${cg.powDifficulty != null ? ' · difficulty `${cg.powDifficulty}`' : ''}'
        '${cg.turnstileRequired ? ' · Turnstile=ON' : ''}',
      )
      ..writeln(
        '- **Claude API 门禁**：`${cl.status}` (${cl.region ?? '—'}${cl.httpStatus != null ? ' · HTTP ${cl.httpStatus}' : ''})',
      )
      ..writeln(
        '- **Google / YouTube 送中**：${gg.redirectedToCn ? '⚠️ 触发送中 (${gg.detail ?? 'CN/HK'})' : (gg.hasEvidence ? '未发现送中' : '未能判定')}'
        ' (YT=${gg.youtubeRegion ?? '—'} · Gemini=${gg.geminiRegion ?? '—'})',
      );
    if (aiRisk.devServices.isNotEmpty) {
      final devLine = aiRisk.devServices
          .map((d) => '${d.displayName}: ${d.status}')
          .join(' | ');
      buf.writeln('- **AI 开发者套件**：$devLine');
    }
    buf.writeln();
  }

  if (report.dnsbl != null && report.dnsbl!.zones.isNotEmpty) {
    final dnsbl = report.dnsbl!;
    buf
      ..writeln(
        '## DoH DNSBL 黑名单反查 (${dnsbl.hitCount}/${dnsbl.queriedCount} 命中)',
      )
      ..writeln(
        dnsbl.hits.isEmpty
            ? '- ${dnsbl.queriedCount == 0 ? '未取得有效结果' : '${dnsbl.queriedCount} 个有效查询未命中'}'
            : '- ⚠️ 命中黑名单：${dnsbl.hits.map((h) => '${h.label} (${h.returnCode ?? 'listed'})').join(', ')}',
      )
      ..writeln(dnsbl.failedCount > 0 ? '- ${dnsbl.failedCount} 个源未能判定' : '')
      ..writeln();
  }

  if (leakReport != null) {
    buf
      ..writeln('## 双通道防泄漏检测 (DIRECT vs PROXY)')
      ..writeln(
        '- **DNS 泄漏**：${leakReport.dnsLeakDetected ? '⚠️ 存在风险' : (leakReport.hasDnsEvidence ? '未发现异常' : '未能判定')} (${leakReport.dnsGeo ?? '—'})',
      )
      ..writeln(
        '- **IPv6 串线 / 直连逃逸**：${leakReport.ipv6LeakDetected || leakReport.ipv6DirectEscapeDetected ? '⚠️ 存在风险' : (leakReport.ipv6 != null && leakReport.directIpv6 != null ? '未发现异常' : '未能判定')}',
      )
      ..writeln(
        '- **时区一致性**：${leakReport.timezoneMismatchDetected ? '⚠️ 存在偏差 (${leakReport.expectedTimezoneHint ?? ''})' : (leakReport.expectedTimezoneHint != null ? '未发现明显偏差' : '未能判定')}',
      )
      ..writeln(
        '- **Cloudflare 落地**：${leakReport.cfColo ?? '—'} (${leakReport.cfLoc ?? '—'})',
      )
      ..writeln();
  }

  if (linkReport != null) {
    buf
      ..writeln('## 真实代理链路健康度')
      ..writeln(
        '- **RTT / 抖动 / 丢包**：平均 ${linkReport.avgMs ?? '--'}ms · 抖动 ${linkReport.jitterMs?.toStringAsFixed(1) ?? '--'}ms · 丢包 ${linkReport.lossPercent.toStringAsFixed(0)}%',
      )
      ..writeln(
        '- **下载吞吐 / 代理 NAT**：${linkReport.downloadMbps != null ? '${linkReport.downloadMbps} Mbps' : '未测速'} · ${linkReport.natType.name}',
      )
      ..writeln();
  }

  buf
    ..writeln('## 工具与服务可用性')
    ..writeln('| 分类 | 服务 | 状态 | 地区 | 延迟 |')
    ..writeln('| :--- | :--- | :--- | :---: | :---: |');
  for (final cat in ToolCategory.values) {
    for (final target in cat.targets) {
      final c = serviceChecks[target];
      final st = c?.status.id ?? 'pending';
      final region = c?.region ?? '—';
      final delay = c?.delay != null ? '${c!.delay}ms' : '—';
      buf.writeln(
        '| ${cat.name.toUpperCase()} | ${target.label} | $st | $region | $delay |',
      );
    }
  }
  for (final cr in customResults) {
    buf.writeln(
      '| CUSTOM | ${cr.rule.name} | ${cr.available ? 'available' : 'failed'} | — | ${cr.latencyMs != null ? '${cr.latencyMs}ms' : '—'} |',
    );
  }

  buf
    ..writeln()
    ..writeln(
      '## 多库风险因子横向对比矩阵 (${report.succeededSourceCount}/${report.verdicts.length})',
    )
    ..writeln('| 测评源 | 类型 | 风险分 | 代理 | VPN | Tor | 滥用 | 原/广 | 延迟 |')
    ..writeln(
      '| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |',
    );
  for (final v in report.verdicts) {
    String flagCell(bool hit) => !v.succeeded ? '—' : (hit ? '⚠️' : '✓');
    final originCell = !v.succeeded || v.isBroadcast == null
        ? '—'
        : (v.isBroadcast! ? '广播' : '原生');
    buf.writeln(
      '| ${v.source.label} | ${v.succeeded ? v.networkKind.name : v.status.name} | ${v.riskScore ?? '—'} | ${flagCell(v.isProxy)} | ${flagCell(v.isVpn)} | ${flagCell(v.isTor)} | ${flagCell(v.isAbuser)} | $originCell | ${v.latencyMs != null ? '${v.latencyMs}ms' : '—'} |',
    );
  }

  return buf.toString();
}
