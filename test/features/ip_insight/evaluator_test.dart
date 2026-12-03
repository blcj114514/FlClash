import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:fl_clash/features/ip_insight/ip_insight.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test(
    'batch results and live route penalties do not poison the full cache',
    () async {
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (req, handler) {
              handler.resolve(
                Response<String>(
                  requestOptions: req,
                  statusCode: 200,
                  data: req.uri.host == 'my.ippure.com'
                      ? '{"ip":"203.0.113.5","countryCode":"US","isResidential":true,"fraudScore":4}'
                      : '{"Status":3}',
                ),
              );
            },
          ),
        );
      final evaluator = IpInsightEvaluator(enableDiskCache: false);
      const ip = '203.0.113.5';
      final batch = await evaluator.evaluate(dio, ip, includeDnsbl: false);
      expect(batch.dnsbl, isNull);
      expect(evaluator.cached(ip), isNull);
      final full = await evaluator.evaluate(dio, ip);
      expect(full.dnsbl?.queriedCount, 5);
      expect(
        evaluator
            .applyGoogleRedirectStatus(full, googleRedirectedToCn: true)
            .googleRedirectedToCn,
        isTrue,
      );
      expect(evaluator.cached(ip)?.googleRedirectedToCn, isFalse);
      expect(
        (await evaluator.evaluate(dio, ip, includeDnsbl: false)).dnsbl,
        isNull,
      );
      dio.close();
    },
  );

  test('concurrent readers await the same persisted cache load', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const ip = '203.0.113.5';
    final report = evaluateIpInsight(ip: ip, verdicts: const []);
    SharedPreferences.setMockInitialValues({
      'flclash_ip_insight_report_cache_v4':
          '{"${IpInsightEvaluator.buildCacheKey(ip)}":${jsonEncode(report.toJson())}}',
    });
    final dio = Dio();
    final evaluator = IpInsightEvaluator();
    final results = await Future.wait([
      evaluator.evaluate(dio, ip),
      evaluator.evaluate(dio, ip),
    ]);
    expect(results.every((r) => r.fromCache), isTrue);
    dio.close();
  });

  group('IpInsightEvaluator parsers & cache key', () {
    test(
      'IPPure isResidential=false does not forcibly label IP as hosting',
      () {
        const body = '''
      {
        "ip": "203.0.113.5",
        "countryCode": "US",
        "country": "United States",
        "city": "Los Angeles",
        "asn": 15169,
        "asOrganization": "Example Business ISP",
        "isResidential": false,
        "isBroadcast": false,
        "fraudScore": 12
      }
      ''';
        final verdict = parseIpInsightSourceForTest(
          IpInsightSource.ipPure,
          '203.0.113.5',
          body,
        );

        expect(verdict.succeeded, isTrue);
        expect(verdict.networkKind, IpNetworkKind.unknown);
        expect(verdict.isHosting, isFalse);
        expect(verdict.isBroadcast, isFalse);
        expect(verdict.riskScore, 12);
      },
    );

    test('IPPure rejects mismatched exit IP cleanly', () {
      const body = '{"ip": "1.1.1.1", "isResidential": true, "fraudScore": 5}';
      final verdict = parseIpInsightSourceForTest(
        IpInsightSource.ipPure,
        '8.8.8.8',
        body,
      );
      expect(verdict.status, IpSourceProbeStatus.failed);
      expect(verdict.note, contains('IP mismatch'));
    });

    test('cache keys isolate BYOK API key changes', () {
      final k1 = IpInsightEvaluator.buildCacheKey('1.2.3.4');
      final k2 = IpInsightEvaluator.buildCacheKey(
        '1.2.3.4',
        abuseIpDbKey: 'key_alpha',
      );
      final k3 = IpInsightEvaluator.buildCacheKey(
        '1.2.3.4',
        abuseIpDbKey: 'key_beta',
      );
      expect(k1, isNot(equals(k2)));
      expect(k2, isNot(equals(k3)));
    });

    test('ProxyCheck & ipapi.is preserve Business and Mobile types', () {
      const proxyCheckJson = '''
      {
        "status": "ok",
        "198.51.100.7": {
          "network": {"type": "Business", "asn": "AS1234", "organisation": "Corp Fiber"},
          "location": {"country_code": "JP", "country_name": "Japan", "city_name": "Tokyo"},
          "detections": {"risk": 14, "proxy": false, "vpn": false, "tor": false, "hosting": false}
        }
      }
      ''';
      final pc = parseIpInsightSourceForTest(
        IpInsightSource.proxyCheck,
        '198.51.100.7',
        proxyCheckJson,
      );
      expect(pc.networkKind, IpNetworkKind.business);
      expect(pc.riskScore, 14);

      const ipApiIsJson = '''
      {
        "is_datacenter": false,
        "is_mobile": true,
        "is_proxy": false,
        "company": {"name": "NTT Docomo", "type": "isp"}
      }
      ''';
      final mobile = parseIpInsightSourceForTest(
        IpInsightSource.ipApiIs,
        '198.51.100.8',
        ipApiIsJson,
      );
      expect(mobile.networkKind, IpNetworkKind.mobile);
      expect(mobile.isMobile, isTrue);
    });

    test('parseCoreUdpNatResult maps all Go Core STUN outcomes accurately', () {
      final cone = parseCoreUdpNatResult({
        'nat-type': 'cone',
        'mapped-address-1': '1.2.3.4:40000',
        'mapped-address-2': '1.2.3.4:40000',
        'chains': ['US-Proxy'],
      });
      expect(cone.type, NatType.fullOrCone);
      expect(cone.viaProxy, isTrue);
      expect(cone.chains, ['US-Proxy']);

      final single = parseCoreUdpNatResult({'nat-type': 'single-server'});
      expect(single.type, NatType.singleServer);

      final unsupported = parseCoreUdpNatResult({
        'nat-type': 'udp-unsupported',
      });
      expect(unsupported.type, NatType.udpUnsupported);
    });

    test('coalesces concurrent evaluations for the same IP', () async {
      var ipPureCalls = 0;
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (req, handler) {
              if (req.uri.host == 'my.ippure.com') {
                ipPureCalls++;
                Future<void>.delayed(const Duration(milliseconds: 25)).then((_) {
                  handler.resolve(
                    Response<String>(
                      requestOptions: req,
                      statusCode: 200,
                      data:
                          '{"ip":"203.0.113.9","countryCode":"US","isResidential":true,"fraudScore":3}',
                    ),
                  );
                });
                return;
              }
              handler.resolve(
                Response<String>(
                  requestOptions: req,
                  statusCode: 200,
                  data: '{"Status":3}',
                ),
              );
            },
          ),
        );
      final evaluator = IpInsightEvaluator(enableDiskCache: false);
      final results = await Future.wait([
        evaluator.evaluate(dio, '203.0.113.9', includeDnsbl: false),
        evaluator.evaluate(dio, '203.0.113.9', includeDnsbl: false),
      ]);
      expect(ipPureCalls, 1);
      expect(results[0].ip, '203.0.113.9');
      expect(results[1].ip, '203.0.113.9');
      dio.close();
    });
  });
}
