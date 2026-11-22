import 'package:fl_clash/common/service_probe.dart';

import 'leak_check.dart';
import 'link_health.dart';
import 'models.dart';
import 'settings.dart';

/// Masks the tail of an IPv4 or IPv6 address for safe sharing.
String maskIpAddress(String ip) {
  if (ip.contains(':')) {
    final parts = ip.split(':');
    if (parts.length <= 3) return '***:***';
    return '${parts.take(3).join(':')}:*:*:*:*';
  }
  final parts = ip.split('.');
  if (parts.length == 4) {
    return '${parts[0]}.${parts[1]}.*.*';
  }
  return '***';
}

/// Generates a clean, desensitized Markdown report ready to paste into chats or posts.
String exportSanitizedMarkdown({
  required IpInsightReport report,
  required Map<ServiceTarget, ServiceCheck?> serviceChecks,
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
    ..writeln('- **综合评分**：`${report.score} / 100` (${report.grade.name})')
    ..writeln('- **出口节点**：${nodeName ?? '当前路由'}')
    ..writeln('- **出口 IP**：`$shownIp` (${report.isIpv6 ? 'IPv6' : 'IPv4'})')
    ..writeln(
      '- **IP 属性**：${report.networkKind.name} · ${report.broadcastKind.name}',
    )
    ..writeln(
      '- **归属地 / ASN**：${[report.countryCode, report.city, if (report.asn != null) 'AS${report.asn}', report.organization].whereType<String>().join(' · ')}',
    )
    ..writeln('- **检测时间**：${report.checkedAt.toIso8601String()}')
    ..writeln();

  if (leakReport != null) {
    buf
      ..writeln('## 防泄漏检测')
      ..writeln('- **DNS 泄漏**：${leakReport.dnsLeakDetected ? '⚠️ 存在风险' : '✅ 正常'} (${leakReport.dnsGeo ?? '—'})')
      ..writeln('- **IPv6 串线**：${leakReport.ipv6LeakDetected ? '⚠️ 存在风险' : '✅ 正常'}')
      ..writeln('- **Cloudflare 落地**：${leakReport.cfColo ?? '—'} (${leakReport.cfLoc ?? '—'})')
      ..writeln();
  }

  if (linkReport != null) {
    buf
      ..writeln('## 链路健康度')
      ..writeln(
        '- **RTT / 抖动 / 丢包**：平均 ${linkReport.avgMs ?? '--'}ms · 抖动 ${linkReport.jitterMs?.toStringAsFixed(1) ?? '--'}ms · 丢包 ${linkReport.lossPercent.toStringAsFixed(0)}%',
      )
      ..writeln(
        '- **下载吞吐 / NAT**：${linkReport.downloadMbps != null ? '${linkReport.downloadMbps} Mbps' : '未测速'} · ${linkReport.natType.name}',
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
      buf.writeln('| ${cat.name.toUpperCase()} | ${target.label} | $st | $region | $delay |');
    }
  }
  for (final cr in customResults) {
    buf.writeln(
      '| CUSTOM | ${cr.rule.name} | ${cr.available ? 'available' : 'failed'} | — | ${cr.latencyMs != null ? '${cr.latencyMs}ms' : '—'} |',
    );
  }

  buf
    ..writeln()
    ..writeln('## 内置测评源横向对比 (${report.succeededSourceCount}/${report.verdicts.length})')
    ..writeln('| 测评源 | 状态 | 识别类型 | 风险分 | 延迟 |')
    ..writeln('| :--- | :--- | :--- | :---: | :---: |');
  for (final v in report.verdicts) {
    buf.writeln(
      '| ${v.source.label} | ${v.status.name} | ${v.networkKind.name} | ${v.riskScore ?? '—'} | ${v.latencyMs != null ? '${v.latencyMs}ms' : '—'} |',
    );
  }

  return buf.toString();
}
