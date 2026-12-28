import 'dart:convert';
import 'dart:typed_data';
import 'telemetry.dart';

/// Descriptive data completeness, not a medical quality score.
class SessionQuality {
  SessionQuality(this.session);
  final TelemetrySession session;
  int get expectedBins => (session.durationMs / 1000).ceil();
  int _bins(bool Function(TelemetryRow) valid) => session.samples
      .where((r) => r.ms >= 0 && r.ms < session.durationMs && valid(r))
      .map((r) => r.ms ~/ 1000).toSet().length;
  int get noiseBins => _bins((r) => !r.tts && r.noise?.isFinite == true);
  int get motionBins => _bins((r) => r.motion?.isFinite == true);
  int get jointBins => _bins((r) => !r.tts && r.noise?.isFinite == true && r.motion?.isFinite == true);
  int get ttsBins => _bins((r) => r.tts);
  double? fraction(int bins) => expectedBins == 0 ? null : bins / expectedBins;
  int get hrPackets => session.blePackets.where((p) => p.validHeartRate).length;
  int get poorContact => session.blePackets.where((p) => p.contact == 'poor').length;
  int get rmssdPackets => session.blePackets.where((p) => p.rmssd != null).length;
  int get observations => session.rows.where((r) => r.kind == 'annotation' &&
      (r.code == 'observed_discomfort' || r.code == 'observed_no_discomfort')).length;
  String get endReason => session.rows.isNotEmpty && session.rows.last.kind == 'end'
      ? session.rows.last.code : 'unknown';
  bool get partial => endReason == 'interrupted_checkpoint' || endReason == 'unknown';
  String percent(int bins) {
    final f = fraction(bins);
    return f == null ? '—' : '${(f * 100).toStringAsFixed(1)}%';
  }

  static const header = 'session_id,participant_id,mode,signal_version,duration_ms,expected_bins,'
      'noise_bins,motion_bins,joint_bins,tts_bins,ble_packets,valid_hr_packets,poor_contact_packets,'
      'rmssd_packets,independent_annotations,partial,end_reason';
  String get csvLine => [
    session.id, session.participantId ?? '', session.mode, session.signalVersion,
    session.durationMs, expectedBins, noiseBins, motionBins, jointBins, ttsBins,
    session.blePackets.length, hrPackets, poorContact, rmssdPackets,
    observations, partial ? 1 : 0,
    RegExp(r'^[a-z_]+$').hasMatch(endReason) ? endReason : 'unknown',
  ].join(',');
}

Map<String, Uint8List> researchDataset(List<TelemetrySession> sessions) {
  if (sessions.isEmpty || sessions.length > 20 ||
      sessions.any((s) => s.participantId == null) ||
      sessions.map((s) => s.id).toSet().length != sessions.length) {
    throw ArgumentError('Select unique sessions assigned to a participant');
  }
  final entries = <String, Uint8List>{};
  final manifest = StringBuffer('file,participant_id,heart_source,hrv_source,cardiac_origin\n');
  final quality = StringBuffer('${SessionQuality.header}\n');
  Uint8List bytes(String s) => Uint8List.fromList(utf8.encode(s));
  for (final s in sessions) {
    final path = 'sessions/${s.id}.csv';
    entries[path] = s.csv();
    manifest.writeln('$path,${s.participantId},,,${s.bleEnabled ? "ble" : "none"}');
    quality.writeln(SessionQuality(s).csvLine);
  }
  entries['manifest.csv'] = bytes(manifest.toString());
  entries['quality.csv'] = bytes(quality.toString());
  entries['README.txt'] = bytes(
      'CAA-PoC research export. Sensitive pseudonymised data, not anonymous.\n'
      'Verify participant assignments and consent before analysis/sharing.\n'
      'Do not mix legacy and native signal versions in one evaluation.\n'
      'BLE uses receipt time; Health Connect uses measurement time.\n'
      'To include Health Connect, explicitly set cardiac_origin=health_connect and '
      'select heart_source and/or hrv_source per session; default none excludes them.\n'
      'The quality report describes coverage, not clinical validity. '
      'Partial sessions must be reviewed before inclusion.\n');
  if (entries.values.fold<int>(0, (n, v) => n + v.length) > 16 * 1024 * 1024) {
    throw const FormatException('Dataset too large: select fewer sessions');
  }
  return entries;
}
