import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'models.dart';

const _historyFileName = 'ip_insight_history_v1.json';
const _maxHistoryEntries = 200;

@immutable
class IpCheckHistoryEntry {
  const IpCheckHistoryEntry({
    required this.timestamp,
    required this.nodeName,
    required this.ip,
    required this.score,
    required this.grade,
    required this.networkKind,
    required this.broadcastKind,
    required this.aiAvailable,
    required this.aiTotal,
    required this.isPeakHour,
    this.countryCode,
    this.avgMs,
    this.lossPercent,
  });

  final DateTime timestamp;
  final String nodeName;
  final String ip;
  final int score;
  final IpPurityGrade grade;
  final IpNetworkKind networkKind;
  final IpBroadcastKind broadcastKind;
  final String? countryCode;
  final int aiAvailable;
  final int aiTotal;
  final int? avgMs;
  final double? lossPercent;
  final bool isPeakHour;

  Map<String, dynamic> toJson() => {
    'timestamp': timestamp.millisecondsSinceEpoch,
    'nodeName': nodeName,
    'ip': ip,
    'score': score,
    'grade': grade.name,
    'networkKind': networkKind.name,
    'broadcastKind': broadcastKind.name,
    'countryCode': countryCode,
    'aiAvailable': aiAvailable,
    'aiTotal': aiTotal,
    'avgMs': avgMs,
    'lossPercent': lossPercent,
    'isPeakHour': isPeakHour,
  };

  factory IpCheckHistoryEntry.fromJson(Map<String, dynamic> json) {
    final ts = (json['timestamp'] as num?)?.toInt() ?? 0;
    return IpCheckHistoryEntry(
      timestamp: DateTime.fromMillisecondsSinceEpoch(ts),
      nodeName: (json['nodeName'] as String?) ?? 'Active',
      ip: (json['ip'] as String?) ?? '',
      score: (json['score'] as num?)?.toInt() ?? 0,
      grade: IpPurityGrade.values.asNameMap()[json['grade']] ?? IpPurityGrade.moderate,
      networkKind:
          IpNetworkKind.values.asNameMap()[json['networkKind']] ?? IpNetworkKind.unknown,
      broadcastKind:
          IpBroadcastKind.values.asNameMap()[json['broadcastKind']] ??
          IpBroadcastKind.unknown,
      countryCode: json['countryCode'] as String?,
      aiAvailable: (json['aiAvailable'] as num?)?.toInt() ?? 0,
      aiTotal: (json['aiTotal'] as num?)?.toInt() ?? 6,
      avgMs: (json['avgMs'] as num?)?.toInt(),
      lossPercent: (json['lossPercent'] as num?)?.toDouble(),
      isPeakHour: (json['isPeakHour'] as bool?) ?? false,
    );
  }
}

@immutable
class NodeHealthSummary {
  const NodeHealthSummary({
    required this.nodeName,
    required this.samples,
    required this.avgScore,
    required this.peakAvgScore,
    required this.avgAiRate,
    required this.lastCheckedAt,
    this.lastCountryCode,
    this.lastIp,
  });

  final String nodeName;
  final int samples;
  final double avgScore;
  final double? peakAvgScore;
  final double avgAiRate;
  final DateTime lastCheckedAt;
  final String? lastCountryCode;
  final String? lastIp;
}

/// Computes per-node historical stability rankings (including peak-hour 20:00-23:59 stats).
List<NodeHealthSummary> buildNodeHealthRankings(
  List<IpCheckHistoryEntry> entries,
) {
  final grouped = <String, List<IpCheckHistoryEntry>>{};
  for (final e in entries) {
    final key = e.nodeName.isNotEmpty ? e.nodeName : e.ip;
    grouped.putIfAbsent(key, () => []).add(e);
  }
  final summaries = <NodeHealthSummary>[];
  for (final entry in grouped.entries) {
    final list = entry.value..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    final avgScore =
        list.fold<int>(0, (sum, e) => sum + e.score) / list.length;
    final peak = list.where((e) => e.isPeakHour).toList();
    final peakAvg = peak.isEmpty
        ? null
        : peak.fold<int>(0, (sum, e) => sum + e.score) / peak.length;
    final aiRate =
        list.fold<double>(
          0,
          (sum, e) => sum + (e.aiTotal == 0 ? 0 : e.aiAvailable / e.aiTotal),
        ) /
        list.length;
    summaries.add(
      NodeHealthSummary(
        nodeName: entry.key,
        samples: list.length,
        avgScore: avgScore,
        peakAvgScore: peakAvg,
        avgAiRate: aiRate,
        lastCheckedAt: list.first.timestamp,
        lastCountryCode: list.first.countryCode,
        lastIp: list.first.ip,
      ),
    );
  }
  summaries.sort((a, b) {
    final scoreCmp = b.avgScore.compareTo(a.avgScore);
    if (scoreCmp != 0) return scoreCmp;
    return b.avgAiRate.compareTo(a.avgAiRate);
  });
  return summaries;
}

class IpInsightHistoryStore {
  Future<void> _writeChain = Future<void>.value();

  Future<File?> _file() async {
    try {
      final dir = await getApplicationSupportDirectory();
      return File(p.join(dir.path, _historyFileName));
    } catch (_) {
      return null;
    }
  }

  Future<List<IpCheckHistoryEntry>> load() async {
    try {
      final file = await _file();
      if (file == null || !await file.exists()) return const [];
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((e) => IpCheckHistoryEntry.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<List<IpCheckHistoryEntry>> append(
    List<IpCheckHistoryEntry> existing,
    IpCheckHistoryEntry entry,
  ) {
    final next = [entry, ...existing];
    if (next.length > _maxHistoryEntries) {
      next.removeRange(_maxHistoryEntries, next.length);
    }
    return _enqueueWrite(() => _writeNow(next)).then((_) => next);
  }

  Future<void> clear() => _enqueueWrite(() => _writeNow(const []));

  Future<void> _enqueueWrite(Future<void> Function() task) {
    final run = _writeChain.then((_) => task(), onError: (_) => task());
    _writeChain = run.catchError((_) {});
    return run;
  }

  Future<void> _writeNow(List<IpCheckHistoryEntry> entries) async {
    try {
      final file = await _file();
      if (file == null) return;
      await file.writeAsString(
        jsonEncode([for (final e in entries) e.toJson()]),
      );
    } catch (_) {}
  }
}
