import 'dart:convert';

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

const aiGuardScriptLabel = 'FlClash IP Insight · AI Guard';
const aiGuardBlockStart = '// >>> FLCLASH-IP-INSIGHT-AI-GUARD:START >>>';
const aiGuardBlockEnd = '// <<< FLCLASH-IP-INSIGHT-AI-GUARD:END <<<';

const List<String> aiGuardDomains = [
  'openai.com',
  'chatgpt.com',
  'oaistatic.com',
  'oaiusercontent.com',
  'anthropic.com',
  'claude.ai',
  'claude.com',
  'gemini.google.com',
  'generativelanguage.googleapis.com',
  'aistudio.google.com',
  'perplexity.ai',
  'x.ai',
  'grok.com',
  'copilot.microsoft.com',
  'cursor.sh',
  'cursor.com',
];

const List<String> aiGuardFakeIpFilters = [
  '*.lan',
  '*.local',
  'dns.msftnsci.com',
  'www.msftconnecttest.com',
  '+.stun.*.*',
  '+.stun.*.*.*',
  'time.*.com',
  'ntp.*.com',
];

enum AiGuardSeverity { info, warning, critical }

enum AiGuardScriptConflict {
  /// Current profile has no script attached (safe to create & bind directly).
  noScript,

  /// Current profile already uses our dedicated AI Guard script (safe to update).
  alreadyDedicated,

  /// Current profile uses a user custom script that already contains our safe block.
  alreadyAppended,

  /// Current profile uses a different user custom script (must ask user!).
  hasOtherUserScript,

  /// No active profile selected.
  noActiveProfile,
}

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

/// Evaluates whether the newly observed [report] (plus optional deep [aiRisk])
/// violates AI Sticky IP Guard policies (restricted region, ChatGPT silent
/// degradation, Google 送中, DNSBL hit, low purity score, or country drift).
AiGuardEvent? evaluateAiGuard({
  required IpInsightReport report,
  required IpInsightSettings settings,
  AiRiskReport? aiRisk,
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
      title: zh
          ? 'AI 护航告警：出口落入受限地区 ($cc)'
          : 'AI Guard: Restricted region ($cc)',
      detail: zh
          ? '当前出口 IP (${report.ip}) 位于 $cc，Claude / ChatGPT / Gemini 可能拒绝访问或触发风控，建议立即切换节点。'
          : 'Exit IP (${report.ip}) landed in $cc where major AI platforms restrict access.',
      ip: report.ip,
      countryCode: cc,
    );
  }

  // 2. ChatGPT silent degradation detected via Sentinel PoW.
  if (aiRisk != null && aiRisk.chatGpt.isDegraded) {
    final diff = aiRisk.chatGpt.powDifficulty ?? 'low';
    return AiGuardEvent(
      timestamp: DateTime.now(),
      severity: AiGuardSeverity.warning,
      title: zh
          ? 'AI 护航告警：ChatGPT 疑似隐性降智 (PoW $diff)'
          : 'AI Guard: ChatGPT silent degradation risk (PoW $diff)',
      detail: zh
          ? 'OpenAI Sentinel 下发极严苛 PoW 算力目标 ($diff)，联网搜索/生图/深度思考可能被静默降级，建议切换低风控静态节点。'
          : 'OpenAI Sentinel returned a strict PoW target ($diff), strongly correlated with silent degradation.',
      ip: report.ip,
      countryCode: cc,
    );
  }

  // 3. Google / YouTube / Gemini 送中 detected.
  if (report.googleRedirectedToCn || (aiRisk?.google.redirectedToCn ?? false)) {
    final detailText = aiRisk?.google.detail ?? 'CN/HK';
    return AiGuardEvent(
      timestamp: DateTime.now(),
      severity: AiGuardSeverity.warning,
      title: zh
          ? 'AI 护航提醒：节点触发 Google 送中 ($detailText)'
          : 'AI Guard: Google region redirected to CN/HK ($detailText)',
      detail: zh
          ? '海外出口 IP (${report.ip}) 被 Google/YouTube 识别为 $detailText，可能导致 Gemini 不可用或 YouTube Premium 失效。'
          : 'Overseas exit IP (${report.ip}) is classified as $detailText by Google/YouTube.',
      ip: report.ip,
      countryCode: cc,
    );
  }

  // 4. Hit verified DNSBL blocklists.
  if ((report.dnsbl?.hitCount ?? 0) > 0) {
    final names = report.dnsbl!.hits.map((h) => h.label).join(', ');
    return AiGuardEvent(
      timestamp: DateTime.now(),
      severity: AiGuardSeverity.warning,
      title: zh
          ? 'AI 护航告警：IP 命中黑名单 ($names)'
          : 'AI Guard: IP listed on DNSBL ($names)',
      detail: zh
          ? '当前出口 IP (${report.ip}) 命中实时 DNSBL 黑名单，注册或登录 AI 账号极易触发风控拦截。'
          : 'Exit IP (${report.ip}) is listed on real-time DNSBL blocklists ($names).',
      ip: report.ip,
      countryCode: cc,
    );
  }

  // 5. Purity score dropped below user threshold.
  if (report.hasScore && report.score < settings.guardMinScore) {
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

  // 6. Country drifted away from anchor or previous session country.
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
String generateAiStaticOverrideYaml(
  String staticNodeName, {
  List<String> extraNodes = const [],
  bool includeLeakHardening = false,
}) {
  final nodes = _normalizeNodes(staticNodeName, extraNodes);
  final buf = StringBuffer()
    ..writeln('# FlClash IP Insight · AI 专属静态防风控分流覆写')
    ..writeln('# 说明：将所有主流 AI 平台锁定到单一高纯净静态节点，避免自动测速频繁跳 IP 导致封号')
    ..writeln('proxy-groups:')
    ..writeln('  - name: "🤖 AI-Static-Guard"')
    ..writeln('    type: select')
    ..writeln('    proxies:');
  for (final node in nodes) {
    buf.writeln('      - ${jsonEncode(node)}');
  }
  buf
    ..writeln()
    ..writeln('rules:');
  if (includeLeakHardening) {
    buf.writeln('  - AND,((NETWORK,UDP),(DST-PORT,443)),REJECT');
  }
  for (final domain in aiGuardDomains) {
    buf.writeln('  - DOMAIN-SUFFIX,$domain,🤖 AI-Static-Guard');
  }
  return buf.toString();
}

/// Generates a standalone FlClash/Mihomo JavaScript override (`main(config)`)
/// creating `🤖 AI-Static-Guard`, prepending AI rules, and optionally injecting
/// QUIC UDP 443 block + `fake-ip-filter` leak hardening.
String generateAiStaticOverrideJs({
  required List<String> nodes,
  bool includeLeakHardening = true,
}) {
  final cleanNodes = _normalizeNodes(
    nodes.isNotEmpty ? nodes.first : '',
    nodes.length > 1 ? nodes.sublist(1) : const [],
  );
  final body = _buildApplyGuardBody(
    nodes: cleanNodes,
    includeLeakHardening: includeLeakHardening,
  );
  return '''
// $aiGuardScriptLabel
// Auto-generated by FlClash IP Insight plugin (reversible via AI Guard tab)
$aiGuardBlockStart
function main(config) {
$body
}
$aiGuardBlockEnd
''';
}

/// Returns true if [scriptContent] contains our managed AI Guard block markers.
bool hasAiGuardBlock(String scriptContent) {
  return _guardSuffix.hasMatch(scriptContent);
}

// The two leading newlines are part of our suffix, not the user's source.
final _guardSuffix = RegExp(
  '\\n\\n${RegExp.escape(aiGuardBlockStart)}\\n'
  r'\(function \(\) \{\n  const __ipInsightPrevMain = [\s\S]*?\n\}\)\(\);\n'
  '${RegExp.escape(aiGuardBlockEnd)}\\n?\$',
);

/// Non-destructively appends our managed AI Guard wrapper to a user's existing
/// FlClash JS script without modifying any line of the user's code above it.
///
/// Re-running on an already-wrapped script replaces only the managed block
/// (idempotent) and [stripAiGuardBlock] restores the user's original script
/// byte-for-byte.
String wrapExistingScriptWithAiGuard(
  String existingContent, {
  required List<String> nodes,
  bool includeLeakHardening = true,
}) {
  final original = stripAiGuardBlock(existingContent);
  final cleanNodes = _normalizeNodes(
    nodes.isNotEmpty ? nodes.first : '',
    nodes.length > 1 ? nodes.sublist(1) : const [],
  );
  final body = _buildApplyGuardBody(
    nodes: cleanNodes,
    includeLeakHardening: includeLeakHardening,
  );
  final block =
      '''
$aiGuardBlockStart
(function () {
  const __ipInsightPrevMain = typeof main === 'function' ? main : null;
  const __ipInsightApply = function (config) {
$body
  };
  const __ipInsightWrappedMain = async function (config, profileName) {
    const fallback = JSON.parse(JSON.stringify(config));
    const base = __ipInsightPrevMain
      ? (await __ipInsightPrevMain(config, profileName)) ?? fallback
      : config;
    return __ipInsightApply(base);
  };
  try {
    main = __ipInsightWrappedMain;
  } catch (_) {
    throw new Error('AI Guard cannot wrap an immutable main binding');
  }
  if (main !== __ipInsightWrappedMain) {
    throw new Error('AI Guard cannot wrap the existing main binding');
  }
})();
$aiGuardBlockEnd''';

  return '$original\n\n$block\n';
}

/// Removes the managed AI Guard block from [scriptContent], restoring the
/// user's original script cleanly.
String stripAiGuardBlock(String scriptContent) {
  final match = _guardSuffix.firstMatch(scriptContent);
  return match == null
      ? scriptContent
      : scriptContent.substring(0, match.start);
}

List<String> _normalizeNodes(String primary, List<String> extra) {
  final seen = <String>{};
  final out = <String>[];
  for (final raw in [primary, ...extra]) {
    if (raw.trim().isNotEmpty && seen.add(raw)) {
      out.add(raw);
    }
  }
  if (out.isEmpty) {
    out.add('YOUR_CLEAN_STATIC_NODE');
  }
  return out;
}

String _buildApplyGuardBody({
  required List<String> nodes,
  required bool includeLeakHardening,
}) {
  final nodesJson = jsonEncode(nodes);
  final domainsJson = jsonEncode(aiGuardDomains);
  final fakeIpJson = jsonEncode(aiGuardFakeIpFilters);
  return '''
  if (!config || typeof config !== 'object') return config;
  const groupName = '🤖 AI-Static-Guard';
  const targetNodes = $nodesJson;
  const aiDomains = $domainsJson;

  config['proxy-groups'] = Array.isArray(config['proxy-groups'])
    ? config['proxy-groups'].filter((g) => g && g.name !== groupName)
    : [];
  config['proxy-groups'].unshift({
    name: groupName,
    type: 'select',
    proxies: targetNodes,
  });

  const existingRules = Array.isArray(config.rules) ? config.rules : [];
  const aiRules = aiDomains.map((d) => 'DOMAIN-SUFFIX,' + d + ',' + groupName);
  const hardeningRules = ${includeLeakHardening ? "['AND,((NETWORK,UDP),(DST-PORT,443)),REJECT']" : '[]'};
  const injectedSet = new Set([...hardeningRules, ...aiRules]);
  config.rules = [
    ...hardeningRules,
    ...aiRules,
    ...existingRules.filter((r) => !injectedSet.has(r)),
  ];
  ${includeLeakHardening ? '''
  if (config.dns && typeof config.dns === 'object') {
    const curFilter = Array.isArray(config.dns['fake-ip-filter'])
      ? config.dns['fake-ip-filter']
      : [];
    const extraFilter = $fakeIpJson;
    config.dns['fake-ip-filter'] = Array.from(new Set([...curFilter, ...extraFilter]));
  }''' : ''}
  return config;''';
}
