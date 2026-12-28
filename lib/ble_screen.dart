import 'dart:async';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'device_bridge.dart';

class BleScreen extends StatefulWidget {
  const BleScreen({super.key});
  @override
  State<BleScreen> createState() => _BleScreenState();
}

class _BleScreenState extends State<BleScreen> with WidgetsBindingObserver {
  Map<String, dynamic> _status = {};
  String _message = '';
  bool _busy = false, _polling = false, _foreground = true;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startPoll();
  }

  void _startPoll() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 750), (_) {
      unawaited(_refresh());
    });
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    if (_polling || !_foreground || !mounted) return;
    _polling = true;
    try {
      final status = await DeviceBridge.bleStatus();
      if (mounted && _foreground) setState(() => _status = status);
    } catch (_) {
      if (mounted) setState(() => _message = 'Connessione al servizio non disponibile');
    } finally {
      _polling = false;
    }
  }

  Future<void> _action(Future<void> Function() task) async {
    if (_busy) return;
    setState(() { _busy = true; _message = ''; });
    try {
      await task();
      await _refresh();
    } catch (_) {
      if (mounted) {
        setState(() => _message = 'Operazione non riuscita. Controlla Bluetooth, '
            'permessi, servizio sensoriale e compatibilità del wearable.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _scan() => _action(() async {
    final ok = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Cercare un sensore cardiaco?'),
      content: const Text('Seleziona esclusivamente il dispositivo della persona '
          'consenziente. I nomi dei dispositivi vengono mostrati solo durante '
          'la ricerca; indirizzi Bluetooth e nomi non vengono salvati nelle sessioni. '
          'La lettura può proseguire in background con la notifica del servizio.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Cerca')),
      ],
    ));
    if (ok != true || !mounted || !_foreground) return;
    final permissions = await [Permission.bluetoothScan, Permission.bluetoothConnect].request();
    if (!mounted || !_foreground) return;
    if (permissions.values.any((p) => !p.isGranted)) {
      setState(() => _message = 'Autorizza i dispositivi nelle vicinanze nelle impostazioni Android.');
      return;
    }
    await DeviceBridge.bleScan();
  });

  Future<void> _choose(String id, String name) => _action(() async {
    final ok = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Connettere il sensore?'),
      content: Text('Dispositivo: $name. Conferma che è indossato dalla persona '
          'osservata e che l’acquisizione è autorizzata. La connessione non implica '
          'il salvataggio: per registrare scegli esplicitamente Osservazione + BLE.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Connetti')),
      ],
    ));
    if (mounted && _foreground && ok == true) {
      await DeviceBridge.bleChoose(id);
    }
  });

  Future<void> _stopScan() async {
    try {
      await DeviceBridge.bleStopScan();
    } catch (_) {
      // Scan is independently bounded in the native service.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _foreground = true;
      _startPoll();
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden || state == AppLifecycleState.detached) {
      _foreground = false;
      _timer?.cancel();
      unawaited(_stopScan());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    unawaited(_stopScan());
    super.dispose();
  }

  String _label(String? state) => switch (state) {
    'service_off' => 'Avvia prima il monitoraggio sensoriale',
    'idle' => 'Nessun dispositivo connesso',
    'scanning' => 'Ricerca in corso (massimo 12 s)',
    'connecting' || 'discovering' || 'subscribing' => 'Connessione in corso',
    'connected' => 'Sensore connesso',
    'reconnecting' => 'Riconnessione in corso',
    'unsupported' => 'Heart Rate Service non compatibile',
    'unavailable' => 'Bluetooth o permessi non disponibili',
    'no_data' => 'Nessun dato ricevuto',
    null => 'Verifica servizio…',
    _ => 'Connessione interrotta: riprova',
  };

  @override
  Widget build(BuildContext context) {
    final state = _status['state'] as String?;
    final supported = _status['supported'] == true;
    final locked = _status['locked'] == true;
    final selected = _status['selected'] as String?;
    final devices = (_status['devices'] as List? ?? []).map(
        (v) => Map<String, dynamic>.from(v as Map)).toList();
    final bpm = _status['bpm'] as num?;
    final rmssd = _status['rmssd'] as num?;
    final age = _status['age_ms'] as num?;
    final contact = _status['contact'] as String?;
    final contactLabel = switch (contact) {
      'detected' => 'Rilevato',
      'poor' => 'Assente o insufficiente',
      'unknown' => 'Non comunicato dal dispositivo',
      _ => 'Dato non disponibile',
    };
    return PopScope(canPop: !_busy, child: Scaffold(
      appBar: AppBar(title: const Text('Sensore cardiaco BLE')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(_label(state), style: Theme.of(context).textTheme.titleLarge),
        if (_status.isNotEmpty && !supported)
          const Text('La funzione BLE sperimentale richiede Android 12 o superiore.'),
        if (selected != null) Text(selected),
        const Text('Compatibile con Heart Rate Service standard. Non tutti gli smartwatch '
            'trasmettono direttamente HR o intervalli RR. Nessuna interpretazione clinica.'),
        if (locked)
          const Text('Sessione attiva: termina la registrazione per scegliere un altro sensore.'),
        const SizedBox(height: 12),
        Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(
          crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Frequenza cardiaca', style: Theme.of(context).textTheme.titleMedium),
            Text(bpm == null ? '— bpm' : '${bpm.toInt()} bpm',
                style: Theme.of(context).textTheme.headlineMedium),
            Text('Contatto: $contactLabel'),
            Text('Intervalli RR nell’ultimo pacchetto: ${_status['rr_count'] ?? "—"}'),
            Text(age == null ? 'Nessun pacchetto recente' :
                'Ricevuto ${(age / 1000).toStringAsFixed(1)} s fa'),
            const Divider(),
            Text('RMSSD sperimentale', style: Theme.of(context).textTheme.titleMedium),
            Text(rmssd == null ? 'Dati insufficienti' : '${rmssd.toStringAsFixed(1)} ms',
                style: Theme.of(context).textTheme.titleLarge),
            Text('Intervalli nella stima: ${_status['rmssd_count'] ?? "—"}'),
            const Text('Finestra fino a 60 s; nessuna stima se mancano RR, continuità '
                'o copertura sufficiente. Non è una misura clinicamente validata.'),
          ],
        ))),
        if (_busy) const LinearProgressIndicator(),
        Text(_message),
        if (supported && state != 'service_off') ...[
          if (selected == null && !locked)
            FilledButton.icon(onPressed: _busy || _status['scanning'] == true ? null : _scan,
                icon: const Icon(Icons.bluetooth_searching), label: const Text('Cerca sensori')),
          if (_status['scanning'] == true)
            OutlinedButton(onPressed: _busy ? null : () => _action(DeviceBridge.bleStopScan),
                child: const Text('Ferma ricerca')),
          if (selected != null)
            OutlinedButton(onPressed: _busy ? null : () => _action(DeviceBridge.bleDisconnect),
                child: const Text('Disconnetti sensore')),
          if (selected == null && !locked)
            for (var i = 0; i < devices.length; i++)
              ListTile(
                title: Text(devices[i]['name'] as String? ?? 'Sensore cardiaco'),
                subtitle: Text('Dispositivo ${i + 1} · RSSI ${devices[i]['rssi']} dBm'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _busy ? null : () => _choose(devices[i]['id'] as String,
                    devices[i]['name'] as String? ?? 'Sensore cardiaco'),
              ),
        ],
        const SizedBox(height: 12),
        const Text('Per salvare le misure: torna alla home → Strumenti → '
            'Avvia sessione sensoriale → Osservazione + BLE. '
            'Ferma monitoraggio nella notifica per interrompere tutte le acquisizioni.'),
      ]),
    ));
  }
}
