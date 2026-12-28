import 'package:flutter/material.dart';
import 'device_bridge.dart';
import 'shadow.dart';
import 'telemetry.dart';

class ShadowScreen extends StatefulWidget {
  const ShadowScreen({super.key, required this.session, required this.baselines});
  final TelemetrySession session;
  final List<TelemetrySession> baselines;
  @override
  State<ShadowScreen> createState() => _ShadowScreenState();
}

class _ShadowScreenState extends State<ShadowScreen> {
  String? _selected;
  ShadowBaseline? _baseline;
  List<ShadowPoint> _points = [];
  bool _busy = false;
  String _status = '';

  void _run() {
    final selected = widget.baselines.firstWhere((s) => s.id == _selected);
    final baseline = ShadowBaseline.fromSession(selected);
    setState(() {
      _baseline = baseline;
      _points = replayShadow(widget.session, baseline);
      _status = '';
    });
  }

  Future<void> _export() async {
    final baseline = _baseline;
    if (baseline == null || _busy) return;
    setState(() => _busy = true);
    try {
      final saved = await DeviceBridge.exportCsv(
          shadowCsv(widget.session.id, baseline, _points));
      if (mounted) setState(() => _status = saved ? 'CSV esportato' : 'Esportazione annullata');
    } catch (_) {
      if (mounted) setState(() => _status = 'Esportazione non riuscita');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final valid = _points.where((p) => p.score != null).length;
    final deviations = _points.where((p) => p.status == 'deviation').length;
    final baseline = _baseline;
    return PopScope(canPop: !_busy, child: Scaffold(
      appBar: AppBar(title: const Text('Analisi shadow')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Replay sperimentale, non in tempo reale. Non cambia l’interfaccia, '
            'non parla e non rileva stress o emozioni.'),
        const Text('Seleziona solo una calibrazione precedente dello stesso dispositivo, '
            'persona e contesto comparabile. L’app non verifica l’identità.'),
        DropdownButtonFormField<String>(
          value: _selected,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Baseline separata'),
          items: widget.baselines.map((s) => DropdownMenuItem(
              value: s.id, child: Text('${s.id} · ${(s.durationMs / 1000).round()} s'))).toList(),
          onChanged: _busy ? null : (v) => setState(() {
            _selected = v; _baseline = null; _points = [];
          })),
        FilledButton(onPressed: _selected == null || _busy ? null : _run,
            child: const Text('Esegui replay')),
        if (widget.baselines.isEmpty)
          const Text('Registra prima una sessione di calibrazione tecnica.'),
        if (baseline != null) ...[
          const Divider(),
          Text('Rumore: ${baseline.noise?.count ?? 0} campioni di riferimento validati'),
          Text('Movimento: ${baseline.motion?.count ?? 0} campioni di riferimento validati'),
          Text('Finestre valutabili: $valid / ${_points.length}'),
          Text('Deviazioni tecniche: $deviations · Astensioni: ${_points.length - valid}'),
          const Text('Almeno 60 campioni validi per canale nella baseline; '
              'finestre di 10 s, passo 5 s, almeno 7 campioni validi per canale. '
              'Punteggio RMS delle deviazioni normalizzate; soglia sperimentale 3. '
              'Le metriche cardiache sono analizzabili offline, non in questo replay.'),
          FilledButton.icon(onPressed: _busy ? null : _export,
              icon: const Icon(Icons.download), label: const Text('Esporta replay CSV')),
          Text(_status),
          for (final p in _points)
            ListTile(
              title: Text('${p.ms ~/ 1000} s · ${p.status == 'abstain' ? 'Dati insufficienti' : p.status == 'deviation' ? 'Deviazione' : 'Riferimento'}'),
              subtitle: Text('Rumore: ${p.noiseZ?.toStringAsFixed(2) ?? "—"} · '
                  'Movimento: ${p.motionZ?.toStringAsFixed(2) ?? "—"}'),
              trailing: Text(p.score?.toStringAsFixed(2) ?? '—')),
        ],
      ]),
    ));
  }
}
