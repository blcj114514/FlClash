import 'package:fl_clash/common/service_probe.dart';
import 'package:flutter/foundation.dart';

/// Built-in zero-key IP intelligence sources + optional BYOK premium sources.
enum IpInsightSource {
  ipPure('IPPure', 'ippure.com', 1.3),
  proxyCheck('ProxyCheck', 'proxycheck.io', 1.2),
  ipLocate('IPLocate', 'iplocate.io', 1.1),
  ipQuery('IPQuery', 'ipquery.io', 0.9),
  scamalytics('Scamalytics', 'scamalytics.com', 1.3),
  ipApiCom('IP-API', 'ip-api.com', 0.8),
  ipApiIs('ipapi.is', 'ipapi.is', 1.0),
  abuseIpDb('AbuseIPDB', 'abuseipdb.com', 1.4, requiresKey: true),
  ipqs('IPQualityScore', 'ipqualityscore.com', 1.4, requiresKey: true);

  const IpInsightSource(
    this.label,
    this.domain,
    this.weight, {
    this.requiresKey = false,
  });

  final String label;
  final String domain;
  final double weight;
  final bool requiresKey;
}

/// Network / ASN classification of an IP address.
enum IpNetworkKind {
  residential,
  mobile,
  business,
  education,
  hosting,
  unknown,
}

/// Whether the IP is natively registered to its physical country or announced
/// (broadcast) from another registration country.
enum IpBroadcastKind { nativeIp, broadcast, unknown }

/// Five-tier purity classification derived from the 0–100 composite score.
enum IpPurityGrade {
  /// 85–100: Minimal risk, ideal for strict AI / streaming / account workflows.
  pristine,

  /// 70–84: Low risk, stable for everyday AI and media usage.
  clean,

  /// 50–69: Typical datacenter or broadcast range; some strict sites may challenge.
  moderate,

  /// 30–49: Elevated risk / abuse / proxy signals; frequent CAPTCHAs or limits.
  polluted,

  /// 0–29: Severe risk / blocklist / Tor / abuser; switching node is recommended.
  severe,
}

enum IpSourceProbeStatus { ok, rateLimited, timeout, failed }

/// Grouping for tool & service unlock checks.
enum ToolCategory {
  ai([
    ServiceTarget.chatgpt,
    ServiceTarget.claude,
    ServiceTarget.gemini,
    ServiceTarget.perplexity,
    ServiceTarget.copilot,
    ServiceTarget.grok,
  ]),
  streaming([
    ServiceTarget.netflix,
    ServiceTarget.disneyPlus,
    ServiceTarget.youtube,
    ServiceTarget.tiktok,
    ServiceTarget.primeVideo,
    ServiceTarget.spotify,
  ]),
  general([
    ServiceTarget.google,
    ServiceTarget.github,
    ServiceTarget.discord,
    ServiceTarget.bilibili,
  ]);

  const ToolCategory(this.targets);

  final List<ServiceTarget> targets;

  static List<ServiceTarget> get allTargets => [
    for (final category in values) ...category.targets,
  ];
}

/// Live-verified zero-false-positive DoH DNSBL hit record.
@immutable
class DnsblZoneResult {
  const DnsblZoneResult({
    required this.zone,
    required this.label,
    required this.listed,
    this.returnCode,
    this.error = false,
  });

  final String zone;
  final String label;
  final bool listed;
  final String? returnCode;
  final bool error;

  Map<String, dynamic> toJson() => {
    'zone': zone,
    'label': label,
    'listed': listed,
    if (returnCode != null) 'returnCode': returnCode,
    'error': error,
  };

  factory DnsblZoneResult.fromJson(Map<String, dynamic> json) {
    return DnsblZoneResult(
      zone: (json['zone'] as String?) ?? '',
      label: (json['label'] as String?) ?? '',
      listed: json['listed'] == true,
      returnCode: json['returnCode'] as String?,
      error: json['error'] == true,
    );
  }
}

@immutable
class DnsblReport {
  const DnsblReport({
    required this.checkedAt,
    required this.ip,
    required this.zones,
    this.subnet24,
  });

  final DateTime checkedAt;
  final String ip;
  final List<DnsblZoneResult> zones;
  final String? subnet24;

  List<DnsblZoneResult> get hits => zones.where((z) => z.listed).toList();
  int get hitCount => zones.where((z) => z.listed).length;
  int get queriedCount => zones.where((z) => !z.error).length;
  int get failedCount => zones.length - queriedCount;
  bool get isClean => hitCount == 0 && queriedCount > 0 && failedCount == 0;

  Map<String, dynamic> toJson() => {
    'checkedAt': checkedAt.toIso8601String(),
    'ip': ip,
    'subnet24': subnet24,
    'zones': [for (final z in zones) z.toJson()],
  };

  factory DnsblReport.fromJson(Map<String, dynamic> json) {
    final rawZones = json['zones'];
    return DnsblReport(
      checkedAt:
          DateTime.tryParse((json['checkedAt'] as String?) ?? '') ??
          DateTime.now(),
      ip: (json['ip'] as String?) ?? '',
      subnet24: json['subnet24'] as String?,
      zones: rawZones is List
          ? [
              for (final item in rawZones.whereType<Map>())
                DnsblZoneResult.fromJson(Map<String, dynamic>.from(item)),
            ]
          : const [],
    );
  }
}

/// Deep AI anti-risk telemetry returned by Go Core `probe.aiRisk`.
enum ChatGptRiskStatus {
  full,
  elevated,
  degraded,
  blocked,
  unsupportedRegion,
  authRequired,
  failed,
}

@immutable
class ChatGptRisk {
  const ChatGptRisk({
    required this.status,
    this.persona,
    this.powRequired = false,
    this.powDifficulty,
    this.powDifficultyRank = 0,
    this.turnstileRequired = false,
    this.forceLogin = false,
    this.region,
    this.delayMs,
  });

  final ChatGptRiskStatus status;
  final String? persona;
  final bool powRequired;
  final String? powDifficulty;
  final int powDifficultyRank;
  final bool turnstileRequired;
  final bool forceLogin;
  final String? region;
  final int? delayMs;

  bool get isDegraded => status == ChatGptRiskStatus.degraded;

  factory ChatGptRisk.fromCoreJson(Map<String, dynamic> json) {
    final rawStatus = (json['status'] as String?) ?? 'failed';
    final status = switch (rawStatus) {
      'full' => ChatGptRiskStatus.full,
      'elevated' => ChatGptRiskStatus.elevated,
      'degraded' => ChatGptRiskStatus.degraded,
      'blocked' => ChatGptRiskStatus.blocked,
      'unsupported-region' => ChatGptRiskStatus.unsupportedRegion,
      'auth-required' => ChatGptRiskStatus.authRequired,
      _ => ChatGptRiskStatus.failed,
    };
    return ChatGptRisk(
      status: status,
      persona: _nonEmpty(json['persona']),
      powRequired: json['pow-required'] == true,
      powDifficulty: _nonEmpty(json['pow-difficulty']),
      powDifficultyRank: (json['pow-difficulty-rank'] as num?)?.toInt() ?? 0,
      turnstileRequired: json['turnstile-required'] == true,
      forceLogin: json['force-login'] == true,
      region: _nonEmpty(json['region']),
      delayMs: (json['delay'] as num?)?.toInt(),
    );
  }
}

@immutable
class ClaudeRisk {
  const ClaudeRisk({
    required this.status,
    this.region,
    this.httpStatus,
    this.detail,
    this.delayMs,
  });

  final String status;
  final String? region;
  final int? httpStatus;
  final String? detail;
  final int? delayMs;

  bool get isAvailable => status == 'available';

  factory ClaudeRisk.fromCoreJson(Map<String, dynamic> json) {
    return ClaudeRisk(
      status: (json['status'] as String?) ?? 'failed',
      region: _nonEmpty(json['region']),
      httpStatus: (json['http-status'] as num?)?.toInt(),
      detail: _nonEmpty(json['detail']),
      delayMs: (json['delay'] as num?)?.toInt(),
    );
  }
}

@immutable
class GoogleRedirectRisk {
  const GoogleRedirectRisk({
    this.redirectedToCn = false,
    this.exitCountry,
    this.youtubeRegion,
    this.geminiRegion,
    this.googleDomain,
    this.detail,
  });

  final bool redirectedToCn;
  final String? exitCountry;
  final String? youtubeRegion;
  final String? geminiRegion;
  final String? googleDomain;
  final String? detail;

  factory GoogleRedirectRisk.fromCoreJson(Map<String, dynamic> json) {
    return GoogleRedirectRisk(
      redirectedToCn: json['redirected-to-cn'] == true,
      exitCountry: _nonEmpty(json['exit-country']),
      youtubeRegion: _nonEmpty(json['youtube-region']),
      geminiRegion: _nonEmpty(json['gemini-region']),
      googleDomain: _nonEmpty(json['google-domain']),
      detail: _nonEmpty(json['detail']),
    );
  }

  bool get hasEvidence => youtubeRegion != null || geminiRegion != null;
}

@immutable
class AiDevServiceRisk {
  const AiDevServiceRisk({
    required this.id,
    required this.status,
    this.httpStatus,
    this.delayMs,
    this.detail,
  });

  final String id;
  final String status;
  final int? httpStatus;
  final int? delayMs;
  final String? detail;

  bool get isAvailable => status == 'available';

  String get displayName => switch (id) {
    'openai-api' => 'OpenAI API',
    'anthropic-api' => 'Anthropic API',
    'cursor' => 'Cursor API',
    _ => id,
  };

  factory AiDevServiceRisk.fromCoreJson(Map<String, dynamic> json) {
    return AiDevServiceRisk(
      id: (json['id'] as String?) ?? '',
      status: (json['status'] as String?) ?? 'failed',
      httpStatus: (json['http-status'] as num?)?.toInt(),
      delayMs: (json['delay'] as num?)?.toInt(),
      detail: _nonEmpty(json['detail']),
    );
  }
}

@immutable
class AiRiskReport {
  const AiRiskReport({
    required this.chatGpt,
    required this.claude,
    required this.google,
    required this.devServices,
    required this.checkedAt,
  });

  final ChatGptRisk chatGpt;
  final ClaudeRisk claude;
  final GoogleRedirectRisk google;
  final List<AiDevServiceRisk> devServices;
  final DateTime checkedAt;

  factory AiRiskReport.fromCoreJson(Map<String, dynamic> json) {
    final cg = json['chatgpt'] is Map
        ? Map<String, dynamic>.from(json['chatgpt'] as Map)
        : const <String, dynamic>{};
    final cl = json['claude'] is Map
        ? Map<String, dynamic>.from(json['claude'] as Map)
        : const <String, dynamic>{};
    final gg = json['google'] is Map
        ? Map<String, dynamic>.from(json['google'] as Map)
        : const <String, dynamic>{};
    final devs = json['dev-services'];
    final ts = (json['checked-at'] as num?)?.toInt();
    return AiRiskReport(
      chatGpt: ChatGptRisk.fromCoreJson(cg),
      claude: ClaudeRisk.fromCoreJson(cl),
      google: GoogleRedirectRisk.fromCoreJson(gg),
      devServices: devs is List
          ? [
              for (final item in devs.whereType<Map>())
                AiDevServiceRisk.fromCoreJson(Map<String, dynamic>.from(item)),
            ]
          : const [],
      checkedAt: ts != null && ts > 0
          ? DateTime.fromMillisecondsSinceEpoch(ts)
          : DateTime.now(),
    );
  }
}

@immutable
class IpSourceVerdict {
  const IpSourceVerdict({
    required this.source,
    required this.status,
    this.latencyMs,
    this.networkKind = IpNetworkKind.unknown,
    this.inferredType = false,
    this.isBroadcast,
    this.riskScore,
    this.countryCode,
    this.countryName,
    this.asnCountryCode,
    this.city,
    this.asn,
    this.organization,
    this.isProxy = false,
    this.isVpn = false,
    this.isTor = false,
    this.isAbuser = false,
    this.isCompromised = false,
    this.isScraper = false,
    this.isHosting = false,
    this.isMobile = false,
    this.note,
  });

  final IpInsightSource source;
  final IpSourceProbeStatus status;
  final int? latencyMs;
  final IpNetworkKind networkKind;
  final bool inferredType;
  final bool? isBroadcast;

  /// Normalized 0–100 risk / fraud score where 0 is cleanest and 100 is highest risk.
  final int? riskScore;
  final String? countryCode;
  final String? countryName;
  final String? asnCountryCode;
  final String? city;
  final int? asn;
  final String? organization;
  final bool isProxy;
  final bool isVpn;
  final bool isTor;
  final bool isAbuser;
  final bool isCompromised;
  final bool isScraper;
  final bool isHosting;
  final bool isMobile;
  final String? note;

  bool get succeeded => status == IpSourceProbeStatus.ok;

  Map<String, dynamic> toJson() => {
    'source': source.name,
    'status': status.name,
    if (latencyMs != null) 'latencyMs': latencyMs,
    'networkKind': networkKind.name,
    'inferredType': inferredType,
    if (isBroadcast != null) 'isBroadcast': isBroadcast,
    if (riskScore != null) 'riskScore': riskScore,
    if (countryCode != null) 'countryCode': countryCode,
    if (countryName != null) 'countryName': countryName,
    if (asnCountryCode != null) 'asnCountryCode': asnCountryCode,
    if (city != null) 'city': city,
    if (asn != null) 'asn': asn,
    if (organization != null) 'organization': organization,
    'isProxy': isProxy,
    'isVpn': isVpn,
    'isTor': isTor,
    'isAbuser': isAbuser,
    'isCompromised': isCompromised,
    'isScraper': isScraper,
    'isHosting': isHosting,
    'isMobile': isMobile,
    if (note != null) 'note': note,
  };

  factory IpSourceVerdict.fromJson(Map<String, dynamic> json) {
    return IpSourceVerdict(
      source: IpInsightSource.values.firstWhere(
        (e) => e.name == json['source'],
        orElse: () => IpInsightSource.ipPure,
      ),
      status: IpSourceProbeStatus.values.firstWhere(
        (e) => e.name == json['status'],
        orElse: () => IpSourceProbeStatus.failed,
      ),
      latencyMs: (json['latencyMs'] as num?)?.toInt(),
      networkKind: IpNetworkKind.values.firstWhere(
        (e) => e.name == json['networkKind'],
        orElse: () => IpNetworkKind.unknown,
      ),
      inferredType: json['inferredType'] == true,
      isBroadcast: json['isBroadcast'] is bool
          ? json['isBroadcast'] as bool
          : null,
      riskScore: (json['riskScore'] as num?)?.toInt(),
      countryCode: json['countryCode'] as String?,
      countryName: json['countryName'] as String?,
      asnCountryCode: json['asnCountryCode'] as String?,
      city: json['city'] as String?,
      asn: (json['asn'] as num?)?.toInt(),
      organization: json['organization'] as String?,
      isProxy: json['isProxy'] == true,
      isVpn: json['isVpn'] == true,
      isTor: json['isTor'] == true,
      isAbuser: json['isAbuser'] == true,
      isCompromised: json['isCompromised'] == true,
      isScraper: json['isScraper'] == true,
      isHosting: json['isHosting'] == true,
      isMobile: json['isMobile'] == true,
      note: json['note'] as String?,
    );
  }
}

@immutable
class IpScoreBreakdown {
  const IpScoreBreakdown({
    this.baseScore = 100,
    required this.networkAdjustment,
    required this.riskPenalty,
    required this.anonymityPenalty,
    required this.broadcastPenalty,
    this.dnsblPenalty = 0,
    this.googleCnPenalty = 0,
    required this.consensusBonus,
    required this.weightedRiskScore,
    required this.finalScore,
  });

  final int baseScore;
  final int networkAdjustment;
  final int riskPenalty;
  final int anonymityPenalty;
  final int broadcastPenalty;
  final int dnsblPenalty;
  final int googleCnPenalty;
  final int consensusBonus;
  final double weightedRiskScore;
  final int finalScore;

  Map<String, dynamic> toJson() => {
    'baseScore': baseScore,
    'networkAdjustment': networkAdjustment,
    'riskPenalty': riskPenalty,
    'anonymityPenalty': anonymityPenalty,
    'broadcastPenalty': broadcastPenalty,
    'dnsblPenalty': dnsblPenalty,
    'googleCnPenalty': googleCnPenalty,
    'consensusBonus': consensusBonus,
    'weightedRiskScore': weightedRiskScore,
    'finalScore': finalScore,
  };

  factory IpScoreBreakdown.fromJson(Map<String, dynamic> json) {
    return IpScoreBreakdown(
      baseScore: (json['baseScore'] as num?)?.toInt() ?? 100,
      networkAdjustment: (json['networkAdjustment'] as num?)?.toInt() ?? 0,
      riskPenalty: (json['riskPenalty'] as num?)?.toInt() ?? 0,
      anonymityPenalty: (json['anonymityPenalty'] as num?)?.toInt() ?? 0,
      broadcastPenalty: (json['broadcastPenalty'] as num?)?.toInt() ?? 0,
      dnsblPenalty: (json['dnsblPenalty'] as num?)?.toInt() ?? 0,
      googleCnPenalty: (json['googleCnPenalty'] as num?)?.toInt() ?? 0,
      consensusBonus: (json['consensusBonus'] as num?)?.toInt() ?? 0,
      weightedRiskScore: (json['weightedRiskScore'] as num?)?.toDouble() ?? 0.0,
      finalScore: (json['finalScore'] as num?)?.toInt() ?? 0,
    );
  }
}

@immutable
class IpRiskFlags {
  const IpRiskFlags({
    this.isProxy = false,
    this.isVpn = false,
    this.isTor = false,
    this.isAbuser = false,
    this.isCompromised = false,
    this.isScraper = false,
  });

  final bool isProxy;
  final bool isVpn;
  final bool isTor;
  final bool isAbuser;
  final bool isCompromised;
  final bool isScraper;

  bool get hasAny =>
      isProxy || isVpn || isTor || isAbuser || isCompromised || isScraper;

  Map<String, dynamic> toJson() => {
    'isProxy': isProxy,
    'isVpn': isVpn,
    'isTor': isTor,
    'isAbuser': isAbuser,
    'isCompromised': isCompromised,
    'isScraper': isScraper,
  };

  factory IpRiskFlags.fromJson(Map<String, dynamic> json) {
    return IpRiskFlags(
      isProxy: json['isProxy'] == true,
      isVpn: json['isVpn'] == true,
      isTor: json['isTor'] == true,
      isAbuser: json['isAbuser'] == true,
      isCompromised: json['isCompromised'] == true,
      isScraper: json['isScraper'] == true,
    );
  }
}

@immutable
class IpInsightReport {
  const IpInsightReport({
    required this.ip,
    required this.isIpv6,
    required this.networkKind,
    required this.broadcastKind,
    required this.score,
    required this.grade,
    required this.breakdown,
    required this.flags,
    required this.verdicts,
    required this.checkedAt,
    this.countryCode,
    this.countryName,
    this.asnCountryCode,
    this.city,
    this.asn,
    this.organization,
    this.dnsbl,
    this.googleRedirectedToCn = false,
    this.fromCache = false,
  });

  final String ip;
  final bool isIpv6;
  final String? countryCode;
  final String? countryName;
  final String? asnCountryCode;
  final String? city;
  final int? asn;
  final String? organization;
  final IpNetworkKind networkKind;
  final IpBroadcastKind broadcastKind;
  final int score;
  final IpPurityGrade grade;
  final IpScoreBreakdown breakdown;
  final IpRiskFlags flags;
  final List<IpSourceVerdict> verdicts;
  final DateTime checkedAt;
  final DnsblReport? dnsbl;
  final bool googleRedirectedToCn;
  final bool fromCache;

  int get succeededSourceCount => verdicts.where((v) => v.succeeded).length;

  bool get hasScore =>
      verdicts
              .where(
                (v) =>
                    v.succeeded &&
                    (v.riskScore != null ||
                        (v.networkKind != IpNetworkKind.unknown &&
                            !v.inferredType)),
              )
              .map((v) => v.source)
              .toSet()
              .length >=
          2 &&
      (dnsbl == null || dnsbl!.queriedCount >= 2);

  int? get estimatedScore => hasScore ? score : null;
  IpPurityGrade? get estimatedGrade => hasScore ? grade : null;

  /// Returns `/24` IPv4 subnet prefix (e.g. `104.28.12.0/24`) for neighbor-risk visibility.
  String? get subnet24 {
    if (isIpv6) return null;
    final parts = ip.split('.');
    if (parts.length != 4) return null;
    return '${parts[0]}.${parts[1]}.${parts[2]}.0/24';
  }

  IpInsightReport copyWith({
    bool? fromCache,
    DnsblReport? dnsbl,
    bool? googleRedirectedToCn,
    int? score,
    IpPurityGrade? grade,
    IpScoreBreakdown? breakdown,
  }) {
    return IpInsightReport(
      ip: ip,
      isIpv6: isIpv6,
      countryCode: countryCode,
      countryName: countryName,
      asnCountryCode: asnCountryCode,
      city: city,
      asn: asn,
      organization: organization,
      networkKind: networkKind,
      broadcastKind: broadcastKind,
      score: score ?? this.score,
      grade: grade ?? this.grade,
      breakdown: breakdown ?? this.breakdown,
      flags: flags,
      verdicts: verdicts,
      checkedAt: checkedAt,
      dnsbl: dnsbl ?? this.dnsbl,
      googleRedirectedToCn: googleRedirectedToCn ?? this.googleRedirectedToCn,
      fromCache: fromCache ?? this.fromCache,
    );
  }

  Map<String, dynamic> toJson() => {
    'ip': ip,
    'isIpv6': isIpv6,
    'countryCode': countryCode,
    'countryName': countryName,
    'asnCountryCode': asnCountryCode,
    'city': city,
    'asn': asn,
    'organization': organization,
    'networkKind': networkKind.name,
    'broadcastKind': broadcastKind.name,
    'score': score,
    'grade': grade.name,
    'breakdown': breakdown.toJson(),
    'flags': flags.toJson(),
    'verdicts': [for (final v in verdicts) v.toJson()],
    'checkedAt': checkedAt.toIso8601String(),
    if (dnsbl != null) 'dnsbl': dnsbl!.toJson(),
    'googleRedirectedToCn': googleRedirectedToCn,
  };

  factory IpInsightReport.fromJson(Map<String, dynamic> json) {
    final rawVerdicts = json['verdicts'];
    return IpInsightReport(
      ip: (json['ip'] as String?) ?? '',
      isIpv6: json['isIpv6'] == true,
      countryCode: json['countryCode'] as String?,
      countryName: json['countryName'] as String?,
      asnCountryCode: json['asnCountryCode'] as String?,
      city: json['city'] as String?,
      asn: (json['asn'] as num?)?.toInt(),
      organization: json['organization'] as String?,
      networkKind: IpNetworkKind.values.firstWhere(
        (e) => e.name == json['networkKind'],
        orElse: () => IpNetworkKind.unknown,
      ),
      broadcastKind: IpBroadcastKind.values.firstWhere(
        (e) => e.name == json['broadcastKind'],
        orElse: () => IpBroadcastKind.unknown,
      ),
      score: (json['score'] as num?)?.toInt() ?? 0,
      grade: IpPurityGrade.values.firstWhere(
        (e) => e.name == json['grade'],
        orElse: () => IpPurityGrade.moderate,
      ),
      breakdown: json['breakdown'] is Map
          ? IpScoreBreakdown.fromJson(
              Map<String, dynamic>.from(json['breakdown'] as Map),
            )
          : const IpScoreBreakdown(
              networkAdjustment: 0,
              riskPenalty: 0,
              anonymityPenalty: 0,
              broadcastPenalty: 0,
              consensusBonus: 0,
              weightedRiskScore: 0,
              finalScore: 0,
            ),
      flags: json['flags'] is Map
          ? IpRiskFlags.fromJson(
              Map<String, dynamic>.from(json['flags'] as Map),
            )
          : const IpRiskFlags(),
      verdicts: rawVerdicts is List
          ? [
              for (final item in rawVerdicts.whereType<Map>())
                IpSourceVerdict.fromJson(Map<String, dynamic>.from(item)),
            ]
          : const [],
      checkedAt:
          DateTime.tryParse((json['checkedAt'] as String?) ?? '') ??
          DateTime.now(),
      dnsbl: json['dnsbl'] is Map
          ? DnsblReport.fromJson(
              Map<String, dynamic>.from(json['dnsbl'] as Map),
            )
          : null,
      googleRedirectedToCn: json['googleRedirectedToCn'] == true,
      fromCache: true,
    );
  }
}

String? _nonEmpty(Object? v) =>
    v is String && v.trim().isNotEmpty ? v.trim() : null;
