import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'profile.dart';
import 'wearable.dart';
import 'ble_packet.dart';
import 'device_bridge.dart';
import 'live_shadow.dart';

const telemetryModes = ['observation', 'baseline'];
const observationCodes = ['observed_discomfort', 'observed_no_discomfort', 'uncertain'];
const reviewCodes = ['confirmed_by_observer', 'not_confirmed_by_observer', 'uncertain'];

class TelemetryRow {
  const TelemetryRow(this.ms, this.kind, {this.noise, this.motion,
    this.state = '', this.code = '', this.alertId, this.tts = false});
  final int ms;
  final String kind, state, code;
  final double? noise, motion;
  final int? alertId;
  final bool tts;

  Map<String, Object?> toJson() => {
    'ms': ms, 'kind': kind, 'noise': noise, 'motion': motion,
    'state': state, 'code': code, 'alert_id': alertId, 'tts': tts,
  };
  factory TelemetryRow.fromJson(Map<String, dynamic> j) => TelemetryRow(
    j['ms'] as int, j['kind'] as String,
    noise: (j['noise'] as num?)?.toDouble(), motion: (j['motion'] as num?)?.toDouble(),
    state: j['state'] as String, code: j['code'] as String,
    alertId: j['alert_id'] as int?, tts: j['tts'] as bool,
  );
}

class TelemetrySession {
  TelemetrySession({required this.id, required this.mode,
    required this.noiseThreshold, required this.motionThreshold,
    required this.activation, required this.recovery, this.wearableStartMs,
    this.signalVersion = 'legacy-flutter-v1', this.bleEnabled = false, this.participantId});
  static const maxDurationMs = 15 * 60 * 1000;
  static const maxRows = 3000;
  final String id, mode, signalVersion;
  final double noiseThreshold, motionThreshold;
  final int activation, recovery;
  final bool bleEnabled;
  final String? participantId;
  LiveShadowModel? _shadowModel;
  LiveShadowModel? get shadowModel => _shadowModel;
  List<LiveShadowPoint> _shadowPoints = const [];
  List<LiveShadowPoint> get shadowPoints => _shadowPoints;
  List<BlePacket> _blePackets = const [];
  List<BlePacket> get blePackets => _blePackets;
  int? wearableStartMs;
  List<WearablePoint> wearablePoints = const [];
  bool get canImportWearable => wearableStartMs != null && durationMs > 0;

  void replaceWearable(List<WearablePoint> points) {
    if (!canImportWearable || points.length > 10000 ||
        points.any((p) => !p.valid || p.elapsedMs > durationMs)) {
      throw const FormatException('Dati wearable non validi');
    }
    wearablePoints = List.unmodifiable(points);
  }

  void clearWearable() {
    wearablePoints = const [];
    wearableStartMs = null;
  }
  final List<TelemetryRow> _rows = [];
  List<TelemetryRow> get rows => List.unmodifiable(_rows);
  Iterable<TelemetryRow> get samples => _rows.where((r) => r.kind == 'sample');
  int? _latestAlert;
  int _lastSample = -1000;
  bool get full => _rows.length >= maxRows;
  int get durationMs => _rows.isEmpty ? 0 : _rows.last.ms;
  int get alertCount => _rows.where((r) => r.kind == 'transition' && r.code == 'alert').length;
  int countReview(String code) => _rows.where((r) => r.kind == 'review' && r.code == code).length;
  int get reviewed => reviewCodes.fold(0, (n, c) => n + countReview(c));
  bool get canReview => _latestAlert != null &&
      !_rows.any((r) => r.kind == 'review' && r.alertId == _latestAlert);
  int get unreviewed => alertCount - reviewed;

  factory TelemetrySession.start(Profile p, String mode, {int? wearableStartMs}) {
    if (!telemetryModes.contains(mode)) throw ArgumentError('mode');
    final id = Random.secure().nextInt(1 << 30).toRadixString(16).padLeft(8, '0') +
        Random.secure().nextInt(1 << 30).toRadixString(16).padLeft(8, '0');
    return TelemetrySession(id: id, mode: mode, noiseThreshold: p.noise,
        motionThreshold: p.motion, activation: p.activation, recovery: p.recovery,
        wearableStartMs: wearableStartMs);
  }
  bool _append(TelemetryRow row) {
    if (full || row.ms < durationMs || row.ms > maxDurationMs) return false;
    _rows.add(row);
    return true;
  }
  void sample(int ms, double? noise, double? motion, String state, {required bool tts}) {
    if (ms - _lastSample < 1000) return;
    if (_append(TelemetryRow(ms, 'sample',
      noise: !tts && noise != null && noise.isFinite ? noise : null,
      motion: motion != null && motion.isFinite ? motion : null,
      state: state, alertId: _latestAlert, tts: tts))) {
      _lastSample = ms;
    }
  }
  void transition(int ms, String state) {
    final id = state == 'alert' ? alertCount + 1 : _latestAlert;
    if (_append(TelemetryRow(ms, 'transition', state: state, code: state, alertId: id))) {
      if (state == 'alert') _latestAlert = id;
    }
  }
  void annotate(int ms, String code) {
    if (observationCodes.contains(code)) {
      _append(TelemetryRow(ms, 'annotation', code: code));
    }
  }
  void review(int ms, String code) {
    if (canReview && reviewCodes.contains(code)) {
      _append(TelemetryRow(ms, 'review', code: code, alertId: _latestAlert));
    }
  }
  void finish(int ms, String reason) {
    _append(TelemetryRow(ms.clamp(durationMs, maxDurationMs).toInt(), 'end', code: reason));
  }
  List<double> validValues(bool noise) =>
      samples.map((r) => noise ? r.noise : r.motion).whereType<double>().toList();
  double? percentile(bool noise, double fraction) {
    final values = validValues(noise)..sort();
    if (values.length < 30) return null;
    final rank = ((values.length - 1) * fraction).clamp(0, values.length - 1);
    final lo = rank.floor(), hi = rank.ceil();
    return values[lo] + (values[hi] - values[lo]) * (rank - lo);
  }
  Map<String, Object?> toJson() => {
    'schema': 1, 'id': id, 'mode': mode, 'signal_version': signalVersion,
    'noise_threshold': noiseThreshold,
    'motion_threshold': motionThreshold, 'activation_s': activation,
    'recovery_s': recovery, 'rows': _rows.map((r) => r.toJson()).toList(),
    'wearable_start_ms': wearableStartMs,
    'wearable_points': wearablePoints.map((p) => p.toJson()).toList(),
    'participant_id': participantId,
    'shadow_model': _shadowModel?.json,
    'shadow_points': _shadowPoints.map((p) => p.toJson()).toList(),
    'ble_enabled': bleEnabled,
    'ble_packets': _blePackets.map((p) => p.toJson()).toList(),
  };
  factory TelemetrySession.fromJson(Map<String, dynamic> j) {
    if (j['schema'] != 1) throw const FormatException('Schema');
    final id = j['id'] as String, mode = j['mode'] as String;
    if (id.length != 16 || !RegExp(r'^[0-9a-f]+$').hasMatch(id) ||
        !telemetryModes.contains(mode)) {
      throw const FormatException('Sessione');
    }
    final session = TelemetrySession(id: id, mode: mode,
        noiseThreshold: (j['noise_threshold'] as num).toDouble(),
        motionThreshold: (j['motion_threshold'] as num).toDouble(),
        activation: j['activation_s'] as int, recovery: j['recovery_s'] as int,
        wearableStartMs: j['wearable_start_ms'] as int?,
        signalVersion: j['signal_version'] as String? ?? 'legacy-flutter-v1',
        bleEnabled: j['ble_enabled'] as bool? ?? false,
        participantId: j['participant_id'] as String?);
    if (session.participantId != null &&
        !RegExp(r'^P-[0-9a-f]{12}$').hasMatch(session.participantId!)) {
      throw const FormatException('Codice partecipante non valido');
    }
    for (final item in j['rows'] as List) {
      final row = TelemetryRow.fromJson(Map<String, dynamic>.from(item as Map));
      if (!session._append(row)) throw const FormatException('Riga non valida');
      if (row.kind == 'transition' && row.code == 'alert') {
        session._latestAlert = row.alertId;
      }
    }
    final points = (j['wearable_points'] as List? ?? []).map((p) =>
        WearablePoint.fromJson(Map<String, dynamic>.from(p as Map))).toList();
    if (points.isNotEmpty) session.replaceWearable(points);
    final rawBle = j['ble_packets'] as List? ?? [];
    if (rawBle.length > 3000 || (rawBle.isNotEmpty && !session.bleEnabled)) {
      throw const FormatException('Pacchetti BLE non validi');
    }
    final ble = <BlePacket>[];
    for (final item in rawBle) {
      final packet = BlePacket.fromJson(Map<String, dynamic>.from(item as Map));
      if (!packet.valid || packet.ms > session.durationMs ||
          (ble.isNotEmpty && (packet.ms < ble.last.ms || packet.segment < ble.last.segment))) {
        throw const FormatException('Pacchetto BLE non valido');
      }
      ble.add(packet);
    }
    session._blePackets = List.unmodifiable(ble);
    final model = j['shadow_model'];
    if (model != null) {
      session._shadowModel = LiveShadowModel.fromJson(Map<String, dynamic>.from(model as Map));
      if (session._shadowModel!.participant != session.participantId ||
          session.mode != 'observation' || session.signalVersion != 'native-pcm-v1') {
        throw const FormatException('Associazione shadow non valida');
      }
    }
    final rawShadow = j['shadow_points'] as List? ?? [];
    if (rawShadow.length > 180 || (rawShadow.isNotEmpty && model == null)) {
      throw const FormatException('Stime shadow non valide');
    }
    final shadow = <LiveShadowPoint>[];
    for (final item in rawShadow) {
      final point = LiveShadowPoint.fromJson(Map<String, dynamic>.from(item as Map));
      if (point.ms > session.durationMs || point.rowCount >= session.rows.length ||
          point.packetCount > ble.length || (shadow.isNotEmpty && point.ms <= shadow.last.ms)) {
        throw const FormatException('Riferimenti shadow non validi');
      }
      shadow.add(point);
    }
    session._shadowPoints = List.unmodifiable(shadow);
    return session;
  }
  Uint8List csv() {
    final out = StringBuffer('schema,session_id,mode,elapsed_ms,kind,noise_pcm,movement_m_s2,'
        'detector_state,event_code,alert_id,tts_active,noise_threshold,movement_threshold,'
        'activation_s,recovery_s,heart_rate_bpm,hrv_rmssd_ms,health_source,age_at_read_ms,signal_version,'
        'ble_bpm,ble_contact,ble_rr_ticks,ble_segment,ble_rmssd_ms,ble_rmssd_count,ble_rmssd_span_ms,'
        'shadow_algorithm,shadow_mode,shadow_baseline_id,shadow_model_b64,shadow_features,shadow_deviations,'
        'shadow_score,shadow_status,shadow_reason,shadow_row_count,shadow_packet_count\r\n');
    final model = _shadowModel;
    void write(List<Object?> cells, {LiveShadowPoint? point, bool metadata = false}) {
      final modelCells = model != null && (point != null || metadata)
          ? [model.algorithm, model.mode, model.baselineId, model.encoded]
          : ['', '', '', ''];
      out.writeln([...cells, ...modelCells,
        point == null ? '' : point.vector(point.features),
        point == null ? '' : point.vector(point.deviations),
        point?.score ?? '', point?.status ?? '', point?.reason ?? '',
        point?.rowCount ?? '', point?.packetCount ?? '',
      ].join(','));
    }
    for (final r in _rows) {
      write([4, id, mode, r.ms, r.kind, r.noise?.toStringAsFixed(3) ?? '',
        r.motion?.toStringAsFixed(3) ?? '', r.state, r.code, r.alertId ?? '',
        r.tts ? 1 : 0, noiseThreshold, motionThreshold, activation, recovery,
        '', '', '', '', signalVersion, '', '', '', '', '', '', ''], metadata: r.kind == 'end');
    }
    for (final p in wearablePoints) {
      write([4, id, mode, p.elapsedMs, 'wearable', '', '', '', '', '', '',
        noiseThreshold, motionThreshold, activation, recovery,
        p.metric == 'heart_rate_bpm' ? p.value : '',
        p.metric == 'hrv_rmssd_ms' ? p.value : '', p.source, p.ageAtReadMs, signalVersion, '', '', '', '', '', '', '']);
    }
    for (final p in _blePackets) {
      write([4, id, mode, p.ms, 'ble', '', '', '', '', '', '',
        noiseThreshold, motionThreshold, activation, recovery,
        '', '', '', '', signalVersion, p.bpm, p.contact, p.rrTicks.join('|'), p.segment,
        p.rmssd?.toStringAsFixed(3) ?? '', p.rmssdCount ?? '', p.rmssdSpanMs ?? '']);
    }
    for (final p in _shadowPoints) {
      write([4, id, mode, p.ms, 'shadow', '', '', '', '', '', '',
        noiseThreshold, motionThreshold, activation, recovery,
        '', '', '', '', signalVersion, '', '', '', '', '', '', ''], point: p);
    }
    return Uint8List.fromList(utf8.encode(out.toString()));
  }
}

class TelemetryStore {
  // File backend remains for host-side unit tests only.
  TelemetryStore(ProfileStore profileStore)
      : dir = Directory('${profileStore.dir.path}/telemetry-v1'), _native = false;
  TelemetryStore.android(ProfileStore profileStore)
      : dir = Directory('${profileStore.dir.path}/telemetry-v1'), _native = true;
  final Directory dir;
  final bool _native;
  static const maxSessions = 20;
  File _file(String id) => File('${dir.path}/$id.json');

  Future<List<File>> _files() async {
    if (!await dir.exists()) return [];
    final files = await dir.list().where((e) => e is File && e.path.endsWith('.json')).cast<File>().toList();
    files.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    return files;
  }
  Future<int> count() async => _native ? await DeviceBridge.archiveCount() : (await _files()).length;
  Future<List<TelemetrySession>> list() async {
    final sessions = <TelemetrySession>[];
    if (_native) {
      for (final id in await DeviceBridge.archiveIds()) {
        sessions.add(TelemetrySession.fromJson(Map<String, dynamic>.from(
            jsonDecode(await DeviceBridge.archiveRead(id)) as Map)));
      }
      return sessions;
    }
    for (final file in await _files()) {
      sessions.add(TelemetrySession.fromJson(Map<String, dynamic>.from(
          jsonDecode(await file.readAsString()) as Map)));
    }
    return sessions;
  }
  Future<void> save(TelemetrySession session) async {
    if (_native) {
      await DeviceBridge.archiveWearable(jsonEncode(session.toJson()));
      return;
    }
    await dir.create(recursive: true);
    final file = _file(session.id);
    if (!await file.exists() && await count() >= maxSessions) {
      throw const FileSystemException('Archivio pieno');
    }
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(session.toJson()), flush: true);
    await tmp.rename(file.path);
  }
  Future<String?> assign(String id, String? selection) =>
      DeviceBridge.archiveAssign(id, selection);
  Future<void> delete(String id) async {
    if (_native) {
      await DeviceBridge.archiveDelete(id);
      return;
    }
    if (id.length != 16 || !RegExp(r'^[0-9a-f]+$').hasMatch(id)) throw ArgumentError('id');
    final file = _file(id);
    if (await file.exists()) await file.delete();
  }
  Future<void> deleteAll() async {
    if (_native) {
      await DeviceBridge.archiveDeleteAll();
      return;
    }
    if (await dir.exists()) await dir.delete(recursive: true);
  }
}
