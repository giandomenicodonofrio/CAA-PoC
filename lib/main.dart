import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:noise_meter/noise_meter.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sensors_plus/sensors_plus.dart';

import 'sensory_controller.dart';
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
  var _detector = SensoryController();
  Profile _profile = const Profile();
  ProfileStore? _store;
  String _profileStatus = 'Caricamento profilo…';
  TelemetrySession? _recording, _pendingRecording;
  Duration? _recordingStart;
  bool _recordingStarting = false, _recordingSaving = false;
  String _recordingStatus = '';
  final _clock = Stopwatch()..start();
  StreamSubscription<NoiseReading>? _noiseSub;
  StreamSubscription<UserAccelerometerEvent>? _motionSub;
  Timer? _timer;
  bool _monitoring = false;
  bool _starting = false;
  bool _foreground = true;
  bool _autoCompact = false;
  bool _compact = false;
  bool _help = false;
  bool _diagnostics = false;
  bool _ttsReady = false;
  bool _speaking = false;
  int _generation = 0;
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
  }

  void _applyProfile(Profile profile) {
    _profile = profile;
    _detector = SensoryController(noiseThreshold: profile.noise,
        movementThreshold: profile.motion,
        activation: Duration(seconds: profile.activation),
        recovery: Duration(seconds: profile.recovery));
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
      _stopMonitoring();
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
    _stopMonitoring();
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

  int get _recordingMs => _recordingStart == null
      ? 0 : (_clock.elapsed - _recordingStart!).inMilliseconds;

  Future<void> _startRecording() async {
    final store = _store;
    if (store == null || _recording != null || _pendingRecording != null ||
        _recordingStarting || _recordingSaving) {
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
        TextButton(onPressed: () => Navigator.pop(context, 'wearable'), child: const Text('Osservazione + wearable')),
        FilledButton(onPressed: () => Navigator.pop(context, 'observation'), child: const Text('Osservazione')),
      ],
    ));
    if (!mounted || mode == null) return;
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
      if (await TelemetryStore(store).count() >= TelemetryStore.maxSessions) {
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
      _detector.reset();
      setState(() {
        _recording = TelemetrySession.start(_profile, mode == 'wearable' ? 'observation' : mode,
            wearableStartMs: mode == 'wearable' ? DateTime.now().millisecondsSinceEpoch : null);
        _recordingStart = _clock.elapsed;
        _recordingStatus = '';
      });
    } catch (_) {
      if (mounted) setState(() => _recordingStatus = 'Avvio sessione non riuscito.');
    } finally {
      if (mounted) setState(() => _recordingStarting = false);
    }
  }

  void _finishRecording(String reason) {
    final session = _recording;
    if (session == null) return;
    final elapsed = _recordingMs;
    final anchor = session.wearableStartMs;
    if (anchor != null &&
        (DateTime.now().millisecondsSinceEpoch - anchor - elapsed).abs() > 2000) {
      session.clearWearable();
    }
    session.finish(elapsed, reason);
    _recording = null;
    _recordingStart = null;
    _pendingRecording = session;
    unawaited(_saveRecording());
  }

  Future<void> _saveRecording() async {
    final session = _pendingRecording;
    final store = _store;
    if (session == null || store == null || _recordingSaving) return;
    _recordingSaving = true;
    try {
      await TelemetryStore(store).save(session);
      _pendingRecording = null;
      _recordingStatus = 'Sessione salvata';
    } catch (_) {
      _recordingStatus = 'Salvataggio non riuscito. Riprova prima di chiudere l’app.';
    } finally {
      _recordingSaving = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _openTelemetry() async {
    final store = _store;
    if (store == null || _recordingSaving || _recordingStarting) return;
    if (_recording != null) {
      _stopMonitoring();
      return;
    }
    _stopMonitoring();
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => TelemetryScreen(store: TelemetryStore(store)),
    ));
  }

  Widget _recordingBar() {
    final s = _recording;
    if (s == null) {
      return Row(children: [
        Expanded(child: Text(_recordingSaving ? 'Salvataggio sessione…' : _recordingStatus,
            style: const TextStyle(fontSize: 12))),
        if (_pendingRecording != null && !_recordingSaving)
          TextButton(onPressed: _saveRecording, child: const Text('Riprova')),
      ]);
    }
    return Row(children: [
      const Icon(Icons.fiber_manual_record, color: Colors.red, size: 16),
      const SizedBox(width: 4),
      Expanded(child: Text('Sessione · ${(_recordingMs / 1000).floor()} s',
          style: const TextStyle(fontSize: 12))),
      PopupMenuButton<String>(
        tooltip: 'Annota osservazione',
        icon: const Icon(Icons.edit_note),
        onSelected: (value) => setState(() {
          if (!identical(_recording, s)) return;
          if (observationCodes.contains(value)) {
            s.annotate(_recordingMs, value);
          } else {
            s.review(_recordingMs, value == 'review_uncertain' ? 'uncertain' : value);
          }
        }),
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'observed_discomfort', child: Text('Osservato disagio')),
          const PopupMenuItem(value: 'observed_no_discomfort', child: Text('Nessun disagio osservato')),
          const PopupMenuItem(value: 'uncertain', child: Text('Osservazione incerta')),
          if (s.canReview) ...[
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
    _stopMonitoring();
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => nfc
          ? NfcScreen(profile: _profile, store: store,
              onSpeak: _speak, onProfile: _acceptProfile)
          : BackupScreen(profile: _profile, store: store, onProfile: _acceptProfile),
    ));
  }

  Future<void> _openComposer() async {
    _stopMonitoring();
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
    _detector.clearNoise();
    if (!_ttsReady) return;
    try {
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
        _detector.clearNoise();
        setState(() => _speaking = false);
      }
    }
  }

  Future<void> _startMonitoring() async {
    if (_starting || _monitoring || !_foreground) return;
    final generation = ++_generation;
    setState(() {
      _starting = true;
      _sensorStatus = 'Avvio sensori…';
    });
    bool microphone = false;
    try {
      microphone = (await Permission.microphone.request()).isGranted;
    } catch (_) {
      microphone = false;
    }
    if (!mounted || generation != _generation || !_foreground) return;
    _detector.reset();
    setState(() {
      _monitoring = true;
      _starting = false;
      _sensorStatus = microphone
          ? 'Monitoraggio sperimentale attivo'
          : 'Microfono non autorizzato; solo movimento';
    });
    if (microphone) {
      try {
        _noiseSub = NoiseMeter().noise.listen(
          (reading) {
            if (_monitoring && generation == _generation && !_speaking) {
              _detector.updateNoise(reading.meanDecibel, _clock.elapsed);
            }
          },
          onError: (Object error) {
            if (!mounted || generation != _generation) return;
            _detector.clearNoise();
            setState(() => _sensorStatus = 'Microfono non disponibile');
          },
          cancelOnError: true,
        );
      } catch (_) {
        _detector.clearNoise();
        setState(() => _sensorStatus = 'Microfono non disponibile');
      }
    }
    try {
      _motionSub = userAccelerometerEventStream(
        samplingPeriod: const Duration(milliseconds: 100),
      ).listen(
        (event) {
          if (_monitoring && generation == _generation) {
            final magnitude = sqrt(
                event.x * event.x + event.y * event.y + event.z * event.z);
            _detector.updateMovement(magnitude, _clock.elapsed);
          }
        },
        onError: (Object error) {
          if (!mounted || generation != _generation) return;
          _detector.clearMovement();
          setState(() => _sensorStatus = 'Accelerometro non disponibile');
        },
        cancelOnError: true,
      );
    } catch (_) {
      setState(() => _sensorStatus = 'Accelerometro non disponibile');
    }
    _timer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!mounted || !_monitoring) return;
      final previous = _detector.state;
      _detector.tick(_clock.elapsed);
      if (_detector.state != previous && _autoCompact && !_help &&
          _recording?.mode != 'baseline') {
        _compact = _detector.state == SensoryState.alert;
      }
      final session = _recording;
      if (session != null) {
        final ms = _recordingMs;
        if (ms >= TelemetrySession.maxDurationMs || session.full) {
          _finishRecording('limit');
          _stopMonitoring();
          return;
        }
        if (_detector.state != previous) session.transition(ms, _detector.state.name);
        session.sample(ms, _detector.noise, _detector.movement,
            _detector.state.name, tts: _speaking);
      }
      if (_diagnostics || previous != _detector.state || session != null) setState(() {});
    });
  }

  void _stopMonitoring({bool notify = true}) {
    _finishRecording('monitoring_stopped');
    ++_generation;
    _timer?.cancel();
    final noise = _noiseSub;
    final motion = _motionSub;
    _noiseSub = null;
    _motionSub = null;
    if (noise != null) unawaited(noise.cancel());
    if (motion != null) unawaited(motion.cancel());
    _detector.reset();
    _monitoring = false;
    _starting = false;
    _sensorStatus = 'Sensori disattivati';
    if (notify && mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _foreground = true;
    // The Android permission dialog can temporarily mark the app inactive.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _foreground = false;
      _stopMonitoring();
      ++_speechId;
      _speaking = false;
      unawaited(_stopSpeech());
    }
  }

  Future<void> _stopSpeech() async {
    try {
      await _tts.stop();
    } catch (_) {
      // A missing engine or plugin must not break lifecycle cleanup.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopMonitoring(notify: false);
    ++_speechId;
    unawaited(_stopSpeech());
    super.dispose();
  }

  void _openHelp() => setState(() => _help = true);

  Future<void> _stopVoiceFromUi() async {
    ++_speechId;
    setState(() => _speaking = false);
    _detector.clearNoise();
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
                const Text('I segnali non misurano lo stress. Il microfono '
                    'viene usato solo in primo piano e non salva registrazioni.'),
                SwitchListTile(
                  title: const Text('Monitoraggio rumore e movimento'),
                  value: _monitoring || _starting,
                  onChanged: (value) async {
                    if (value) {
                      await _startMonitoring();
                    } else {
                      _stopMonitoring();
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
    final alert = _monitoring && _detector.state == SensoryState.alert;
    final navigating = !_recordingStarting && !_starting;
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
              } else if (value == 'telemetry') {
                _openTelemetry();
              } else {
                _openTools(value == 'nfc');
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'nfc', child: Text('Tessere NFC')),
              const PopupMenuItem(value: 'backup', child: Text('Backup profilo')),
              PopupMenuItem(value: 'record', enabled: _recording == null &&
                  _pendingRecording == null && !_recordingStarting && !_recordingSaving,
                  child: const Text('Avvia sessione sensoriale')),
              PopupMenuItem(value: 'telemetry', enabled: _recording == null &&
                  !_recordingStarting && !_recordingSaving, child: const Text('Telemetria e CSV')),
            ],
          ),
          IconButton(
            tooltip: 'Profilo e vocabolario',
            onPressed: _store == null || !navigating ? null : _editProfile,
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
                    if (_recording != null || _recordingSaving || _recordingStatus.isNotEmpty)
                      _recordingBar(),
                    if (!_ttsReady)
                      Text(_voiceStatus, style: Theme.of(context).textTheme.bodySmall),
                    if (_profileStatus.isNotEmpty)
                      Text(_profileStatus, style: Theme.of(context).textTheme.bodySmall),
                    if (_diagnostics)
                      Text('PCM: ${_detector.noise?.toStringAsFixed(1) ?? "—"} '
                          '| Movimento: ${_detector.movement?.toStringAsFixed(1) ?? "—"} m/s²\n'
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
