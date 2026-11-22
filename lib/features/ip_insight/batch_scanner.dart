import 'dart:async';

import 'package:dio/dio.dart';
import 'package:fl_clash/common/service_probe.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:flutter/foundation.dart';

import 'evaluator.dart';
import 'models.dart';
import 'settings.dart';

const _batchBuiltinNames = {'DIRECT', 'REJECT', 'REJECT-DROP', 'PASS'};

const _batchServiceTargets = [
  ServiceTarget.chatgpt,
  ServiceTarget.claude,
  ServiceTarget.gemini,
  ServiceTarget.netflix,
];

enum NodeScanStatus { pending, scanning, done, failed }

@immutable
class NodeScanResult {
  const NodeScanResult({
    required this.nodeName,
    required this.status,
    this.ip,
    this.countryCode,
    this.delayMs,
    this.score,
    this.grade,
    this.networkKind = IpNetworkKind.unknown,
    this.broadcastKind = IpBroadcastKind.unknown,
    this.aiAvailable = 0,
    this.aiTotal = 3,
    this.netflixStatus,
    this.error,
  });

  final String nodeName;
  final NodeScanStatus status;
  final String? ip;
  final String? countryCode;
  final int? delayMs;
  final int? score;
  final IpPurityGrade? grade;
  final IpNetworkKind networkKind;
  final IpBroadcastKind broadcastKind;
  final int aiAvailable;
  final int aiTotal;
  final ServiceProbeStatus? netflixStatus;
  final String? error;

  /// Combined ranking metric prioritizing purity score, AI unlocks, and lower latency.
  double get compositeRank {
    if (status != NodeScanStatus.done || score == null) return -1;
    final aiBonus = aiAvailable * 8.0;
    final nfBonus = netflixStatus == ServiceProbeStatus.available ? 5.0 : 0.0;
    final delayPenalty = delayMs != null ? (delayMs! / 40.0).clamp(0.0, 15.0) : 5.0;
    return score! + aiBonus + nfBonus - delayPenalty;
  }
}

@immutable
class BatchScanState {
  const BatchScanState({
    this.groupName,
    this.scanning = false,
    this.completed = 0,
    this.total = 0,
    this.results = const [],
  });

  final String? groupName;
  final bool scanning;
  final int completed;
  final int total;
  final List<NodeScanResult> results;

  double get progress => total == 0 ? 0 : (completed / total).clamp(0.0, 1.0);

  NodeScanResult? get bestAiNode {
    final done = results
        .where((r) => r.status == NodeScanStatus.done && r.score != null)
        .toList();
    if (done.isEmpty) return null;
    done.sort((a, b) => b.compositeRank.compareTo(a.compositeRank));
    return done.first;
  }

  BatchScanState copyWith({
    String? groupName,
    bool? scanning,
    int? completed,
    int? total,
    List<NodeScanResult>? results,
  }) {
    return BatchScanState(
      groupName: groupName ?? this.groupName,
      scanning: scanning ?? this.scanning,
      completed: completed ?? this.completed,
      total: total ?? this.total,
      results: results ?? this.results,
    );
  }
}

/// Scans a proxy group concurrently through FlClash Go Core without changing
/// the user's active outbound selection.
Future<void> runBatchNodeScan({
  required CoreController core,
  required Dio dio,
  required IpInsightEvaluator evaluator,
  required IpInsightSettings settings,
  required List<String> nodeNames,
  required bool Function() isCancelled,
  required void Function(NodeScanResult result) onNodeUpdate,
  int concurrency = 3,
}) async {
  final targets = [
    for (final name in nodeNames)
      if (!_batchBuiltinNames.contains(name)) name,
  ];
  if (targets.isEmpty) return;

  var cursor = 0;

  Future<void> worker() async {
    while (true) {
      if (isCancelled()) return;
      final index = cursor++;
      if (index >= targets.length) return;
      final nodeName = targets[index];

      onNodeUpdate(
        NodeScanResult(nodeName: nodeName, status: NodeScanStatus.scanning),
      );

      try {
        final outbound = await lookupOutboundIp(
          core,
          nodeName,
          timeout: const Duration(seconds: 6),
        );
        if (isCancelled()) return;
        final ipInfo = parseOutboundIp(outbound);
        if (ipInfo == null || ipInfo.ip.isEmpty) {
          onNodeUpdate(
            NodeScanResult(
              nodeName: nodeName,
              status: NodeScanStatus.failed,
              error: outbound.error ?? 'No exit IP',
            ),
          );
          continue;
        }

        final results = await Future.wait([
          evaluator.evaluate(
            dio,
            ipInfo.ip,
            abuseIpDbKey: settings.abuseIpDbKey,
            ipqsKey: settings.ipqsKey,
          ),
          checkServices(
            core,
            proxyName: nodeName,
            targets: _batchServiceTargets,
            timeout: const Duration(seconds: 6),
          ),
        ]);
        if (isCancelled()) return;

        final report = results[0] as IpInsightReport;
        final services = results[1] as Map<ServiceTarget, ServiceCheck>;
        const aiTargets = [
          ServiceTarget.chatgpt,
          ServiceTarget.claude,
          ServiceTarget.gemini,
        ];
        final aiAvail = aiTargets
            .where((t) => services[t]?.status == ServiceProbeStatus.available)
            .length;
        final delayMs = outbound.delay > 0 ? outbound.delay : null;

        onNodeUpdate(
          NodeScanResult(
            nodeName: nodeName,
            status: NodeScanStatus.done,
            ip: ipInfo.ip,
            countryCode: report.countryCode ?? ipInfo.countryCode,
            delayMs: delayMs,
            score: report.score,
            grade: report.grade,
            networkKind: report.networkKind,
            broadcastKind: report.broadcastKind,
            aiAvailable: aiAvail,
            aiTotal: aiTargets.length,
            netflixStatus: services[ServiceTarget.netflix]?.status,
          ),
        );
      } catch (err) {
        if (isCancelled()) return;
        onNodeUpdate(
          NodeScanResult(
            nodeName: nodeName,
            status: NodeScanStatus.failed,
            error: '$err',
          ),
        );
      }
    }
  }

  final workerCount = targets.length < concurrency ? targets.length : concurrency;
  await Future.wait([for (var i = 0; i < workerCount; i++) worker()]);
}
