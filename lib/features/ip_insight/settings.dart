import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _prefsKey = 'flclash_ip_insight_settings_v2';

@immutable
class CustomProbeRule {
  const CustomProbeRule({
    required this.id,
    required this.name,
    required this.url,
    this.expectedMinStatus = 200,
    this.expectedMaxStatus = 399,
    this.enabled = true,
  });

  final String id;
  final String name;
  final String url;
  final int expectedMinStatus;
  final int expectedMaxStatus;
  final bool enabled;

  CustomProbeRule copyWith({
    String? name,
    String? url,
    int? expectedMinStatus,
    int? expectedMaxStatus,
    bool? enabled,
  }) {
    return CustomProbeRule(
      id: id,
      name: name ?? this.name,
      url: url ?? this.url,
      expectedMinStatus: expectedMinStatus ?? this.expectedMinStatus,
      expectedMaxStatus: expectedMaxStatus ?? this.expectedMaxStatus,
      enabled: enabled ?? this.enabled,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'url': url,
    'expectedMinStatus': expectedMinStatus,
    'expectedMaxStatus': expectedMaxStatus,
    'enabled': enabled,
  };

  factory CustomProbeRule.fromJson(Map<String, dynamic> json) {
    return CustomProbeRule(
      id: (json['id'] as String?) ?? DateTime.now().microsecondsSinceEpoch.toString(),
      name: (json['name'] as String?) ?? 'Custom',
      url: (json['url'] as String?) ?? '',
      expectedMinStatus: (json['expectedMinStatus'] as num?)?.toInt() ?? 200,
      expectedMaxStatus: (json['expectedMaxStatus'] as num?)?.toInt() ?? 399,
      enabled: (json['enabled'] as bool?) ?? true,
    );
  }
}

/// Popular ready-to-add probe presets for developer, AI & cross-border workflows.
const List<CustomProbeRule> builtInCustomProbePresets = [
  CustomProbeRule(
    id: 'preset_cursor',
    name: 'Cursor API',
    url: 'https://api2.cursor.sh/',
    expectedMinStatus: 200,
    expectedMaxStatus: 404,
  ),
  CustomProbeRule(
    id: 'preset_midjourney',
    name: 'Midjourney',
    url: 'https://www.midjourney.com/',
  ),
  CustomProbeRule(
    id: 'preset_steam',
    name: 'Steam Store',
    url: 'https://store.steampowered.com/',
  ),
  CustomProbeRule(
    id: 'preset_paypal',
    name: 'PayPal',
    url: 'https://www.paypal.com/',
  ),
  CustomProbeRule(
    id: 'preset_reddit',
    name: 'Reddit',
    url: 'https://www.reddit.com/robots.txt',
  ),
];

@immutable
class CustomProbeResult {
  const CustomProbeResult({
    required this.rule,
    required this.available,
    this.statusCode,
    this.latencyMs,
    this.error,
  });

  final CustomProbeRule rule;
  final bool available;
  final int? statusCode;
  final int? latencyMs;
  final String? error;
}

@immutable
class IpInsightSettings {
  const IpInsightSettings({
    this.guardEnabled = true,
    this.guardMinScore = 60,
    this.guardAnchorCountry,
    this.cellularDataSaver = true,
    this.abuseIpDbKey = '',
    this.ipqsKey = '',
    this.hideLowScoreNodes = false,
    this.customProbes = const [
      CustomProbeRule(
        id: 'preset_cursor',
        name: 'Cursor API',
        url: 'https://api2.cursor.sh/',
        expectedMinStatus: 200,
        expectedMaxStatus: 404,
      ),
      CustomProbeRule(
        id: 'preset_reddit',
        name: 'Reddit',
        url: 'https://www.reddit.com/robots.txt',
      ),
    ],
  });

  final bool guardEnabled;
  final int guardMinScore;
  final String? guardAnchorCountry;
  final bool cellularDataSaver;
  final String abuseIpDbKey;
  final String ipqsKey;
  final bool hideLowScoreNodes;
  final List<CustomProbeRule> customProbes;

  bool get hasAbuseIpDbKey => abuseIpDbKey.trim().isNotEmpty;
  bool get hasIpqsKey => ipqsKey.trim().isNotEmpty;

  IpInsightSettings copyWith({
    bool? guardEnabled,
    int? guardMinScore,
    String? guardAnchorCountry,
    bool clearAnchorCountry = false,
    bool? cellularDataSaver,
    String? abuseIpDbKey,
    String? ipqsKey,
    bool? hideLowScoreNodes,
    List<CustomProbeRule>? customProbes,
  }) {
    return IpInsightSettings(
      guardEnabled: guardEnabled ?? this.guardEnabled,
      guardMinScore: guardMinScore ?? this.guardMinScore,
      guardAnchorCountry: clearAnchorCountry
          ? null
          : (guardAnchorCountry ?? this.guardAnchorCountry),
      cellularDataSaver: cellularDataSaver ?? this.cellularDataSaver,
      abuseIpDbKey: abuseIpDbKey ?? this.abuseIpDbKey,
      ipqsKey: ipqsKey ?? this.ipqsKey,
      hideLowScoreNodes: hideLowScoreNodes ?? this.hideLowScoreNodes,
      customProbes: customProbes ?? this.customProbes,
    );
  }

  Map<String, dynamic> toJson() => {
    'guardEnabled': guardEnabled,
    'guardMinScore': guardMinScore,
    'guardAnchorCountry': guardAnchorCountry,
    'cellularDataSaver': cellularDataSaver,
    'abuseIpDbKey': abuseIpDbKey,
    'ipqsKey': ipqsKey,
    'hideLowScoreNodes': hideLowScoreNodes,
    'customProbes': [for (final r in customProbes) r.toJson()],
  };

  factory IpInsightSettings.fromJson(Map<String, dynamic> json) {
    final rawProbes = json['customProbes'];
    final probes = rawProbes is List
        ? rawProbes
            .whereType<Map>()
            .map((e) => CustomProbeRule.fromJson(Map<String, dynamic>.from(e)))
            .where((r) => r.url.isNotEmpty)
            .toList()
        : const IpInsightSettings().customProbes;

    return IpInsightSettings(
      guardEnabled: (json['guardEnabled'] as bool?) ?? true,
      guardMinScore: (json['guardMinScore'] as num?)?.toInt().clamp(20, 95) ?? 60,
      guardAnchorCountry: json['guardAnchorCountry'] as String?,
      cellularDataSaver: (json['cellularDataSaver'] as bool?) ?? true,
      abuseIpDbKey: (json['abuseIpDbKey'] as String?) ?? '',
      ipqsKey: (json['ipqsKey'] as String?) ?? '',
      hideLowScoreNodes: (json['hideLowScoreNodes'] as bool?) ?? false,
      customProbes: probes,
    );
  }
}

class IpInsightSettingsStore {
  Future<IpInsightSettings> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null || raw.isEmpty) return const IpInsightSettings();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return IpInsightSettings.fromJson(decoded);
      }
    } catch (_) {}
    return const IpInsightSettings();
  }

  Future<void> save(IpInsightSettings settings) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, jsonEncode(settings.toJson()));
    } catch (_) {}
  }
}
