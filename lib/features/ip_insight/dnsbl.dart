import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import 'models.dart';

/// DNSBL zones checked over DoH. Unavailable zones are not treated as clean.
const List<({String zone, String label})> verifiedDnsblZones = [
  (zone: 'b.barracudacentral.org', label: 'Barracuda'),
  (zone: 'psbl.surriel.com', label: 'PSBL'),
  (zone: 'dnsbl.dronebl.org', label: 'DroneBL'),
  (zone: 'all.s5h.net', label: 'S5H'),
  (zone: 'dnsbl-1.uceprotect.net', label: 'UCEPROTECT-1'),
];

/// Returns the `/24` IPv4 subnet prefix (e.g. `203.0.113.0/24`), or null if
/// [ip] is not a valid IPv4 address.
String? ipv4Subnet24(String ip) {
  final octets = _parseIpv4Octets(ip);
  if (octets == null) return null;
  return '${octets[0]}.${octets[1]}.${octets[2]}.0/24';
}

/// Reverses IPv4 octets for RFC 5782 DNSBL lookup (`1.2.3.4` -> `4.3.2.1`).
String? reverseIpv4(String ip) {
  final octets = _parseIpv4Octets(ip);
  if (octets == null) return null;
  return '${octets[3]}.${octets[2]}.${octets[1]}.${octets[0]}';
}

/// Queries all 5 live-verified DNSBL zones over DoH JSON (zero UDP 53 leak).
Future<DnsblReport> runDnsblCheck(
  Dio dio,
  String ip, {
  Duration timeout = const Duration(seconds: 6),
  CancelToken? cancelToken,
}) async {
  final reversed = reverseIpv4(ip);
  final subnet = ipv4Subnet24(ip);
  if (reversed == null) {
    return DnsblReport(
      checkedAt: DateTime.now(),
      ip: ip,
      subnet24: subnet,
      zones: const [],
    );
  }

  final results = await Future.wait([
    for (final entry in verifiedDnsblZones)
      _queryDnsblZone(
        dio,
        reversed: reversed,
        zone: entry.zone,
        label: entry.label,
        timeout: timeout,
        cancelToken: cancelToken,
      ),
  ]);

  return DnsblReport(
    checkedAt: DateTime.now(),
    ip: ip,
    subnet24: subnet,
    zones: List.unmodifiable(results),
  );
}

Future<DnsblZoneResult> _queryDnsblZone(
  Dio dio, {
  required String reversed,
  required String zone,
  required String label,
  required Duration timeout,
  CancelToken? cancelToken,
}) async {
  final qname = '$reversed.$zone';
  final endpoints = [
    'https://cloudflare-dns.com/dns-query?name=$qname&type=A',
    'https://dns.google/resolve?name=$qname&type=A',
  ];
  String? refusalCode;

  for (final url in endpoints) {
    if (cancelToken?.isCancelled == true) break;
    try {
      final res = await dio
          .get<String>(
            url,
            cancelToken: cancelToken,
            options: Options(
              responseType: ResponseType.plain,
              headers: const {'Accept': 'application/dns-json'},
              validateStatus: (_) => true,
            ),
          )
          .timeout(timeout);
      if (res.statusCode != 200 || (res.data ?? '').isEmpty) continue;
      final decoded = jsonDecode(res.data!);
      if (decoded is! Map<String, dynamic>) continue;
      final parsed = parseDnsblAnswer(decoded);
      if (parsed.error) {
        refusalCode ??= parsed.returnCode;
        continue;
      }
      return DnsblZoneResult(
        zone: zone,
        label: label,
        listed: parsed.listed,
        returnCode: parsed.returnCode,
        error: parsed.error,
      );
    } catch (_) {
      continue;
    }
  }

  return DnsblZoneResult(
    zone: zone,
    label: label,
    listed: false,
    returnCode: refusalCode,
    error: true,
  );
}

/// Parses a DoH JSON response (`Status` + `Answer`) for a DNSBL query.
///
/// Defensively rejects `127.255.255.*` resolver-refusal error codes (RFC 5782 /
/// Spamhaus open-resolver block) and any non-`127.x.x.x` A records so they
/// never cause false positive listings.
({bool listed, String? returnCode, bool error}) parseDnsblAnswer(
  Map<String, dynamic> json,
) {
  if (json['TC'] == true) return (listed: false, returnCode: null, error: true);
  final status = json['Status'];
  // Status 3 = NXDOMAIN (clean / not listed).
  if (status == 3) {
    return (listed: false, returnCode: null, error: false);
  }
  if (status != 0) {
    return (listed: false, returnCode: null, error: true);
  }

  final answers = json['Answer'];
  if (answers == null || (answers is List && answers.isEmpty)) {
    return (listed: false, returnCode: null, error: false);
  }
  if (answers is! List || answers.any((answer) => answer is! Map)) {
    return (listed: false, returnCode: null, error: true);
  }

  String? listing;
  var unexpectedA = false;
  for (final raw in answers.whereType<Map>()) {
    if (raw['type'] != 1) continue;
    final data = raw['data'];
    if (data is! String || _parseIpv4Octets(data)?.first != 127) {
      unexpectedA = true;
      continue;
    }
    // Provider-specific refusal codes are not listings.
    if (data.startsWith('127.255.255.')) {
      return (listed: false, returnCode: data, error: true);
    }
    listing ??= data;
  }

  if (listing != null && !unexpectedA) {
    return (listed: true, returnCode: listing, error: false);
  }
  return (listed: false, returnCode: null, error: true);
}

final _ipv4OctetPattern = RegExp(r'^(0|[1-9][0-9]{0,2})$');

List<int>? _parseIpv4Octets(String ip) {
  final parts = ip.trim().split('.');
  if (parts.length != 4) return null;
  final out = <int>[];
  for (final p in parts) {
    if (!_ipv4OctetPattern.hasMatch(p)) return null;
    final v = int.tryParse(p);
    if (v == null || v < 0 || v > 255) return null;
    out.add(v);
  }
  return out;
}
