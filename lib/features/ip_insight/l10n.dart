import 'package:flutter/widgets.dart';

import 'leak_check.dart';
import 'link_health.dart';
import 'models.dart';

/// Self-contained bilingual localization for the IP Insight plugin suite,
/// following FlClash's active locale without touching generated ARB tables.
class IpInsightStrings {
  const IpInsightStrings._(this.zh);

  final bool zh;

  factory IpInsightStrings.of(BuildContext context) {
    final locale = Localizations.maybeLocaleOf(context);
    final isZh = locale?.languageCode.toLowerCase() == 'zh';
    return IpInsightStrings._(isZh);
  }

  String get cardTitle => zh ? 'IP 质量体检' : 'IP Quality Insight';
  String get cardDescription => zh
      ? '多源 IP 纯净度、防泄漏、链路质量、全节点优选与 AI 护航'
      : 'Multi-source IP purity, leak check, link health, node selector & AI guard';
  String get sheetTitle => zh ? 'IP 与链路体检中心' : 'IP & Network Insight';
  String get runCheckup => zh ? '一键全检' : 'Full Checkup';
  String get recheck => zh ? '重新测评' : 'Recheck';
  String get checking => zh ? '多源测评中...' : 'Evaluating...';
  String get waitingOutbound => zh ? '等待获取出口 IP' : 'Waiting for exit IP';
  String get cellularPaused => zh ? '蜂窝省流已暂停自动体检（点此手动测）' : 'Paused on cellular (tap to run)';
  String get scoreOutOf => '/ 100';
  String get scoreLabel => zh ? '综合评分' : 'Composite Score';
  String get cachedTag => zh ? '缓存' : 'Cached';
  String get liveTag => zh ? '实时' : 'Live';
  String get sourcesSummary => zh ? '测评源' : 'Sources';
  String get exportMarkdown => zh ? '复制脱敏报告' : 'Copy Masked Report';
  String get reportCopied => zh ? '已复制脱敏 Markdown 体检报告' : 'Sanitized Markdown report copied';

  // Sheet Tabs
  String get tabOverview => zh ? '总览' : 'Overview';
  String get tabLeakLink => zh ? '防泄漏/链路' : 'Leak & Link';
  String get tabBatch => zh ? '节点优选' : 'Batch Pick';
  String get tabGuardHistory => zh ? '护航/历史' : 'Guard & Log';
  String get tabSettings => zh ? '设置/自定义' : 'Settings';

  String get sectionOverview => zh ? 'IP 属性画像' : 'IP Profile';
  String get sectionScoreBreakdown => zh ? '评分拆解' : 'Score Breakdown';
  String get sectionToolAvailability => zh ? '工具与服务可用性' : 'Tool Availability';
  String get sectionCustomProbes => zh ? '自定义站点探测' : 'Custom Probes';
  String get sectionSources => zh ? '内置测评网站对比' : 'Evaluation Sources';

  String get fieldIpAddress => zh ? '出口 IP' : 'Exit IP';
  String get fieldIpVersion => zh ? '协议栈' : 'IP Stack';
  String get fieldNetworkType => zh ? 'IP 所属类型' : 'IP Type';
  String get fieldBroadcastType => zh ? '原生 / 广播' : 'Origin Type';
  String get fieldLocation => zh ? '地理位置' : 'Location';
  String get fieldAsn => zh ? 'ASN / 运营商' : 'ASN / ISP';
  String get fieldRiskFlags => zh ? '风险污染标记' : 'Risk Signals';
  String get noRiskFlags => zh ? '无明显风险标记' : 'No risk flags';

  String get breakdownBase => zh ? '基准分' : 'Base Score';
  String get breakdownNetwork => zh ? 'IP 属性修正' : 'IP Type Factor';
  String get breakdownRisk => zh ? '多源欺诈风险扣分' : 'Weighted Risk Penalty';
  String get breakdownAnonymity => zh ? '代理 / 滥用污染扣分' : 'Anonymity & Abuse';
  String get breakdownBroadcast => zh ? '广播 IP 修正' : 'Broadcast Factor';
  String get breakdownConsensus => zh ? '多源纯净一致加分' : 'Clean Consensus Bonus';

  String get aiReadiness => zh ? 'AI 可用' : 'AI';
  String get streamingReadiness => zh ? '流媒体' : 'Media';
  String get generalReadiness => zh ? '常用' : 'Tools';

  // Leak & Link
  String get sectionLeak => zh ? '隐私与防泄漏体检' : 'Leak Protection Check';
  String get sectionLink => zh ? '真实链路健康度 (RTT / 抖动 / NAT)' : 'Link Health & NAT';
  String get runLeakBtn => zh ? '运行防泄漏检测' : 'Run Leak Check';
  String get runLinkBtn => zh ? '运行链路与 NAT 检测' : 'Run Link & NAT Probe';
  String get dnsLeakLabel => zh ? 'DNS 解析出口' : 'DNS Resolver';
  String get ipv4ExitLabel => zh ? 'IPv4 出口' : 'IPv4 Exit';
  String get ipv6ExitLabel => zh ? 'IPv6 出口' : 'IPv6 Exit';
  String get cfEdgeLabel => zh ? 'Cloudflare 落地机房' : 'Cloudflare Edge';
  String get leakSafe => zh ? '无泄漏' : 'Clean';
  String get leakWarn => zh ? '存在漂移' : 'Drift';
  String get leakDanger => zh ? '发现泄漏' : 'Leaking';
  String get rttAvgLabel => zh ? '平均延迟 / 极值' : 'Avg / Min-Max RTT';
  String get jitterLossLabel => zh ? '抖动 / 丢包率' : 'Jitter / Packet Loss';
  String get throughputLabel => zh ? '下载吞吐 / 首字节' : 'Throughput / TTFB';
  String get natTypeLabel => zh ? 'UDP / NAT 类型' : 'UDP / NAT Type';

  // Batch Scanner
  String get batchTitle => zh ? '全组节点批量体检与智能优选' : 'Batch Node Scanner';
  String get batchStart => zh ? '开始扫描当前分组' : 'Scan Selected Group';
  String get batchStop => zh ? '停止扫描' : 'Stop Scan';
  String get batchSwitchBest => zh ? '一键切换最纯净 AI 节点' : 'Switch to Best AI Node';
  String get batchSwitched => zh ? '已切换至最优节点：' : 'Switched to best node: ';
  String get batchNoGroups => zh ? '未检测到可选代理策略组，请先加载配置并启动内核。' : 'No selectable proxy groups found.';
  String get batchHideBad => zh ? '隐藏低分/失败节点 (<50分)' : 'Hide low-score/failed nodes';

  // AI Guard & History
  String get guardSection => zh ? 'AI 防风控护航 (Sticky IP Guard)' : 'AI Sticky IP Guard';
  String get guardToggle => zh ? '开启出口漂移与污染预警' : 'Alert on IP drift & pollution';
  String get guardThreshold => zh ? '纯净度预警下限' : 'Minimum Purity Threshold';
  String get guardCopyYaml => zh ? '复制 AI 静态防封分流覆写 YAML' : 'Copy AI Static Override YAML';
  String get guardYamlCopied => zh ? '已复制 AI 静态分流 YAML 覆写配置' : 'AI static override YAML copied';
  String get guardAlertsTitle => zh ? '近期守护告警记录' : 'Recent Guard Alerts';
  String get guardNoAlerts => zh ? '暂无风险告警，当前会话环境稳定' : 'No guard alerts recorded yet';
  String get historyRankingTitle => zh ? '节点质量排行榜 (含晚高峰统计)' : 'Node Stability Ranking';
  String get historyRecentTitle => zh ? '历史体检记录' : 'Recent Checkup History';
  String get historyClear => zh ? '清空历史' : 'Clear History';
  String get historyEmpty => zh ? '暂无历史体检记录，完成一次检测后自动归档' : 'No history yet.';

  // Settings & Custom Probes
  String get byokSection => zh ? '自带 API Key 增强 (可选 BYOK)' : 'Optional BYOK API Keys';
  String get cellularSection => zh ? 'Android 移动端省流量' : 'Mobile Data Saver';
  String get cellularToggle => zh ? '蜂窝网络下暂停自动体检' : 'Pause auto-check on cellular';
  String get customAddTitle => zh ? '添加自定义探测站点' : 'Add Custom Probe';
  String get customPresetsTitle => zh ? '热门快捷模板（一键添加）' : 'Quick Add Templates';

  String leakLevelLabel(LeakRiskLevel level) {
    return switch (level) {
      LeakRiskLevel.safe => leakSafe,
      LeakRiskLevel.warning => leakWarn,
      LeakRiskLevel.leak => leakDanger,
    };
  }

  String linkGradeLabel(LinkQualityGrade grade) {
    return switch (grade) {
      LinkQualityGrade.excellent => zh ? '极稳低抖' : 'Excellent',
      LinkQualityGrade.good => zh ? '良好流畅' : 'Good',
      LinkQualityGrade.unstable => zh ? '存在波动' : 'Unstable',
      LinkQualityGrade.poor => zh ? '丢包严重' : 'Poor',
    };
  }

  String natTypeLabelOf(NatType nat) {
    return switch (nat) {
      NatType.fullOrCone => zh ? 'Full / Cone NAT (游戏友好)' : 'Cone NAT (UDP OK)',
      NatType.symmetric => zh ? 'Symmetric NAT (对称受限)' : 'Symmetric NAT',
      NatType.udpBlocked => zh ? 'UDP 受限 / 不可用' : 'UDP Blocked',
      NatType.unknown => zh ? '未知' : 'Unknown',
    };
  }

  String categoryLabel(ToolCategory category) {
    return switch (category) {
      ToolCategory.ai => zh ? 'AI 工具可用性' : 'AI Tools',
      ToolCategory.streaming => zh ? '流媒体解锁' : 'Streaming Media',
      ToolCategory.general => zh ? '开发与常用工具' : 'Developer & General',
    };
  }

  String networkKindLabel(IpNetworkKind kind) {
    return switch (kind) {
      IpNetworkKind.residential => zh ? '家庭住宅 IP' : 'Residential',
      IpNetworkKind.mobile => zh ? '移动蜂窝 IP' : 'Mobile',
      IpNetworkKind.business => zh ? '商业宽带 IP' : 'Business',
      IpNetworkKind.education => zh ? '教育机构 IP' : 'Education',
      IpNetworkKind.hosting => zh ? '机房 / IDC' : 'Datacenter',
      IpNetworkKind.unknown => zh ? '未知类型' : 'Unknown',
    };
  }

  String networkKindShort(IpNetworkKind kind) {
    return switch (kind) {
      IpNetworkKind.residential => zh ? '住宅 IP' : 'Residential',
      IpNetworkKind.mobile => zh ? '移动 IP' : 'Mobile',
      IpNetworkKind.business => zh ? '商宽 IP' : 'Business',
      IpNetworkKind.education => zh ? '教育 IP' : 'Edu',
      IpNetworkKind.hosting => zh ? '机房 IP' : 'IDC',
      IpNetworkKind.unknown => zh ? '待判定' : 'Unknown',
    };
  }

  String broadcastLabel(IpBroadcastKind kind) {
    return switch (kind) {
      IpBroadcastKind.nativeIp => zh ? '原生 IP' : 'Native IP',
      IpBroadcastKind.broadcast => zh ? '广播 IP' : 'Broadcast',
      IpBroadcastKind.unknown => zh ? '路由未知' : 'Unknown',
    };
  }

  String gradeLabel(IpPurityGrade grade) {
    return switch (grade) {
      IpPurityGrade.pristine => zh ? '极佳纯净' : 'Pristine',
      IpPurityGrade.clean => zh ? '优质低险' : 'Clean',
      IpPurityGrade.moderate => zh ? '常规可用' : 'Moderate',
      IpPurityGrade.polluted => zh ? '存在污染' : 'Polluted',
      IpPurityGrade.severe => zh ? '高危污染' : 'Severe',
    };
  }

  String gradeHint(IpPurityGrade grade) {
    return switch (grade) {
      IpPurityGrade.pristine =>
        zh
            ? '多源交叉验证极为纯净，适合高敏感 AI 与流媒体环境'
            : 'Verified clean across multiple sources; ideal for AI & streaming',
      IpPurityGrade.clean =>
        zh
            ? '风险极低，AI 工具与主流流媒体访问稳定'
            : 'Low risk; reliable for AI tools and media platforms',
      IpPurityGrade.moderate =>
        zh
            ? '多为标准机房或广播段，部分风控站点可能触发人机验证'
            : 'Typical datacenter/broadcast range; strict sites may challenge',
      IpPurityGrade.polluted =>
        zh
            ? '检测到代理/欺诈风险特征，易遇验证码、限流或 AI 拦截'
            : 'Elevated fraud/proxy flags; CAPTCHAs or AI blocks likely',
      IpPurityGrade.severe =>
        zh
            ? '存在严重滥用或高危污染标记，强烈建议切换其他出口节点'
            : 'Severe abuse or blocklist signals; switch exit node',
    };
  }

  String sourceStatusLabel(IpSourceProbeStatus status) {
    return switch (status) {
      IpSourceProbeStatus.ok => zh ? '正常' : 'OK',
      IpSourceProbeStatus.rateLimited => zh ? '限流' : 'Limited',
      IpSourceProbeStatus.timeout => zh ? '超时' : 'Timeout',
      IpSourceProbeStatus.failed => zh ? '失败' : 'Failed',
    };
  }

  List<String> flagLabels(IpRiskFlags flags) {
    return [
      if (flags.isTor) 'Tor',
      if (flags.isAbuser) zh ? '历史滥用' : 'Abuser',
      if (flags.isCompromised) zh ? '曾被入侵' : 'Compromised',
      if (flags.isScraper) zh ? '爬虫标记' : 'Scraper',
      if (flags.isVpn) 'VPN',
      if (flags.isProxy) zh ? '公开代理' : 'Proxy',
    ];
  }
}
