import 'package:fl_clash/features/ip_insight/ip_insight.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('evaluateIpInsight', () {
    test('scores clean native residential IP as pristine (85-100)', () {
      final report = evaluateIpInsight(
        ip: '73.162.40.12',
        verdicts: const [
          IpSourceVerdict(
            source: IpInsightSource.ipPure,
            status: IpSourceProbeStatus.ok,
            networkKind: IpNetworkKind.residential,
            isBroadcast: false,
            riskScore: 4,
            countryCode: 'US',
            countryName: 'United States',
            city: 'San Jose',
            asn: 7922,
            organization: 'Comcast Cable Communications',
          ),
          IpSourceVerdict(
            source: IpInsightSource.proxyCheck,
            status: IpSourceProbeStatus.ok,
            networkKind: IpNetworkKind.residential,
            riskScore: 0,
            countryCode: 'US',
          ),
          IpSourceVerdict(
            source: IpInsightSource.ipLocate,
            status: IpSourceProbeStatus.ok,
            networkKind: IpNetworkKind.residential,
            isBroadcast: false,
            countryCode: 'US',
            asnCountryCode: 'US',
          ),
          IpSourceVerdict(
            source: IpInsightSource.scamalytics,
            status: IpSourceProbeStatus.ok,
            riskScore: 2,
          ),
        ],
      );

      expect(report.networkKind, IpNetworkKind.residential);
      expect(report.broadcastKind, IpBroadcastKind.nativeIp);
      expect(report.grade, IpPurityGrade.pristine);
      expect(report.score, greaterThanOrEqualTo(95));
      expect(report.flags.hasAny, isFalse);
      expect(report.isIpv6, isFalse);
    });

    test('detects broadcast datacenter IP as moderate', () {
      final report = evaluateIpInsight(
        ip: '31.56.228.147',
        verdicts: const [
          IpSourceVerdict(
            source: IpInsightSource.ipPure,
            status: IpSourceProbeStatus.ok,
            networkKind: IpNetworkKind.hosting,
            isBroadcast: true,
            isHosting: true,
            riskScore: 40,
            countryCode: 'FR',
          ),
          IpSourceVerdict(
            source: IpInsightSource.proxyCheck,
            status: IpSourceProbeStatus.ok,
            networkKind: IpNetworkKind.hosting,
            isHosting: true,
            riskScore: 33,
            countryCode: 'FR',
          ),
          IpSourceVerdict(
            source: IpInsightSource.ipLocate,
            status: IpSourceProbeStatus.ok,
            networkKind: IpNetworkKind.hosting,
            isBroadcast: true,
            isHosting: true,
            countryCode: 'FR',
            asnCountryCode: 'HK',
          ),
        ],
      );

      expect(report.networkKind, IpNetworkKind.hosting);
      expect(report.broadcastKind, IpBroadcastKind.broadcast);
      expect(report.grade, IpPurityGrade.moderate);
      expect(report.score, inInclusiveRange(50, 69));
    });

    test('penalizes abusive Tor/proxy node into severe tier', () {
      final report = evaluateIpInsight(
        ip: '185.220.101.4',
        verdicts: const [
          IpSourceVerdict(
            source: IpInsightSource.ipPure,
            status: IpSourceProbeStatus.ok,
            networkKind: IpNetworkKind.hosting,
            isHosting: true,
            isBroadcast: true,
            riskScore: 92,
            countryCode: 'DE',
          ),
          IpSourceVerdict(
            source: IpInsightSource.proxyCheck,
            status: IpSourceProbeStatus.ok,
            networkKind: IpNetworkKind.hosting,
            isHosting: true,
            isTor: true,
            isProxy: true,
            riskScore: 95,
          ),
          IpSourceVerdict(
            source: IpInsightSource.ipLocate,
            status: IpSourceProbeStatus.ok,
            networkKind: IpNetworkKind.hosting,
            isHosting: true,
            isAbuser: true,
            isTor: true,
          ),
        ],
      );

      expect(report.grade, IpPurityGrade.severe);
      expect(report.score, lessThan(30));
      expect(report.flags.isTor, isTrue);
      expect(report.flags.isAbuser, isTrue);
    });

    test('AI Guard triggers on restricted region, low score, and drift', () {
      const settings = IpInsightSettings(guardEnabled: true, guardMinScore: 65);

      final hkReport = evaluateIpInsight(
        ip: '1.2.3.4',
        verdicts: const [
          IpSourceVerdict(
            source: IpInsightSource.ipPure,
            status: IpSourceProbeStatus.ok,
            networkKind: IpNetworkKind.residential,
            riskScore: 5,
            countryCode: 'HK',
          ),
        ],
      );
      final hkAlert = evaluateAiGuard(report: hkReport, settings: settings);
      expect(hkAlert, isNotNull);
      expect(hkAlert!.severity, AiGuardSeverity.critical);

      final jpReport = evaluateIpInsight(
        ip: '5.6.7.8',
        verdicts: const [
          IpSourceVerdict(
            source: IpInsightSource.ipPure,
            status: IpSourceProbeStatus.ok,
            networkKind: IpNetworkKind.residential,
            riskScore: 5,
            countryCode: 'JP',
          ),
        ],
      );
      final driftAlert = evaluateAiGuard(
        report: jpReport,
        settings: settings,
        previousIp: '73.162.40.12',
        previousCountry: 'US',
      );
      expect(driftAlert, isNotNull);
      expect(driftAlert!.severity, AiGuardSeverity.warning);
    });

    test('maskIpAddress masks IPv4 and IPv6 safely', () {
      expect(maskIpAddress('73.162.40.12'), '73.162.*.*');
      expect(
        maskIpAddress('2409:8a5c:1a72:1190:f1fb:fafc:72d1:a0f7'),
        '2409:8a5c:1a72:*:*:*:*',
      );
    });

    test('buildNodeHealthRankings sorts nodes and computes peak-hour averages', () {
      final now = DateTime(2026, 11, 22, 21, 30);
      final rankings = buildNodeHealthRankings([
        IpCheckHistoryEntry(
          timestamp: now,
          nodeName: 'US-Clean',
          ip: '73.162.40.12',
          score: 96,
          grade: IpPurityGrade.pristine,
          networkKind: IpNetworkKind.residential,
          broadcastKind: IpBroadcastKind.nativeIp,
          aiAvailable: 6,
          aiTotal: 6,
          isPeakHour: true,
        ),
        IpCheckHistoryEntry(
          timestamp: now,
          nodeName: 'SG-VPS',
          ip: '128.199.184.21',
          score: 54,
          grade: IpPurityGrade.moderate,
          networkKind: IpNetworkKind.hosting,
          broadcastKind: IpBroadcastKind.broadcast,
          aiAvailable: 3,
          aiTotal: 6,
          isPeakHour: true,
        ),
      ]);

      expect(rankings.first.nodeName, 'US-Clean');
      expect(rankings.first.peakAvgScore, 96);
      expect(rankings.last.nodeName, 'SG-VPS');
    });
  });
}
