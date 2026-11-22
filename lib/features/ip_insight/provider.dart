import 'dart:async';

import 'package:dio/dio.dart';
import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/service_probe.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/plugins/app.dart';
import 'package:fl_clash/providers/outbound_ip.dart';
import 'package:fl_clash/providers/providers.dart';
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
import 'settings.dart';

@immutable
class IpInsightState {
  const IpInsightState({
    this.ip,
    this.report,
    this.isEvaluating = false,
    this.leakReport,
    this.isCheckingLeak = false,
    this.linkReport,
    this.isCheckingLink = false,
    this.customResults = const [],
    this.isCheckingCustom = false,
    this.guardEvents = const [],
    this.onCellular = false,
    this.pausedForCellular = false,
    this.error,
  });

  final String? ip;
  final IpInsightReport? report;
  final bool isEvaluating;
  final LeakCheckReport? leakReport;
  final bool isCheckingLeak;
  final LinkHealthReport? linkReport;
  final bool isCheckingLink;
  final List<CustomProbeResult> customResults;
  final bool isCheckingCustom;
  final List<AiGuardEvent> guardEvents;
  final bool onCellular;
  final bool pausedForCellular;
  final String? error;

  IpInsightState copyWith({
    String? ip,
    IpInsightReport? report,
    bool clearReport = false,
    bool? isEvaluating,
    LeakCheckReport? leakReport,
    bool? isCheckingLeak,
    LinkHealthReport? linkReport,
    bool? isCheckingLink,
    List<CustomProbeResult>? customResults,
    bool? isCheckingCustom,
    List<AiGuardEvent>? guardEvents,
    bool? onCellular,
    bool? pausedForCellular,
    String? error,
    bool clearError = false,
  }) {
    return IpInsightState(
      ip: ip ?? this.ip,
      report: clearReport ? null : (report ?? this.report),
      isEvaluating: isEvaluating ?? this.isEvaluating,
      leakReport: leakReport ?? this.leakReport,
      isCheckingLeak: isCheckingLeak ?? this.isCheckingLeak,
      linkReport: linkReport ?? this.linkReport,
      isCheckingLink: isCheckingLink ?? this.isCheckingLink,
      customResults: customResults ?? this.customResults,
      isCheckingCustom: isCheckingCustom ?? this.isCheckingCustom,
      guardEvents: guardEvents ?? this.guardEvents,
      onCellular: onCellular ?? this.onCellular,
      pausedForCellular: pausedForCellular ?? this.pausedForCellular,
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

class IpInsightSettingsController extends Notifier<IpInsightSettings> {
  @override
  IpInsightSettings build() {
    scheduleMicrotask(_load);
    return const IpInsightSettings();
  }

  Future<void> _load() async {
    final loaded = await ref.read(ipInsightSettingsStoreProvider).load();
    state = loaded;
  }

  Future<void> update(
    IpInsightSettings Function(IpInsightSettings current) transform,
  ) async {
    final next = transform(state);
    state = next;
    await ref.read(ipInsightSettingsStoreProvider).save(next);
  }
}

final ipInsightHistoryProvider =
    NotifierProvider<IpInsightHistoryController, List<IpCheckHistoryEntry>>(
      IpInsightHistoryController.new,
    );

class IpInsightHistoryController extends Notifier<List<IpCheckHistoryEntry>> {
  @override
  List<IpCheckHistoryEntry> build() {
    scheduleMicrotask(_load);
    return const [];
  }

  Future<void> _load() async {
    final loaded = await ref.read(ipInsightHistoryStoreProvider).load();
    state = loaded;
  }

  Future<void> record(IpCheckHistoryEntry entry) async {
    final next = await ref
        .read(ipInsightHistoryStoreProvider)
        .append(state, entry);
    state = next;
  }

  Future<void> clear() async {
    await ref.read(ipInsightHistoryStoreProvider).clear();
    state = const [];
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
    ref.onDispose(() {
      _generation++;
    });
    return const BatchScanState();
  }

  void cancel() {
    _generation++;
    state = state.copyWith(scanning: false);
  }

  Future<void> scanGroup(Group group) async {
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
      dio: request.dio,
      evaluator: ref.read(ipInsightEvaluatorProvider),
      settings: ref.read(ipInsightSettingsProvider),
      nodeNames: nodes,
      isCancelled: () => generation != _generation,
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
    _netSub?.cancel();
    if (system.isAndroid && app != null) {
      _netSub = app!.networkChanges.listen((net) {
        _onCellular = !net.wifi;
        if (state.onCellular != _onCellular) {
          state = state.copyWith(onCellular: _onCellular);
        }
      });
    }

    ref.onDispose(() {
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
    final settings = ref.read(ipInsightSettingsProvider);

    if (exitIp == null || exitIp.isEmpty) {
      return IpInsightState(onCellular: _onCellular);
    }

    final evaluator = ref.read(ipInsightEvaluatorProvider);
    final cached = evaluator.cached(exitIp);
    if (cached != null) {
      return IpInsightState(
        ip: exitIp,
        report: cached,
        onCellular: _onCellular,
      );
    }

    if (system.isAndroid && _onCellular && settings.cellularDataSaver) {
      return IpInsightState(
        ip: exitIp,
        onCellular: true,
        pausedForCellular: true,
      );
    }

    scheduleMicrotask(() => evaluate(exitIp));
    return IpInsightState(
      ip: exitIp,
      isEvaluating: true,
      onCellular: _onCellular,
    );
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

  /// Evaluates [ip] across all built-in zero-key sources + optional BYOK keys.
  Future<void> evaluate(String ip, {bool forceRefresh = false}) async {
    if (ip.isEmpty) return;
    _cancelToken?.cancel();
    final token = CancelToken();
    _cancelToken = token;
    final generation = ++_generation;
    final settings = ref.read(ipInsightSettingsProvider);

    state = state.copyWith(
      ip: ip,
      isEvaluating: true,
      pausedForCellular: false,
      clearError: true,
      clearReport: state.ip != ip,
    );

    try {
      final evaluator = ref.read(ipInsightEvaluatorProvider);
      final report = await evaluator.evaluate(
        request.dio,
        ip,
        forceRefresh: forceRefresh,
        abuseIpDbKey: settings.abuseIpDbKey,
        ipqsKey: settings.ipqsKey,
        cancelToken: token,
      );
      if (generation != _generation) return;

      // Evaluate AI Sticky IP Guard
      final guardAlert = evaluateAiGuard(
        report: report,
        settings: settings,
        previousIp: _lastObservedIp,
        previousCountry: _lastObservedCountry,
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

      // Record persistent history + peak-hour tag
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
      unawaited(
        ref.read(ipInsightHistoryProvider.notifier).record(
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
            ),
      );

      // Sync Android Home Screen Widget (AppWidget)
      if (system.isAndroid && app != null) {
        unawaited(
          app!.updateIpInsightWidget(
            score: report.score,
            grade: _widgetGradeLabel(report.grade),
            ip: report.ip,
            meta: [
              if (report.countryCode != null) report.countryCode!,
              _widgetKindLabel(report.networkKind),
              if (report.broadcastKind == IpBroadcastKind.nativeIp)
                '原生IP'
              else if (report.broadcastKind == IpBroadcastKind.broadcast)
                '广播IP',
            ].join(' · '),
            aiSummary: 'AI $aiAvail/${ToolCategory.ai.targets.length}',
          ),
        );
      }
    } catch (error) {
      if (generation != _generation) return;
      if (error is DioException && error.type == DioExceptionType.cancel) {
        return;
      }
      state = state.copyWith(
        isEvaluating: false,
        error: compactError(error),
      );
    }
  }

  /// Runs custom HTTP probe rules configured by the user.
  Future<void> runCustomProbesNow() async {
    final settings = ref.read(ipInsightSettingsProvider);
    state = state.copyWith(isCheckingCustom: true);
    try {
      final results = await ref
          .read(ipInsightEvaluatorProvider)
          .runCustomProbes(request.dio, settings.customProbes);
      state = state.copyWith(
        customResults: results,
        isCheckingCustom: false,
      );
    } catch (_) {
      state = state.copyWith(isCheckingCustom: false);
    }
  }

  /// Runs environment leak check (DNS leak, IPv4/IPv6 dual-stack, Cloudflare colo).
  Future<void> runLeakDiagnostics() async {
    _diagCancelToken?.cancel();
    final token = CancelToken();
    _diagCancelToken = token;
    state = state.copyWith(isCheckingLeak: true);
    try {
      final report = await runLeakCheck(
        request.dio,
        expectedCountryCode: state.report?.countryCode,
        cancelToken: token,
      );
      state = state.copyWith(leakReport: report, isCheckingLeak: false);
    } catch (_) {
      state = state.copyWith(isCheckingLeak: false);
    }
  }

  /// Runs continuous RTT jitter, packet loss, lightweight throughput & STUN NAT check.
  Future<void> runLinkDiagnostics({bool? includeThroughput}) async {
    final settings = ref.read(ipInsightSettingsProvider);
    final runThroughput =
        includeThroughput ?? !(system.isAndroid && _onCellular && settings.cellularDataSaver);
    state = state.copyWith(isCheckingLink: true);
    try {
      final report = await runLinkHealthCheck(
        request.dio,
        includeThroughput: runThroughput,
      );
      state = state.copyWith(linkReport: report, isCheckingLink: false);
    } catch (_) {
      state = state.copyWith(isCheckingLink: false);
    }
  }

  /// Triggers a complete checkup: IP score + AI/Media/General tools + Custom probes
  /// + Leak check + Link health.
  Future<void> runFullCheckup() async {
    final outboundNotifier = ref.read(outboundIpProbeProvider.notifier);
    final currentIp = ref
        .read(outboundIpProbeProvider)
        .entryOf(routedOutbound)
        .value
        ?.ip;

    ref
        .read(serviceStatusProvider.notifier)
        .refresh(ToolCategory.allTargets);
    unawaited(runCustomProbesNow());
    unawaited(runLeakDiagnostics());
    unawaited(runLinkDiagnostics());

    if (currentIp == null || currentIp.isEmpty) {
      outboundNotifier.refresh(const [routedOutbound]);
      return;
    }
    await evaluate(currentIp, forceRefresh: true);
  }
}

String _widgetGradeLabel(IpPurityGrade grade) {
  return switch (grade) {
    IpPurityGrade.pristine => '极佳纯净',
    IpPurityGrade.clean => '优质低险',
    IpPurityGrade.moderate => '常规可用',
    IpPurityGrade.polluted => '存在污染',
    IpPurityGrade.severe => '高危污染',
  };
}

String _widgetKindLabel(IpNetworkKind kind) {
  return switch (kind) {
    IpNetworkKind.residential => '住宅IP',
    IpNetworkKind.mobile => '移动IP',
    IpNetworkKind.business => '商宽IP',
    IpNetworkKind.education => '教育IP',
    IpNetworkKind.hosting => '机房IP',
    IpNetworkKind.unknown => '未知',
  };
}
