import 'package:dio/dio.dart';
import 'package:fl_clash/features/ip_insight/ip_insight.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('positive DoH control reaches the score, guard and export', () async {
    const ip = '203.0.113.5';
    final questions = <String>[];
    final dio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (request, handler) {
            final name = request.uri.queryParameters['name']!;
            questions.add(name);
            final body = switch (name) {
              '5.113.0.203.dnsbl.dronebl.org' =>
                '{"Status":0,"Answer":[{"type":1,"data":"127.0.0.2"}]}',
              '5.113.0.203.b.barracudacentral.org' =>
                '{"Status":0,"Answer":[{"type":1,"data":"127.255.255.254"}]}',
              _ => '{"Status":3}',
            };
            handler.resolve(
              Response(requestOptions: request, statusCode: 200, data: body),
            );
          },
        ),
      );
    addTearDown(dio.close);
    final dnsbl = await runDnsblCheck(dio, ip);
    expect(questions.toSet(), {
      for (final zone in verifiedDnsblZones) '5.113.0.203.${zone.zone}',
    });
    expect(dnsbl.hits.single.label, 'DroneBL');
    expect(dnsbl.queriedCount, 4);
    expect(dnsbl.failedCount, 1);
    const verdicts = [
      IpSourceVerdict(
        source: IpInsightSource.ipPure,
        status: IpSourceProbeStatus.ok,
        networkKind: IpNetworkKind.residential,
        riskScore: 0,
      ),
      IpSourceVerdict(
        source: IpInsightSource.proxyCheck,
        status: IpSourceProbeStatus.ok,
        networkKind: IpNetworkKind.residential,
        riskScore: 0,
      ),
    ];
    final report = evaluateIpInsight(ip: ip, verdicts: verdicts, dnsbl: dnsbl);
    expect(report.estimatedScore, 94);
    expect(report.breakdown.dnsblPenalty, -6);
    expect(
      evaluateAiGuard(
        report: report,
        settings: const IpInsightSettings(),
      )?.title,
      contains('DroneBL'),
    );
    final export = exportSanitizedMarkdown(report: report, serviceChecks: {});
    expect(export, contains('1/4'));
    expect(export, contains('DroneBL (127.0.0.2)'));
    expect(export, contains('1 个源未能判定'));
    expect(export, isNot(contains(ip)));

    final incomplete = evaluateIpInsight(
      ip: ip,
      verdicts: verdicts.take(1).toList(),
      dnsbl: dnsbl,
    );
    expect(incomplete.estimatedScore, isNull);
    expect(incomplete.estimatedGrade, isNull);
    expect(
      exportSanitizedMarkdown(report: incomplete, serviceChecks: {}),
      contains('证据不足'),
    );
  });

  test(
    'DNSBL falls back after refusals and reports failed zones separately',
    () async {
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (req, handler) {
              final endpoint = req.uri.host;
              final qname = req.uri.queryParameters['name'] ?? '';
              handler.resolve(
                Response<String>(
                  requestOptions: req,
                  statusCode: 200,
                  data: endpoint == 'dns.google' && qname.contains('surriel')
                      ? '{"Status":3}'
                      : '{"Status":5}',
                ),
              );
            },
          ),
        );
      final result = await runDnsblCheck(dio, '203.0.113.5');
      expect(result.queriedCount, 1);
      expect(result.failedCount, 4);
      expect(result.hitCount, 0);
      expect(result.isClean, isFalse);
      dio.close();
    },
  );

  test(
    'all failed leak probes are inconclusive and only use the routed client by default',
    () async {
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (req, handler) {
              handler.resolve(
                Response<String>(requestOptions: req, statusCode: 503),
              );
            },
          ),
        );
      final result = await runLeakCheck(dio);
      expect(result.hasDnsEvidence, isFalse);
      expect(result.hasExitEvidence, isFalse);
      expect(result.level, LeakRiskLevel.warning);
      expect(result.directIpv4, isNull);
      expect(result.directIpv6, isNull);
      dio.close();
    },
  );

  group('DoH DNSBL & Dual-channel Leak utilities', () {
    test('reverses IPv4 octets and derives /24 subnet prefix', () {
      expect(reverseIpv4('104.28.12.99'), '99.12.28.104');
      expect(ipv4Subnet24('104.28.12.99'), '104.28.12.0/24');
      expect(reverseIpv4('2001:db8::1'), isNull);
      expect(ipv4Subnet24('2001:db8::1'), isNull);
    });

    test(
      'parseDnsblAnswer detects real listings and rejects 127.255.255.* refusal codes',
      () {
        final clean = parseDnsblAnswer({'Status': 3});
        expect(clean.listed, isFalse);
        expect(clean.error, isFalse);

        final listed = parseDnsblAnswer({
          'Status': 0,
          'Answer': [
            {'type': 1, 'data': '127.0.0.2'},
          ],
        });
        expect(listed.listed, isTrue);
        expect(listed.returnCode, '127.0.0.2');
        expect(listed.error, isFalse);

        // Spamhaus open-resolver query-refused code MUST NOT trigger false positive!
        final spamhausRefused = parseDnsblAnswer({
          'Status': 0,
          'Answer': [
            {'type': 1, 'data': '127.255.255.254'},
          ],
        });
        expect(spamhausRefused.listed, isFalse);
        expect(spamhausRefused.error, isTrue);
        expect(
          parseDnsblAnswer({'Status': 0, 'Answer': 'not a list'}).error,
          isTrue,
        );
        expect(
          parseDnsblAnswer({
            'Status': 0,
            'Answer': [
              {'type': 5, 'data': 'unresolved.example.'},
            ],
          }).error,
          isTrue,
        );
      },
    );

    test(
      'isDomesticChinaDns recognizes AliDNS, DNSPod, Tencent, 114DNS and China ISPs',
      () {
        expect(isDomesticChinaDns('China - AliDNS Public'), isTrue);
        expect(isDomesticChinaDns('DNSPod / Tencent Cloud'), isTrue);
        expect(isDomesticChinaDns('114DNS Nanjing'), isTrue);
        expect(isDomesticChinaDns('China Telecom Guangdong'), isTrue);
        expect(
          isDomesticChinaDns('United States - Cloudflare San Jose'),
          isFalse,
        );
        expect(isDomesticChinaDns('Japan - Google Public DNS'), isFalse);
      },
    );

    test(
      'checkTimezoneDrift flags large offset gaps while allowing local matches',
      () {
        final usDrift = checkTimezoneDrift(8, 'US');
        expect(usDrift.mismatch, isTrue);
        expect(usDrift.expectedHint, isNotNull);

        final jpMatch = checkTimezoneDrift(8, 'JP');
        expect(jpMatch.mismatch, isFalse);

        final sgMatch = checkTimezoneDrift(8, 'SG');
        expect(sgMatch.mismatch, isFalse);
      },
    );
  });
}
