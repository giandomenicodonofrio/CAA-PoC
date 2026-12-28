import 'package:flutter/material.dart';
import 'backup.dart';
import 'device_bridge.dart';
import 'profile.dart';

class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key, required this.profile, required this.store,
    required this.onProfile});
  final Profile profile;
  final ProfileStore store;
  final ValueChanged<Profile> onProfile;
  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  late Profile _profile = widget.profile;
  bool _busy = false;
  String _status = '';
  Future<void> _run(bool restore) async {
    if (_busy) return;
    if (restore) {
      final ok = await showDialog<bool>(context: context, builder: (context) =>
        AlertDialog(title: const Text('Sostituire il profilo?'),
          content: const Text('Il vocabolario, le soglie e le associazioni NFC attuali verranno sostituiti. '
              'Esporta prima una copia se vuoi conservarli.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Continua')),
          ]));
      if (ok != true || !mounted) return;
    }
    setState(() { _busy = true; _status = ''; });
    try {
      if (restore) {
        final bytes = await DeviceBridge.importFile();
        if (bytes == null) return;
        final next = await ProfileBackup.restore(widget.store, bytes);
        widget.onProfile(next);
        if (mounted) setState(() { _profile = next; _status = 'Profilo ripristinato'; });
      } else {
        final bytes = await ProfileBackup.export(widget.store, _profile);
        final saved = await DeviceBridge.exportFile(bytes);
        if (mounted) setState(() => _status = saved ? 'Backup esportato' : 'Esportazione annullata');
      }
    } catch (_) {
      if (mounted) setState(() => _status = 'Operazione non riuscita. Controlla il file o lo spazio disponibile.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(canPop: !_busy, child: Scaffold(
    appBar: AppBar(title: const Text('Backup profilo')),
    body: ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Il file include parole, frasi, soglie, associazioni NFC e immagini ARASAAC disponibili. '
          'Non è cifrato: conservalo in un luogo privato e importa solo copie fidate.'),
      const SizedBox(height: 16),
      FilledButton.icon(onPressed: _busy ? null : () => _run(false),
          icon: const Icon(Icons.download), label: const Text('Esporta backup')),
      OutlinedButton.icon(onPressed: _busy ? null : () => _run(true),
          icon: const Icon(Icons.upload), label: const Text('Importa backup')),
      if (_busy) const LinearProgressIndicator(),
      Text(_status),
    ]),
  ));
}
