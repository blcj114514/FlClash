import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:fl_clash/core/controller.dart';
import 'package:flutter/foundation.dart';

enum LinkQualityGrade { excellent, good, unstable, poor }

enum NatType {
  fullOrCone,
  symmetric,
  singleServer,
  udpBlocked,
  udpUnsupported,
  unknown,
}

@immutable
class LinkHealthReport {
  const LinkHealthReport({
    required this.checkedAt,
    required this.sent,
    required this.received,
    required this.lossPercent,
    required this.samplesMs,
    required this.grade,
    required this.natType,
    this.minMs,
    this.avgMs,
    this.maxMs,
    this.jitterMs,
    this.downloadMbps,
    this.ttfbMs,
    this.stunMappedAddress,
    this.stunMappedAddress2,
    this.stunChains = const [],
    this.testedViaProxy = false,
  });

  final DateTime checkedAt;
  final int sent;
  final int received;
  final double lossPercent;
  final List<int?> samplesMs;
  final int? minMs;
  final int? avgMs;
  final int? maxMs;
  final double? jitterMs;
  final double? downloadMbps;
  final int? ttfbMs;
  final LinkQualityGrade grade;
  final NatType natType;
  final String? stunMappedAddress;
  final String? stunMappedAddress2;
  final List<String> stunChains;
  final bool testedViaProxy;
}

/// Runs real continuous RTT probes (jitter + packet loss), lightweight
/// Cloudflare download throughput test (optional, 1.5 MB), and real proxy-routed
/// RFC 5389 STUN UDP NAT type detection via Go Core (`probe.udpNat`).
Future<LinkHealthReport> runLinkHealthCheck(
  Dio dio, {
  CoreController? core,
  String proxyName = '',
  int probeCount = 8,
  bool includeThroughput = true,
  CancelToken? cancelToken,
}) async {
  final samples = <int?>[];
  const probeUrl = 'https://www.gstatic.com/generate_204';

  for (var i = 0; i < probeCount; i++) {
    if (cancelToken?.isCancelled == true) break;
    final sw = Stopwatch()..start();
    try {
      final res = await dio
          .get<void>(
            '$probeUrl?t=${DateTime.now().microsecondsSinceEpoch}',
            cancelToken: cancelToken,
            options: Options(
              responseType: ResponseType.plain,
              validateStatus: (_) => true,
              headers: const {'Cache-Control': 'no-cache'},
            ),
          )
          .timeout(const Duration(milliseconds: 3500));
      sw.stop();
      if (res.statusCode != null &&
          res.statusCode! >= 200 &&
          res.statusCode! < 400) {
        samples.add(sw.elapsedMilliseconds);
      } else {
        samples.add(null);
      }
    } catch (_) {
      sw.stop();
      samples.add(null);
    }
    if (i + 1 < probeCount) {
      await Future<void>.delayed(const Duration(milliseconds: 120));
    }
  }

  final valid = samples.whereType<int>().toList();
  final sent = samples.length;
  final received = valid.length;
  final lossPercent = sent == 0 ? 100.0 : ((sent - received) * 100.0 / sent);

  int? minMs;
  int? maxMs;
  int? avgMs;
  double? jitterMs;
  if (valid.isNotEmpty) {
    minMs = valid.reduce(math.min);
    maxMs = valid.reduce(math.max);
    avgMs = (valid.reduce((a, b) => a + b) / valid.length).round();
    if (valid.length >= 2) {
      var diffSum = 0;
      for (var i = 1; i < valid.length; i++) {
        diffSum += (valid[i] - valid[i - 1]).abs();
      }
      jitterMs = diffSum / (valid.length - 1);
    } else {
      jitterMs = 0;
    }
  }

  // Run lightweight throughput + real proxy-routed STUN NAT probe in parallel.
  final extra = await Future.wait([
    includeThroughput
        ? _measureCloudflareThroughput(dio, cancelToken: cancelToken)
        : Future<({double? mbps, int? ttfbMs})>.value((
            mbps: null,
            ttfbMs: null,
          )),
    _probeStunViaCore(core, proxyName: proxyName),
  ]);

  final throughput = extra[0] as ({double? mbps, int? ttfbMs});
  final stun = extra[1] as StunOutcome;

  final grade = _gradeLink(
    lossPercent: lossPercent,
    avgMs: avgMs,
    jitterMs: jitterMs,
  );

  return LinkHealthReport(
    checkedAt: DateTime.now(),
    sent: sent,
    received: received,
    lossPercent: lossPercent,
    samplesMs: List.unmodifiable(samples),
    minMs: minMs,
    avgMs: avgMs,
    maxMs: maxMs,
    jitterMs: jitterMs,
    downloadMbps: throughput.mbps,
    ttfbMs: throughput.ttfbMs,
    grade: grade,
    natType: stun.type,
    stunMappedAddress: stun.mapped1,
    stunMappedAddress2: stun.mapped2,
    stunChains: stun.chains,
    testedViaProxy: stun.viaProxy,
  );
}

LinkQualityGrade _gradeLink({
  required double lossPercent,
  int? avgMs,
  double? jitterMs,
}) {
  if (avgMs == null || lossPercent >= 25) return LinkQualityGrade.poor;
  if (lossPercent > 0 || (jitterMs ?? 0) > 65 || avgMs > 420) {
    return LinkQualityGrade.unstable;
  }
  if (avgMs <= 160 && (jitterMs ?? 0) <= 22) {
    return LinkQualityGrade.excellent;
  }
  return LinkQualityGrade.good;
}

Future<({double? mbps, int? ttfbMs})> _measureCloudflareThroughput(
  Dio dio, {
  CancelToken? cancelToken,
}) async {
  // 1.5 MB payload: fast, low cellular impact, enough for stable Mbps estimate.
  const bytes = 1500000;
  final sw = Stopwatch()..start();
  int? ttfb;
  try {
    final res = await dio
        .get<List<int>>(
          'https://speed.cloudflare.com/__down?bytes=$bytes',
          cancelToken: cancelToken,
          options: Options(
            responseType: ResponseType.bytes,
            validateStatus: (_) => true,
          ),
          onReceiveProgress: (received, _) {
            ttfb ??= sw.elapsedMilliseconds;
          },
        )
        .timeout(const Duration(seconds: 10));
    sw.stop();
    final len = res.data?.length ?? 0;
    if (res.statusCode == 200 && len > 0 && sw.elapsedMilliseconds > 0) {
      final seconds = sw.elapsedMilliseconds / 1000.0;
      final mbps = (len * 8) / (seconds * 1000 * 1000);
      return (mbps: double.parse(mbps.toStringAsFixed(1)), ttfbMs: ttfb);
    }
  } catch (_) {}
  return (mbps: null, ttfbMs: null);
}

typedef StunOutcome = ({
  NatType type,
  String? mapped1,
  String? mapped2,
  List<String> chains,
  bool viaProxy,
});

/// Routes dual-server RFC 5389 STUN through FlClash Go Core's actual proxy
/// outbound (`probe.udpNat`), never falling back to bypassing local OS sockets.
Future<StunOutcome> _probeStunViaCore(
  CoreController? core, {
  String proxyName = '',
}) async {
  if (core == null) {
    return (
      type: NatType.unknown,
      mapped1: null,
      mapped2: null,
      chains: const <String>[],
      viaProxy: false,
    );
  }
  try {
    final json = await core.probeUdpNat(proxyName: proxyName, timeoutMs: 5000);
    return parseCoreUdpNatResult(json);
  } catch (_) {
    return (
      type: NatType.unknown,
      mapped1: null,
      mapped2: null,
      chains: const <String>[],
      viaProxy: true,
    );
  }
}

@visibleForTesting
StunOutcome parseCoreUdpNatResult(Map<String, dynamic> json) {
  final rawType = (json['nat-type'] as String?) ?? 'unknown';
  final type = switch (rawType) {
    'cone' => NatType.fullOrCone,
    'symmetric' => NatType.symmetric,
    'single-server' => NatType.singleServer,
    'udp-blocked' => NatType.udpBlocked,
    'udp-unsupported' => NatType.udpUnsupported,
    _ => NatType.unknown,
  };
  final rawChains = json['chains'];
  final chains = rawChains is List
      ? [for (final c in rawChains.whereType<String>()) c]
      : const <String>[];
  final m1 = json['mapped-address-1'] as String?;
  final m2 = json['mapped-address-2'] as String?;
  return (
    type: type,
    mapped1: m1 != null && m1.isNotEmpty ? m1 : null,
    mapped2: m2 != null && m2.isNotEmpty ? m2 : null,
    chains: List.unmodifiable(chains),
    viaProxy: true,
  );
}
