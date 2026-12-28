class BlePacket {
  BlePacket({required this.ms, required this.segment, required this.bpm,
    required this.contact, required List<int> rrTicks,
    this.rmssd, this.rmssdCount, this.rmssdSpanMs})
      : rrTicks = List.unmodifiable(rrTicks);

  final int ms, segment, bpm;
  final String contact;
  final List<int> rrTicks;
  final double? rmssd;
  final int? rmssdCount, rmssdSpanMs;
  bool get validHeartRate => bpm >= 1 && bpm <= 300 && contact != 'poor';
  List<double> get rrMs => rrTicks.map((v) => v * 1000 / 1024).toList();

  bool get valid => ms >= 0 && segment > 0 && bpm >= 0 && bpm <= 65535 &&
      const ['unknown', 'detected', 'poor'].contains(contact) &&
      rrTicks.length <= 64 && rrTicks.every((v) => v >= 0 && v <= 65535) &&
      (rmssd == null
          ? rmssdCount == null && rmssdSpanMs == null
          : rmssd!.isFinite && rmssd! >= 0 && rmssd! <= 2250 &&
            validHeartRate && rrTicks.isNotEmpty &&
            rmssdCount != null && rmssdCount! >= 30 && rmssdCount! <= 19200 &&
            rmssdSpanMs != null && rmssdSpanMs! >= 45000 && rmssdSpanMs! <= 60000);

  factory BlePacket.fromJson(Map<String, dynamic> j) => BlePacket(
    ms: j['ms'] as int, segment: j['segment'] as int, bpm: j['bpm'] as int,
    contact: j['contact'] as String,
    rrTicks: List<int>.from(j['rr_ticks'] as List),
    rmssd: (j['rmssd_ms'] as num?)?.toDouble(),
    rmssdCount: j['rmssd_count'] as int?,
    rmssdSpanMs: j['rmssd_span_ms'] as int?,
  );

  Map<String, Object?> toJson() => {
    'ms': ms, 'segment': segment, 'bpm': bpm, 'contact': contact,
    'rr_ticks': rrTicks, 'rmssd_ms': rmssd, 'rmssd_count': rmssdCount,
    'rmssd_span_ms': rmssdSpanMs,
  };
}
