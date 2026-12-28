import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'telemetry.dart';

double median(List<double> values) {
  final sorted = [...values]..sort();
  final n = sorted.length;
  return n.isOdd ? sorted[n ~/ 2] : (sorted[n ~/ 2 - 1] + sorted[n ~/ 2]) / 2;
}

class RobustChannel {
  const RobustChannel(this.center, this.scale, this.count);
  final double center, scale;
  final int count;
  static RobustChannel? fit(Iterable<double> input, double floor) {
    final values = input.where((v) => v.isFinite).toList();
    if (values.length < 60) return null;
    final center = median(values);
    final mad = median(values.map((v) => (v - center).abs()).toList());
    return RobustChannel(center, max(floor, 1.4826 * mad), values.length);
  }
  double deviation(double value) => (value - center).abs() / scale;
}

class ShadowBaseline {
  const ShadowBaseline(this.sessionId, this.noise, this.motion, this.signalVersion);
  final String sessionId, signalVersion;
  final RobustChannel? noise, motion;
  factory ShadowBaseline.fromSession(TelemetrySession session) {
    if (session.mode != 'baseline') throw ArgumentError('Serve una sessione di calibrazione');
    return ShadowBaseline(session.id,
        RobustChannel.fit(session.validValues(true), 2),
        RobustChannel.fit(session.validValues(false), .2), session.signalVersion);
  }
}

class ShadowPoint {
  const ShadowPoint(this.ms, this.noiseZ, this.motionZ, this.score);
  final int ms;
  final double? noiseZ, motionZ, score;
  int get channels => (noiseZ == null ? 0 : 1) + (motionZ == null ? 0 : 1);
  String get status => score == null ? 'abstain' : score! >= 3 ? 'deviation' : 'reference';
}

/// Causal replay. Only samples in the preceding 10 seconds are used.
/// A fused score is available only if both channels have enough coverage.
List<ShadowPoint> replayShadow(TelemetrySession session, ShadowBaseline baseline) {
  if (session.id == baseline.sessionId || session.mode != 'observation' ||
      session.signalVersion != baseline.signalVersion) {
    throw ArgumentError('Sessione di osservazione separata necessaria');
  }
  final samples = session.samples.toList()..sort((a, b) => a.ms.compareTo(b.ms));
  final result = <ShadowPoint>[];
  for (var t = 10000; t <= session.durationMs; t += 5000) {
    final window = samples.where((r) => r.ms > t - 10000 && r.ms <= t);
    double? z(bool noise, RobustChannel? reference) {
      if (reference == null) return null;
      final valid = window.map((r) => noise ? r.noise : r.motion)
          .whereType<double>().where((v) => v.isFinite).toList();
      if (valid.length < 7) return null;
      return reference.deviation(median(valid));
    }
    final noise = z(true, baseline.noise), motion = z(false, baseline.motion);
    result.add(ShadowPoint(t, noise, motion,
        noise == null || motion == null ? null : sqrt((noise * noise + motion * motion) / 2)));
  }
  return List.unmodifiable(result);
}

Uint8List shadowCsv(String sessionId, ShadowBaseline baseline, List<ShadowPoint> points) {
  final output = StringBuffer('algorithm,session_id,baseline_id,elapsed_ms,noise_z,motion_z,score,status,channels\n');
  for (final p in points) {
    output.writeln(['robust-replay-v1', sessionId, baseline.sessionId, p.ms,
      p.noiseZ?.toStringAsFixed(4) ?? '', p.motionZ?.toStringAsFixed(4) ?? '',
      p.score?.toStringAsFixed(4) ?? '', p.status, p.channels].join(','));
  }
  return Uint8List.fromList(utf8.encode(output.toString()));
}
