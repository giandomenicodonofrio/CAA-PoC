import 'package:flutter/material.dart';
import 'device_bridge.dart';
import 'telemetry.dart';
import 'wearable.dart';

class HealthPanel extends StatefulWidget {
  const HealthPanel({super.key, required this.session, required this.store,
      required this.onChanged, required this.onBusy});
  final TelemetrySession session;
  final TelemetryStore store;
  final VoidCallback onChanged;
  final ValueChanged<bool> onBusy;
  @override
  State<HealthPanel> createState() => _HealthPanelState();
}
class _HealthPanelState extends State<HealthPanel> {
  bool _busy = false;
  String _status = 'Health Connect: verifica disponibilità';

  Future<void> _run(String action) async {
    if (_busy) return;
    setState(() => _busy = true);
    widget.onBusy(true);
    try {
      if (action == 'clear') {
        final s = widget.session;
        final anchor = s.wearableStartMs;
        final previous = s.wearablePoints;
        s.clearWearable();
        try {
          await widget.store.save(s);
        } catch (_) {
          s.wearableStartMs = anchor;
          s.wearablePoints = previous;
          rethrow;
        }
        widget.onChanged();
        if (mounted) setState(() => _status = 'Dati e riferimento temporale rimossi');
        return;
      }
      if (action == 'settings') {
        await DeviceBridge.healthSettings();
        return;
      }
      final status = await DeviceBridge.healthStatus();
      if (status != 'ready') {
        if (mounted) {
          setState(() => _status = status == 'update'
              ? 'Installa o aggiorna Health Connect'
              : 'Health Connect non disponibile');
        }
        return;
      }
      if (action == 'heart_rate_bpm' || action == 'hrv_rmssd_ms') {
        final permissions = await DeviceBridge.requestHealth(action);
        if (mounted) {
          setState(() => _status = permissions.contains(action)
              ? 'Permesso concesso' : 'Permesso non concesso');
        }
        return;
      }
      if (action == 'read') {
        final s = widget.session;
        final start = s.wearableStartMs;
        if (start == null) return;
        final result = await DeviceBridge.readHealth(start, start + s.durationMs);
        final records = (result['records'] as List).map((r) =>
            Map<String, dynamic>.from(r as Map));
        final points = alignWearable(records: records, startEpochMs: start,
            durationMs: s.durationMs, readEpochMs: result['read_ms'] as int);
        final granted = List<String>.from(result['granted'] as List);
        if (!mounted) return;
        final ok = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
          title: const Text('Salvare i campioni cardiaci?'),
          content: Text('Campioni nella finestra: ${points.length}. '
              'Permessi: ${granted.join(", ")}. I campioni precedentemente importati saranno sostituiti. '
              'Conferma che appartengono alla persona osservata.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Salva')),
          ],
        ));
        if (!mounted || ok != true) return;
        final previous = s.wearablePoints;
        s.replaceWearable(points);
        try {
          await widget.store.save(s);
        } catch (_) {
          s.wearablePoints = previous;
          rethrow;
        }
        widget.onChanged();
        if (mounted) {
          setState(() => _status = points.isEmpty
              ? 'Nessun campione nella finestra. Verifica la sincronizzazione del wearable.'
              : '${points.length} campioni salvati');
        }
        return;
      }
      if (mounted) setState(() => _status = 'Health Connect disponibile');
    } catch (_) {
      if (mounted) {
        setState(() => _status = 'Operazione non riuscita. Controlla permessi, provider e finestra temporale.');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        widget.onBusy(false);
      }
    }
  }

  Widget _series(String metric, String source, List<WearablePoint> points) {
    final sorted = [...points]..sort((a, b) => a.elapsedMs.compareTo(b.elapsedMs));
    final latest = sorted.last;
    final unit = metric == 'heart_rate_bpm' ? 'bpm' : 'ms RMSSD';
    final minValue = sorted.map((p) => p.value).reduce((a, b) => a < b ? a : b);
    final maxValue = sorted.map((p) => p.value).reduce((a, b) => a > b ? a : b);
    return Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(metric == 'heart_rate_bpm' ? 'Frequenza cardiaca' : 'HRV', style: const TextStyle(fontWeight: FontWeight.bold)),
        Text(source),
        Text('${sorted.length} campioni · Min ${minValue.toStringAsFixed(1)} / Max ${maxValue.toStringAsFixed(1)} $unit'),
        Text('Ultimo nella sessione: ${latest.value.toStringAsFixed(1)} $unit a ${(latest.elapsedMs / 1000).toStringAsFixed(1)} s'),
        Text('Età del campione al momento della lettura: ${(latest.ageAtReadMs / 1000).round()} s'),
        SizedBox(height: 110, width: double.infinity, child: CustomPaint(
            painter: _PointPlot(sorted, widget.session.durationMs, minValue, maxValue))),
        const Text('Punti alle misure effettive; nessuna interpolazione. Asse X: tempo della sessione.',
            style: TextStyle(fontSize: 11)),
      ],
    )));
  }

  @override
  Widget build(BuildContext context) {
    final groups = <String, List<WearablePoint>>{};
    for (final p in widget.session.wearablePoints) {
      (groups['${p.metric}|${p.source}'] ??= []).add(p);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Wearable · Health Connect', style: TextStyle(fontSize: 22)),
      const Text('Lettura retrospettiva su richiesta; non è streaming né misura di stress. '
          'Le fonti sono separate e il dato può arrivare in ritardo.'),
      if (!widget.session.canImportWearable)
        const Text('Sessione non abilitata al collegamento cardiaco. Avvia una nuova sessione Osservazione + wearable.'),
      if (widget.session.canImportWearable) ...[
        TextButton(onPressed: _busy ? null : () => _run('status'), child: const Text('Verifica Health Connect')),
        OutlinedButton(onPressed: _busy ? null : () => _run('heart_rate_bpm'), child: const Text('Autorizza frequenza cardiaca')),
        OutlinedButton(onPressed: _busy ? null : () => _run('hrv_rmssd_ms'), child: const Text('Autorizza HRV')),
        FilledButton(onPressed: _busy ? null : () => _run('read'), child: const Text('Importa dati della sessione')),
        OutlinedButton(onPressed: _busy ? null : () => _run('clear'), child: const Text('Rimuovi dati cardiaci e riferimento temporale')),
      ],
      TextButton(onPressed: _busy ? null : () => _run('settings'), child: const Text('Impostazioni e revoca permessi')),
      if (_busy) const LinearProgressIndicator(),
      Text(_status),
      for (final e in groups.entries) _series(e.value.first.metric, e.value.first.source, e.value),
    ]);
  }
}

class _PointPlot extends CustomPainter {
  _PointPlot(this.points, this.duration, this.minValue, this.maxValue);
  final List<WearablePoint> points;
  final int duration;
  final double minValue, maxValue;
  @override
  void paint(Canvas canvas, Size size) {
    final span = maxValue == minValue ? 1.0 : maxValue - minValue;
    final axis = Paint()..color = const Color(0xff94a3b8);
    final dot = Paint()..color = const Color(0xff245e91);
    canvas.drawLine(Offset(0, size.height - 4), Offset(size.width, size.height - 4), axis);
    for (final p in points) {
      final x = size.width * p.elapsedMs / (duration == 0 ? 1 : duration);
      final y = (size.height - 8) * (1 - (p.value - minValue) / span) + 4;
      canvas.drawCircle(Offset(x, y), 2.5, dot);
    }
  }
  @override
  bool shouldRepaint(covariant _PointPlot oldDelegate) => true;
}
