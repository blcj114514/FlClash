import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/service_probe.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/providers/outbound_ip.dart';
import 'package:fl_clash/providers/providers.dart';
import 'package:fl_clash/providers/routed_probe.dart';
import 'package:fl_clash/providers/service_status.dart';
import 'package:fl_clash/widgets/widgets.dart' show BannerLevel;
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'ai_guard.dart';
import 'batch_scanner.dart';
import 'evaluator.dart';
import 'history_store.dart';
import 'leak_check.dart';
import 'link_health.dart';
import 'models.dart';
import 'report_exporter.dart';
import 'settings.dart';

@immutable
class IpInsightState {
  const IpInsightState({
    this.ip,
    this.report,
    this.isEvaluating = false,
    this.aiRisk,
    this.isCheckingAiRisk = false,
    this.leakReport,
    this.isCheckingLeak = false,
    this.linkReport,
    this.isCheckingLink = false,
    this.customResults = const [],
    this.isCheckingCustom = false,
    this.guardEvents = const [],
    this.onCellular = false,
    this.error,
  });

  final String? ip;
  final IpInsightReport? report;
  final bool isEvaluating;
  final AiRiskReport? aiRisk;
  final bool isCheckingAiRisk;
  final LeakCheckReport? leakReport;
  final bool isCheckingLeak;
  final LinkHealthReport? linkReport;
  final bool isCheckingLink;
  final List<CustomProbeResult> customResults;
  final bool isCheckingCustom;
  final List<AiGuardEvent> guardEvents;
  final bool onCellular;
  final String? error;

  IpInsightState copyWith({
    String? ip,
    IpInsightReport? report,
    bool clearReport = false,
    bool? isEvaluating,
    AiRiskReport? aiRisk,
    bool clearAiRisk = false,
    bool? isCheckingAiRisk,
    LeakCheckReport? leakReport,
    bool? isCheckingLeak,
    LinkHealthReport? linkReport,
    bool? isCheckingLink,
    List<CustomProbeResult>? customResults,
    bool? isCheckingCustom,
    List<AiGuardEvent>? guardEvents,
    bool? onCellular,
    String? error,
    bool clearError = false,
  }) {
    return IpInsightState(
      ip: ip ?? this.ip,
      report: clearReport ? null : (report ?? this.report),
      isEvaluating: isEvaluating ?? this.isEvaluating,
      aiRisk: clearAiRisk ? null : (aiRisk ?? this.aiRisk),
      isCheckingAiRisk: isCheckingAiRisk ?? this.isCheckingAiRisk,
      leakReport: leakReport ?? this.leakReport,
      isCheckingLeak: isCheckingLeak ?? this.isCheckingLeak,
      linkReport: linkReport ?? this.linkReport,
      isCheckingLink: isCheckingLink ?? this.isCheckingLink,
      customResults: customResults ?? this.customResults,
      isCheckingCustom: isCheckingCustom ?? this.isCheckingCustom,
      guardEvents: guardEvents ?? this.guardEvents,
      onCellular: onCellular ?? this.onCellular,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

final ipInsightEvaluatorProvider = Provider<IpInsightEvaluator>((ref) {
  return IpInsightEvaluator();
});

final ipInsightSettingsStoreProvider = Provider<IpInsightSettingsStore>((ref) {
  return IpInsightSettingsStore();
});

final ipInsightHistoryStoreProvider = Provider<IpInsightHistoryStore>((ref) {
  return IpInsightHistoryStore();
});

final ipInsightSettingsProvider =
    NotifierProvider<IpInsightSettingsController, IpInsightSettings>(
      IpInsightSettingsController.new,
    );

final ipInsightRouteReadyProvider = Provider<bool>((ref) {
  return ref.watch(isStartProvider) &&
      !ref.watch(suspendProvider) &&
      ref.watch(
        patchClashConfigProvider.select(
          (config) => config.mode != Mode.direct && config.mixedPort > 0,
        ),
      );
});

final automaticDashboardChecksProvider = Provider<bool>((ref) {
  return ref.watch(
    ipInsightSettingsProvider.select(
      (settings) =>
          settings.diagnosticsEnabled && settings.automaticDashboardChecks,
    ),
  );
});

final _diagnosticsAllowedProvider = Provider<bool>((ref) {
  return ref.watch(
        ipInsightSettingsProvider.select(
          (settings) => settings.diagnosticsEnabled,
        ),
      ) &&
      ref.watch(ipInsightRouteReadyProvider);
});

final _ipInsightHttpProvider = Provider<Dio>((ref) {
  final dio = Dio(BaseOptions(headers: {'User-Agent': browserUa}))
    ..httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () => HttpClient()
        ..badCertificateCallback = ((_, _, _) => false)
        ..findProxy = (url) {
          if (!ref.read(_diagnosticsAllowedProvider)) {
            throw StateError('IP Insight diagnostics are disabled or offline');
          }
          final proxy = FlClashHttpOverrides.findProxyForReader(ref.read, url);
          if (!proxy.startsWith('PROXY ')) {
            throw StateError('IP Insight requires a local proxy');
          }
          return proxy;
        },
    );
  ref.listen(_diagnosticsAllowedProvider, (_, allowed) {
    if (!allowed) ref.invalidateSelf();
  });
  ref.onDispose(() => dio.close(force: true));
  return dio;
});

class IpInsightSettingsController extends Notifier<IpInsightSettings> {
  late Future<void> _loaded;
  Future<void> _saved = Future.value();

  @override
  IpInsightSettings build() {
    final store = ref.read(ipInsightSettingsStoreProvider);
    _loaded = Future<void>.microtask(() async {
      final loaded = await store.load();
      if (ref.mounted) state = loaded;
    });
    return const IpInsightSettings();
  }

  Future<void> whenLoaded() => _loaded;

  Future<void> update(
    IpInsightSettings Function(IpInsightSettings current) transform,
  ) async {
    await _loaded;
    if (!ref.mounted) return;
    final next = transform(state);
    final store = ref.read(ipInsightSettingsStoreProvider);
    state = next;
    _saved = _saved.then((_) => store.save(next));
    await _saved;
  }
}

final ipInsightHistoryProvider =
    NotifierProvider<IpInsightHistoryController, List<IpCheckHistoryEntry>>(
      IpInsightHistoryController.new,
    );

class IpInsightHistoryController extends Notifier<List<IpCheckHistoryEntry>> {
  var _revision = 0;

  @override
  List<IpCheckHistoryEntry> build() {
    final store = ref.read(ipInsightHistoryStoreProvider);
    final revision = ++_revision;
    scheduleMicrotask(() async {
      final loaded = await store.load();
      if (ref.mounted && _revision == revision) state = loaded;
    });
    return const [];
  }

  Future<void> record(IpCheckHistoryEntry entry) async {
    final revision = ++_revision;
    final next = await ref
        .read(ipInsightHistoryStoreProvider)
        .append(state, entry);
    if (ref.mounted && _revision == revision) state = next;
  }

  Future<void> clear() async {
    final revision = ++_revision;
    await ref.read(ipInsightHistoryStoreProvider).clear();
    if (ref.mounted && _revision == revision) state = const [];
  }
}

final ipInsightBatchScanProvider =
    NotifierProvider<IpInsightBatchScanController, BatchScanState>(
      IpInsightBatchScanController.new,
    );

class IpInsightBatchScanController extends Notifier<BatchScanState> {
  int _generation = 0;

  @override
  BatchScanState build() {
    ref.watch(_diagnosticsAllowedProvider);
    ref.onDispose(() {
      _generation++;
    });
    return const BatchScanState();
  }

  void cancel() {
    _generation++;
    state = state.copyWith(scanning: false);
  }

  Future<void> scanGroup(Group group, {bool includeDeepAiRisk = true}) async {
    if (!ref.read(_diagnosticsAllowedProvider)) return;
    final generation = ++_generation;
    final nodes = [
      for (final p in group.all)
        if (p.name != 'DIRECT' &&
            p.name != 'REJECT' &&
            p.name != 'REJECT-DROP' &&
            p.name != 'PASS')
          p.name,
    ];
    final initial = [
      for (final n in nodes)
        NodeScanResult(nodeName: n, status: NodeScanStatus.pending),
    ];
    state = BatchScanState(
      groupName: group.name,
      scanning: true,
      completed: 0,
      total: nodes.length,
      results: initial,
    );

    final byName = <String, NodeScanResult>{
      for (final r in initial) r.nodeName: r,
    };

    await runBatchNodeScan(
      core: ref.read(coreHandlerProvider),
      dio: ref.read(_ipInsightHttpProvider),
      evaluator: ref.read(ipInsightEvaluatorProvider),
      settings: ref.read(ipInsightSettingsProvider),
      nodeNames: nodes,
      includeDeepAiRisk: includeDeepAiRisk,
      isCancelled: () =>
          generation != _generation ||
          !ref.mounted ||
          !ref.read(_diagnosticsAllowedProvider),
      onNodeUpdate: (result) {
        if (generation != _generation) return;
        byName[result.nodeName] = result;
        final list = byName.values.toList()
          ..sort((a, b) {
            final rankCmp = b.compositeRank.compareTo(a.compositeRank);
            if (rankCmp != 0) return rankCmp;
            return a.status.index.compareTo(b.status.index);
          });
        final doneCount = list
            .where(
              (r) =>
                  r.status == NodeScanStatus.done ||
                  r.status == NodeScanStatus.failed,
            )
            .length;
        state = state.copyWith(completed: doneCount, results: list);
      },
    );

    if (generation == _generation) {
      state = state.copyWith(scanning: false);
    }
  }

  Future<bool> switchToNode(String groupName, String nodeName) async {
    try {
      await ref
          .read(proxiesActionProvider.notifier)
          .changeProxy(groupName: groupName, proxyName: nodeName);
      return true;
    } catch (_) {
      return false;
    }
  }
}

final ipInsightProvider = NotifierProvider<IpInsightController, IpInsightState>(
  IpInsightController.new,
);

class IpInsightController extends Notifier<IpInsightState> {
  CancelToken? _cancelToken;
  CancelToken? _diagCancelToken;
  StreamSubscription<dynamic>? _netSub;
  int _generation = 0;
  String? _lastObservedIp;
  String? _lastObservedCountry;
  bool _onCellular = false;

  @override
  IpInsightState build() {
    final allowed = ref.watch(_diagnosticsAllowedProvider);
    _netSub?.cancel();
    if (ref.mounted && system.isAndroid && app != null) {
      _netSub = app!.networkChanges.listen((net) {
        _onCellular = !net.wifi;
        if (state.onCellular != _onCellular) {
          state = state.copyWith(onCellular: _onCellular);
        }
      });
    }

    ref.onDispose(() {
      _generation++;
      _cancelToken?.cancel();
      _diagCancelToken?.cancel();
      _netSub?.cancel();
      _cancelToken = null;
      _diagCancelToken = null;
      _netSub = null;
    });

    final exitIp = ref.watch(
      outboundIpProbeProvider.select(
        (probe) => probe.entryOf(routedOutbound).value?.ip,
      ),
    );
    if (!allowed || exitIp == null || exitIp.isEmpty) {
      return IpInsightState(ip: exitIp, onCellular: _onCellular);
    }
    final keys = ref.watch(
      ipInsightSettingsProvider.select((s) => (s.abuseIpDbKey, s.ipqsKey)),
    );

    final evaluator = ref.read(ipInsightEvaluatorProvider);
    final cached = evaluator.cached(
      exitIp,
      abuseIpDbKey: keys.$1,
      ipqsKey: keys.$2,
    );
    if (cached != null) {
      return IpInsightState(
        ip: exitIp,
        report: cached,
        onCellular: _onCellular,
      );
    }

    final generation = _generation;
    scheduleMicrotask(() async {
      final report = await evaluator.loadCached(
        exitIp,
        abuseIpDbKey: keys.$1,
        ipqsKey: keys.$2,
      );
      if (report != null &&
          ref.mounted &&
          generation == _generation &&
          !_fullCheckRunning &&
          ref.read(_diagnosticsAllowedProvider)) {
        state = state.copyWith(report: report);
      }
    });
    return IpInsightState(ip: exitIp, onCellular: _onCellular);
  }

  bool _isZhLocale() {
    final configured = ref.read(appSettingProvider).locale;
    if (configured != null && configured.isNotEmpty) {
      return configured.toLowerCase().startsWith('zh');
    }
    return PlatformDispatcher.instance.locale.languageCode.toLowerCase() ==
        'zh';
  }

  String _activeNodeName() {
    final groups = ref.read(groupsProvider);
    for (final g in groups) {
      if (g.type == GroupType.Selector && g.now != null && g.now!.isNotEmpty) {
        return g.now!;
      }
    }
    return groups.firstOrNull?.now ?? 'Active';
  }

  LeakConfigSnapshot _readLeakConfigSnapshot() {
    final patch = ref.read(patchClashConfigProvider);
    return LeakConfigSnapshot(
      tunEnabled: patch.tun.enable,
      dnsEnabled: patch.dns.enable,
      fakeIpMode: patch.dns.enhancedMode == DnsMode.fakeIp,
      ipv6Enabled: patch.ipv6,
      dnsIpv6Enabled: patch.dns.ipv6,
    );
  }

  Future<IpInsightReport?> _evaluate(String ip) async {
    if (ip.isEmpty || !ref.read(_diagnosticsAllowedProvider)) return null;
    _cancelToken?.cancel();
    final token = CancelToken();
    _cancelToken = token;
    final generation = ++_generation;
    final settings = ref.read(ipInsightSettingsProvider);
    final zh = _isZhLocale();

    state = state.copyWith(
      ip: ip,
      isEvaluating: true,
      clearError: true,
      clearReport: state.ip != ip,
      clearAiRisk: state.ip != ip,
    );

    try {
      final evaluator = ref.read(ipInsightEvaluatorProvider);
      var report = await evaluator.evaluate(
        ref.read(_ipInsightHttpProvider),
        ip,
        forceRefresh: true,
        abuseIpDbKey: settings.abuseIpDbKey,
        ipqsKey: settings.ipqsKey,
        cancelToken: token,
      );
      if (generation != _generation) return null;

      // Also sync Google 送中 penalty if AI risk already detected it for this IP.
      if (state.aiRisk?.google.redirectedToCn == true) {
        report = evaluator.applyGoogleRedirectStatus(
          report,
          googleRedirectedToCn: true,
        );
      }

      // Evaluate AI Sticky IP Guard
      final guardAlert = evaluateAiGuard(
        report: report,
        settings: settings,
        aiRisk: state.aiRisk,
        previousIp: _lastObservedIp,
        previousCountry: _lastObservedCountry,
        zh: zh,
      );
      _lastObservedIp = report.ip;
      _lastObservedCountry = report.countryCode ?? _lastObservedCountry;

      var nextEvents = state.guardEvents;
      if (guardAlert != null) {
        nextEvents = [guardAlert, ...state.guardEvents].take(20).toList();
        dialogs.showBanner(
          guardAlert.title,
          level: guardAlert.severity == AiGuardSeverity.critical
              ? BannerLevel.error
              : BannerLevel.warning,
        );
      }

      state = state.copyWith(
        ip: ip,
        report: report,
        isEvaluating: false,
        guardEvents: nextEvents,
        clearError: true,
      );

      return report;
    } catch (error) {
      if (generation != _generation) return null;
      if (error is DioException && error.type == DioExceptionType.cancel) {
        return null;
      }
      state = state.copyWith(isEvaluating: false, error: compactError(error));
      return null;
    }
  }

  /// Runs deep AI anti-risk probes through Go Core (`probe.aiRisk`):
  /// ChatGPT Sentinel PoW difficulty, Claude API gate, Google 送中, and AI Dev
  /// suite (OpenAI API / Anthropic API / Cursor).
  Future<AiRiskReport?> runAiRiskDiagnostics({String? exitCountry}) async {
    if (!ref.read(_diagnosticsAllowedProvider)) return null;
    final generation = _generation;
    state = state.copyWith(isCheckingAiRisk: true);
    try {
      final cc = exitCountry ?? state.report?.countryCode ?? '';
      final raw = await ref
          .read(coreHandlerProvider)
          .probeAiRisk(exitCountry: cc, timeoutMs: 8000);
      if (!ref.mounted || generation != _generation) return null;
      final aiRisk = AiRiskReport.fromCoreJson(raw);

      var nextReport = state.report;
      if (nextReport != null &&
          aiRisk.google.redirectedToCn != nextReport.googleRedirectedToCn) {
        nextReport = ref
            .read(ipInsightEvaluatorProvider)
            .applyGoogleRedirectStatus(
              nextReport,
              googleRedirectedToCn: aiRisk.google.redirectedToCn,
            );
      }

      var nextEvents = state.guardEvents;
      if (nextReport != null &&
          (aiRisk.chatGpt.isDegraded || aiRisk.google.redirectedToCn)) {
        final alert = evaluateAiGuard(
          report: nextReport,
          settings: ref.read(ipInsightSettingsProvider),
          aiRisk: aiRisk,
          zh: _isZhLocale(),
        );
        if (alert != null &&
            (nextEvents.isEmpty || nextEvents.first.title != alert.title)) {
          nextEvents = [alert, ...nextEvents].take(20).toList();
        }
      }

      state = state.copyWith(
        aiRisk: aiRisk,
        report: nextReport,
        guardEvents: nextEvents,
        isCheckingAiRisk: false,
      );
      return aiRisk;
    } catch (_) {
      if (ref.mounted && generation == _generation) {
        state = state.copyWith(isCheckingAiRisk: false);
      }
      return null;
    }
  }

  Future<void> _archiveAndSyncWidget(IpInsightReport report) async {
    if (!ref.read(_diagnosticsAllowedProvider)) return;
    final serviceState = ref.read(serviceStatusProvider);
    final aiAvail = ToolCategory.ai.targets
        .where(
          (t) =>
              serviceState.entryOf(t).value?.status ==
              ServiceProbeStatus.available,
        )
        .length;
    final now = DateTime.now();
    final isPeak = now.hour >= 20 && now.hour <= 23;
    if (report.hasScore) {
      await ref
          .read(ipInsightHistoryProvider.notifier)
          .record(
            IpCheckHistoryEntry(
              timestamp: now,
              nodeName: _activeNodeName(),
              ip: report.ip,
              score: report.score,
              grade: report.grade,
              networkKind: report.networkKind,
              broadcastKind: report.broadcastKind,
              countryCode: report.countryCode,
              aiAvailable: aiAvail,
              aiTotal: ToolCategory.ai.targets.length,
              avgMs: state.linkReport?.avgMs,
              lossPercent: state.linkReport?.lossPercent,
              isPeakHour: isPeak,
            ),
          );
    }

    // Sync Android Home Screen Widget (strictly respecting hideIp privacy toggle!)
    if (ref.mounted &&
        ref.read(_diagnosticsAllowedProvider) &&
        system.isAndroid &&
        app != null) {
      final hideIp = ref.read(appSettingProvider).hideIp;
      final zh = _isZhLocale();
      final displayIp = hideIp ? maskIpAddress(report.ip) : report.ip;
      final cnTag = report.googleRedirectedToCn
          ? (zh ? '送中' : 'CN-Redir')
          : null;
      await app!.updateIpInsightWidget(
        score: report.estimatedScore ?? -1,
        grade: report.hasScore
            ? _widgetGradeLabel(report.grade, zh: zh)
            : currentAppLocalizations.ipInsightInsufficientEvidence,
        ip: displayIp,
        meta: [
          if (report.countryCode != null) report.countryCode!,
          _widgetKindLabel(report.networkKind, zh: zh),
          if (cnTag != null)
            cnTag
          else if (report.broadcastKind == IpBroadcastKind.nativeIp)
            zh ? '原生IP' : 'Native'
          else if (report.broadcastKind == IpBroadcastKind.broadcast)
            zh ? '广播IP' : 'Broadcast',
        ].join(' · '),
        aiSummary: 'AI $aiAvail/${ToolCategory.ai.targets.length}',
      );
    }
  }

  /// Runs custom HTTP probe rules configured by the user.
  Future<void> runCustomProbesNow() async {
    if (!ref.read(_diagnosticsAllowedProvider)) return;
    final generation = _generation;
    final settings = ref.read(ipInsightSettingsProvider);
    state = state.copyWith(isCheckingCustom: true);
    try {
      final results = await ref
          .read(ipInsightEvaluatorProvider)
          .runCustomProbes(
            ref.read(_ipInsightHttpProvider),
            settings.customProbes,
          );
      if (!ref.mounted || generation != _generation) return;
      state = state.copyWith(customResults: results, isCheckingCustom: false);
    } catch (_) {
      if (ref.mounted && generation == _generation) {
        state = state.copyWith(isCheckingCustom: false);
      }
    }
  }

  /// Runs dual-channel leak check (Direct vs Proxy, DNS leak, IPv6 escape,
  /// timezone drift, and local TUN/DNS config audit).
  Future<void> runLeakDiagnostics({bool includeDirectBaseline = false}) async {
    if (!ref.read(_diagnosticsAllowedProvider)) return;
    _diagCancelToken?.cancel();
    final token = CancelToken();
    _diagCancelToken = token;
    state = state.copyWith(isCheckingLeak: true);
    try {
      final report = await runLeakCheck(
        ref.read(_ipInsightHttpProvider),
        includeDirectBaseline: includeDirectBaseline,
        expectedCountryCode: state.report?.countryCode,
        configSnapshot: _readLeakConfigSnapshot(),
        zh: _isZhLocale(),
        cancelToken: token,
      );
      if (!ref.mounted || token.isCancelled) return;
      state = state.copyWith(leakReport: report, isCheckingLeak: false);
    } catch (_) {
      if (ref.mounted && !token.isCancelled) {
        state = state.copyWith(isCheckingLeak: false);
      }
    }
  }

  /// Runs continuous RTT jitter, packet loss, lightweight throughput & real
  /// proxy-routed Go Core STUN NAT check.
  Future<void> runLinkDiagnostics({bool? includeThroughput}) async {
    if (!ref.read(_diagnosticsAllowedProvider)) return;
    final generation = _generation;
    final settings = ref.read(ipInsightSettingsProvider);
    final runThroughput =
        includeThroughput ??
        !(system.isAndroid && _onCellular && settings.cellularDataSaver);
    state = state.copyWith(isCheckingLink: true);
    try {
      final report = await runLinkHealthCheck(
        ref.read(_ipInsightHttpProvider),
        core: ref.read(coreHandlerProvider),
        includeThroughput: runThroughput,
      );
      if (!ref.mounted || generation != _generation) return;
      state = state.copyWith(linkReport: report, isCheckingLink: false);
    } catch (_) {
      if (ref.mounted && generation == _generation) {
        state = state.copyWith(isCheckingLink: false);
      }
    }
  }

  /// Inspects whether the active profile already has a custom JS override
  /// script attached before applying AI Static Guard.
  Future<({AiGuardScriptConflict conflict, String? existingLabel})>
  inspectAiGuardScriptConflict() async {
    final profile = ref.read(currentProfileProvider);
    if (profile == null || profile.type == ProfileType.custom) {
      return (
        conflict: AiGuardScriptConflict.noActiveProfile,
        existingLabel: null,
      );
    }
    final scriptId = profile.scriptId;
    if (scriptId == null) {
      return (conflict: AiGuardScriptConflict.noScript, existingLabel: null);
    }
    final scripts = await ref.read(scriptsProvider.future);
    final existing = scripts.get(scriptId);
    if (existing == null) {
      return (
        conflict: AiGuardScriptConflict.hasOtherUserScript,
        existingLabel: null,
      );
    }
    final settings = ref.read(ipInsightSettingsProvider);
    if (existing.id == settings.deployedGuardScriptId) {
      return (
        conflict: AiGuardScriptConflict.alreadyDedicated,
        existingLabel: existing.label,
      );
    }
    final content = await existing.content ?? '';
    if (hasAiGuardBlock(content)) {
      return (
        conflict: AiGuardScriptConflict.alreadyAppended,
        existingLabel: existing.label,
      );
    }
    return (
      conflict: AiGuardScriptConflict.hasOtherUserScript,
      existingLabel: existing.label,
    );
  }

  /// Deploys the AI Static Guard JS override cleanly into FlClash's native
  /// script engine. When [appendToExisting] is true and a user custom script is
  /// bound, wraps it non-destructively with managed markers for one-click undo.
  Future<bool> applyAiGuardScript({
    required List<String> nodes,
    required bool includeLeakHardening,
    bool appendToExisting = false,
  }) async {
    final profile = ref.read(currentProfileProvider);
    if (profile == null || profile.type == ProfileType.custom) return false;

    final scripts = await ref.read(scriptsProvider.future);
    if (!ref.mounted || ref.read(currentProfileProvider) != profile) {
      return false;
    }
    final currentScript = scripts.get(profile.scriptId);
    if (profile.scriptId != null && currentScript == null) return false;
    final settings = ref.read(ipInsightSettingsProvider);
    final isDedicated =
        currentScript != null &&
        currentScript.id == settings.deployedGuardScriptId;

    if (currentScript != null && !isDedicated) {
      final existingContent = await currentScript.content;
      if (existingContent == null ||
          (!appendToExisting && !hasAiGuardBlock(existingContent))) {
        return false;
      }
      if (!ref.mounted || ref.read(currentProfileProvider) != profile) {
        return false;
      }
      final wrapped = wrapExistingScriptWithAiGuard(
        existingContent,
        nodes: nodes,
        includeLeakHardening: includeLeakHardening,
      );
      if (!await _verifyGuardScript(profile, wrapped)) return false;
      if (await currentScript.content != existingContent ||
          !ref.mounted ||
          ref.read(currentProfileProvider) != profile) {
        return false;
      }
      final saved = await currentScript.save(wrapped);
      ref.read(scriptsActionProvider.notifier).putScript(saved);
      await ref
          .read(ipInsightSettingsProvider.notifier)
          .update(
            (s) => s.copyWith(guardIncludeLeakHardening: includeLeakHardening),
          );
      return true;
    }

    final js = generateAiStaticOverrideJs(
      nodes: nodes,
      includeLeakHardening: includeLeakHardening,
    );
    if (!await _verifyGuardScript(profile, js)) return false;
    final target = currentScript ?? Script.create(label: aiGuardScriptLabel);
    final saved = await target.save(js);
    ref.read(scriptsActionProvider.notifier).putScript(saved);
    ref
        .read(profilesProvider.notifier)
        .updateWhere(
          (p) => p.id == profile.id,
          (p) => p.copyWith(scriptId: saved.id),
        );
    ref.read(setupActionProvider.notifier).applyProfileDebounce(silence: true);
    await ref
        .read(ipInsightSettingsProvider.notifier)
        .update(
          (s) => s.copyWith(
            guardIncludeLeakHardening: includeLeakHardening,
            deployedGuardScriptId: saved.id,
          ),
        );
    return true;
  }

  Future<bool> _verifyGuardScript(Profile profile, String js) async {
    try {
      final raw = await ref.read(coreHandlerProvider).readConfig(profile.id);
      final config = await handleEvaluate(js, raw);
      final groups = config['proxy-groups'];
      return ref.mounted &&
          ref.read(currentProfileProvider) == profile &&
          groups is List &&
          groups.any((g) => g is Map && g['name'] == '🤖 AI-Static-Guard');
    } catch (_) {
      return false;
    }
  }

  /// Reverts AI Static Guard: if appended to a user's script, strips our block
  /// cleanly restoring their original code; if dedicated, unbinds & deletes it.
  Future<bool> revertAiGuardScript() async {
    final profile = ref.read(currentProfileProvider);
    if (profile == null || profile.scriptId == null) return false;
    final scripts = await ref.read(scriptsProvider.future);
    if (!ref.mounted || ref.read(currentProfileProvider) != profile) {
      return false;
    }
    final currentScript = scripts.get(profile.scriptId);
    if (currentScript == null) return false;
    final settings = ref.read(ipInsightSettingsProvider);

    final isDedicated = currentScript.id == settings.deployedGuardScriptId;
    if (isDedicated) {
      if (ref
          .read(profilesProvider)
          .any((p) => p.id != profile.id && p.scriptId == currentScript.id)) {
        ref
            .read(profilesProvider.notifier)
            .updateWhere(
              (p) => p.id == profile.id,
              (p) => p.copyWith(scriptId: null),
            );
        ref
            .read(setupActionProvider.notifier)
            .applyProfileDebounce(silence: true);
        return true;
      }
      ref.read(scriptsActionProvider.notifier).deleteScript(currentScript.id);
      await ref
          .read(ipInsightSettingsProvider.notifier)
          .update((s) => s.copyWith(clearDeployedGuardScriptId: true));
      return true;
    }

    final existingContent = await currentScript.content ?? '';
    if (!hasAiGuardBlock(existingContent)) return false;
    final restored = stripAiGuardBlock(existingContent);
    final saved = await currentScript.save(restored);
    ref.read(scriptsActionProvider.notifier).putScript(saved);
    return true;
  }

  /// Triggers a complete synchronized checkup: IP score + DNSBL + AI Deep Risk
  /// + Service status + Custom probes + Dual-channel leak + Proxy STUN Link,
  /// archiving history & syncing Android widget AFTER all signals settle.
  bool _fullCheckRunning = false;

  void refreshServices(Iterable<ServiceTarget> targets) {
    if (!ref.read(_diagnosticsAllowedProvider)) return;
    ref.read(serviceStatusProvider.notifier).refresh(targets);
  }

  Future<void> runFullCheckup() async {
    await ref.read(ipInsightSettingsProvider.notifier).whenLoaded();
    if (!ref.mounted || !ref.read(_diagnosticsAllowedProvider)) return;
    if (_fullCheckRunning) return;
    _fullCheckRunning = true;
    final routeTracker = ref.read(routeTrackerProvider.notifier)..attach();
    try {
      final nextIp = Completer<String?>();
      final sub = ref.listen(outboundIpProbeProvider, (_, next) {
        final entry = next.entryOf(routedOutbound);
        if (nextIp.isCompleted) return;
        if (entry.phase == ProbePhase.fresh) nextIp.complete(entry.value?.ip);
        if (entry.phase == ProbePhase.failed) nextIp.complete(null);
      });
      final String? currentIp;
      try {
        ref.read(outboundIpProbeProvider.notifier).refresh([routedOutbound]);
        currentIp = await nextIp.future.timeout(
          const Duration(seconds: 15),
          onTimeout: () => null,
        );
      } finally {
        sub.close();
      }
      if (!ref.mounted ||
          !ref.read(_diagnosticsAllowedProvider) ||
          currentIp == null ||
          currentIp.isEmpty) {
        return;
      }
      final route = ref.read(routeTrackerProvider);

      final services = Completer<void>();
      final serviceSub = ref.listen(serviceStatusProvider, (_, next) {
        if (!services.isCompleted &&
            ToolCategory.allTargets.every((target) {
              final phase = next.entryOf(target).phase;
              return phase == ProbePhase.fresh || phase == ProbePhase.failed;
            })) {
          services.complete();
        }
      });
      try {
        refreshServices(ToolCategory.allTargets);
        final evaluation = _evaluate(currentIp);
        final generation = _generation;
        final results = await Future.wait([
          evaluation,
          runLinkDiagnostics(),
          runCustomProbesNow(),
          services.future.timeout(
            const Duration(seconds: 15),
            onTimeout: () {},
          ),
        ]);
        final evaluated = results.first as IpInsightReport?;
        if (!ref.mounted || generation != _generation || evaluated == null) {
          return;
        }
        await Future.wait([
          runAiRiskDiagnostics(exitCountry: evaluated.countryCode),
          runLeakDiagnostics(includeDirectBaseline: false),
        ]);
        if (ref.mounted &&
            generation == _generation &&
            ref.read(routeTrackerProvider).coreEpoch == route.coreEpoch &&
            ref.read(routeTrackerProvider).routeVersion == route.routeVersion &&
            ref.read(routeTrackerProvider).hostEpoch == route.hostEpoch) {
          final report = state.report;
          if (report != null) await _archiveAndSyncWidget(report);
        }
      } finally {
        serviceSub.close();
      }
    } finally {
      if (ref.mounted) routeTracker.detach();
      _fullCheckRunning = false;
    }
  }
}

String _widgetGradeLabel(IpPurityGrade grade, {required bool zh}) {
  return switch (grade) {
    IpPurityGrade.pristine => zh ? '观测风险很低' : 'Very low observed risk',
    IpPurityGrade.clean => zh ? '观测风险较低' : 'Low observed risk',
    IpPurityGrade.moderate => zh ? '常规可用' : 'Moderate',
    IpPurityGrade.polluted => zh ? '存在污染' : 'Polluted',
    IpPurityGrade.severe => zh ? '高危污染' : 'Severe',
  };
}

String _widgetKindLabel(IpNetworkKind kind, {required bool zh}) {
  return switch (kind) {
    IpNetworkKind.residential => zh ? '住宅IP' : 'Resi',
    IpNetworkKind.mobile => zh ? '移动IP' : 'Mobile',
    IpNetworkKind.business => zh ? '商宽IP' : 'Biz',
    IpNetworkKind.education => zh ? '教育IP' : 'Edu',
    IpNetworkKind.hosting => zh ? '机房IP' : 'IDC',
    IpNetworkKind.unknown => zh ? '未知' : 'Unknown',
  };
}
