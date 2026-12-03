import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/models/core.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dnsbl.dart';
import 'models.dart';
import 'scoring.dart';
import 'settings.dart';

const _diskCachePrefsKey = 'flclash_ip_insight_report_cache_v4';
const _maxDiskCacheEntries = 120;

/// Parallel multi-source IP quality evaluator (7 zero-key + optional BYOK +
/// 5-zone DoH DNSBL) with 72-hour persistent cache, per-node Go Core IPPure
/// routing, and 429 source cooldown circuit breaker.
class IpInsightEvaluator {
  IpInsightEvaluator({
    this.timeout = const Duration(seconds: 8),
    this.cacheTtl = const Duration(hours: 72),
    this.rateLimitCooldown = const Duration(seconds: 120),
    this.enableDiskCache = true,
  });

  final Duration timeout;
  final Duration cacheTtl;
  final Duration rateLimitCooldown;
  final bool enableDiskCache;

  final _cache = <String, IpInsightReport>{};
  final _rateLimitUntil = <IpInsightSource, DateTime>{};
  final _inFlight = <String, Future<IpInsightReport>>{};
  Future<void>? _diskLoad;
  Future<void>? _persistInFlight;
  var _persistPending = false;

  /// Builds a deterministic cache key incorporating IP + BYOK key fingerprint
  /// so changing BYOK keys never returns stale pre-BYOK reports.
  static String buildCacheKey(
    String ip, {
    String abuseIpDbKey = '',
    String ipqsKey = '',
    bool includeDnsbl = true,
  }) {
    final fingerprint = sha256.convert(
      utf8.encode(jsonEncode([abuseIpDbKey.trim(), ipqsKey.trim()])),
    );
    return '$ip|$fingerprint|$includeDnsbl';
  }

  Future<void> _ensureDiskCacheLoaded() =>
      enableDiskCache ? (_diskLoad ??= _loadDiskCache()) : Future.value();

  Future<void> _loadDiskCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_diskCachePrefsKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final now = DateTime.now();
      for (final entry in decoded.entries) {
        if (entry.value is! Map) continue;
        final report = IpInsightReport.fromJson(
          Map<String, dynamic>.from(entry.value as Map),
        );
        if (report.ip.isNotEmpty &&
            now.difference(report.checkedAt) <= cacheTtl) {
          _cache.putIfAbsent(entry.key, () => report);
        }
      }
    } catch (_) {}
  }

  void _schedulePersistDiskCache() {
    if (!enableDiskCache) return;
    if (_persistInFlight != null) {
      _persistPending = true;
      return;
    }
    _persistInFlight = _drainPersistDiskCache();
  }

  Future<void> _drainPersistDiskCache() async {
    try {
      do {
        _persistPending = false;
        await _persistDiskCache();
      } while (_persistPending);
    } finally {
      _persistInFlight = null;
    }
  }

  List<MapEntry<String, IpInsightReport>> _pruneMemoryCache(DateTime now) {
    _cache.removeWhere((_, report) => now.difference(report.checkedAt) > cacheTtl);
    final valid = _cache.entries.toList()
      ..sort((a, b) => b.value.checkedAt.compareTo(a.value.checkedAt));
    if (valid.length > _maxDiskCacheEntries) {
      for (final stale in valid.skip(_maxDiskCacheEntries)) {
        _cache.remove(stale.key);
      }
      return valid.sublist(0, _maxDiskCacheEntries);
    }
    return valid;
  }

  Future<void> _persistDiskCache() async {
    if (!enableDiskCache) return;
    try {
      final trimmed = _pruneMemoryCache(DateTime.now());
      final prefs = await SharedPreferences.getInstance();
      if (trimmed.isEmpty) {
        await prefs.remove(_diskCachePrefsKey);
        return;
      }
      final payload = <String, dynamic>{
        for (final entry in trimmed) entry.key: entry.value.toJson(),
      };
      await prefs.setString(_diskCachePrefsKey, jsonEncode(payload));
    } catch (_) {}
  }

  IpInsightReport? cached(
    String ip, {
    String abuseIpDbKey = '',
    String ipqsKey = '',
    bool includeDnsbl = true,
  }) {
    final key = buildCacheKey(
      ip,
      abuseIpDbKey: abuseIpDbKey,
      ipqsKey: ipqsKey,
      includeDnsbl: includeDnsbl,
    );
    final existing = _cache[key];
    if (existing == null) return null;
    if (DateTime.now().difference(existing.checkedAt) > cacheTtl) {
      _cache.remove(key);
      return null;
    }
    return existing.copyWith(fromCache: true);
  }

  Future<IpInsightReport?> loadCached(
    String ip, {
    required String abuseIpDbKey,
    required String ipqsKey,
  }) async {
    await _ensureDiskCacheLoaded();
    return cached(ip, abuseIpDbKey: abuseIpDbKey, ipqsKey: ipqsKey);
  }

  void clearCache([String? ip]) {
    if (ip == null) {
      _cache.clear();
      _rateLimitUntil.clear();
      _inFlight.clear();
      _schedulePersistDiskCache();
    } else {
      _cache.removeWhere((key, _) => key.startsWith('$ip|'));
      _schedulePersistDiskCache();
    }
  }

  bool isRateLimited(IpInsightSource source) {
    final until = _rateLimitUntil[source];
    if (until == null) return false;
    if (DateTime.now().isAfter(until)) {
      _rateLimitUntil.remove(source);
      return false;
    }
    return true;
  }

  /// Queries all built-in zero-key sources (plus optional BYOK sources and
  /// 5-zone DoH DNSBL) in parallel and aggregates them.
  ///
  /// When [core] and [proxyName] are provided (such as during batch scanning),
  /// `IPPure` is routed directly through Go Core's outbound dialer for
  /// [proxyName], eliminating `IP mismatch` errors on non-active nodes.
  Future<IpInsightReport> evaluate(
    Dio dio,
    String ip, {
    bool forceRefresh = false,
    String abuseIpDbKey = '',
    String ipqsKey = '',
    CoreController? core,
    String? proxyName,
    bool includeDnsbl = true,
    CancelToken? cancelToken,
  }) async {
    await _ensureDiskCacheLoaded();
    if (cancelToken?.cancelError case final error?) throw error;
    final trimmedAbuse = abuseIpDbKey.trim();
    final trimmedIpqs = ipqsKey.trim();
    final cacheKey = buildCacheKey(
      ip,
      abuseIpDbKey: trimmedAbuse,
      ipqsKey: trimmedIpqs,
      includeDnsbl: includeDnsbl,
    );
    if (!forceRefresh) {
      final hit = cached(
        ip,
        abuseIpDbKey: trimmedAbuse,
        ipqsKey: trimmedIpqs,
        includeDnsbl: includeDnsbl,
      );
      if (hit != null) return hit;
    }

    final flightKey = !forceRefresh && cancelToken == null
        ? '$cacheKey|${proxyName ?? ''}'
        : null;
    if (flightKey != null) {
      final existing = _inFlight[flightKey];
      if (existing != null) return existing;
    }

    Future<IpInsightReport> runEvaluation() async {
      final activeSources = <IpInsightSource>[
        for (final source in IpInsightSource.values)
          if (!source.requiresKey ||
              (source == IpInsightSource.abuseIpDb && trimmedAbuse.isNotEmpty) ||
              (source == IpInsightSource.ipqs && trimmedIpqs.isNotEmpty))
            source,
      ];

      final verdictsFuture = Future.wait([
        for (final source in activeSources)
          _probeSource(
            dio,
            source,
            ip,
            abuseIpDbKey: trimmedAbuse,
            ipqsKey: trimmedIpqs,
            core: core,
            proxyName: proxyName,
            cancelToken: cancelToken,
          ),
      ]);

      final dnsblFuture = includeDnsbl && !ip.contains(':')
          ? runDnsblCheck(dio, ip, timeout: timeout, cancelToken: cancelToken)
          : Future<DnsblReport?>.value(null);

      final results = await Future.wait([verdictsFuture, dnsblFuture]);
      if (cancelToken?.cancelError case final error?) throw error;
      final verdicts = results[0] as List<IpSourceVerdict>;
      final dnsbl = results[1] as DnsblReport?;

      final report = evaluateIpInsight(
        ip: ip,
        verdicts: verdicts,
        dnsbl: dnsbl,
        checkedAt: DateTime.now(),
      );
      if (report.succeededSourceCount > 0) {
        _cache[cacheKey] = report;
        _pruneMemoryCache(DateTime.now());
        _schedulePersistDiskCache();
      }
      return report;
    }

    if (flightKey == null) return runEvaluation();
    final future = runEvaluation();
    _inFlight[flightKey] = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlight[flightKey], future)) {
        unawaited(_inFlight.remove(flightKey));
      }
    }
  }

  /// Applies a live route signal without persisting it as IP reputation.
  IpInsightReport applyGoogleRedirectStatus(
    IpInsightReport report, {
    required bool googleRedirectedToCn,
  }) {
    if (report.googleRedirectedToCn == googleRedirectedToCn) return report;
    return evaluateIpInsight(
      ip: report.ip,
      verdicts: report.verdicts,
      dnsbl: report.dnsbl,
      googleRedirectedToCn: googleRedirectedToCn,
      checkedAt: report.checkedAt,
      fromCache: report.fromCache,
    );
  }

  Future<List<CustomProbeResult>> runCustomProbes(
    Dio dio,
    List<CustomProbeRule> rules, {
    CancelToken? cancelToken,
  }) async {
    final enabled = rules
        .where((r) => r.enabled && r.url.trim().isNotEmpty)
        .toList();
    if (enabled.isEmpty) return const [];
    return Future.wait([
      for (final rule in enabled)
        _probeCustomRule(dio, rule, cancelToken: cancelToken),
    ]);
  }

  Future<CustomProbeResult> _probeCustomRule(
    Dio dio,
    CustomProbeRule rule, {
    CancelToken? cancelToken,
  }) async {
    final sw = Stopwatch()..start();
    try {
      final res = await dio
          .get<void>(
            rule.url.trim(),
            cancelToken: cancelToken,
            options: Options(
              responseType: ResponseType.plain,
              validateStatus: (_) => true,
            ),
          )
          .timeout(timeout);
      sw.stop();
      final code = res.statusCode ?? 0;
      final ok =
          code >= rule.expectedMinStatus && code <= rule.expectedMaxStatus;
      return CustomProbeResult(
        rule: rule,
        available: ok,
        statusCode: code,
        latencyMs: sw.elapsedMilliseconds,
      );
    } catch (err) {
      sw.stop();
      return CustomProbeResult(
        rule: rule,
        available: false,
        latencyMs: sw.elapsedMilliseconds,
        error: '$err',
      );
    }
  }

  Future<IpSourceVerdict> _probeSource(
    Dio dio,
    IpInsightSource source,
    String ip, {
    String abuseIpDbKey = '',
    String ipqsKey = '',
    CoreController? core,
    String? proxyName,
    CancelToken? cancelToken,
  }) async {
    if (isRateLimited(source)) {
      return IpSourceVerdict(
        source: source,
        status: IpSourceProbeStatus.rateLimited,
        note: 'Cooldown',
      );
    }

    // Route IPPure directly through the specified proxy node via Go Core so
    // non-active nodes in batch scan never fail with IP mismatch.
    if (source == IpInsightSource.ipPure &&
        core != null &&
        proxyName != null &&
        proxyName.isNotEmpty) {
      return _probeIpPureViaCore(core, proxyName, ip);
    }

    final stopwatch = Stopwatch()..start();
    try {
      final headers = <String, dynamic>{
        if (source == IpInsightSource.abuseIpDb && abuseIpDbKey.isNotEmpty) ...{
          'Key': abuseIpDbKey,
          'Accept': 'application/json',
        },
      };
      final response = await dio
          .get<String>(
            _urlFor(source, ip, ipqsKey: ipqsKey),
            cancelToken: cancelToken,
            options: Options(
              responseType: ResponseType.plain,
              headers: headers.isEmpty ? null : headers,
              validateStatus: (_) => true,
            ),
          )
          .timeout(timeout);
      stopwatch.stop();

      if (response.statusCode == HttpStatus.tooManyRequests) {
        _rateLimitUntil[source] = DateTime.now().add(rateLimitCooldown);
        return IpSourceVerdict(
          source: source,
          status: IpSourceProbeStatus.rateLimited,
          latencyMs: stopwatch.elapsedMilliseconds,
        );
      }
      if (response.statusCode != HttpStatus.ok) {
        return IpSourceVerdict(
          source: source,
          status: IpSourceProbeStatus.failed,
          latencyMs: stopwatch.elapsedMilliseconds,
        );
      }
      final body = response.data ?? '';
      final parsed = _parseResponse(
        source,
        ip,
        body,
        latencyMs: stopwatch.elapsedMilliseconds,
      );
      if (parsed.status == IpSourceProbeStatus.rateLimited) {
        _rateLimitUntil[source] = DateTime.now().add(rateLimitCooldown);
      }
      return parsed;
    } on TimeoutException {
      stopwatch.stop();
      return IpSourceVerdict(
        source: source,
        status: IpSourceProbeStatus.timeout,
        latencyMs: stopwatch.elapsedMilliseconds,
      );
    } on DioException catch (error) {
      stopwatch.stop();
      final isTimeout =
          error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.sendTimeout ||
          error.type == DioExceptionType.receiveTimeout;
      return IpSourceVerdict(
        source: source,
        status: isTimeout
            ? IpSourceProbeStatus.timeout
            : IpSourceProbeStatus.failed,
        latencyMs: stopwatch.elapsedMilliseconds,
      );
    } catch (_) {
      stopwatch.stop();
      return IpSourceVerdict(
        source: source,
        status: IpSourceProbeStatus.failed,
        latencyMs: stopwatch.elapsedMilliseconds,
      );
    }
  }

  Future<IpSourceVerdict> _probeIpPureViaCore(
    CoreController core,
    String proxyName,
    String expectedIp,
  ) async {
    final stopwatch = Stopwatch()..start();
    try {
      final res = await core.outboundIp(
        OutboundIpParams(
          proxyName: proxyName,
          urls: const ['https://my.ippure.com/v1/info'],
          timeout: timeout.inMilliseconds,
        ),
      );
      stopwatch.stop();
      if (res.error != null || res.body.isEmpty) {
        return IpSourceVerdict(
          source: IpInsightSource.ipPure,
          status: res.error == 'timeout'
              ? IpSourceProbeStatus.timeout
              : IpSourceProbeStatus.failed,
          latencyMs: res.delay > 0 ? res.delay : stopwatch.elapsedMilliseconds,
        );
      }
      return _parseResponse(
        IpInsightSource.ipPure,
        expectedIp,
        res.body,
        latencyMs: res.delay > 0 ? res.delay : stopwatch.elapsedMilliseconds,
      );
    } catch (_) {
      stopwatch.stop();
      return IpSourceVerdict(
        source: IpInsightSource.ipPure,
        status: IpSourceProbeStatus.failed,
        latencyMs: stopwatch.elapsedMilliseconds,
      );
    }
  }
}

@visibleForTesting
IpSourceVerdict parseIpInsightSourceForTest(
  IpInsightSource source,
  String ip,
  String body, {
  int latencyMs = 100,
}) => _parseResponse(source, ip, body, latencyMs: latencyMs);

String _urlFor(IpInsightSource source, String ip, {String ipqsKey = ''}) {
  final encodedIp = Uri.encodeComponent(ip);
  final encodedKey = Uri.encodeComponent(ipqsKey);
  return switch (source) {
    IpInsightSource.ipPure => 'https://my.ippure.com/v1/info',
    IpInsightSource.proxyCheck => 'https://proxycheck.io/v3/$encodedIp',
    IpInsightSource.ipLocate => 'https://iplocate.io/api/lookup/$encodedIp',
    IpInsightSource.ipQuery => 'https://api.ipquery.io/$encodedIp',
    IpInsightSource.scamalytics => 'https://scamalytics.com/ip/$encodedIp',
    IpInsightSource.ipApiCom =>
      'http://ip-api.com/json/$encodedIp?fields=status,country,countryCode,city,isp,org,as,mobile,proxy,hosting,query',
    IpInsightSource.ipApiIs => 'https://api.ipapi.is/?q=$encodedIp',
    IpInsightSource.abuseIpDb =>
      'https://api.abuseipdb.com/api/v2/check?ipAddress=$encodedIp&maxAgeInDays=90',
    IpInsightSource.ipqs =>
      'https://www.ipqualityscore.com/api/json/ip/$encodedKey/$encodedIp?strictness=1&allow_public_access_points=true',
  };
}

IpSourceVerdict _parseResponse(
  IpInsightSource source,
  String ip,
  String body, {
  required int latencyMs,
}) {
  if (source == IpInsightSource.scamalytics) {
    return _parseScamalyticsHtml(body, latencyMs: latencyMs);
  }
  final decoded = jsonDecode(body);
  if (decoded is! Map<String, dynamic>) {
    return IpSourceVerdict(
      source: source,
      status: IpSourceProbeStatus.failed,
      latencyMs: latencyMs,
    );
  }
  return switch (source) {
    IpInsightSource.ipPure => _parseIpPure(ip, decoded, latencyMs: latencyMs),
    IpInsightSource.proxyCheck => _parseProxyCheck(
      ip,
      decoded,
      latencyMs: latencyMs,
    ),
    IpInsightSource.ipLocate => _parseIpLocate(decoded, latencyMs: latencyMs),
    IpInsightSource.ipQuery => _parseIpQuery(decoded, latencyMs: latencyMs),
    IpInsightSource.ipApiCom => _parseIpApiCom(decoded, latencyMs: latencyMs),
    IpInsightSource.ipApiIs => _parseIpApiIs(decoded, latencyMs: latencyMs),
    IpInsightSource.abuseIpDb => _parseAbuseIpDb(decoded, latencyMs: latencyMs),
    IpInsightSource.ipqs => _parseIpqs(decoded, latencyMs: latencyMs),
    IpInsightSource.scamalytics => _parseScamalyticsHtml(
      body,
      latencyMs: latencyMs,
    ),
  };
}

IpSourceVerdict _parseAbuseIpDb(
  Map<String, dynamic> json, {
  required int latencyMs,
}) {
  final data = _map(json['data']);
  if (data.isEmpty) {
    return IpSourceVerdict(
      source: IpInsightSource.abuseIpDb,
      status: IpSourceProbeStatus.failed,
      latencyMs: latencyMs,
    );
  }
  final confidence = _int(data['abuseConfidenceScore'])?.clamp(0, 100);
  final usageType = (_str(data['usageType']) ?? '').toLowerCase();
  final isHosting =
      usageType.contains('data center') || usageType.contains('web hosting');
  final isMobile = usageType.contains('mobile');
  final kind = isHosting
      ? IpNetworkKind.hosting
      : isMobile
      ? IpNetworkKind.mobile
      : usageType.contains('fixed line') || usageType.contains('isp')
      ? IpNetworkKind.residential
      : usageType.contains('commercial')
      ? IpNetworkKind.business
      : IpNetworkKind.unknown;
  return IpSourceVerdict(
    source: IpInsightSource.abuseIpDb,
    status: IpSourceProbeStatus.ok,
    latencyMs: latencyMs,
    networkKind: kind,
    riskScore: confidence,
    countryCode: _str(data['countryCode']),
    organization: _str(data['isp']),
    isTor: _bool(data['isTor']),
    isAbuser: (confidence ?? 0) >= 40,
    isHosting: isHosting,
    isMobile: isMobile,
    note: confidence != null ? 'Abuse $confidence%' : null,
  );
}

IpSourceVerdict _parseIpqs(
  Map<String, dynamic> json, {
  required int latencyMs,
}) {
  if (json['success'] == false) {
    return IpSourceVerdict(
      source: IpInsightSource.ipqs,
      status: IpSourceProbeStatus.failed,
      latencyMs: latencyMs,
      note: _str(json['message']),
    );
  }
  final fraudScore = _int(json['fraud_score'])?.clamp(0, 100);
  final isMobile = _bool(json['mobile']);
  final connType = (_str(json['connection_type']) ?? '').toLowerCase();
  final isHosting =
      connType.contains('data center') || _bool(json['is_crawler']);
  final kind = isHosting
      ? IpNetworkKind.hosting
      : isMobile
      ? IpNetworkKind.mobile
      : connType.contains('residential')
      ? IpNetworkKind.residential
      : connType.contains('corporate')
      ? IpNetworkKind.business
      : IpNetworkKind.unknown;
  return IpSourceVerdict(
    source: IpInsightSource.ipqs,
    status: IpSourceProbeStatus.ok,
    latencyMs: latencyMs,
    networkKind: kind,
    riskScore: fraudScore,
    countryCode: _str(json['country_code']),
    city: _str(json['city']),
    asn: _asn(json['ASN']),
    organization: _str(json['organization']) ?? _str(json['ISP']),
    isProxy: _bool(json['proxy']),
    isVpn: _bool(json['vpn']) || _bool(json['active_vpn']),
    isTor: _bool(json['tor']) || _bool(json['active_tor']),
    isAbuser: _bool(json['recent_abuse']) || (fraudScore ?? 0) >= 75,
    isScraper: _bool(json['bot_status']),
    isHosting: isHosting,
    isMobile: isMobile,
    note: fraudScore != null ? 'IPQS $fraudScore' : null,
  );
}

IpSourceVerdict _parseIpPure(
  String expectedIp,
  Map<String, dynamic> json, {
  required int latencyMs,
}) {
  final seenIp = _str(json['ip']);
  if (seenIp != null && seenIp != expectedIp) {
    return IpSourceVerdict(
      source: IpInsightSource.ipPure,
      status: IpSourceProbeStatus.failed,
      latencyMs: latencyMs,
      note: 'IP mismatch ($seenIp)',
    );
  }
  final isResidential = json['isResidential'] == true;
  final isBroadcast = json['isBroadcast'] is bool
      ? json['isBroadcast'] as bool
      : null;
  final fraudScore = _int(json['fraudScore'])?.clamp(0, 100);
  // IMPORTANT: IPPure only exposes a binary `isResidential` boolean. When false,
  // the IP may be business broadband, mobile cellular, or education — never
  // forcibly mark it as datacenter/hosting so specialized DBs can classify it.
  return IpSourceVerdict(
    source: IpInsightSource.ipPure,
    status: IpSourceProbeStatus.ok,
    latencyMs: latencyMs,
    networkKind: isResidential
        ? IpNetworkKind.residential
        : IpNetworkKind.unknown,
    isBroadcast: isBroadcast,
    riskScore: fraudScore,
    countryCode: _str(json['countryCode']),
    countryName: _str(json['country']),
    city: _str(json['city']),
    asn: _asn(json['asn']),
    organization: _str(json['asOrganization']),
    isHosting: false,
    note: fraudScore != null ? 'Fraud $fraudScore' : null,
  );
}

IpSourceVerdict _parseProxyCheck(
  String ip,
  Map<String, dynamic> json, {
  required int latencyMs,
}) {
  final status = _str(json['status']);
  if (status == 'denied') {
    return IpSourceVerdict(
      source: IpInsightSource.proxyCheck,
      status: IpSourceProbeStatus.rateLimited,
      latencyMs: latencyMs,
    );
  }
  if (status != 'ok' && status != 'warning') {
    return IpSourceVerdict(
      source: IpInsightSource.proxyCheck,
      status: IpSourceProbeStatus.failed,
      latencyMs: latencyMs,
    );
  }
  final entry = _map(json[ip]);
  final network = _map(entry['network']);
  final location = _map(entry['location']);
  final detections = _map(entry['detections']);
  final rawType = _str(network['type']);
  final isHosting = _bool(detections['hosting']) || rawType == 'Hosting';
  final isMobile = rawType == 'Wireless';
  final kind = _pickNetworkKind(
    isHosting: isHosting,
    isMobile: isMobile,
    declared: switch (rawType) {
      'Residential' => IpNetworkKind.residential,
      'Business' => IpNetworkKind.business,
      'Education' => IpNetworkKind.education,
      'Hosting' => IpNetworkKind.hosting,
      _ => null,
    },
  );
  final risk = _int(detections['risk'])?.clamp(0, 100);
  return IpSourceVerdict(
    source: IpInsightSource.proxyCheck,
    status: IpSourceProbeStatus.ok,
    latencyMs: latencyMs,
    networkKind: kind,
    riskScore: risk,
    countryCode: _str(location['country_code']),
    countryName: _str(location['country_name']),
    city: _str(location['city_name']),
    asn: _asn(network['asn']),
    organization: _str(network['organisation']) ?? _str(network['provider']),
    isProxy: _bool(detections['proxy']),
    isVpn: _bool(detections['vpn']),
    isTor: _bool(detections['tor']),
    isCompromised: _bool(detections['compromised']),
    isScraper: _bool(detections['scraper']),
    isHosting: isHosting,
    isMobile: isMobile,
    note: risk != null ? 'Risk $risk' : rawType,
  );
}

IpSourceVerdict _parseIpLocate(
  Map<String, dynamic> json, {
  required int latencyMs,
}) {
  final privacy = _map(json['privacy']);
  final company = _map(json['company']);
  final asnObj = _map(json['asn']);
  final isHosting = _bool(privacy['is_hosting']);
  final declared =
      _declaredKind(_str(company['type'])) ??
      _declaredKind(_str(asnObj['type']));
  final kind = _pickNetworkKind(isHosting: isHosting, declared: declared);
  final geoCc = _str(json['country_code'])?.toUpperCase();
  final asnCc = _str(asnObj['country_code'])?.toUpperCase();
  final isBroadcast = geoCc != null && asnCc != null ? geoCc != asnCc : null;
  return IpSourceVerdict(
    source: IpInsightSource.ipLocate,
    status: IpSourceProbeStatus.ok,
    latencyMs: latencyMs,
    networkKind: kind,
    isBroadcast: isBroadcast,
    countryCode: geoCc,
    countryName: _str(json['country']),
    asnCountryCode: asnCc,
    city: _str(json['city']),
    asn: _asn(asnObj['asn']),
    organization: _str(company['name']) ?? _str(asnObj['name']),
    isProxy: _bool(privacy['is_proxy']),
    isVpn: _bool(privacy['is_vpn']),
    isTor: _bool(privacy['is_tor']),
    isAbuser: _bool(privacy['is_abuser']),
    isHosting: isHosting,
    note: asnCc != null && geoCc != null && asnCc != geoCc
        ? 'ASN $asnCc -> $geoCc'
        : _str(company['type']),
  );
}

IpSourceVerdict _parseIpQuery(
  Map<String, dynamic> json, {
  required int latencyMs,
}) {
  final risk = _map(json['risk']);
  final isp = _map(json['isp']);
  final location = _map(json['location']);
  final isHosting = _bool(risk['is_datacenter']);
  final isMobile = _bool(risk['is_mobile']);
  final explicit = _pickNetworkKind(isHosting: isHosting, isMobile: isMobile);
  final inferred = explicit == IpNetworkKind.unknown;
  final riskScore = _int(risk['risk_score'])?.clamp(0, 100);
  return IpSourceVerdict(
    source: IpInsightSource.ipQuery,
    status: IpSourceProbeStatus.ok,
    latencyMs: latencyMs,
    networkKind: inferred ? IpNetworkKind.residential : explicit,
    inferredType: inferred,
    riskScore: riskScore,
    countryCode: _str(location['country_code']),
    countryName: _str(location['country']),
    city: _str(location['city']),
    asn: _asn(isp['asn']),
    organization: _str(isp['org']) ?? _str(isp['isp']),
    isProxy: _bool(risk['is_proxy']),
    isVpn: _bool(risk['is_vpn']),
    isTor: _bool(risk['is_tor']),
    isHosting: isHosting,
    isMobile: isMobile,
    note: riskScore != null ? 'Risk $riskScore' : null,
  );
}

IpSourceVerdict _parseIpApiCom(
  Map<String, dynamic> json, {
  required int latencyMs,
}) {
  if (_str(json['status']) != 'success') {
    return IpSourceVerdict(
      source: IpInsightSource.ipApiCom,
      status: IpSourceProbeStatus.failed,
      latencyMs: latencyMs,
    );
  }
  final isHosting = _bool(json['hosting']);
  final isMobile = _bool(json['mobile']);
  final explicit = _pickNetworkKind(isHosting: isHosting, isMobile: isMobile);
  final inferred = explicit == IpNetworkKind.unknown;
  return IpSourceVerdict(
    source: IpInsightSource.ipApiCom,
    status: IpSourceProbeStatus.ok,
    latencyMs: latencyMs,
    networkKind: inferred ? IpNetworkKind.residential : explicit,
    inferredType: inferred,
    countryCode: _str(json['countryCode']),
    countryName: _str(json['country']),
    city: _str(json['city']),
    asn: _asn(json['as']),
    organization: _str(json['org']) ?? _str(json['isp']),
    isProxy: _bool(json['proxy']),
    isHosting: isHosting,
    isMobile: isMobile,
  );
}

IpSourceVerdict _parseIpApiIs(
  Map<String, dynamic> json, {
  required int latencyMs,
}) {
  final companyRaw = json['company'];
  final asnRaw = json['asn'];
  final company = _map(companyRaw);
  final asnObj = _map(asnRaw);
  final isHosting = _bool(json['is_datacenter']);
  final isMobile = _bool(json['is_mobile']);
  final declared =
      _declaredKind(_str(company['type'])) ??
      _declaredKind(_str(asnObj['type']));
  final kind = _pickNetworkKind(
    isHosting: isHosting,
    isMobile: isMobile,
    declared: declared,
  );

  // ipapi.is full responses include "abuser_score": "0.1234 (High)".
  final abuserRatio =
      _parseAbuserScore(_str(company['abuser_score'])) ??
      _parseAbuserScore(_str(asnObj['abuser_score']));
  final riskScore = abuserRatio != null
      ? (abuserRatio * 100).round().clamp(0, 100)
      : null;

  final organization = companyRaw is String
      ? _str(companyRaw)
      : _str(company['name']) ?? _str(asnObj['org']);

  return IpSourceVerdict(
    source: IpInsightSource.ipApiIs,
    status: IpSourceProbeStatus.ok,
    latencyMs: latencyMs,
    networkKind: kind,
    riskScore: riskScore,
    countryName: _str(json['country']),
    city: _str(json['city']),
    asn: _asn(asnRaw is Map ? asnObj['asn'] : asnRaw),
    organization: organization,
    isProxy: _bool(json['is_proxy']),
    isVpn: _bool(json['is_vpn']),
    isTor: _bool(json['is_tor']),
    isAbuser: _bool(json['is_abuser']),
    isHosting: isHosting,
    isMobile: isMobile,
    note:
        _str(company['abuser_score']) ??
        (organization != null ? 'Basic' : null),
  );
}

final _scamalyticsScoreJsonRe = RegExp(r'"score"\s*:\s*"?(\d{1,3})"?');
final _scamalyticsScoreTextRe = RegExp(
  r'Fraud Score:\s*(\d{1,3})',
  caseSensitive: false,
);
final _scamalyticsRiskRe = RegExp(r'"risk"\s*:\s*"([^"]+)"');
final _scamalyticsProxyRe = RegExp(
  r'Anonymizing VPN.*?yes|Public Proxy.*?yes',
  caseSensitive: false,
  dotAll: true,
);
final _scamalyticsTorRe = RegExp(
  r'Tor Exit Node.*?yes',
  caseSensitive: false,
  dotAll: true,
);
final _scamalyticsServerRe = RegExp(
  r'Server.*?yes',
  caseSensitive: false,
  dotAll: true,
);
final _abuserRatioRe = RegExp(r'([0-9]*\.?[0-9]+)');
final _asnDigitsRe = RegExp(r'\d+');

IpSourceVerdict _parseScamalyticsHtml(String html, {required int latencyMs}) {
  final scoreMatch =
      _scamalyticsScoreJsonRe.firstMatch(html) ??
      _scamalyticsScoreTextRe.firstMatch(html);
  if (scoreMatch == null) {
    return IpSourceVerdict(
      source: IpInsightSource.scamalytics,
      status: IpSourceProbeStatus.failed,
      latencyMs: latencyMs,
    );
  }
  final score = int.tryParse(scoreMatch.group(1) ?? '')?.clamp(0, 100);
  final riskLabel = _scamalyticsRiskRe.firstMatch(html)?.group(1);
  final isProxy = _scamalyticsProxyRe.hasMatch(html);
  final isTor = _scamalyticsTorRe.hasMatch(html);
  final isHosting = _scamalyticsServerRe.hasMatch(html);

  return IpSourceVerdict(
    source: IpInsightSource.scamalytics,
    status: IpSourceProbeStatus.ok,
    latencyMs: latencyMs,
    networkKind: isHosting ? IpNetworkKind.hosting : IpNetworkKind.unknown,
    riskScore: score,
    isProxy: isProxy,
    isTor: isTor,
    isHosting: isHosting,
    note: riskLabel != null ? 'Fraud $score ($riskLabel)' : 'Fraud $score',
  );
}

IpNetworkKind _pickNetworkKind({
  bool isHosting = false,
  bool isMobile = false,
  IpNetworkKind? declared,
}) {
  if (isHosting || declared == IpNetworkKind.hosting) {
    return IpNetworkKind.hosting;
  }
  if (isMobile) {
    return IpNetworkKind.mobile;
  }
  return declared ?? IpNetworkKind.unknown;
}

IpNetworkKind? _declaredKind(String? raw) {
  return switch (raw?.toLowerCase()) {
    'isp' || 'residential' => IpNetworkKind.residential,
    'business' || 'government' || 'banking' => IpNetworkKind.business,
    'education' => IpNetworkKind.education,
    'hosting' || 'datacenter' => IpNetworkKind.hosting,
    'mobile' || 'wireless' => IpNetworkKind.mobile,
    _ => null,
  };
}

double? _parseAbuserScore(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  final match = _abuserRatioRe.firstMatch(raw);
  if (match == null) return null;
  return double.tryParse(match.group(1)!);
}

Map<String, dynamic> _map(Object? value) =>
    value is Map<String, dynamic> ? value : const {};

bool _bool(Object? value) => value == true;

String? _str(Object? value) =>
    value is String && value.trim().isNotEmpty ? value.trim() : null;

int? _int(Object? value) {
  return switch (value) {
    final int n => n,
    final num n => n.round(),
    final String s => int.tryParse(s.trim()),
    _ => null,
  };
}

int? _asn(Object? value) {
  final parsed = switch (value) {
    final int n => n,
    final String s => int.tryParse(
      _asnDigitsRe.firstMatch(s)?.group(0) ?? '',
    ),
    _ => null,
  };
  return parsed == null || parsed == 0 ? null : parsed;
}
