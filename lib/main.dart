import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:permission_handler/permission_handler.dart';

import 'device_bridge.dart';
import 'ble_screen.dart';
import 'live_shadow.dart';
import 'profile.dart';
import 'profile_editor.dart';
import 'arasaac.dart';
import 'nfc_screen.dart';
import 'backup_screen.dart';
import 'composer_screen.dart';
import 'telemetry.dart';
import 'telemetry_screen.dart';

void main() => runApp(const AdaptiveApp());

class AdaptiveApp extends StatelessWidget {
  const AdaptiveApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'Comunicatore',
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff245e91)),
          scaffoldBackgroundColor: const Color(0xfff5f7fa),
          appBarTheme: const AppBarTheme(backgroundColor: Color(0xfff5f7fa),
              foregroundColor: Color(0xff172c43), elevation: 0),
          filledButtonTheme: FilledButtonThemeData(
              style: FilledButton.styleFrom(minimumSize: const Size(48, 48))),
          outlinedButtonTheme: OutlinedButtonThemeData(
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48))),
          textButtonTheme: TextButtonThemeData(
              style: TextButton.styleFrom(minimumSize: const Size(48, 48))),
        ),
        home: const AdaptiveScreen(),
      );
}

class Choice {
  const Choice(this.label, this.speech, this.icon, this.color);
  final String label, speech;
  final IconData icon;
  final Color color;
  int? get picture => null;
}

class PersonalChoice extends Choice {
  const PersonalChoice(super.label, super.speech, super.icon, super.color, this.symbol);
  final int? symbol;
  @override
  int? get picture => symbol;
}

const choices = [
  Choice('Acqua', 'Voglio bere acqua', Icons.water_drop, Color(0xff205e9d)),
  Choice('Cibo', 'Ho fame', Icons.restaurant, Color(0xff9a4c10)),
  Choice('Bagno', 'Devo andare in bagno', Icons.wc, Color(0xff176963)),
  Choice('Giocare', 'Voglio giocare', Icons.toys, Color(0xff356b3f)),
  Choice('Aiuto', 'Ho bisogno di aiuto', Icons.pan_tool, Color(0xff684493)),
  Choice('Pausa', 'Ho bisogno di una pausa', Icons.pause_circle, Color(0xff805718)),
];
const quickChoices = [
  Choice('Troppo rumore', 'C’è troppo rumore, mi dà fastidio',
      Icons.volume_off, Color(0xff9a4c10)),
  Choice('Voglio una pausa', 'Ho bisogno di una pausa',
      Icons.pause_circle, Color(0xff805718)),
];

const helpMessage =
    'Ho bisogno di una pausa. Per favore, abbassa la voce e aiutami a trovare un posto tranquillo.';

class AdaptiveScreen extends StatefulWidget {
  const AdaptiveScreen({super.key});

  @override
  State<AdaptiveScreen> createState() => _AdaptiveScreenState();
}

class _AdaptiveScreenState extends State<AdaptiveScreen>
    with WidgetsBindingObserver {
  final _tts = FlutterTts();
  String _sensorState = 'calm';
  double? _noise, _motion;
  Profile _profile = const Profile();
  ProfileStore? _store;
  String _profileStatus = 'Caricamento profilo…';
  String? _recording, _recordingMode, _shadowMode;
  LiveShadowPoint? _shadowPoint;
  int _recordingMs = 0;
  bool _recordingStarting = false, _canReview = false, _stopping = false;
  String _recordingStatus = '';
  Timer? _timer;
  bool _polling = false;
  int _pollEpoch = 0;
  bool _monitoring = false;
  bool _starting = false;
  bool _foreground = true;
  bool _autoCompact = false;
  bool _compact = false;
  bool _help = false;
  bool _diagnostics = false;
  bool _ttsReady = false;
  bool _speaking = false;
  int _speechId = 0;
  String _phrase = '';
  String _sensorStatus = 'Sensori disattivati';
  String _voiceStatus = 'Inizializzazione voce…';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_initVoice());
    unawaited(_loadProfile());
    unawaited(_refreshService());
  }

  void _applyProfile(Profile profile) {
    _profile = profile;

  }

  Future<void> _loadProfile() async {
    try {
      final store = await ProfileStore.open();
      Profile profile = const Profile();
      var status = '';
      try {
        profile = await store.load();
      } catch (_) {
        status = 'Profilo non leggibile. Vocabolario base attivo; salva un nuovo profilo.';
      }
      if (!mounted) return;
      setState(() {
        _store = store;
        _applyProfile(profile);
        _profileStatus = status;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _profileStatus =
            'Archivio locale non disponibile. Vocabolario base attivo.');
      }
    }
  }

  List<Choice> get _personalChoices => _profile.words.map((word) {
    final index = defaultWords.indexWhere((w) => w.id == word.id);
    final base = index < 0
        ? const Choice('', '', Icons.chat_bubble_outline, Color(0xff245e91))
        : choices[index];
    return PersonalChoice(word.label, word.speech, base.icon, base.color, word.picture);
  }).toList();

  Future<void> _editProfile() async {
    final store = _store;
    if (store == null) return;
    if (_monitoring || _starting) return;
    final profile = await Navigator.of(context).push<Profile>(MaterialPageRoute(
      builder: (_) => ProfileEditor(profile: _profile, store: store),
    ));
    if (!mounted || profile == null) return;
    setState(() {
      _applyProfile(profile);
      _profileStatus = '';
    });
  }

  void _acceptProfile(Profile profile) {
    if (!mounted) return;
    setState(() {
      _applyProfile(profile);
      _profileStatus = '';
    });
  }

  Future<void> _startRecording() async {
    final store = _store;
    if (store == null || _recording != null || _recordingStarting || _stopping) {
      return;
    }
    final mode = await showDialog<String>(context: context, builder: (context) => AlertDialog(
      title: const Text('Nuova sessione di telemetria'),
      content: const Text('Avvia solo con consenso appropriato. Registra metriche numeriche locali, '
          'non audio o contenuti delle frasi. Durata massima 15 minuti. '
          'Calibrazione: osservazione a riposo del dispositivo in condizioni ordinarie, '
          'senza provocare disagio. Nessuna valutazione clinica.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
        TextButton(onPressed: () => Navigator.pop(context, 'baseline'), child: const Text('Calibrazione')),
        TextButton(onPressed: () => Navigator.pop(context, 'baseline_ble'), child: const Text('Calibrazione + BLE')),
        TextButton(onPressed: () => Navigator.pop(context, 'shadow'), child: const Text('Osservazione shadow live')),
        TextButton(onPressed: () => Navigator.pop(context, 'wearable'), child: const Text('Osservazione + Health Connect')),
        TextButton(onPressed: () => Navigator.pop(context, 'ble'), child: const Text('Osservazione + BLE')),
        FilledButton(onPressed: () => Navigator.pop(context, 'observation'), child: const Text('Osservazione')),
      ],
    ));
    if (!mounted || mode == null || _recordingStarting) return;
    String? shadowMode, baselineId, participant;
    if (mode == 'shadow') {
      try {
        final sessions = await TelemetryStore.android(store).list();
        if (!mounted) return;
        final candidates = sessions.where((s) => s.mode == 'baseline' &&
            s.signalVersion == 'native-pcm-v1' && s.participantId != null &&
            s.rows.isNotEmpty && s.rows.last.kind == 'end' &&
            const ['user_stop', 'notification_stop', 'session_limit', 'monitor_limit'].contains(s.rows.last.code)).toList();
        if (candidates.isEmpty) {
          setState(() => _recordingStatus = 'Registra e assegna prima una calibrazione completa a un partecipante.');
          return;
        }
        final baseline = await showDialog<TelemetrySession>(context: context,
            builder: (context) => SimpleDialog(
          title: const Text('Seleziona calibrazione della stessa persona'),
          children: [
            const Padding(padding: EdgeInsets.all(16), child: Text(
                'Usa solo una calibrazione autorizzata della stessa persona, '
                'con telefono, posizione e condizioni confrontabili. '
                'La sessione sarà associata al codice selezionato.')),
            for (final s in candidates)
              SimpleDialogOption(onPressed: () => Navigator.pop(context, s),
                  child: Text('${s.participantId} · ${s.id}\n${s.durationMs ~/ 1000} s · ${s.bleEnabled ? "BLE" : "ambientale"}')),
            SimpleDialogOption(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
          ],
        ));
        if (!mounted || baseline == null) return;
        baselineId = baseline.id;
        participant = baseline.participantId;
        shadowMode = await showDialog<String>(context: context, builder: (context) => SimpleDialog(
          title: const Text('Configurazione shadow'),
          children: [
            const Padding(padding: EdgeInsets.all(16), child: Text(
                'Stima sperimentale di deviazione, non probabilità di disagio. '
                'Il motore non modifica le parole o la comunicazione. '
                'Se manca un canale, si astiene. Conferma la registrazione autorizzata.')),
            for (final entry in liveShadowModes.entries)
              if (entry.key == 'environment' || baseline.bleEnabled)
                SimpleDialogOption(onPressed: () => Navigator.pop(context, entry.key),
                    child: Text(entry.value)),
            SimpleDialogOption(onPressed: () => Navigator.pop(context), child: const Text('Annulla')),
          ],
        ));
        if (!mounted || shadowMode == null) return;
      } catch (_) {
        if (mounted) setState(() => _recordingStatus = 'Calibrazioni non disponibili');
        return;
      }
    }
    if (mode == 'ble' || mode == 'baseline_ble' ||
        (shadowMode != null && shadowMode != 'environment')) {
      final status = await DeviceBridge.bleStatus().catchError((Object _) => <String, dynamic>{});
      if (!mounted) return;
      if (status['ready'] != true) {
        setState(() => _recordingStatus = 'Connetti prima un sensore in Strumenti → Sensore cardiaco BLE.');
        return;
      }
      final consent = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: const Text('Registrare HR e intervalli RR?'),
        content: const Text('Conferma che il sensore appartiene alla persona osservata '
            'e che la registrazione locale delle metriche cardiache è autorizzata. '
            'I dati sono sensibili; non sono usati per adattare la comunicazione.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Registra')),
        ],
      ));
      if (!mounted || consent != true) return;
    }
    if (mode == 'wearable') {
      final consent = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: const Text('Abilitare dati cardiaci per questa sessione?'),
        content: const Text('Viene conservato l’orario di inizio locale per associare, solo su richiesta, '
            'i dati Health Connect della stessa persona osservata. Usa un account e un wearable '
            'della persona corretta; non collegare dati del caregiver a quelli del bambino. '
            'Il dato non modifica l’interfaccia.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Continua')),
        ],
      ));
      if (!mounted || consent != true) return;
    }
    setState(() { _recordingStarting = true; _recordingStatus = ''; });
    try {
      if (await TelemetryStore.android(store).count() >= TelemetryStore.maxSessions) {
        if (mounted) {
          setState(() => _recordingStatus = 'Archivio pieno: esporta e cancella una sessione.');
        }
        return;
      }
      if (!mounted || !_foreground) return;
      if (!_monitoring) await _startMonitoring();
      if (!mounted || !_monitoring || !_foreground) {
        if (mounted) setState(() => _recordingStatus = 'Sensori non avviati. Riprova.');
        return;
      }
      if (shadowMode != null) {
        await DeviceBridge.shadowSession(shadowMode, baselineId!, participant!);
      } else {
        await DeviceBridge.sensorySession(mode);
      }
      await _refreshService();
    } catch (_) {
      if (mounted) {
        setState(() => _recordingStatus = mode == 'shadow'
            ? 'Shadow non avviato: verifica copertura della calibrazione, partecipante e sensori.'
            : 'Avvio sessione non riuscito.');
      }
    } finally {
      if (mounted) setState(() => _recordingStarting = false);
    }
  }

  Future<void> _openTelemetry() async {
    final store = _store;
    if (store == null || _recordingStarting || _stopping) return;
    await _refreshService();
    if (!mounted || _recording != null) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => TelemetryScreen(store: TelemetryStore.android(store)),
    ));
  }

  Widget _recordingBar() {
    final s = _recording;
    if (s == null) {
      return Text(_recordingStatus, style: const TextStyle(fontSize: 12));
    }
    return Row(children: [
      const Icon(Icons.fiber_manual_record, color: Colors.red, size: 16),
      const SizedBox(width: 4),
      Expanded(child: Text('Sessione · ${(_recordingMs / 1000).floor()} s',
          style: const TextStyle(fontSize: 12))),
      PopupMenuButton<String>(
        tooltip: 'Annota osservazione',
        icon: const Icon(Icons.edit_note),
        onSelected: (value) async {
          if (_recording != s) return;
          try {
            await DeviceBridge.sensoryAnnotate(s, value);
            await _refreshService();
          } catch (_) {
            if (mounted) setState(() => _recordingStatus = 'Annotazione non riuscita');
          }
        },
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'observed_discomfort', child: Text('Osservato disagio')),
          const PopupMenuItem(value: 'observed_no_discomfort', child: Text('Nessun disagio osservato')),
          const PopupMenuItem(value: 'uncertain', child: Text('Osservazione incerta')),
          if (_canReview) ...[
            const PopupMenuDivider(),
            const PopupMenuItem(value: 'confirmed_by_observer', child: Text('Ultima attivazione: confermata')),
            const PopupMenuItem(value: 'not_confirmed_by_observer', child: Text('Ultima attivazione: non confermata')),
            const PopupMenuItem(value: 'review_uncertain', child: Text('Ultima attivazione: incerta')),
          ],
        ],
      ),
      IconButton(tooltip: 'Termina sessione', onPressed: _stopMonitoring,
          icon: const Icon(Icons.stop_circle_outlined)),
    ]);
  }

  Future<void> _openTools(bool nfc) async {
    final store = _store;
    if (store == null) return;
    if (_monitoring && !nfc) return;
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => nfc
          ? NfcScreen(profile: _profile, store: store,
              onSpeak: _speak, onProfile: _acceptProfile)
          : BackupScreen(profile: _profile, store: store, onProfile: _acceptProfile),
    ));
  }

  Future<void> _openBle() async {
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => const BleScreen(),
    ));
    if (mounted) await _refreshService();
  }

  Future<void> _openComposer() async {
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => ComposerScreen(profile: _profile, store: _store, onSpeak: _speak),
    ));
  }

  Future<void> _initVoice() async {
    try {
      final result = await _tts.setLanguage('it-IT');
      await _tts.setSpeechRate(0.45);
      await _tts.setPitch(1.0);
      await _tts.awaitSpeakCompletion(true);
      if (!mounted) return;
      setState(() {
        _ttsReady = result == 1 || result == true;
        _voiceStatus = _ttsReady
            ? 'Voce italiana disponibile'
            : 'Voce italiana non disponibile: verifica il motore TTS Android';
      });
    } catch (_) {
      if (mounted) setState(() => _voiceStatus = 'Voce non disponibile');
    }
  }

  Future<void> _speak(String phrase) async {
    if (!mounted || !_foreground) return;
    final id = ++_speechId;
    setState(() {
      _phrase = phrase;
      _speaking = _ttsReady;
    });
    if (!_ttsReady) return;
    try {
      await DeviceBridge.sensorySpeech(true);
      await _tts.stop();
      if (!mounted || id != _speechId || !_foreground) return;
      final result = await _tts.speak(phrase);
      if (result != 1 && mounted && id == _speechId) {
        setState(() => _voiceStatus = 'Riproduzione vocale non riuscita');
      }
    } catch (_) {
      if (mounted && id == _speechId) {
        setState(() => _voiceStatus = 'Riproduzione vocale non riuscita');
      }
    } finally {
      if (mounted && id == _speechId) {
        await _endNativeSpeech();
        if (mounted && id == _speechId) setState(() => _speaking = false);
      }
    }
  }

  Future<void> _refreshService() async {
    if (_polling || !mounted || !_foreground) return;
    final epoch = _pollEpoch;
    _polling = true;
    try {
      final status = await DeviceBridge.sensoryStatus();
      if (!mounted || !_foreground || epoch != _pollEpoch) return;
      final previous = _sensorState;
      final active = status['active'] == true;
      final state = status['state'] as String? ?? 'calm';
      setState(() {
        _monitoring = active;
        _sensorState = state;
        _noise = (status['noise'] as num?)?.toDouble();
        _motion = (status['motion'] as num?)?.toDouble();
        _recording = status['recording_id'] as String?;
        _recordingMode = status['mode'] as String?;
        _shadowMode = status['shadow_mode'] as String?;
        final rawShadow = status['shadow_point'];
        _shadowPoint = rawShadow == null ? null :
            LiveShadowPoint.fromJson(Map<String, dynamic>.from(rawShadow as Map));
        _recordingMs = (status['elapsed_ms'] as num?)?.toInt() ?? 0;
        _canReview = status['can_review'] == true;
        _recordingStatus = status['recording_status'] as String? ?? '';
        _sensorStatus = status['status'] as String? ?? 'Sensori disattivati';
        if (active && status['motion_available'] == false) {
          _sensorStatus += ' · accelerometro lineare non disponibile';
        }
        if (active && state != previous && _autoCompact && !_help &&
            _recordingMode != 'baseline' && _shadowMode == null) {
          _compact = state == 'alert';
        }
      });
      if (active || status['starting'] == true || _starting) {
        _timer ??= Timer.periodic(const Duration(milliseconds: 500), (_) {
          unawaited(_refreshService());
        });
      } else {
        _timer?.cancel();
        _timer = null;
      }
    } catch (_) {
      // Flutter widget tests and unsupported platforms have no native service.
      if (mounted && _monitoring) {
        setState(() => _sensorStatus = 'Connessione al servizio non disponibile');
      }
    } finally {
      _polling = false;
      if (mounted && _foreground && epoch != _pollEpoch) {
        unawaited(_refreshService());
      }
    }
  }

  Future<void> _startMonitoring() async {
    if (_starting || _monitoring || !_foreground || _stopping) return;
    setState(() { _starting = true; _sensorStatus = 'Richiesta autorizzazione…'; });
    try {
      final consent = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: const Text('Monitoraggio anche in background'),
        content: const Text('Il microfono e il movimento saranno elaborati anche a schermo bloccato. '
            'Nessun audio viene salvato. Attiva solo con il consenso appropriato; '
            'la notifica permanente consente di fermare i sensori. Limite 60 minuti, '
            '15 minuti per una sessione registrata. Non è un sistema di sorveglianza clinica.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annulla')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Attiva')),
        ],
      ));
      if (!mounted || !_foreground || consent != true) return;
      if (!(await Permission.microphone.request()).isGranted) {
        if (mounted) setState(() => _sensorStatus = 'Microfono non autorizzato');
        return;
      }
      if (!(await Permission.notification.request()).isGranted) {
        if (mounted) setState(() => _sensorStatus = 'Abilita le notifiche per il monitoraggio');
        return;
      }
      if (!mounted || !_foreground) return;
      ++_speechId;
      await _stopSpeech();
      if (!mounted || !_foreground) return;
      setState(() => _speaking = false);
      await DeviceBridge.sensoryStart({
        'noise': _profile.noise, 'motion': _profile.motion,
        'activation': _profile.activation, 'recovery': _profile.recovery,
      });
      for (var i = 0; i < 20 && mounted && _foreground; i++) {
        await _refreshService();
        if (_monitoring) break;
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    } catch (_) {
      if (mounted) setState(() => _sensorStatus = 'Avvio non riuscito: controlla permessi e notifiche');
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _stopMonitoring() async {
    if (_stopping) return;
    setState(() => _stopping = true);
    try {
      await DeviceBridge.sensoryStop();
      await _refreshService();
    } catch (_) {
      if (mounted) setState(() => _sensorStatus = 'Stop non confermato: usa la notifica Android');
    } finally {
      if (mounted) setState(() => _stopping = false);
    }
  }

  Future<void> _endNativeSpeech() async {
    try {
      await DeviceBridge.sensorySpeech(false);
    } catch (_) {
      // Native acquisition stops if its TTS suppression deadline expires.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _foreground = true;
      unawaited(_refreshService());
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _foreground = false;
      ++_pollEpoch;
      _timer?.cancel();
      _timer = null;
      ++_speechId;
      _speaking = false;
      unawaited(_stopSpeech());
    }
  }

  Future<void> _stopSpeech() async {
    final id = _speechId;
    try {
      await _tts.stop();
      if (id == _speechId) await _endNativeSpeech();
    } catch (_) {
      // If stopping speech is not confirmed, native timeout is fail-closed.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ++_pollEpoch;
    _timer?.cancel();
    ++_speechId;
    unawaited(_stopSpeech());
    super.dispose();
  }

  void _openHelp() => setState(() => _help = true);

  Future<void> _stopVoiceFromUi() async {
    ++_speechId;
    setState(() => _speaking = false);
    await _stopSpeech();
  }

  Future<void> _showFullPhrase() => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Messaggio'),
      content: SingleChildScrollView(child: SelectableText(_phrase)),
      actions: [TextButton(onPressed: () => Navigator.pop(context),
          child: const Text('Chiudi'))],
    ),
  );

  Widget _messageBar() => SafeArea(
    top: false,
    child: Material(
      color: Colors.white,
      elevation: 3,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(children: [
          Expanded(child: Semantics(liveRegion: true, child: InkWell(
            onTap: _showFullPhrase,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(_phrase, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600)),
            ),
          ))),
          IconButton(tooltip: 'Ripeti messaggio', onPressed: () => _speak(_phrase),
              icon: const Icon(Icons.volume_up_outlined)),
          if (_speaking)
            IconButton(tooltip: 'Ferma voce', onPressed: _stopVoiceFromUi,
                icon: const Icon(Icons.stop_circle_outlined)),
        ]),
      ),
    ),
  );

  Future<void> _settings() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, refresh) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Impostazioni sperimentali',
                    style: Theme.of(context).textTheme.titleLarge),
                const Text('I segnali non misurano lo stress. Il servizio continua '
                    'anche in background, con notifica di stop. Non salva audio.'),
                SwitchListTile(
                  title: const Text('Monitoraggio rumore e movimento'),
                  value: _monitoring || _starting,
                  onChanged: _starting || _stopping ? null : (value) async {
                    if (value) {
                      await _startMonitoring();
                    } else {
                      await _stopMonitoring();
                    }
                    if (context.mounted) refresh(() {});
                  },
                ),
                SwitchListTile(
                  title: const Text('Semplificazione automatica'),
                  subtitle: const Text('Opzionale; tutte le parole restano accessibili'),
                  value: _autoCompact,
                  onChanged: (value) {
                    setState(() => _autoCompact = value);
                    refresh(() {});
                  },
                ),
                SwitchListTile(
                  title: const Text('Mostra diagnostica'),
                  value: _diagnostics,
                  onChanged: (value) {
                    setState(() => _diagnostics = value);
                    refresh(() {});
                  },
                ),
                Text(_sensorStatus),
                Text(_voiceStatus),
                TextButton(
                  onPressed: () async {
                    await _initVoice();
                    if (context.mounted) refresh(() {});
                  },
                  child: const Text('Riprova voce italiana'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Chiudi'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final alert = _monitoring && _sensorState == 'alert';
    final navigating = !_recordingStarting && !_starting && !_stopping;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Comunicatore'),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Strumenti',
            enabled: _store != null && navigating,
            onSelected: (value) {
              if (value == 'record') {
                _startRecording();
              } else if (value == 'ble') {
                _openBle();
              } else if (value == 'telemetry') {
                _openTelemetry();
              } else {
                _openTools(value == 'nfc');
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'nfc', child: Text('Tessere NFC')),
              const PopupMenuItem(value: 'ble', child: Text('Sensore cardiaco BLE')),
              PopupMenuItem(value: 'backup', enabled: !_monitoring, child: const Text('Backup profilo')),
              PopupMenuItem(value: 'record', enabled: _recording == null &&
                  !_recordingStarting && !_stopping,
                  child: const Text('Avvia sessione sensoriale')),
              PopupMenuItem(value: 'telemetry', enabled: _recording == null &&
                  !_recordingStarting && !_stopping, child: const Text('Telemetria e CSV')),
            ],
          ),
          IconButton(
            tooltip: 'Profilo e vocabolario',
            onPressed: _store == null || !navigating || _monitoring ? null : _editProfile,
            icon: const Icon(Icons.edit_note),
          ),
          IconButton(
            tooltip: 'Impostazioni',
            onPressed: navigating ? _settings : null,
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      bottomNavigationBar: _phrase.isEmpty ? null : _messageBar(),
      body: SafeArea(
        child: LayoutBuilder(builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context).scale(1);
          final singleColumn = constraints.maxWidth < 300 || scale > 1.5;
          return CustomScrollView(
            key: ValueKey(_help ? 'help' : _compact ? 'compact' : 'board'),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                sliver: SliverToBoxAdapter(child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    if (_monitoring)
                      Row(children: [
                        const Icon(Icons.sensors, size: 20),
                        const SizedBox(width: 8),
                        Expanded(child: Text(_sensorStatus)),
                        IconButton(tooltip: 'Ferma monitoraggio', onPressed: _stopping ? null : _stopMonitoring,
                            icon: const Icon(Icons.stop_circle_outlined)),
                      ]),
                    if (_recording != null || _recordingStatus.isNotEmpty)
                      _recordingBar(),
                    if (!_ttsReady)
                      Text(_voiceStatus, style: Theme.of(context).textTheme.bodySmall),
                    if (_profileStatus.isNotEmpty)
                      Text(_profileStatus, style: Theme.of(context).textTheme.bodySmall),
                    if (_diagnostics && _shadowMode != null)
                      Text('Shadow · ${liveShadowModes[_shadowMode]}\n'
                          '${_shadowPoint?.label ?? "Raccolta finestra iniziale"}'
                          '${_shadowPoint?.score == null ? "" : " · ${_shadowPoint!.score!.toStringAsFixed(2)}"}\n'
                          'Deviazione tecnica, non stato emotivo.'),
                    if (_diagnostics)
                      Text('PCM: ${_noise?.toStringAsFixed(1) ?? "—"} '
                          '| Movimento: ${_motion?.toStringAsFixed(1) ?? "—"} m/s²\n'
                          '$_sensorStatus'),
                    if (!_help) ...[
                      Text(_compact ? 'Opzioni rapide' : 'Cosa vuoi comunicare?',
                          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w600)),
                      const SizedBox(height: 8),
                      Wrap(spacing: 8, runSpacing: 4, children: [
                        OutlinedButton(onPressed: () => setState(() => _compact = !_compact),
                            child: Text(_compact ? 'Tutte le parole' : 'Poche parole')),
                        OutlinedButton(onPressed: _openHelp, child: const Text('Parla per me')),
                        FilledButton.icon(onPressed: navigating ? _openComposer : null,
                            icon: const Icon(Icons.chat_bubble_outline),
                            label: const Text('Componi frase')),
                      ]),
                      const SizedBox(height: 4),
                      Row(children: [
                        Expanded(child: OutlinedButton(onPressed: () => _speak('Sì'),
                            child: const Text('Sì'))),
                        const SizedBox(width: 8),
                        Expanded(child: OutlinedButton(onPressed: () => _speak('No'),
                            child: const Text('No'))),
                      ]),
                    ],
                    if (alert && !_help)
                      TextButton(onPressed: () => setState(() => _compact = true),
                          child: const Text('Segnale intenso · mostra opzioni rapide')),
                  ],
                )),
              ),
              if (_help)
                SliverPadding(padding: const EdgeInsets.symmetric(horizontal: 16),
                    sliver: SliverToBoxAdapter(child: _helpCard()))
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  sliver: _board(_compact ? quickChoices : _personalChoices,
                      _compact || singleColumn ? 1 : 2, scale),
                ),
              if (!_compact && !_help && _profile.words.any((w) => w.picture != null))
                const SliverPadding(padding: EdgeInsets.all(12),
                  sliver: SliverToBoxAdapter(child: Text(arasaacCredit, textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 10)))),
            ],
          );
        }),
      ),
    );
  }

  Widget _board(List<Choice> items, int columns, double scale) => SliverGrid(
    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: columns, crossAxisSpacing: 12, mainAxisSpacing: 12,
      mainAxisExtent: 118 + 44 * max(1.0, scale),
    ),
    delegate: SliverChildBuilderDelegate((context, index) {
      final item = items[index];
      return FilledButton(
        key: ValueKey('board-$index'),
        style: FilledButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: const Color(0xff172c43),
          side: BorderSide(color: item.color, width: 1.5),
          padding: const EdgeInsets.all(10),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        ),
        onPressed: () => _speak(item.speech),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          ExcludeSemantics(child: Container(
            width: 64, height: 64,
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(color: item.color.withValues(alpha: .09),
                borderRadius: BorderRadius.circular(16)),
            child: item.picture != null && _store != null
                ? Image.file(_store!.image(item.picture!), fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => Icon(item.icon, color: item.color, size: 44))
                : Icon(item.icon, color: item.color, size: 44),
          )),
          const SizedBox(height: 8),
          Flexible(child: Text(item.label, textAlign: TextAlign.center,
            maxLines: 3, overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w600))),
        ]),
      );
    }, childCount: items.length),
  );

  Widget _helpCard() => Card(
          color: const Color(0xff263746),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.pan_tool_alt, color: Colors.white, size: 64),
                const SizedBox(height: 16),
                const Text('Ho bisogno di una pausa',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white, fontSize: 30,
                        fontWeight: FontWeight.bold)),
                const SizedBox(height: 16),
                const Text(helpMessage, textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white, fontSize: 22)),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: () => _speak(helpMessage),
                  child: const Text('Riproduci messaggio'),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.white,
                      side: const BorderSide(color: Colors.white)),
                  onPressed: () => setState(() {
                    _help = false;
                    _compact = false;
                  }),
                  child: const Text('Tutte le parole'),
                ),
              ],
            ),
          ),
      );
}
