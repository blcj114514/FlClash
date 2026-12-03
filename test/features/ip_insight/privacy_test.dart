import 'dart:convert';

import 'package:fl_clash/common/service_probe.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:fl_clash/core/interface.dart';
import 'package:fl_clash/features/ip_insight/ip_insight.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/providers/core.dart';
import 'package:fl_clash/providers/outbound_ip.dart';
import 'package:fl_clash/providers/routed_probe.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:riverpod/riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Core extends Mock implements CoreHandlerInterface {}

class _Outbound extends OutboundIpProbe {
  @override
  RoutedProbeState<String, IpInfo> build() => const RoutedProbeState();

  void setIp(String ip) {
    state = RoutedProbeState({
      routedOutbound: ProbeEntry(
        phase: ProbePhase.fresh,
        value: IpInfo(ip: ip, countryCode: 'US'),
      ),
    });
  }

  @override
  void refresh(Iterable<String> targets) {
    throw StateError('An outbound refresh was attempted');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('pre-consent settings migrate without enabling probes', () async {
    final legacy = IpInsightSettings.fromJson({
      'guardEnabled': false,
      'guardMinScore': 65,
      'cellularDataSaver': false,
      'deployedGuardScriptId': 17,
      'customProbes': <Object>[],
    });
    expect(legacy.diagnosticsEnabled, isFalse);
    expect(legacy.guardEnabled, isFalse);
    expect(legacy.guardMinScore, 65);
    expect(legacy.cellularDataSaver, isFalse);
    expect(legacy.deployedGuardScriptId, 17);
    expect(legacy.customProbes, isEmpty);

    SharedPreferences.setMockInitialValues({});
    final store = IpInsightSettingsStore();
    await store.save(legacy.copyWith(diagnosticsEnabled: true));
    expect((await IpInsightSettingsStore().load()).diagnosticsEnabled, isTrue);
    await store.save(legacy);
    expect((await IpInsightSettingsStore().load()).diagnosticsEnabled, isFalse);
    expect(
      IpInsightSettings.fromJson({
        'diagnosticsEnabled': 'true',
      }).diagnosticsEnabled,
      isFalse,
    );
  });

  test(
    'disabled diagnostics entry points never reach Core or refresh IP',
    () async {
      for (final routeReady in [true, false]) {
        SharedPreferences.setMockInitialValues({});
        final core = _Core();
        final container = ProviderContainer(
          overrides: [
            coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
            outboundIpProbeProvider.overrideWith(_Outbound.new),
            ipInsightRouteReadyProvider.overrideWithValue(routeReady),
          ],
        );
        addTearDown(container.dispose);
        final controller = container.read(ipInsightProvider.notifier);
        if (!routeReady) {
          await container
              .read(ipInsightSettingsProvider.notifier)
              .update((s) => s.copyWith(diagnosticsEnabled: true));
        }
        await controller.runFullCheckup();
        await controller.runAiRiskDiagnostics();
        await controller.runLeakDiagnostics(includeDirectBaseline: true);
        await controller.runCustomProbesNow();
        await controller.runLinkDiagnostics();
        controller.refreshServices(ToolCategory.allTargets);
        verifyZeroInteractions(core);
      }
    },
  );

  test(
    'consent and an exit IP change only restore a local cached report',
    () async {
      const ip = '203.0.113.5';
      final cached = evaluateIpInsight(ip: ip, verdicts: const []);
      SharedPreferences.setMockInitialValues({
        'flclash_ip_insight_report_cache_v4': jsonEncode({
          IpInsightEvaluator.buildCacheKey(ip): cached.toJson(),
        }),
      });
      final core = _Core();
      final container = ProviderContainer(
        overrides: [
          coreHandlerProvider.overrideWithValue(CoreController.scoped(core)),
          outboundIpProbeProvider.overrideWith(_Outbound.new),
          ipInsightRouteReadyProvider.overrideWithValue(true),
        ],
      );
      addTearDown(container.dispose);
      container.listen(ipInsightProvider, (_, _) {});
      final outbound =
          container.read(outboundIpProbeProvider.notifier) as _Outbound;
      final settings = container.read(ipInsightSettingsProvider.notifier);
      await settings.update((s) => s.copyWith(diagnosticsEnabled: true));
      outbound.setIp(ip);
      await pumpEventQueue();
      expect(container.read(ipInsightProvider).report?.fromCache, isTrue);
      expect(container.read(ipInsightProvider).isEvaluating, isFalse);

      outbound.setIp('203.0.113.10');
      await pumpEventQueue();
      expect(container.read(ipInsightProvider).report, isNull);
      expect(container.read(ipInsightProvider).isEvaluating, isFalse);

      await settings.update((s) => s.copyWith(diagnosticsEnabled: false));
      outbound.setIp(ip);
      await pumpEventQueue();
      expect(container.read(ipInsightProvider).report, isNull);
      verifyZeroInteractions(core);
    },
  );
}
