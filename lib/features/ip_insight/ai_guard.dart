import 'package:flutter/foundation.dart';

import 'models.dart';
import 'settings.dart';

const _aiRestrictedCountries = {
  'CN',
  'HK',
  'MO',
  'RU',
  'BY',
  'KP',
  'IR',
  'SY',
  'CU',
};

enum AiGuardSeverity { info, warning, critical }

@immutable
class AiGuardEvent {
  const AiGuardEvent({
    required this.timestamp,
    required this.severity,
    required this.title,
    required this.detail,
    required this.ip,
    this.countryCode,
  });

  final DateTime timestamp;
  final AiGuardSeverity severity;
  final String title;
  final String detail;
  final String ip;
  final String? countryCode;
}

/// Evaluates whether the newly observed [report] violates AI Sticky IP Guard
/// policies (country drift, AI-blocked region, or purity score drop).
AiGuardEvent? evaluateAiGuard({
  required IpInsightReport report,
  required IpInsightSettings settings,
  String? previousIp,
  String? previousCountry,
  bool zh = true,
}) {
  if (!settings.guardEnabled) return null;

  final cc = report.countryCode?.toUpperCase();
  final anchor = settings.guardAnchorCountry?.toUpperCase();

  // 1. Landed in an AI-restricted region.
  if (cc != null && _aiRestrictedCountries.contains(cc)) {
    return AiGuardEvent(
      timestamp: DateTime.now(),
      severity: AiGuardSeverity.critical,
      title: zh ? 'AI 护航告警：出口落入受限地区 ($cc)' : 'AI Guard: Restricted region ($cc)',
      detail: zh
          ? '当前出口 IP (${report.ip}) 位于 $cc，Claude / ChatGPT / Gemini 可能拒绝访问或触发风控，建议立即切换节点。'
          : 'Exit IP (${report.ip}) landed in $cc where major AI platforms restrict access.',
      ip: report.ip,
      countryCode: cc,
    );
  }

  // 2. Purity score dropped below user threshold.
  if (report.succeededSourceCount > 0 && report.score < settings.guardMinScore) {
    return AiGuardEvent(
      timestamp: DateTime.now(),
      severity: report.score < 35
          ? AiGuardSeverity.critical
          : AiGuardSeverity.warning,
      title: zh
          ? 'AI 护航告警：IP 纯净度过低 (${report.score} 分)'
          : 'AI Guard: Low IP purity (${report.score}/100)',
      detail: zh
          ? '当前分数低于你设定的安全阈值 ${settings.guardMinScore} 分，存在验证码、限流或封号风险。'
          : 'Score dropped below your threshold (${settings.guardMinScore}). Consider switching nodes.',
      ip: report.ip,
      countryCode: cc,
    );
  }

  // 3. Country drifted away from anchor or previous session country.
  final expected = anchor ?? previousCountry?.toUpperCase();
  if (expected != null &&
      cc != null &&
      cc != expected &&
      previousIp != null &&
      previousIp != report.ip) {
    return AiGuardEvent(
      timestamp: DateTime.now(),
      severity: AiGuardSeverity.warning,
      title: zh
          ? 'AI 护航提醒：出口地区漂移 ($expected → $cc)'
          : 'AI Guard: Exit region drifted ($expected -> $cc)',
      detail: zh
          ? '短时间内跨国切换出口 IP 容易引起 AI 账号异常风控，建议为 AI 域名绑定固定静态节点。'
          : 'Frequent cross-country IP hops can trigger AI account reviews. Bind AI domains to a static node.',
      ip: report.ip,
      countryCode: cc,
    );
  }

  return null;
}

/// Generates a clean Clash/mihomo YAML override snippet binding major AI
/// domains to a dedicated static high-purity node (avoiding URLTest IP hops).
String generateAiStaticOverrideYaml(String staticNodeName) {
  final safeNode = staticNodeName.trim().isEmpty
      ? 'YOUR_CLEAN_STATIC_NODE'
      : staticNodeName.trim();
  return '''
# FlClash IP Insight · AI 专属静态防风控分流覆写
# 说明：将所有主流 AI 平台锁定到单一高纯净静态节点，避免自动测速频繁跳 IP 导致封号
proxy-groups:
  - name: "🤖 AI-Static-Guard"
    type: select
    proxies:
      - "$safeNode"

rules:
  - DOMAIN-SUFFIX,openai.com,🤖 AI-Static-Guard
  - DOMAIN-SUFFIX,chatgpt.com,🤖 AI-Static-Guard
  - DOMAIN-SUFFIX,oaistatic.com,🤖 AI-Static-Guard
  - DOMAIN-SUFFIX,oaiusercontent.com,🤖 AI-Static-Guard
  - DOMAIN-SUFFIX,anthropic.com,🤖 AI-Static-Guard
  - DOMAIN-SUFFIX,claude.ai,🤖 AI-Static-Guard
  - DOMAIN-SUFFIX,claude.com,🤖 AI-Static-Guard
  - DOMAIN-SUFFIX,gemini.google.com,🤖 AI-Static-Guard
  - DOMAIN-SUFFIX,generativelanguage.googleapis.com,🤖 AI-Static-Guard
  - DOMAIN-SUFFIX,aistudio.google.com,🤖 AI-Static-Guard
  - DOMAIN-SUFFIX,perplexity.ai,🤖 AI-Static-Guard
  - DOMAIN-SUFFIX,x.ai,🤖 AI-Static-Guard
  - DOMAIN-SUFFIX,grok.com,🤖 AI-Static-Guard
  - DOMAIN-SUFFIX,copilot.microsoft.com,🤖 AI-Static-Guard
  - DOMAIN-SUFFIX,cursor.sh,🤖 AI-Static-Guard
  - DOMAIN-SUFFIX,cursor.com,🤖 AI-Static-Guard
''';
}
