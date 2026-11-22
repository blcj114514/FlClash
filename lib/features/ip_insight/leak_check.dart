import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

enum LeakRiskLevel { safe, warning, leak }

@immutable
class LeakCheckReport {
  const LeakCheckReport({
    required this.checkedAt,
    required this.level,
    this.ipv4,
    this.ipv6,
    this.ipv4Country,
    this.ipv6Country,
    this.dnsIp,
    this.dnsGeo,
    this.cfColo,
    this.cfLoc,
    this.cfTls,
    this.cfHttp,
    this.cfWarp,
    this.dnsLeakDetected = false,
    this.ipv6LeakDetected = false,
    this.advice = const [],
  });

  final DateTime checkedAt;
  final LeakRiskLevel level;
  final String? ipv4;
  final String? ipv6;
  final String? ipv4Country;
  final String? ipv6Country;
  final String? dnsIp;
  final String? dnsGeo;
  final String? cfColo;
  final String? cfLoc;
  final String? cfTls;
  final String? cfHttp;
  final String? cfWarp;
  final bool dnsLeakDetected;
  final bool ipv6LeakDetected;
  final List<String> advice;
}

/// Evaluates DNS leak, IPv4/IPv6 dual-stack consistency, and Cloudflare edge
/// landing telemetry through the active proxy route.
Future<LeakCheckReport> runLeakCheck(
  Dio dio, {
  String? expectedCountryCode,
  bool zh = true,
  Duration timeout = const Duration(seconds: 7),
  CancelToken? cancelToken,
}) async {
  final results = await Future.wait([
    _fetchJson(dio, 'https://api4.ipify.org?format=json', timeout, cancelToken),
    _fetchJson(dio, 'https://api6.ipify.org?format=json', timeout, cancelToken),
    _fetchEdns(dio, timeout, cancelToken),
    _fetchText(dio, 'https://www.cloudflare.com/cdn-cgi/trace', timeout, cancelToken),
  ]);

  final ipv4Json = results[0] as Map<String, dynamic>?;
  final ipv6Json = results[1] as Map<String, dynamic>?;
  final ednsJson = results[2] as Map<String, dynamic>?;
  final traceText = results[3] as String?;

  final ipv4 = _str(ipv4Json?['ip']);
  final ipv6 = _str(ipv6Json?['ip']);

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

  // Determine IPv4 & IPv6 geo countries when both stacks respond.
  final countryChecks = await Future.wait([
    if (ipv4 != null) _lookupCountryCode(dio, ipv4, timeout, cancelToken) else Future<String?>.value(null),
    if (ipv6 != null) _lookupCountryCode(dio, ipv6, timeout, cancelToken) else Future<String?>.value(null),
  ]);
  final ipv4Country = countryChecks[0] ?? expectedCountryCode?.toUpperCase() ?? cfLoc;
  final ipv6Country = countryChecks[1];

  final targetCountry = (expectedCountryCode ?? ipv4Country ?? cfLoc)?.toUpperCase();

  // Detect DNS leak: exit is outside CN while DNS resolver resolves inside China.
  final dnsGeoLower = (dnsGeo ?? '').toLowerCase();
  final dnsLooksChina =
      dnsGeoLower.contains('china') ||
      dnsGeoLower.contains('beijing') ||
      dnsGeoLower.contains('shanghai') ||
      dnsGeoLower.contains('guangdong') ||
      dnsGeoLower.contains('chinanet') ||
      dnsGeoLower.contains('cmnet') ||
      dnsGeoLower.contains('unicom');
  final dnsLeakDetected =
      targetCountry != null &&
      targetCountry != 'CN' &&
      dnsLooksChina;

  // Detect IPv6 direct leak: IPv4 exits through proxy country while IPv6 exits in a different country (especially CN).
  final ipv6LeakDetected =
      ipv4Country != null &&
      ipv6Country != null &&
      ipv4Country != ipv6Country &&
      (ipv6Country == 'CN' || (targetCountry != null && ipv6Country != targetCountry));

  final advice = <String>[];
  if (dnsLeakDetected) {
    advice.add(
      zh
          ? '检测到 DNS 出口归属国内运营商（$dnsGeo），建议开启 Fake-IP 或将代理 DNS 切换为 DoH/DoT 并关闭直连解析。'
          : 'DNS resolver appears to leak to local ISP ($dnsGeo). Enable Fake-IP or proxy-routed DoH/DoT.',
    );
  }
  if (ipv6LeakDetected) {
    advice.add(
      zh
          ? '检测到 IPv4 ($ipv4Country) 与 IPv6 ($ipv6Country) 出口国家不一致，存在 IPv6 直连泄密风险，建议在网络设置关闭直连 IPv6 或启用 IPv6 代理接管。'
          : 'IPv4 ($ipv4Country) and IPv6 ($ipv6Country) exit countries differ. Disable direct IPv6 or route IPv6 via proxy.',
    );
  }
  if (cfLoc != null && targetCountry != null && cfLoc != targetCountry) {
    advice.add(
      zh
          ? 'Cloudflare 识别出口为 $cfLoc（机房 ${cfColo ?? '--'}），与节点标注地区 $targetCountry 存在差异，可能存在 CDN 路由漂移。'
          : 'Cloudflare sees region $cfLoc (colo ${cfColo ?? '--'}) vs expected $targetCountry.',
    );
  }
  if (advice.isEmpty) {
    advice.add(
      zh
          ? '未发现明显 DNS 泄漏或 IPv6 双栈串线，当前代理隧道隔离良好。'
          : 'No DNS or IPv6 dual-stack leak detected; tunnel isolation looks clean.',
    );
  }

  final level = (dnsLeakDetected || ipv6LeakDetected)
      ? LeakRiskLevel.leak
      : (cfLoc != null && targetCountry != null && cfLoc != targetCountry)
      ? LeakRiskLevel.warning
      : LeakRiskLevel.safe;

  return LeakCheckReport(
    checkedAt: DateTime.now(),
    level: level,
    ipv4: ipv4,
    ipv6: ipv6,
    ipv4Country: ipv4Country,
    ipv6Country: ipv6Country,
    dnsIp: dnsIp,
    dnsGeo: dnsGeo,
    cfColo: cfColo,
    cfLoc: cfLoc,
    cfTls: cfTls,
    cfHttp: cfHttp,
    cfWarp: cfWarp,
    dnsLeakDetected: dnsLeakDetected,
    ipv6LeakDetected: ipv6LeakDetected,
    advice: List.unmodifiable(advice),
  );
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
