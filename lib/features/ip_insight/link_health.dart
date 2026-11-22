import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

enum LinkQualityGrade { excellent, good, unstable, poor }

enum NatType { fullOrCone, symmetric, udpBlocked, unknown }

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
}

/// Runs real continuous RTT probes (jitter + packet loss), lightweight
/// Cloudflare download throughput test (optional, 1.5 MB), and dual-server
/// RFC 5389 STUN UDP NAT type detection.
Future<LinkHealthReport> runLinkHealthCheck(
  Dio dio, {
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
      if (res.statusCode != null && res.statusCode! >= 200 && res.statusCode! < 400) {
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

  // Run lightweight throughput + STUN NAT probe in parallel.
  final extra = await Future.wait([
    includeThroughput
        ? _measureCloudflareThroughput(dio, cancelToken: cancelToken)
        : Future<({double? mbps, int? ttfbMs})>.value((mbps: null, ttfbMs: null)),
    _probeStunNatType(),
  ]);

  final throughput = extra[0] as ({double? mbps, int? ttfbMs});
  final stun = extra[1] as ({NatType type, String? mapped});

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
    stunMappedAddress: stun.mapped,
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

/// Performs RFC 5389 STUN binding against two independent public STUN servers
/// from the same local UDP port to distinguish Cone NAT vs Symmetric NAT.
Future<({NatType type, String? mapped})> _probeStunNatType() async {
  RawDatagramSocket? socket;
  try {
    socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    final first = await _stunBind(socket, 'stun.cloudflare.com', 3478);
    if (first == null) {
      return (type: NatType.udpBlocked, mapped: null);
    }
    final second = await _stunBind(socket, 'stun.l.google.com', 19302);
    if (second == null) {
      return (type: NatType.fullOrCone, mapped: '${first.ip}:${first.port}');
    }
    final sameMapping = first.ip == second.ip && first.port == second.port;
    return (
      type: sameMapping ? NatType.fullOrCone : NatType.symmetric,
      mapped: '${first.ip}:${first.port}',
    );
  } catch (_) {
    return (type: NatType.udpBlocked, mapped: null);
  } finally {
    socket?.close();
  }
}

Future<({String ip, int port})?> _stunBind(
  RawDatagramSocket socket,
  String host,
  int port,
) async {
  try {
    final addresses = await InternetAddress.lookup(
      host,
      type: InternetAddressType.IPv4,
    ).timeout(const Duration(seconds: 3));
    if (addresses.isEmpty) return null;

    final txId = Uint8List(12);
    final rng = math.Random();
    for (var i = 0; i < 12; i++) {
      txId[i] = rng.nextInt(256);
    }

    // STUN Binding Request (20 bytes): Type 0x0001, Length 0, Magic Cookie 0x2112A442
    final packet = Uint8List(20);
    final bd = ByteData.sublistView(packet);
    bd.setUint16(0, 0x0001);
    bd.setUint16(2, 0x0000);
    bd.setUint32(4, 0x2112A442);
    packet.setRange(8, 20, txId);

    final completer = Completer<({String ip, int port})?>();
    late final StreamSubscription<RawSocketEvent> sub;
    sub = socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final datagram = socket.receive();
      if (datagram == null || datagram.data.length < 20) return;
      final parsed = _parseStunMappedAddress(datagram.data, txId);
      if (parsed != null && !completer.isCompleted) {
        completer.complete(parsed);
      }
    });

    socket.send(packet, addresses.first, port);
    try {
      return await completer.future.timeout(
        const Duration(milliseconds: 2200),
        onTimeout: () => null,
      );
    } finally {
      await sub.cancel();
    }
  } catch (_) {
    return null;
  }
}

({String ip, int port})? _parseStunMappedAddress(
  Uint8List data,
  Uint8List expectedTxId,
) {
  if (data.length < 20) return null;
  final bd = ByteData.sublistView(data);
  if (bd.getUint16(0) != 0x0101) return null; // Binding Success Response
  if (bd.getUint32(4) != 0x2112A442) return null;
  for (var i = 0; i < 12; i++) {
    if (data[8 + i] != expectedTxId[i]) return null;
  }

  var offset = 20;
  final msgLen = bd.getUint16(2);
  final end = math.min(data.length, 20 + msgLen);
  while (offset + 4 <= end) {
    final attrType = bd.getUint16(offset);
    final attrLen = bd.getUint16(offset + 2);
    final valueStart = offset + 4;
    if (valueStart + attrLen > end) break;

    // 0x0020 XOR-MAPPED-ADDRESS, 0x0001 MAPPED-ADDRESS (IPv4 family == 0x01)
    if ((attrType == 0x0020 || attrType == 0x0001) &&
        attrLen >= 8 &&
        data[valueStart + 1] == 0x01) {
      final rawPort = bd.getUint16(valueStart + 2);
      final rawIp = bd.getUint32(valueStart + 4);
      final port = attrType == 0x0020 ? rawPort ^ 0x2112 : rawPort;
      final ipInt = attrType == 0x0020 ? rawIp ^ 0x2112A442 : rawIp;
      final ip =
          '${(ipInt >> 24) & 0xff}.${(ipInt >> 16) & 0xff}.${(ipInt >> 8) & 0xff}.${ipInt & 0xff}';
      return (ip: ip, port: port);
    }
    offset = valueStart + ((attrLen + 3) & ~3);
  }
  return null;
}
