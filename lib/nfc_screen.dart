import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'device_bridge.dart';
import 'profile.dart';

class NfcScreen extends StatefulWidget {
  const NfcScreen({super.key, required this.profile, required this.store,
    required this.onSpeak, required this.onProfile});
  final Profile profile;
  final ProfileStore store;
  final Future<void> Function(String) onSpeak;
  final ValueChanged<Profile> onProfile;
  @override
  State<NfcScreen> createState() => _NfcScreenState();
}

class _NfcScreenState extends State<NfcScreen> with WidgetsBindingObserver {
  late Profile _profile = widget.profile;
  String _status = 'Verifica NFC…';
  String _mode = 'off';
  String? _wordId, _pendingUid, _lastUid;
  String _message = '';
  final _clock = Stopwatch()..start();
  Duration _lastAt = Duration.zero;
  bool _ready = false, _busy = false, _starting = false, _foreground = true;
  int _epoch = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    DeviceBridge.channel.setMethodCallHandler(_event);
    unawaited(_check());
  }

  Future<void> _check() async {
    try {
      final status = await DeviceBridge.nfcStatus();
      if (!mounted) return;
      setState(() {
        _ready = status == 'ready';
        _status = switch (status) {
          'ready' => 'NFC disponibile',
          'disabled' => 'Attiva NFC nelle impostazioni Android e riprova',
          _ => 'NFC non disponibile su questo dispositivo',
        };
      });
    } catch (_) {
      if (mounted) {
        setState(() { _ready = false; _status = 'NFC non disponibile'; });
      }
    }
  }

  Future<void> _stop() async {
    ++_epoch;
    if (mounted) setState(() => _mode = 'off');
    try {
      await DeviceBridge.stopNfc();
    } catch (_) {
      // The activity also stops reader mode when paused.
    }
  }

  Future<void> _start(String mode) async {
    if (_busy || _starting || !_ready || !_foreground) return;
    setState(() => _starting = true);
    final stop = _stop();
    final stoppedEpoch = _epoch;
    await stop;
    if (!mounted) return;
    if (!_foreground || _epoch != stoppedEpoch) {
      setState(() => _starting = false);
      return;
    }
    final epoch = ++_epoch;
    setState(() {
      _pendingUid = null;
      _lastUid = null;
      _mode = mode;
      _message = 'Avvicina una tessera NFC';
    });
    try {
      await DeviceBridge.startNfc();
    } catch (_) {
      if (mounted && epoch == _epoch) {
        setState(() {
          _mode = 'off';
          _message = 'Impossibile avviare NFC';
        });
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _event(MethodCall call) async {
    if (call.method != 'tag' || !mounted || !_foreground || _mode == 'off') return;
    final uid = call.arguments;
    if (uid is! String || !RegExp(r'^(?:[0-9A-F]{2}){1,32}$').hasMatch(uid)) return;
    if (_mode == 'bind') {
      final stop = _stop();
      final epoch = _epoch;
      await stop;
      if (!mounted || !_foreground || epoch != _epoch) return;
      setState(() {
        _pendingUid = uid;
        _message = _profile.tags.containsKey(uid)
            ? 'Tessera già associata: conferma per sostituire'
            : 'Tessera letta. Conferma l’associazione.';
      });
      return;
    }
    final now = _clock.elapsed;
    if (_lastUid == uid && now - _lastAt < const Duration(seconds: 3)) return;
    _lastUid = uid;
    _lastAt = now;
    final word = _profile.wordForTag(uid);
    setState(() => _message = word?.speech ?? 'Tessera non associata');
    if (word != null) unawaited(widget.onSpeak(word.speech));
  }

  Future<void> _save(Map<String, String> tags) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final next = _profile.withTags(tags);
      await widget.store.save(next);
      widget.onProfile(next);
      if (mounted) {
        setState(() {
          _profile = next;
          _pendingUid = null;
          _message = 'Associazioni salvate';
        });
      }
    } catch (_) {
      if (mounted) setState(() => _message = 'Salvataggio non riuscito');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _foreground = false;
      unawaited(_stop());
    }
    if (state == AppLifecycleState.resumed) {
      _foreground = true;
      unawaited(_check());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    DeviceBridge.channel.setMethodCallHandler(null);
    unawaited(DeviceBridge.stopNfc().catchError((Object _) {}));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('Tessere NFC')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(_status),
        TextButton(onPressed: _busy ? null : _check, child: const Text('Verifica NFC')),
        FilledButton.icon(
          onPressed: !_ready || _busy || _starting || _mode != 'off' ? null : () => _start('speak'),
          icon: const Icon(Icons.contactless), label: const Text('Attiva comunicazione NFC')),
        if (_mode != 'off')
          OutlinedButton(onPressed: _stop, child: const Text('Ferma lettura')),
        const SizedBox(height: 12),
        if (_message.isNotEmpty)
          Text(_message, textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineSmall),
        const Text('Tieni questa schermata aperta e il telefono sbloccato. '
            'Nessuna lettura in background. Le tessere non vengono scritte.'),
        const Divider(height: 32),
        const Text('Configura tessere', style: TextStyle(fontSize: 22)),
        DropdownButtonFormField<String>(
          value: _wordId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Parola da associare'),
          items: _profile.words.map((word) => DropdownMenuItem(
              value: word.id, child: Text(word.label))).toList(),
          onChanged: _busy || _starting || _mode != 'off' ? null : (value) => setState(() {
            _wordId = value; _pendingUid = null;
          })),
        OutlinedButton(onPressed: !_ready || _busy || _starting || _wordId == null ||
            _mode != 'off' ? null : () => _start('bind'),
            child: const Text('Leggi tessera da associare')),
        if (_pendingUid != null && _wordId != null)
          FilledButton(onPressed: _busy ? null : () => _save({
            ..._profile.tags, _pendingUid!: _wordId!,
          }), child: const Text('Conferma associazione')),
        for (final e in _profile.tags.entries)
          ListTile(
            title: Text(_profile.wordForTag(e.key)?.label ?? 'Parola'),
            subtitle: Text('Tessera ${e.key}'),
            trailing: IconButton(tooltip: 'Rimuovi associazione',
                onPressed: _busy || _mode != 'off' ? null : () {
                  final tags = {..._profile.tags}..remove(e.key);
                  _save(tags);
                }, icon: const Icon(Icons.delete_outline))),
      ]),
    ),
  );
}
