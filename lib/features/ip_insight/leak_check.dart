import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:flutter/foundation.dart';

enum LeakRiskLevel { safe, warning, leak }

/// Snapshot of active FlClash TUN / DNS / IPv6 config for local leak audit.
@immutable
class LeakConfigSnapshot {
  const LeakConfigSnapshot({
    this.tunEnabled = false,
    this.dnsEnabled = false,
    this.fakeIpMode = false,
    this.ipv6Enabled = false,
    this.dnsIpv6Enabled = false,
  });

  final bool tunEnabled;
  final bool dnsEnabled;
  final bool fakeIpMode;
  final bool ipv6Enabled;
  final bool dnsIpv6Enabled;
}

@immutable
class LeakCheckReport {
  const LeakCheckReport({
    required this.checkedAt,
    required this.level,
    this.ipv4,
    this.ipv6,
    this.directIpv4,
    this.directIpv6,
    this.ipv4Country,
    this.ipv6Country,
    this.directIpv6Country,
    this.dnsIp,
    this.dnsGeo,
    this.cfColo,
    this.cfLoc,
    this.cfTls,
    this.cfHttp,
    this.cfWarp,
    this.dnsLeakDetected = false,
    this.hasDnsEvidence = false,
    this.hasExitEvidence = false,
    this.ipv6LeakDetected = false,
    this.ipv6DirectEscapeDetected = false,
    this.timezoneMismatchDetected = false,
    this.localTimezoneOffsetHours,
    this.expectedTimezoneHint,
    this.configSnapshot,
    this.advice = const [],
  });

  final DateTime checkedAt;
  final LeakRiskLevel level;
  final String? ipv4;
  final String? ipv6;
  final String? directIpv4;
  final String? directIpv6;
  final String? ipv4Country;
  final String? ipv6Country;
  final String? directIpv6Country;
  final String? dnsIp;
  final String? dnsGeo;
  final String? cfColo;
  final String? cfLoc;
  final String? cfTls;
  final String? cfHttp;
  final String? cfWarp;
  final bool dnsLeakDetected;
  final bool hasDnsEvidence;
  final bool hasExitEvidence;
  final bool ipv6LeakDetected;
  final bool ipv6DirectEscapeDetected;
  final bool timezoneMismatchDetected;
  final int? localTimezoneOffsetHours;
  final String? expectedTimezoneHint;
  final LeakConfigSnapshot? configSnapshot;
  final List<String> advice;
}

const _chinaDnsKeywords = [
  'china',
  'beijing',
  'shanghai',
  'guangdong',
  'shenzhen',
  'hangzhou',
  'zhejiang',
  'jiangsu',
  'chinanet',
  'cmnet',
  'cmcc',
  'unicom',
  'telecom',
  'alidns',
  'alibaba',
  'dnspod',
  'tencent',
  '114dns',
  'baidu',
  'cernet',
  'cnnic',
];

/// Returns true when the EDNS resolver description points to a mainland China
/// ISP or public resolver (e.g. AliDNS, DNSPod, 114DNS, ChinaNet/CMCC/Unicom).
bool isDomesticChinaDns(String? dnsGeo) {
  if (dnsGeo == null || dnsGeo.trim().isEmpty) return false;
  final lower = dnsGeo.toLowerCase();
  return _chinaDnsKeywords.any(lower.contains);
}

/// Typical UTC hour offset bounds (min, max) for common exit regions.
const _countryUtcRanges = <String, (int, int)>{
  'CN': (8, 8),
  'HK': (8, 8),
  'TW': (8, 8),
  'SG': (8, 8),
  'MY': (8, 8),
  'PH': (8, 8),
  'JP': (9, 9),
  'KR': (9, 9),
  'VN': (7, 7),
  'TH': (7, 7),
  'IN': (5, 6),
  'AE': (4, 4),
  'TR': (3, 3),
  'RU': (2, 12),
  'DE': (1, 2),
  'FR': (1, 2),
  'NL': (1, 2),
  'CH': (1, 2),
  'IT': (1, 2),
  'ES': (1, 2),
  'SE': (1, 2),
  'PL': (1, 2),
  'GB': (0, 1),
  'UK': (0, 1),
  'IE': (0, 1),
  'US': (-10, -4),
  'CA': (-8, -3),
  'MX': (-7, -5),
  'BR': (-5, -2),
  'AR': (-3, -3),
  'AU': (8, 11),
  'NZ': (12, 13),
};

/// Checks if the host OS timezone offset differs markedly from [countryCode].
({bool mismatch, String? expectedHint}) checkTimezoneDrift(
  int localOffsetHours,
  String? countryCode,
) {
  final cc = countryCode?.trim().toUpperCase();
  if (cc == null || cc.isEmpty) return (mismatch: false, expectedHint: null);
  final range = _countryUtcRanges[cc];
  if (range == null) return (mismatch: false, expectedHint: null);
  final (minH, maxH) = range;
  final hint = minH == maxH
      ? 'UTC${minH >= 0 ? '+$minH' : '$minH'}'
      : 'UTC${minH >= 0 ? '+$minH' : '$minH'}..${maxH >= 0 ? '+$maxH' : '$maxH'}';
  final mismatch = localOffsetHours < minH - 1 || localOffsetHours > maxH + 1;
  return (mismatch: mismatch, expectedHint: hint);
}

Dio _buildDirectDio(Duration timeout) {
  final direct = Dio(
    BaseOptions(
      connectTimeout: timeout,
      receiveTimeout: timeout,
      sendTimeout: timeout,
    ),
  );
  direct.httpClientAdapter = IOHttpClientAdapter(
    createHttpClient: () {
      final client = HttpClient();
      client.findProxy = (_) => 'DIRECT';
      return client;
    },
  );
  return direct;
}

/// Evaluates **Direct vs Proxy dual-channel** DNS leak, IPv4/IPv6 escape,
/// Cloudflare edge telemetry, OS timezone drift, and local TUN/DNS config.
Future<LeakCheckReport> runLeakCheck(
  Dio dio, {
  Dio? directDioOverride,
  bool includeDirectBaseline = false,
  String? expectedCountryCode,
  LeakConfigSnapshot? configSnapshot,
  bool zh = true,
  Duration timeout = const Duration(seconds: 7),
  CancelToken? cancelToken,
}) async {
  final directDio =
      directDioOverride ??
      (includeDirectBaseline ? _buildDirectDio(timeout) : null);

  try {
    final results = await Future.wait([
      _fetchJson(
        dio,
        'https://api4.ipify.org?format=json',
        timeout,
        cancelToken,
      ),
      _fetchJson(
        dio,
        'https://api6.ipify.org?format=json',
        timeout,
        cancelToken,
      ),
      _fetchEdns(dio, timeout, cancelToken),
      _fetchText(
        dio,
        'https://www.cloudflare.com/cdn-cgi/trace',
        timeout,
        cancelToken,
      ),
      // Direct baseline channel (bypasses system proxy to detect OS-level IPv6/IPv4 escape)
      if (directDio != null) ...[
        _fetchJson(
          directDio,
          'https://api4.ipify.org?format=json',
          timeout,
          cancelToken,
        ),
        _fetchJson(
          directDio,
          'https://api6.ipify.org?format=json',
          timeout,
          cancelToken,
        ),
      ],
    ]);

    final ipv4Json = results[0] as Map<String, dynamic>?;
    final ipv6Json = results[1] as Map<String, dynamic>?;
    final ednsJson = results[2] as Map<String, dynamic>?;
    final traceText = results[3] as String?;
    final directIpv4Json = results.elementAtOrNull(4) as Map<String, dynamic>?;
    final directIpv6Json = results.elementAtOrNull(5) as Map<String, dynamic>?;

    final ipv4 = _str(ipv4Json?['ip']);
    final ipv6 = _str(ipv6Json?['ip']);
    final directIpv4 = _str(directIpv4Json?['ip']);
    final directIpv6 = _str(directIpv6Json?['ip']);

    // Parse Cloudflare trace telemetry.
    final trace = _parseTrace(traceText);
    final cfColo = trace['colo'];
    final cfLoc = trace['loc']?.toUpperCase();
    final cfTls = trace['tls'];
    final cfHttp = trace['http'];
    final cfWarp = trace['warp'];

    // Parse EDNS (real DNS resolver exit IP & geo).
    final ednsObj = ednsJson?['edns'];
    final dnsMap = ednsJson?['dns'];
    final dnsIp = _str(
      ednsObj is Map ? ednsObj['ip'] : (dnsMap is Map ? dnsMap['ip'] : null),
    );
    final dnsGeo = _str(
      ednsObj is Map ? ednsObj['geo'] : (dnsMap is Map ? dnsMap['geo'] : null),
    );

    // Determine IPv4, Proxy IPv6 & Direct IPv6 countries.
    final countryChecks = await Future.wait([
      if (ipv4 != null)
        _lookupCountryCode(dio, ipv4, timeout, cancelToken)
      else
        Future<String?>.value(null),
      if (ipv6 != null)
        _lookupCountryCode(dio, ipv6, timeout, cancelToken)
      else
        Future<String?>.value(null),
    ]);
    final ipv4Country =
        countryChecks[0] ?? expectedCountryCode?.toUpperCase() ?? cfLoc;
    final ipv6Country = countryChecks[1];
    final directIpv6Country = directIpv6 == ipv6 ? ipv6Country : null;

    final targetCountry = (expectedCountryCode ?? ipv4Country ?? cfLoc)
        ?.toUpperCase();

    // 1. DNS leak: overseas exit while EDNS resolver lands in domestic China DNS.
    final dnsLeakDetected =
        targetCountry != null &&
        targetCountry != 'CN' &&
        isDomesticChinaDns(dnsGeo);

    // 2. Proxy-channel IPv6 mismatch (IPv4 vs IPv6 exit country differ).
    final ipv6LeakDetected =
        ipv4Country != null &&
        ipv6Country != null &&
        ipv4Country != ipv6Country &&
        (ipv6Country == 'CN' ||
            (targetCountry != null && ipv6Country != targetCountry));

    // 3. Direct-channel IPv6 escape: host OS exposes public direct IPv6 outside
    // proxy control (e.g. System Proxy mode without TUN or proxy lacks IPv6).
    final ipv6DirectEscapeDetected =
        directIpv6 != null &&
        configSnapshot?.tunEnabled != true &&
        (ipv6 == null ||
            directIpv6 != ipv6 ||
            (directIpv4 != null && ipv4 != null && directIpv4 != ipv4));

    // 4. System timezone consistency check.
    final localOffsetHours = DateTime.now().timeZoneOffset.inHours;
    final tz = checkTimezoneDrift(localOffsetHours, targetCountry);

    final advice = <String>[];
    final hasExitEvidence = ipv4 != null || ipv6 != null;
    final hasDnsEvidence = dnsGeo != null;
    if (!hasExitEvidence || !hasDnsEvidence) {
      advice.add(
        zh
            ? '部分探针未返回可判定结果，不能确认无泄漏。'
            : 'Some probes were inconclusive; absence of leaks could not be confirmed.',
      );
    }
    if (dnsLeakDetected) {
      advice.add(
        zh
            ? '检测到 DNS 出口归属国内运营商（$dnsGeo），建议开启 Fake-IP 或将代理 DNS 切换为 DoH/DoT 并关闭直连解析。'
            : 'DNS resolver appears to leak to domestic ISP ($dnsGeo). Enable Fake-IP or proxy-routed DoH/DoT.',
      );
    }
    if (ipv6LeakDetected) {
      advice.add(
        zh
            ? '检测到代理内 IPv4 ($ipv4Country) 与 IPv6 ($ipv6Country) 出口国家不一致，存在 IPv6 双栈串线风险，建议关闭代理 IPv6 或使用纯双栈同区节点。'
            : 'IPv4 ($ipv4Country) and IPv6 ($ipv6Country) exit countries differ. Disable IPv6 or align dual-stack routes.',
      );
    }
    if (ipv6DirectEscapeDetected) {
      advice.add(
        zh
            ? '直连对照组检测到本机暴露公网 IPv6（${directIpv6Country ?? '直连'}），未开启 TUN 时浏览器/WebRTC 可能绕过系统代理直连泄漏真实地址，建议开启 TUN 接管或在系统网卡关闭 IPv6。'
            : 'Direct baseline detected public local IPv6 (${directIpv6Country ?? 'DIRECT'}). Non-TUN browsers/WebRTC may bypass system proxy; enable TUN or disable local IPv6.',
      );
    }
    if (cfLoc != null && targetCountry != null && cfLoc != targetCountry) {
      advice.add(
        zh
            ? 'Cloudflare 识别出口为 $cfLoc（机房 ${cfColo ?? '--'}），与节点标注地区 $targetCountry 存在差异，可能存在 CDN 路由漂移。'
            : 'Cloudflare sees region $cfLoc (colo ${cfColo ?? '--'}) vs expected $targetCountry.',
      );
    }
    if (tz.mismatch) {
      final offsetStr =
          'UTC${localOffsetHours >= 0 ? '+$localOffsetHours' : '$localOffsetHours'}';
      advice.add(
        zh
            ? '环境一致性提示：本机系统时区（$offsetStr）与出口地区 $targetCountry（${tz.expectedHint}）偏差较大，高敏感 AI/支付风控可能检测浏览器时区指纹。'
            : 'Environment note: host timezone ($offsetStr) differs from $targetCountry (${tz.expectedHint}); strict AI/payment antifraud may inspect timezone.',
      );
    }
    if (configSnapshot != null) {
      if (!configSnapshot.tunEnabled) {
        advice.add(
          zh
              ? '当前未开启 TUN 模式（仅系统代理），部分桌面客户端/QUIC (UDP 443) 流量可能绕过代理直连；可在「护航」页一键启用防泄漏 JS 覆写阻断 QUIC。'
              : 'TUN mode is off (System Proxy only). Some desktop apps or QUIC (UDP 443) traffic may bypass proxy; enable TUN or apply QUIC block in AI Guard.',
        );
      } else if (configSnapshot.dnsEnabled && !configSnapshot.fakeIpMode) {
        advice.add(
          zh
              ? '当前 TUN 使用 Redir-Host 模式，建议切换为 Fake-IP 模式以进一步降低本机 DNS 探测延迟与泄漏概率。'
              : 'TUN is using Redir-Host DNS; Fake-IP mode reduces local DNS leak risk and latency.',
        );
      }
    }

    if (advice.isEmpty) {
      advice.add(
        zh
            ? '直连对照与代理双通道隔离良好，未发现明显 DNS 泄漏、IPv6 逃逸或环境异常。'
            : 'Dual-channel isolation looks clean; no DNS leak or IPv6 escape detected.',
      );
    }

    final hasHardLeak = dnsLeakDetected || ipv6LeakDetected;
    final hasWarn =
        !hasExitEvidence ||
        !hasDnsEvidence ||
        ipv6DirectEscapeDetected ||
        tz.mismatch ||
        (cfLoc != null && targetCountry != null && cfLoc != targetCountry);

    final level = hasHardLeak
        ? LeakRiskLevel.leak
        : hasWarn
        ? LeakRiskLevel.warning
        : LeakRiskLevel.safe;

    return LeakCheckReport(
      checkedAt: DateTime.now(),
      level: level,
      ipv4: ipv4,
      ipv6: ipv6,
      directIpv4: directIpv4,
      directIpv6: directIpv6,
      ipv4Country: ipv4Country,
      ipv6Country: ipv6Country,
      directIpv6Country: directIpv6Country,
      dnsIp: dnsIp,
      dnsGeo: dnsGeo,
      cfColo: cfColo,
      cfLoc: cfLoc,
      cfTls: cfTls,
      cfHttp: cfHttp,
      cfWarp: cfWarp,
      dnsLeakDetected: dnsLeakDetected,
      hasDnsEvidence: hasDnsEvidence,
      hasExitEvidence: hasExitEvidence,
      ipv6LeakDetected: ipv6LeakDetected,
      ipv6DirectEscapeDetected: ipv6DirectEscapeDetected,
      timezoneMismatchDetected: tz.mismatch,
      localTimezoneOffsetHours: localOffsetHours,
      expectedTimezoneHint: tz.expectedHint,
      configSnapshot: configSnapshot,
      advice: List.unmodifiable(advice),
    );
  } finally {
    if (directDioOverride == null) {
      directDio?.close(force: true);
    }
  }
}

Future<Map<String, dynamic>?> _fetchEdns(
  Dio dio,
  Duration timeout,
  CancelToken? cancelToken,
) async {
  // Unique random subdomain forces a fresh recursive DNS lookup at the active resolver.
  final nonce = _randomNonce(12);
  final fromSubdomain = await _fetchJson(
    dio,
    'https://$nonce.edns.ip-api.com/json',
    timeout,
    cancelToken,
  );
  if (fromSubdomain != null) return fromSubdomain;
  return _fetchJson(dio, 'http://edns.ip-api.com/json', timeout, cancelToken);
}

Future<String?> _lookupCountryCode(
  Dio dio,
  String ip,
  Duration timeout,
  CancelToken? cancelToken,
) async {
  final encoded = Uri.encodeComponent(ip);
  final data = await _fetchJson(
    dio,
    'https://api.country.is/$encoded',
    timeout,
    cancelToken,
  );
  return _str(data?['country'])?.toUpperCase();
}

Future<Map<String, dynamic>?> _fetchJson(
  Dio dio,
  String url,
  Duration timeout,
  CancelToken? cancelToken,
) async {
  final text = await _fetchText(dio, url, timeout, cancelToken);
  if (text == null || text.isEmpty) return null;
  try {
    final decoded = jsonDecode(text);
    return decoded is Map<String, dynamic> ? decoded : null;
  } catch (_) {
    return null;
  }
}

Future<String?> _fetchText(
  Dio dio,
  String url,
  Duration timeout,
  CancelToken? cancelToken,
) async {
  try {
    final res = await dio
        .get<String>(
          url,
          cancelToken: cancelToken,
          options: Options(
            responseType: ResponseType.plain,
            validateStatus: (_) => true,
          ),
        )
        .timeout(timeout);
    if (res.statusCode == 200) return res.data;
  } catch (_) {}
  return null;
}

Map<String, String> _parseTrace(String? body) {
  final result = <String, String>{};
  if (body == null || body.isEmpty) return result;
  for (final line in body.split('\n')) {
    final idx = line.indexOf('=');
    if (idx <= 0) continue;
    result[line.substring(0, idx).trim()] = line.substring(idx + 1).trim();
  }
  return result;
}

String _randomNonce(int length) {
  const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
  final rng = math.Random();
  return List.generate(length, (_) => chars[rng.nextInt(chars.length)]).join();
}

String? _str(Object? val) =>
    val is String && val.trim().isNotEmpty ? val.trim() : null;
