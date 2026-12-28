import 'dart:convert';

const liveShadowChannels = ['noise', 'motion', 'hr', 'rmssd'];
const liveShadowModes = {
  'environment': 'Rumore + movimento',
  'environment_hr': 'Rumore + movimento + HR',
  'environment_hr_rmssd': 'Rumore + movimento + HR + RMSSD',
};

class LiveShadowModel {
  LiveShadowModel.fromJson(Map<String, dynamic> json)
      : json = Map.unmodifiable(json) {
    if (algorithm != 'robust-window-v1' || !liveShadowModes.containsKey(mode) ||
        !RegExp(r'^[0-9a-f]{16}$').hasMatch(baselineId) ||
        !RegExp(r'^P-[0-9a-f]{12}$').hasMatch(participant)) {
      throw const FormatException('Modello shadow non valido');
    }
  }

  final Map<String, dynamic> json;
  String get algorithm => json['algorithm'] as String;
  String get mode => json['mode'] as String;
  String get baselineId => json['baseline_id'] as String;
  String get participant => json['participant_id'] as String;
  String get encoded => base64Url.encode(utf8.encode(jsonEncode(json)));
}

class LiveShadowPoint {
  LiveShadowPoint.fromJson(Map<String, dynamic> j)
      : ms = j['ms'] as int,
        rowCount = j['row_count'] as int,
        packetCount = j['packet_count'] as int,
        score = (j['score'] as num?)?.toDouble(),
        status = j['status'] as String,
        reason = j['reason'] as String,
        features = _numericMap(j['features']),
        deviations = _numericMap(j['deviations']) {
    if (ms < 10000 || ms > 900000 || rowCount < 1 || packetCount < 0 ||
        !const ['reference', 'deviation', 'abstain'].contains(status) ||
        (score == null) != (status == 'abstain') ||
        (score != null && (!score!.isFinite || score! < 0)) ||
        !RegExp(r'^[a-z_]*$').hasMatch(reason)) {
      throw const FormatException('Stima shadow non valida');
    }
  }
  static Map<String, double> _numericMap(Object? value) {
    final map = Map<String, dynamic>.from(value as Map);
    final result = <String, double>{};
    for (final entry in map.entries) {
      final number = (entry.value as num).toDouble();
      if (!liveShadowChannels.contains(entry.key) || !number.isFinite) {
        throw const FormatException('Feature non valida');
      }
      result[entry.key] = number;
    }
    return Map.unmodifiable(result);
  }
  final int ms, rowCount, packetCount;
  final double? score;
  final String status, reason;
  final Map<String, double> features, deviations;
  String get label => switch (status) {
    'reference' => 'Entro il riferimento tecnico',
    'deviation' => 'Deviazione dal riferimento tecnico',
    _ => 'Astensione: dati insufficienti',
  };
  String vector(Map<String, double> values) =>
      liveShadowChannels.map((key) => values[key]?.toString() ?? '').join('|');
  Map<String, Object?> toJson() => {
    'ms': ms, 'row_count': rowCount, 'packet_count': packetCount,
    'score': score, 'status': status, 'reason': reason,
    'features': features, 'deviations': deviations,
  };
}
