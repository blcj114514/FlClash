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
      ? '多源 IP 纯净度、AI 降智/送中、双通道防泄漏、真实代理 NAT 与全节点优选'
      : 'Multi-source purity, AI PoW risk, dual-channel leak check, proxy NAT & batch pick';
  String get sheetTitle => zh ? 'IP 与链路体检中心' : 'IP & Network Insight';
  String get runCheckup => zh ? '一键全检' : 'Full Checkup';
  String get recheck => zh ? '重新测评' : 'Recheck';
  String get recheckCategory => zh ? '重测本组' : 'Test Group';
  String get openBatchQuick => zh ? '节点优选' : 'Pick Node';
  String get tapForDetails => zh ? '查看深度报告' : 'Open full report';
  String get checking => zh ? '多源测评中...' : 'Evaluating...';
  String get waitingOutbound => zh ? '等待获取出口 IP' : 'Waiting for exit IP';
  String get cellularPaused =>
      zh ? '蜂窝省流已暂停自动体检（点此手动测）' : 'Paused on cellular (tap to run)';
  String get scoreOutOf => '/ 100';
  String get scoreLabel => zh ? '综合评分' : 'Composite Score';
  String get cachedTag => zh ? '72h缓存' : '72h Cache';
  String get liveTag => zh ? '实时联测' : 'Live';
  String get sourcesSummary => zh ? '测评源' : 'Sources';
  String get exportMarkdown => zh ? '复制脱敏报告' : 'Copy Masked Report';
  String get reportCopied =>
      zh ? '已复制脱敏 Markdown 体检报告（含多库矩阵）' : 'Sanitized Markdown report copied';
  String get ipCopied => zh ? '已复制出口 IP' : 'Exit IP copied';
  String get geekViewLabel => zh ? '极客矩阵' : 'Geek Matrix';
  String get compactViewLabel => zh ? '精简视图' : 'Compact';

  // Sheet Tabs
  String get tabOverview => zh ? '总览' : 'Overview';
  String get tabLeakLink => zh ? '防泄漏/链路' : 'Leak & Link';
  String get tabBatch => zh ? '节点优选' : 'Batch Pick';
  String get tabGuardHistory => zh ? '护航/历史' : 'Guard & Log';
  String get tabSettings => zh ? '设置/自定义' : 'Settings';

  String get sectionOverview => zh ? 'IP 属性画像' : 'IP Profile';
  String get sectionScoreBreakdown => zh ? '评分拆解' : 'Score Breakdown';
  String get sectionAiDeepRisk =>
      zh ? 'AI 深度防风控与「送中」监测' : 'AI Anti-Risk & Google Region';
  String get sectionDnsbl =>
      zh ? 'DoH DNSBL 黑名单反查 & /24 邻段' : 'DoH DNSBL & /24 Subnet Risk';
  String get sectionSourceMatrix =>
      zh ? '多库风险因子横向对比矩阵' : 'Multi-Source Risk Matrix';
  String get sectionToolAvailability => zh ? '工具与服务可用性' : 'Tool Availability';
  String get sectionCustomProbes => zh ? '自定义站点探测' : 'Custom Probes';
  String get sectionSources => zh ? '内置测评网站对比' : 'Evaluation Sources';

  String get fieldIpAddress => zh ? '出口 IP' : 'Exit IP';
  String get fieldSubnet24 => zh ? '/24 同段邻域' : '/24 Subnet Range';
  String get fieldIpVersion => zh ? '协议栈' : 'IP Stack';
  String get fieldNetworkType => zh ? 'IP 所属类型' : 'IP Type';
  String get fieldBroadcastType => zh ? '原生 / 广播' : 'Origin Type';
  String get fieldLocation => zh ? '地理位置' : 'Location';
  String get fieldAsn => zh ? 'ASN / 运营商' : 'ASN / ISP';
  String get fieldRiskFlags => zh ? '共识风险标记' : 'Consensus Risk Flags';
  String get noRiskFlags => zh ? '无明显风险标记' : 'No risk flags';

  String get breakdownBase => zh ? '基准分' : 'Base Score';
  String get breakdownNetwork => zh ? 'IP 属性修正' : 'IP Type Factor';
  String get breakdownRisk => zh ? '多源欺诈风险扣分' : 'Weighted Risk Penalty';
  String get breakdownAnonymity => zh ? '代理 / 滥用污染扣分' : 'Anonymity & Abuse';
  String get breakdownBroadcast => zh ? '广播 IP 修正' : 'Broadcast Factor';
  String get breakdownDnsbl => zh ? 'DNSBL 黑名单命中' : 'DNSBL Listing Penalty';
  String get breakdownGoogleCn => zh ? 'Google 送中扣分' : 'Google CN Redirect';
  String get breakdownConsensus => zh ? '多源纯净一致加分' : 'Clean Consensus Bonus';

  String get aiReadiness => zh ? 'AI 可用' : 'AI';
  String get streamingReadiness => zh ? '流媒体' : 'Media';
  String get generalReadiness => zh ? '常用' : 'Tools';

  // AI Deep Risk & Google 送中
  String get chatGptPowTitle => zh ? 'ChatGPT 隐性降智 (PoW)' : 'ChatGPT PoW Risk';
  String get claudeApiTitle => zh ? 'Claude API 真实门禁' : 'Claude API Gate';
  String get googleCnTitle =>
      zh ? 'Google / YouTube 送中' : 'Google Region Check';
  String get googleCnBadge => zh ? 'Google 送中' : 'Google→CN';
  String get googleCleanBadge => zh ? '归属正常' : 'Clean';
  String get aiDevSuiteTitle => zh ? 'AI 开发者套件门禁' : 'AI Developer APIs';
  String get runAiDeepBtn => zh ? 'AI 深度风控重测' : 'Run AI Risk Probe';
  String get dnsblCleanText =>
      zh ? '5 大零误报 DoH 黑名单全部干净' : 'Clean across all 5 verified DoH DNSBLs';
  String get subnetNeighborHint => zh
      ? 'Anthropic / OpenAI 存在同 /24 段连坐风控，机房共享段建议配合静态锁流'
      : 'Shared datacenter /24 ranges may trigger neighbor-IP blocks on Claude/OpenAI';

  String chatGptStatusLabel(ChatGptRiskStatus status) {
    return switch (status) {
      ChatGptRiskStatus.full => zh ? '满血低阻' : 'Full Trust',
      ChatGptRiskStatus.elevated => zh ? '轻度挑战' : 'Elevated',
      ChatGptRiskStatus.degraded => zh ? '疑似降智' : 'Likely Degraded',
      ChatGptRiskStatus.blocked => zh ? '风控拦截' : 'Blocked',
      ChatGptRiskStatus.unsupportedRegion => zh ? '地区不支持' : 'Unsupported',
      ChatGptRiskStatus.authRequired => zh ? '需登录校验' : 'Login Req',
      ChatGptRiskStatus.failed => zh ? '检测失败' : 'Failed',
    };
  }

  // Leak & Link
  String get sectionLeak =>
      zh ? '双通道防泄漏体检 (DIRECT vs PROXY)' : 'Dual-Channel Leak Audit';
  String get sectionLink =>
      zh ? '真实代理链路健康度 (RTT / 抖动 / 代理 NAT)' : 'Proxy Link Health & NAT';
  String get sectionRttChart => zh ? '8 样本延迟与抖动分布' : '8-Sample RTT & Jitter';
  String get runLeakBtn => zh ? '双通道防泄漏' : 'Leak Check';
  String get runLinkBtn => zh ? '代理链路/NAT' : 'Link & NAT';
  String get runBothDiagBtn => zh ? '一键双检' : 'Run Both';
  String get dnsLeakLabel => zh ? 'DNS 解析出口' : 'DNS Resolver';
  String get ipv4ExitLabel => zh ? '代理 IPv4 出口' : 'Proxy IPv4';
  String get ipv6ExitLabel => zh ? '代理 IPv6 出口' : 'Proxy IPv6';
  String get directBaselineLabel =>
      zh ? '本机直连对照组 (DIRECT)' : 'Direct Baseline (IPv4/v6)';
  String get timezoneLabel => zh ? '系统时区一致性' : 'Timezone Consistency';
  String get configAuditLabel => zh ? '本地 TUN / DNS 配置' : 'TUN / DNS Config';
  String get cfEdgeLabel => zh ? 'Cloudflare 落地机房' : 'Cloudflare Edge';
  String get leakSafe => zh ? '无泄漏' : 'Clean';
  String get leakWarn => zh ? '存在风险' : 'Warning';
  String get leakDanger => zh ? '发现泄漏' : 'Leaking';
  String get rttAvgLabel => zh ? '平均延迟 / 极值' : 'Avg / Min-Max RTT';
  String get jitterLossLabel => zh ? '抖动 / 丢包率' : 'Jitter / Packet Loss';
  String get throughputLabel => zh ? '下载吞吐 / 首字节' : 'Throughput / TTFB';
  String get natTypeLabel => zh ? '真实代理 UDP / NAT' : 'Proxy UDP / NAT';
  String get kpiPrivacy => zh ? '隐私防泄漏' : 'Privacy';
  String get kpiLatency => zh ? '延迟 / 抖动' : 'RTT / Jitter';
  String get kpiSpeed => zh ? '下载吞吐' : 'Throughput';
  String get kpiNat => zh ? '代理 UDP / NAT' : 'Proxy UDP/NAT';

  // Batch Scanner
  String get batchTitle => zh ? '全组节点批量体检与智能优选' : 'Batch Node Scanner';
  String get batchStart => zh ? '扫描当前分组' : 'Scan Group';
  String get batchStop => zh ? '停止扫描' : 'Stop Scan';
  String get batchSwitchBest => zh ? '切换最佳节点' : 'Use Best Node';
  String get batchTopPickLabel =>
      zh ? '本组推荐最优 AI 节点' : 'Top Recommended AI Node';
  String get batchActiveTag => zh ? '当前使用' : 'Active';
  String get batchSwitched => zh ? '已切换至最优节点：' : 'Switched to best node: ';
  String get batchNoGroups =>
      zh ? '未检测到可选代理策略组，请先加载配置并启动内核。' : 'No selectable proxy groups found.';
  String get batchHideBad => zh ? '仅看可用节点 (≥50分)' : 'Hide low-score (<50)';
  String get batchFilterFullAi => zh ? '仅满血 AI' : 'Full AI';
  String get batchFilterNoCn => zh ? '剔除送中' : 'No CN-Redir';
  String get batchFilterNoIdc => zh ? '剔除机房' : 'Non-IDC';
  String get batchExportCleanYaml =>
      zh ? '导出精选分组 YAML' : 'Copy Clean Group YAML';
  String get batchApplyCleanGuard =>
      zh ? '将精选节点写入 AI 锁流' : 'Apply Clean Nodes to AI Guard';
  String get batchExportCopied =>
      zh ? '已复制精选纯净节点分组 YAML' : 'Clean node group YAML copied';
  String get batchSearchHint =>
      zh ? '筛选节点名 / 地区 / IP...' : 'Filter node, country, IP...';
  String get batchSortComposite => zh ? '综合优选' : 'Smart';
  String get batchSortPurity => zh ? '纯净优先' : 'Purity';
  String get batchSortLatency => zh ? '延迟优先' : 'Latency';
  String get batchEmptyHint => zh
      ? '选择上方策略组并点击「扫描当前分组」，通过 Go 内核经各节点实测 IPPure 纯净度、ChatGPT 降智与 Google 送中，不中断当前连接。'
      : 'Select a proxy group and tap Scan Group to evaluate IPPure purity, ChatGPT PoW, and Google region per node concurrently.';

  // AI Guard & History
  String get guardSection =>
      zh ? 'AI 防风控护航与原生 JS 一键治理' : 'AI Guard & Native Override';
  String get guardToggle =>
      zh ? '开启出口漂移 / 降智 / 送中预警' : 'Alert on drift, PoW & CN-redir';
  String get guardLeakHardeningToggle => zh
      ? '附带防泄漏加固（阻断 UDP 443 QUIC + Fake-IP Filter）'
      : 'Include QUIC UDP 443 block + Fake-IP filter';
  String get guardActiveChip => zh ? '护航开启' : 'Active';
  String get guardPausedChip => zh ? '未开启' : 'Paused';
  String get guardThreshold => zh ? '纯净度预警下限' : 'Min Purity Threshold';
  String get guardDeployScript =>
      zh ? '一键写入 FlClash 原生覆写生效' : 'Apply Native FlClash Script';
  String get guardRevertScript => zh ? '一键撤销覆写' : 'Revert Script';
  String get guardCopyYaml => zh ? '复制 YAML 覆写' : 'Copy YAML';
  String get guardPreviewYaml => zh ? '展开预览' : 'Preview';
  String get guardHideYaml => zh ? '收起预览' : 'Hide';
  String get guardYamlCopied =>
      zh ? '已复制 AI 静态分流 YAML 覆写配置' : 'AI static override YAML copied';
  String get guardJsCopied =>
      zh ? '已复制 AI 静态锁流 JS 覆写脚本' : 'AI static override JS copied';
  String get guardScriptDeployed =>
      zh ? '已写入并立即生效 FlClash AI 静态锁流覆写' : 'AI Guard script deployed & applied';
  String get guardScriptAppended => zh
      ? '已非破坏式安全追加到你当前的自定义脚本并生效（可随时一键还原）'
      : 'Safely appended to your script & applied (one-click reversible)';
  String get guardScriptReverted =>
      zh ? '已撤销 AI 静态锁流覆写并恢复原有配置' : 'AI Guard script reverted';
  String get guardConflictTitle =>
      zh ? '检测到当前订阅已绑定自定义脚本' : 'Existing Custom Script Detected';
  String get guardConflictAppend =>
      zh ? '非破坏式安全追加（可一键还原）' : 'Safe Non-Destructive Append';
  String get guardConflictCopyOnly => zh ? '仅复制 JS 脚本' : 'Copy JS Only';
  String get guardConflictCancel => zh ? '取消' : 'Cancel';
  String get guardAlertsTitle => zh ? '近期守护告警记录' : 'Recent Guard Alerts';
  String get guardNoAlerts =>
      zh ? '暂无风险告警，当前会话环境稳定' : 'No guard alerts recorded yet';
  String get historyTrendTitle =>
      zh ? '近期纯净度趋势（橙点为晚高峰 20–24点）' : 'Purity Trend (Amber = Peak 20–24h)';
  String get historyRankingTitle =>
      zh ? '节点质量排行榜 (含晚高峰统计)' : 'Node Stability Ranking';
  String get historyRecentTitle => zh ? '历史体检记录' : 'Recent Checkup History';
  String get historyClear => zh ? '清空历史记录' : 'Clear History';
  String get historyEmpty => zh ? '暂无历史体检记录，完成一次检测后自动归档' : 'No history yet.';

  // Settings & Custom Probes
  String get byokSection =>
      zh ? '自带 API Key 增强 (可选 BYOK)' : 'Optional BYOK API Keys';
  String get byokConfigured => zh ? '已启用' : 'Enabled';
  String get byokNotSet => zh ? '未配置' : 'Off';
  String get cellularSection => zh ? 'Android 移动端省流量' : 'Mobile Data Saver';
  String get cellularToggle =>
      zh ? '蜂窝网络下跳过下载测速' : 'Skip download speed test on cellular';
  String get desktopSection =>
      zh ? 'Windows 桌面端系统联动' : 'Windows Desktop Integration';
  String get desktopTrayHint => zh
      ? '系统托盘已实时联动当前出口评分与地区，宽窗口下自动启用双栏极客体检工作台。'
      : 'System tray stays synced with score & region; wide windows open the dual-pane workbench.';
  String get customAddTitle => zh ? '添加自定义探测站点' : 'Add Custom Probe';
  String get customPresetsTitle =>
      zh ? '热门快捷模板（点击一键添加）' : 'Quick Add Templates';
  String get customRunAll => zh ? '立即测试自定义站点' : 'Run Custom Probes';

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
      NatType.fullOrCone => zh ? '两目标映射相同' : 'Same mapping across targets',
      NatType.symmetric => zh ? '两目标映射不同' : 'Different mappings across targets',
      NatType.singleServer => zh ? 'UDP 连通 (单服响应)' : 'UDP OK (Single STUN)',
      NatType.udpBlocked => zh ? '未取得 UDP 响应' : 'No UDP response',
      NatType.udpUnsupported => zh ? '节点未开启 UDP' : 'UDP Unsupported',
      NatType.unknown => zh ? '待检测' : 'Unknown',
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
      IpPurityGrade.pristine => zh ? '观测风险很低' : 'Very low observed risk',
      IpPurityGrade.clean => zh ? '观测风险较低' : 'Low observed risk',
      IpPurityGrade.moderate => zh ? '常规可用' : 'Moderate',
      IpPurityGrade.polluted => zh ? '存在污染' : 'Polluted',
      IpPurityGrade.severe => zh ? '高危污染' : 'Severe',
    };
  }

  String gradeHint(IpPurityGrade grade) {
    return switch (grade) {
      IpPurityGrade.pristine =>
        zh
            ? '本次有效数据源观测风险很低，不代表账号资格或服务可用性'
            : 'Very low risk among responding sources; not proof of account or service access',
      IpPurityGrade.clean =>
        zh
            ? '本次有效数据源观测风险较低，不保证服务可用'
            : 'Low risk among responding sources; service access is not guaranteed',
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
