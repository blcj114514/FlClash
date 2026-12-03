import 'dart:async';
import 'dart:convert';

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
  ServiceTarget.youtube,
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
    this.chatGptRiskStatus,
    this.powDifficulty,
    this.googleRedirectedToCn = false,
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
  final ChatGptRiskStatus? chatGptRiskStatus;
  final String? powDifficulty;
  final bool googleRedirectedToCn;
  final String? error;

  bool get isFullTrustAi =>
      status == NodeScanStatus.done &&
      aiAvailable >= aiTotal &&
      chatGptRiskStatus == ChatGptRiskStatus.full &&
      !googleRedirectedToCn;

  /// Combined ranking metric prioritizing purity score, full-trust AI unlocks,
  /// avoiding Google 送中 and ChatGPT silent degradation, and lower latency.
  double get compositeRank {
    if (status != NodeScanStatus.done || score == null) return -1;
    final aiBonus = aiAvailable * 8.0;
    final nfBonus = netflixStatus == ServiceProbeStatus.available ? 5.0 : 0.0;
    final powPenalty = chatGptRiskStatus == ChatGptRiskStatus.degraded
        ? 14.0
        : 0.0;
    final cnPenalty = googleRedirectedToCn ? 12.0 : 0.0;
    final delayPenalty = delayMs != null
        ? (delayMs! / 40.0).clamp(0.0, 15.0)
        : 5.0;
    return score! + aiBonus + nfBonus - powPenalty - cnPenalty - delayPenalty;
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

/// Generates a clean Clash/Mihomo YAML proxy-group snippet containing the
/// selected clean nodes from a batch scan.
String generateCleanGroupYaml(
  List<NodeScanResult> nodes, {
  String groupName = '✨ AI-Clean-Nodes',
}) {
  final names = [
    for (final n in nodes)
      if (n.status == NodeScanStatus.done) n.nodeName,
  ];
  final buf = StringBuffer()
    ..writeln('# FlClash IP Insight · 批量优选纯净节点分组 (${names.length} 节点)')
    ..writeln('proxy-groups:')
    ..writeln('  - name: ${jsonEncode(groupName)}')
    ..writeln('    type: select')
    ..writeln(names.isEmpty ? '    proxies: []' : '    proxies:');
  if (names.isNotEmpty) {
    for (final name in names) {
      buf.writeln('      - ${jsonEncode(name)}');
    }
  }
  return buf.toString();
}

/// Scans a proxy group concurrently through FlClash Go Core without changing
/// the user's active outbound selection.
///
/// Routes `IPPure` through Go Core per node (fixing IP mismatch on non-active
/// nodes), uses 72h disk cache & 429 cooldown backoff, and optionally collects
/// ChatGPT PoW degradation + Google 送中 status per node.
Future<void> runBatchNodeScan({
  required CoreController core,
  required Dio dio,
  required IpInsightEvaluator evaluator,
  required IpInsightSettings settings,
  required List<String> nodeNames,
  required bool Function() isCancelled,
  required void Function(NodeScanResult result) onNodeUpdate,
  int concurrency = 3,
  bool includeDeepAiRisk = true,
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

        final futures = <Future<Object?>>[
          evaluator.evaluate(
            dio,
            ipInfo.ip,
            abuseIpDbKey: settings.abuseIpDbKey,
            ipqsKey: settings.ipqsKey,
            core: core,
            proxyName: nodeName,
            includeDnsbl: false,
          ),
          checkServices(
            core,
            proxyName: nodeName,
            targets: _batchServiceTargets,
            timeout: const Duration(seconds: 6),
          ),
          if (includeDeepAiRisk)
            core
                .probeAiRisk(
                  proxyName: nodeName,
                  exitCountry: ipInfo.countryCode,
                  timeoutMs: 6500,
                )
                .then<AiRiskReport?>(AiRiskReport.fromCoreJson)
                .catchError((_) => null)
          else
            Future<AiRiskReport?>.value(null),
        ];

        final results = await Future.wait(futures);
        if (isCancelled()) return;

        var report = results[0]! as IpInsightReport;
        final services = results[1]! as Map<ServiceTarget, ServiceCheck>;
        final aiRisk = results[2] as AiRiskReport?;

        final exitCc = (report.countryCode ?? ipInfo.countryCode).toUpperCase();
        final ytCc = services[ServiceTarget.youtube]?.region?.toUpperCase();
        final gemCc = services[ServiceTarget.gemini]?.region?.toUpperCase();
        final googleCn =
            (aiRisk?.google.redirectedToCn ?? false) ||
            (exitCc.isNotEmpty &&
                exitCc != 'CN' &&
                exitCc != 'HK' &&
                exitCc != 'MO' &&
                (ytCc == 'CN' ||
                    ytCc == 'HK' ||
                    gemCc == 'CN' ||
                    gemCc == 'HK'));

        if (googleCn) {
          report = evaluator.applyGoogleRedirectStatus(
            report,
            googleRedirectedToCn: true,
          );
        }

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
            countryCode: exitCc,
            delayMs: delayMs,
            score: report.estimatedScore,
            grade: report.estimatedGrade,
            networkKind: report.networkKind,
            broadcastKind: report.broadcastKind,
            aiAvailable: aiAvail,
            aiTotal: aiTargets.length,
            netflixStatus: services[ServiceTarget.netflix]?.status,
            chatGptRiskStatus: aiRisk?.chatGpt.status,
            powDifficulty: aiRisk?.chatGpt.powDifficulty,
            googleRedirectedToCn: googleCn,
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

  final workerCount = targets.length < concurrency
      ? targets.length
      : concurrency;
  await Future.wait([for (var i = 0; i < workerCount; i++) worker()]);
}
