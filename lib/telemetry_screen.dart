import 'dart:math';
import 'package:flutter/material.dart';
import 'device_bridge.dart';
import 'telemetry.dart';
import 'health_panel.dart';
import 'shadow_screen.dart';
import 'ble_packet.dart';
import 'session_quality.dart';
import 'live_shadow.dart';

class TelemetryScreen extends StatefulWidget {
  const TelemetryScreen({super.key, required this.store});
  final TelemetryStore store;
  @override
  State<TelemetryScreen> createState() => _TelemetryScreenState();
}

class _TelemetryScreenState extends State<TelemetryScreen> {
  List<TelemetrySession> _sessions = [];
  String _status = 'Caricamento…';
  bool _busy = false;
  String _filter = 'all';
  bool _readable = false;

  @override
  void initState() {
    super.initState();
    _load();
  }
  Future<void> _load() async {
    setState(() => _busy = true);
    try {
      final sessions = await widget.store.list();
      if (mounted) {
        setState(() {
          _sessions = sessions;
          _readable = true;
          if (_filter != 'all' && _filter != 'unassigned' &&
              !sessions.any((s) => s.participantId == _filter)) {
            _filter = 'all';
          }
          _status = sessions.isEmpty ? 'Nessuna sessione salvata' : '';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _readable = false;
          _sessions = [];
          _status = 'Archivio non leggibile o migrazione interrotta. I dati originali non vengono eliminati in caso di errore di migrazione.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
  Future<void> _delete(String? id) async {
    final ok = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: Text(id == null ? 'Cancellare tutte le sessioni?' : 'Cancellare questa sessione?'),
      content: const Text('L’operazione è irreversibile. Le copie CSV già esportate non saranno cancellate.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Cancella')),
      ],
    ));
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      if (id == null) {
        await widget.store.deleteAll();
      } else {
        await widget.store.delete(id);
      }
      if (mounted) await _load();
    } catch (_) {
      if (mounted) setState(() => _status = 'Cancellazione non riuscita');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<String> get _participants =>
      _sessions.map((s) => s.participantId).whereType<String>().toSet().toList()..sort();

  Future<void> _assign(TelemetrySession s) async {
    if (_busy || !_readable) return;
    final selection = await showDialog<String>(context: context, builder: (context) => SimpleDialog(
      title: const Text('Assegna partecipante'),
      children: [
        const Padding(padding: EdgeInsets.all(16), child: Text(
            'Associa solo sessioni della stessa persona consenziente. '
            'Il codice è casuale, non un nome e non rende i dati anonimi.')),
        SimpleDialogOption(onPressed: () => Navigator.pop(context, 'new'),
            child: const Text('Nuovo codice casuale')),
        for (final code in _participants)
          SimpleDialogOption(onPressed: () => Navigator.pop(context, code), child: Text(code)),
        SimpleDialogOption(onPressed: () => Navigator.pop(context, 'unassigned'),
            child: const Text('Rimuovi associazione')),
        SimpleDialogOption(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
      ],
    ));
    if (selection == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.store.assign(s.id, selection == 'unassigned' ? null : selection);
      if (mounted) await _load();
    } catch (_) {
      if (mounted) setState(() => _status = 'Assegnazione non riuscita');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportDataset() async {
    final candidates = _sessions.where((s) => s.participantId != null).toList();
    final selected = <String>{};
    final ok = await showDialog<bool>(context: context, builder: (context) => StatefulBuilder(
      builder: (context, refresh) => AlertDialog(
        title: const Text('Esporta dataset di ricerca'),
        content: SizedBox(width: 420, child: SingleChildScrollView(child: Column(
          mainAxisSize: MainAxisSize.min, children: [
            const Text('Seleziona solo sessioni autorizzate alla ricerca. Lo ZIP '
                'non è cifrato: contiene dati sensibili pseudonimizzati. '
                'Le sessioni senza partecipante non sono esportabili in blocco.'),
            for (final s in candidates)
              CheckboxListTile(
                value: selected.contains(s.id),
                title: Text(s.participantId!),
                subtitle: Text('${s.id} · ${s.mode} · ${SessionQuality(s).partial ? "parziale" : "salvata"}'),
                onChanged: (value) => refresh(() {
                  if (value == true) { selected.add(s.id); } else { selected.remove(s.id); }
                }),
              ),
          ],
        ))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
          FilledButton(onPressed: selected.isEmpty ? null : () => Navigator.pop(context, true),
              child: const Text('Esporta ZIP')),
        ],
      ),
    ));
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final entries = researchDataset(candidates.where((s) => selected.contains(s.id)).toList());
      final saved = await DeviceBridge.exportDataset(entries);
      if (mounted) setState(() => _status = saved ? 'Dataset esportato' : 'Esportazione annullata');
    } catch (_) {
      if (mounted) setState(() => _status = 'Esportazione non riuscita: seleziona meno sessioni o verifica archivio');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(canPop: !_busy, child: Scaffold(
    appBar: AppBar(title: const Text('Telemetria sperimentale')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Solo metriche numeriche, annotazioni e stato del rilevatore. '
          'Non sono registrati audio, frasi, identificativi NFC o posizione.'),
      const SizedBox(height: 8),
      Text('${_sessions.length} / ${TelemetryStore.maxSessions} sessioni'),
      if (_busy) const LinearProgressIndicator(),
      Text(_status),
      if (_readable) ...[
        DropdownButton<String>(
          isExpanded: true,
          value: _filter,
          onChanged: _busy ? null : (value) => setState(() => _filter = value ?? 'all'),
          items: [
            const DropdownMenuItem(value: 'all', child: Text('Tutti i partecipanti')),
            const DropdownMenuItem(value: 'unassigned', child: Text('Non assegnate')),
            for (final code in _participants) DropdownMenuItem(value: code, child: Text(code)),
          ],
        ),
        FilledButton.icon(onPressed: _busy || _participants.isEmpty ? null : _exportDataset,
            icon: const Icon(Icons.download), label: const Text('Esporta dataset ZIP')),
      ],
      for (final s in _sessions.where((s) => _filter == 'all' ||
          (_filter == 'unassigned' ? s.participantId == null : s.participantId == _filter)))
        ListTile(
          title: Text(s.mode == 'baseline' ? 'Calibrazione tecnica' : 'Osservazione'),
          subtitle: Text('${s.participantId ?? "Non assegnata"} · ${s.id}\n'
              '${(s.durationMs / 1000).round()} s · ${s.alertCount} attivazioni'),
          onTap: _busy ? null : () => Navigator.of(context).push<void>(MaterialPageRoute(
              builder: (_) => _SessionDetails(session: s, store: widget.store,
                  baselines: _sessions.where((b) => b.mode == 'baseline' &&
                      b.signalVersion == s.signalVersion && b.participantId == s.participantId).toList()))),
          trailing: PopupMenuButton<String>(
            enabled: !_busy,
            tooltip: 'Azioni sessione',
            onSelected: (value) {
              if (value == 'assign') { _assign(s); } else { _delete(s.id); }
            },
            itemBuilder: (_) => [
              if (s.shadowModel == null)
                const PopupMenuItem(value: 'assign', child: Text('Assegna partecipante')),
              const PopupMenuItem(value: 'delete', child: Text('Cancella sessione')),
            ],
          ),
        ),
      OutlinedButton(onPressed: _busy || !_readable ? null : () => _delete(null),
          child: const Text('Cancella tutte le sessioni')),
      const Text('Le sessioni sono conservate localmente fino alla cancellazione. '
          'I codici casuali sono pseudonimi: possono essere dati sensibili.'),
    ]),
  ));
}

class _SessionDetails extends StatefulWidget {
  const _SessionDetails({required this.session, required this.store, required this.baselines});
  final TelemetrySession session;
  final TelemetryStore store;
  final List<TelemetrySession> baselines;
  @override
  State<_SessionDetails> createState() => _SessionDetailsState();
}
class _SessionDetailsState extends State<_SessionDetails> {
  bool _busy = false, _healthBusy = false;
  String _status = '';
  Future<void> _export() async {
    if (_busy || _healthBusy) return;
    setState(() => _busy = true);
    try {
      final saved = await DeviceBridge.exportCsv(widget.session.csv());
      if (mounted) setState(() => _status = saved ? 'CSV esportato' : 'Esportazione annullata');
    } catch (_) {
      if (mounted) setState(() => _status = 'Esportazione non riuscita');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _metric(bool noise) {
    final s = widget.session;
    final samples = s.samples.toList();
    final count = s.validValues(noise).length;
    final p50 = s.percentile(noise, .5), p95 = s.percentile(noise, .95);
    final name = noise ? 'Rumore (PCM non calibrato)' : 'Movimento (m/s²)';
    final threshold = noise ? s.noiseThreshold : s.motionThreshold;
    return Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(name, style: const TextStyle(fontWeight: FontWeight.bold)),
        Text('Campioni validi: $count / ${samples.length} · Soglia: $threshold'),
        Text(p50 == null || p95 == null
            ? 'Almeno 30 campioni validi per le statistiche'
            : 'Mediana: ${p50.toStringAsFixed(2)} · P95: ${p95.toStringAsFixed(2)}'),
        if (samples.isNotEmpty)
          SizedBox(height: 140, child: CustomPaint(painter: _Plot(s, noise))),
        const Text('Asse orizzontale: tempo (s). Tratteggio: soglia. '
            'I dati mancanti interrompono la linea.', style: TextStyle(fontSize: 11)),
      ],
    )));
  }

  Widget _qualityCard(SessionQuality q) => Card(child: Padding(
    padding: const EdgeInsets.all(12),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Copertura dei dati', style: TextStyle(fontWeight: FontWeight.bold)),
      Text('Secondi valutabili: ${q.expectedBins}'),
      Text('Rumore valido: ${q.percent(q.noiseBins)}'),
      Text('Movimento valido: ${q.percent(q.motionBins)}'),
      Text('Entrambi validi: ${q.percent(q.jointBins)}'),
      Text('Secondi con TTS: ${q.ttsBins}'),
      Text('Annotazioni indipendenti: ${q.observations}'),
      Text('Fine: ${q.endReason}'),
      const Text('Copertura per intervalli di un secondo; non rappresenta una validazione clinica.'),
    ]),
  ));

  Future<void> _replayLive() async {
    if (_busy || _healthBusy) return;
    setState(() => _busy = true);
    try {
      final r = await DeviceBridge.archiveReplay(widget.session.id);
      if (mounted) {
        setState(() => _status = 'Replay: ${r["points"]} stime, '
            '${r["evaluated"]} valutabili, ${r["mismatches"]} discrepanze');
      }
    } catch (_) {
      if (mounted) setState(() => _status = 'Replay non riuscito');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _liveShadowSummary(TelemetrySession s) {
    final model = s.shadowModel!;
    final points = s.shadowPoints;
    final valid = points.where((p) => p.score != null).toList();
    return Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Shadow live registrato', style: TextStyle(fontWeight: FontWeight.bold)),
        Text(liveShadowModes[model.mode] ?? model.mode),
        Text('Baseline: ${model.baselineId} · ${model.algorithm}'),
        Text('Stime: ${points.length} · Valutabili: ${valid.length} · Astensioni: ${points.length - valid.length}'),
        Text('Deviazioni tecniche: ${valid.where((p) => p.status == "deviation").length}'),
        if (valid.isNotEmpty)
          Text('Ultimo score valutabile: ${valid.last.score!.toStringAsFixed(2)}'),
        for (final p in points.reversed.take(5))
          Text('${(p.ms / 1000).toStringAsFixed(1)} s · ${p.label}'
              '${p.score == null ? "" : " · ${p.score!.toStringAsFixed(2)}"}'),
        const Text('Non è una probabilità di disagio. Baseline e configurazione congelate.'),
        OutlinedButton(onPressed: _busy || _healthBusy ? null : _replayLive,
            child: const Text('Verifica replay live')),
      ],
    )));
  }

  Widget _bleSummary(List<BlePacket> packets) {
    final valid = packets.where((p) => p.validHeartRate).toList();
    final rmssd = packets.where((p) => p.rmssd != null).toList();
    final rrCount = packets.fold<int>(0, (n, p) => n + p.rrTicks.length);
    final segments = packets.map((p) => p.segment).toSet().length;
    return Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Biometria BLE', style: TextStyle(fontWeight: FontWeight.bold)),
        Text('Pacchetti: ${packets.length} · HR utilizzabili: ${valid.length}'),
        Text('Intervalli RR ricevuti: $rrCount · Segmenti di connessione: $segments'),
        Text('Finestre RMSSD valutabili: ${rmssd.length}'),
        if (valid.isNotEmpty)
          Text('HR osservata: ${valid.map((p) => p.bpm).reduce(min)}–'
              '${valid.map((p) => p.bpm).reduce(max)} bpm'),
        if (rmssd.isNotEmpty)
          Text('Ultima stima RMSSD: ${rmssd.last.rmssd!.toStringAsFixed(1)} ms'),
        if (packets.isEmpty) const Text('Nessun pacchetto registrato.'),
        const Text('Timestamp di ricezione del telefono; RR in unità 1/1024 s nel CSV. '
            'Non sono dati Health Connect e non sono interpolati. '
            'Il sensore può non fornire qualità o intervalli RR.'),
      ],
    )));
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    return PopScope(canPop: !_busy && !_healthBusy, child: Scaffold(
      appBar: AppBar(title: const Text('Dettaglio sessione')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(s.mode == 'baseline' ? 'Calibrazione tecnica' : 'Osservazione',
            style: Theme.of(context).textTheme.headlineSmall),
        Text('Durata: ${(s.durationMs / 1000).round()} s'),
        Text('Motore: ${s.signalVersion}'),
        Text('Partecipante: ${s.participantId ?? "Non assegnato"}'),
        _qualityCard(SessionQuality(s)),
        if (s.rows.isNotEmpty && s.rows.last.code == 'interrupted_checkpoint')
          const Text('Sessione parziale recuperata dall’ultimo checkpoint; fine non confermata.'),
        Text('Attivazione: ${s.activation} s · Recupero: ${s.recovery} s'),
        _metric(true), _metric(false),
        if (s.shadowModel != null) _liveShadowSummary(s),
        if (s.bleEnabled) _bleSummary(s.blePackets),
        const Divider(),
        Text('Attivazioni: ${s.alertCount}'),
        Text('Confermate dall’osservatore: ${s.countReview(reviewCodes[0])}'),
        Text('Non confermate: ${s.countReview(reviewCodes[1])}'),
        Text('Incerte: ${s.countReview(reviewCodes[2])} · Non valutate: ${s.unreviewed}'),
        const Text('Valutazioni soggettive, non ground truth. Non consentono di stimare sensibilità o specificità clinica.'),
        if (s.mode == 'baseline')
          const Text('Mediana e P95 descrivono il segnale di questa sessione. '
              'Non sono soglie cliniche e non modificano il profilo automaticamente.'),
        const Divider(),
        for (final r in s.rows.where((r) => r.kind == 'annotation' || r.kind == 'review'))
          ListTile(title: Text(r.code), subtitle: Text('${(r.ms / 1000).toStringAsFixed(1)} s')),
        if (s.mode == 'observation')
          OutlinedButton.icon(onPressed: _busy || _healthBusy ? null : () => Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => ShadowScreen(session: s, baselines: widget.baselines))),
              icon: const Icon(Icons.analytics_outlined), label: const Text('Analisi shadow')),
        AbsorbPointer(absorbing: _busy, child: HealthPanel(session: s, store: widget.store,
            onBusy: (busy) { if (mounted) setState(() => _healthBusy = busy); },
            onChanged: () { if (mounted) setState(() {}); })),
        const Divider(),
        FilledButton.icon(onPressed: _busy || _healthBusy ? null : _export, icon: const Icon(Icons.download),
            label: const Text('Esporta CSV')),
        const Text('CSV non cifrato: salva solo in una destinazione fidata.'),
        Text(_status),
      ]),
    ));
  }
}

class _Plot extends CustomPainter {
  _Plot(this.session, this.noise);
  final TelemetrySession session;
  final bool noise;

  @override
  void paint(Canvas canvas, Size size) {
    final threshold = noise ? session.noiseThreshold : session.motionThreshold;
    final values = session.validValues(noise);
    final top = max(1.0, max(threshold, values.fold<double>(0, max))) * 1.1;
    final bottom = min(0.0, values.fold<double>(0, min));
    final range = top - bottom;
    final duration = max(1000, session.durationMs);
    final axis = Paint()..color = const Color(0xff9ca3af)..strokeWidth = 1;
    final line = Paint()..color = const Color(0xff245e91)..strokeWidth = 2
        ..style = PaintingStyle.stroke;
    final h = max(1.0, size.height - 20);
    final w = max(1.0, size.width);
    double y(double value) => h * (1 - (value - bottom) / range);
    canvas.drawLine(Offset(0, h), Offset(w, h), axis);
    for (double x = 0; x < w; x += 10) {
      canvas.drawLine(Offset(x, y(threshold)), Offset(min(x + 5, w), y(threshold)), axis);
    }
    Offset? previous;
    int? previousMs;
    for (final r in session.samples) {
      final v = noise ? r.noise : r.motion;
      if (v == null) {
        previous = null;
        previousMs = null;
        continue;
      }
      final point = Offset(w * r.ms / duration, y(v));
      if (previous != null && previousMs != null && r.ms - previousMs <= 1500) {
        canvas.drawLine(previous, point, line);
      } else {
        canvas.drawCircle(point, 2, Paint()..color = line.color);
      }
      previous = point;
      previousMs = r.ms;
    }
    final label = TextPainter(text: TextSpan(text: '0 s   ·   ${(duration / 1000).round()} s',
        style: const TextStyle(fontSize: 11, color: Color(0xff475569))),
        textDirection: TextDirection.ltr)..layout(maxWidth: w);
    label.paint(canvas, Offset(0, h + 2));
  }
  @override
  bool shouldRepaint(covariant _Plot oldDelegate) =>
      oldDelegate.session != session || oldDelegate.noise != noise;
}
