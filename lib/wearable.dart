class WearablePoint {
  const WearablePoint(this.elapsedMs, this.metric, this.value, this.source,
      this.ageAtReadMs);
  final int elapsedMs, ageAtReadMs;
  final String metric, source;
  final double value;

  Map<String, Object?> toJson() => {
    'ms': elapsedMs, 'metric': metric, 'value': value,
    'source': source, 'age_at_read_ms': ageAtReadMs,
  };

  factory WearablePoint.fromJson(Map<String, dynamic> j) {
    final point = WearablePoint(j['ms'] as int, j['metric'] as String,
        (j['value'] as num).toDouble(), j['source'] as String,
        j['age_at_read_ms'] as int);
    if (!point.valid) throw const FormatException('Campione wearable non valido');
    return point;
  }

  bool get valid => elapsedMs >= 0 && ageAtReadMs >= 0 &&
      (metric == 'heart_rate_bpm' || metric == 'hrv_rmssd_ms') &&
      value.isFinite && value > 0 && value <= 1000 &&
      source.length <= 200 && RegExp(r'^[A-Za-z0-9_][A-Za-z0-9_.]*$').hasMatch(source);
}

/// Uses measurement time, not the time the provider returned the record.
List<WearablePoint> alignWearable({
  required Iterable<Map<String, dynamic>> records,
  required int startEpochMs, required int durationMs, required int readEpochMs,
}) {
  final result = <WearablePoint>[];
  final keys = <String>{};
  for (final record in records) {
    final timestamp = record['time_ms'] as int;
    final relative = timestamp - startEpochMs;
    if (relative < 0 || relative > durationMs || timestamp > readEpochMs) continue;
    final p = WearablePoint(relative, record['metric'] as String,
        (record['value'] as num).toDouble(), record['source'] as String,
        readEpochMs - timestamp);
    if (!p.valid) continue;
    final key = [p.elapsedMs, p.metric, p.source, p.value].join('|');
    if (keys.add(key)) result.add(p);
  }
  result.sort((a, b) => a.elapsedMs.compareTo(b.elapsedMs));
  return List.unmodifiable(result);
}
