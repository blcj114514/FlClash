import 'package:fl_clash/common/javascript.dart';
import 'package:fl_clash/features/ip_insight/ip_insight.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

import '../../plugins/code_forge/support.dart' show initEditorNative;

void main() {
  test(
    'native QuickJS preserves an async user transform and adds the guard',
    () async {
      await initEditorNative();
      final script = wrapExistingScriptWithAiGuard(
        'async function main(config) { return {...config, "mixed-port": 7899}; }',
        nodes: ['selected'],
      );
      final result = await handleEvaluate(script, {
        'rules': ['MATCH,DIRECT'],
      });
      expect(result['mixed-port'], 7899);
      expect((result['rules'] as List).last, 'MATCH,DIRECT');
      expect((result['proxy-groups'] as List).first['proxies'], ['selected']);
      await expectLater(
        handleEvaluate(
          wrapExistingScriptWithAiGuard(
            'const main = (config) => config;',
            nodes: ['selected'],
          ),
          {},
        ),
        throwsA(anything),
      );
    },
  );
  test(
    'native QuickJS runs a migrated guard and its reverted user script',
    () async {
      await initEditorNative();
      const original =
          'function main(config) { return {...config, "mixed-port": 7899}; }  ';
      const legacy =
          '''$original

$aiGuardBlockStart
(function () {
  const __ipInsightPrevMain = typeof main === 'function' ? main : null;
  const __ipInsightWrappedMain = function (config) {
    return { ...__ipInsightPrevMain(config), legacy: true };
  };
  try {
    main = __ipInsightWrappedMain;
  } catch (_) {}
  globalThis.main = __ipInsightWrappedMain;
})();
$aiGuardBlockEnd
''';
      expect((await handleEvaluate(legacy, {}))['legacy'], isTrue);
      final migrated = wrapExistingScriptWithAiGuard(
        legacy,
        nodes: ['selected'],
      );
      final applied = await handleEvaluate(migrated, {});
      expect(applied['legacy'], isNull);
      expect(applied['proxy-groups'], isNotEmpty);
      final reverted = stripAiGuardBlock(migrated);
      expect(reverted, original);
      expect(await handleEvaluate(reverted, {}), {
        'mixed-port': 7899,
        'proxy-providers': {},
      });
    },
  );
  group('AI Guard JS Override, Non-Destructive Wrapping & Alerts', () {
    test(
      'wrapExistingScriptWithAiGuard preserves user code, is idempotent, and strips cleanly',
      () {
        const userScript = '''
function main(config) {
  config['mixed-port'] = 7899;
  return config;
}
''';
        final wrappedOnce = wrapExistingScriptWithAiGuard(
          userScript,
          nodes: const ['US-Home-1', 'JP-Clean-2'],
          includeLeakHardening: true,
        );
        expect(hasAiGuardBlock(wrappedOnce), isTrue);
        expect(wrappedOnce, contains("config['mixed-port'] = 7899;"));
        expect(wrappedOnce, contains('US-Home-1'));
        expect(
          wrappedOnce,
          contains('AND,((NETWORK,UDP),(DST-PORT,443)),REJECT'),
        );
        expect(wrappedOnce, contains('fake-ip-filter'));

        // Idempotent re-wrap updates node list without duplicating blocks
        final wrappedTwice = wrapExistingScriptWithAiGuard(
          wrappedOnce,
          nodes: const ['SG-Home-3'],
          includeLeakHardening: false,
        );
        expect(aiGuardBlockStart.allMatches(wrappedTwice).length, 1);
        expect(wrappedTwice, contains('SG-Home-3'));
        expect(wrappedTwice, isNot(contains('US-Home-1')));

        // Clean byte-for-byte restore of original user code
        final restored = stripAiGuardBlock(wrappedTwice);
        expect(restored, userScript);
        expect(hasAiGuardBlock(restored), isFalse);
      },
    );

    test(
      'evaluateAiGuard detects ChatGPT PoW degradation, Google CN redirect, and respects locale',
      () {
        const settings = IpInsightSettings(
          guardEnabled: true,
          guardMinScore: 60,
        );
        final cleanReport = evaluateIpInsight(
          ip: '73.162.40.12',
          verdicts: const [
            IpSourceVerdict(
              source: IpInsightSource.ipPure,
              status: IpSourceProbeStatus.ok,
              networkKind: IpNetworkKind.residential,
              riskScore: 4,
              countryCode: 'US',
            ),
          ],
        );

        final degradedRisk = AiRiskReport(
          chatGpt: const ChatGptRisk(
            status: ChatGptRiskStatus.degraded,
            powRequired: true,
            powDifficulty: '000032',
            powDifficultyRank: 1,
          ),
          claude: const ClaudeRisk(status: 'available', region: 'US'),
          google: const GoogleRedirectRisk(),
          devServices: const [],
          checkedAt: DateTime(2026, 11, 25),
        );
        final enAlert = evaluateAiGuard(
          report: cleanReport,
          settings: settings,
          aiRisk: degradedRisk,
          zh: false,
        );
        expect(enAlert, isNotNull);
        expect(enAlert!.title, contains('ChatGPT silent degradation'));
        expect(enAlert.title, contains('000032'));

        final cnRisk = AiRiskReport(
          chatGpt: const ChatGptRisk(status: ChatGptRiskStatus.full),
          claude: const ClaudeRisk(status: 'available', region: 'US'),
          google: const GoogleRedirectRisk(
            redirectedToCn: true,
            exitCountry: 'US',
            youtubeRegion: 'HK',
            detail: 'YouTube=HK',
          ),
          devServices: const [],
          checkedAt: DateTime(2026, 11, 25),
        );
        final cnAlert = evaluateAiGuard(
          report: cleanReport,
          settings: settings,
          aiRisk: cnRisk,
          zh: true,
        );
        expect(cnAlert, isNotNull);
        expect(cnAlert!.title, contains('送中'));
      },
    );

    test(
      'exportSanitizedMarkdown includes risk matrix, AI PoW, DNSBL and masked IP',
      () {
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
            ),
          ],
        );
        final md = exportSanitizedMarkdown(
          report: report,
          serviceChecks: const {},
          aiRisk: AiRiskReport(
            chatGpt: const ChatGptRisk(
              status: ChatGptRiskStatus.full,
              powDifficulty: '06286c',
            ),
            claude: const ClaudeRisk(
              status: 'available',
              region: 'US',
              httpStatus: 401,
            ),
            google: const GoogleRedirectRisk(
              exitCountry: 'US',
              youtubeRegion: 'US',
            ),
            devServices: const [
              AiDevServiceRisk(
                id: 'openai-api',
                status: 'available',
                delayMs: 95,
              ),
            ],
            checkedAt: DateTime(2026, 11, 25),
          ),
          maskIp: true,
        );

        expect(md, contains('73.162.*.*'));
        expect(md, isNot(contains('73.162.40.12')));
        expect(md, contains('06286c'));
        expect(md, contains('多库风险因子横向对比矩阵'));
        expect(md, contains('OpenAI API'));
      },
    );

    test('generateCleanGroupYaml exports done nodes cleanly', () {
      final yaml = generateCleanGroupYaml(const [
        NodeScanResult(
          nodeName: 'US-Resi-01',
          status: NodeScanStatus.done,
          score: 94,
        ),
        NodeScanResult(nodeName: 'Failed-Node', status: NodeScanStatus.failed),
      ]);
      expect(yaml, contains('US-Resi-01'));
      expect(yaml, isNot(contains('Failed-Node')));
    });
  });

  test(
    'AI guard preserves CRLF, trailing whitespace, and unrelated marker text',
    () {
      const user =
          '// $aiGuardBlockStart\r\n// $aiGuardBlockEnd\r\nfunction main(config) { return config; }  \r\n';
      expect(hasAiGuardBlock(user), isFalse);
      final wrapped = wrapExistingScriptWithAiGuard(user, nodes: ['example']);
      expect(stripAiGuardBlock(wrapped), user);
      expect(
        stripAiGuardBlock('$wrapped// extra user code'),
        '$wrapped// extra user code',
      );
    },
  );

  test(
    'YAML exports preserve node and group names and never fall back to DIRECT',
    () {
      const name = 'C:\\proxy "quoted"\nnext line';
      final yaml = loadYaml(
        generateCleanGroupYaml(const [
          NodeScanResult(nodeName: name, status: NodeScanStatus.done),
        ], groupName: name),
      );
      expect(yaml['proxy-groups'][0]['name'], name);
      expect(yaml['proxy-groups'][0]['proxies'], [name]);
      expect(generateCleanGroupYaml(const []), isNot(contains('DIRECT')));
    },
  );

  test('full AI filter excludes missing, failed or challenged deep probes', () {
    NodeScanResult result(ChatGptRiskStatus? risk) => NodeScanResult(
      nodeName: 'node',
      status: NodeScanStatus.done,
      aiAvailable: 3,
      chatGptRiskStatus: risk,
    );
    for (final status in [null, ...ChatGptRiskStatus.values]) {
      expect(
        result(status).isFullTrustAi,
        status == ChatGptRiskStatus.full,
        reason: '$status',
      );
    }
  });
}
