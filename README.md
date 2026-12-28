# CAA-PoC — Comunicatore adattivo

Proof of concept Flutter per Android, in italiano. Comunicazione aumentativa e alternativa (CAA), con sei bisogni base, sintesi vocale e una modalità compatta a due opzioni. **Non è un dispositivo clinicamente validato, un rilevatore di stress o un sistema di emergenza.** Destinato a sviluppo e test tecnici con adulti, non a sostituire una CAA già in uso.

## Avvio locale

Prerequisiti: Flutter 3.32.8 (versione usata in CI), Java 17, Android SDK, Python 3 e telefono Android con debug USB abilitato.

```powershell
git clone https://github.com/giandomenicodonofrio/CAA-PoC.git
cd CAA-PoC
python scripts/bootstrap_android.py
flutter pub get
flutter analyze
flutter test
flutter run
```

Per creare l'APK di sviluppo: `flutter build apk --debug`.
Il file è in `build/app/outputs/flutter-apk/app-debug.apk`.
La cartella Android è generata dal bootstrap per evitare di versionare binari e file locali. Lo script aggiunge permesso microfono, query TTS e minSdk 24.

## APK via GitHub Actions

Il workflow Android APK esegue analisi, test e build a ogni push su main. Se il workflow termina con successo, scaricare l'artefatto CAA-PoC-android-debug dalla pagina Actions, estrarre app-debug.apk e installarlo su un dispositivo di test. Non è firmato per distribuzione commerciale.

## Funzioni

- Griglia di sei bisogni, sempre recuperabile, con icone Material temporanee.
- Modalità manuale Poche parole e messaggio Parla per me, selezionato esplicitamente.
- Sintesi vocale italiana tramite motore Android; la disponibilità offline dipende dalla voce installata. Il testo rimane visibile se la voce non funziona.
- Sensori disattivati all'avvio, attivabili in Impostazioni. Nessun audio salvato o inviato dall'app; monitoraggio solo in primo piano, da riattivare dopo uscita in background.
- Indicatore sperimentale: soglia PCM 72 oppure accelerazione lineare 6,5 m/s² mantenuta per due secondi, con campioni freschi. Otto secondi senza segnale intenso per il ritorno allo stato normale. Il valore PCM non è dB SPL e non è confrontabile fra dispositivi senza calibrazione.
- La semplificazione automatica è separata e opzionale, disattivata all'avvio. Un segnale alto è solo un suggerimento, non prova di disagio. La modalità compatta permette sempre il ritorno a tutte le parole.
- Nessun messaggio automatico basato sull'inattività o sulla rotazione del telefono: questi eventi non dimostrano intenzioni o sovraccarico. Il TTS non parte automaticamente.

## Test tecnici

1. Avviare senza concedere il microfono: tutti i pulsanti e il messaggio manuale devono restare disponibili.
2. Attivare diagnostica e monitoraggio, provare variazioni di rumore a volume confortevole e movimento moderato del telefono, senza coinvolgere bambini né simulare intenzionalmente una crisi.
3. Controllare che campioni isolati non producano transizioni e che le opzioni complete siano sempre accessibili.
4. Mettere l'app in background: i sensori devono fermarsi. Tornare in primo piano e riattivarli esplicitamente.
5. Con una voce italiana scaricata, provare la riproduzione in modalità aereo; verificare anche la visualizzazione del testo se la voce manca.
6. Verificare su più dispositivi e risoluzioni, con TalkBack e dimensioni carattere elevate.

## Limiti e prossimi passi

Le soglie sono illustrative, non personalizzate né validate. Lo smartphone misura il proprio movimento, non lo stimming del bambino. Nessuna garanzia di latenza zero. ARASAAC, NFC, Health Connect, personalizzazione persistente e supporto iOS sono fuori dal perimetro di questa versione. Prima di test con minori: coinvolgere un professionista CAA, definire consenso, accessibilità, protocollo e criteri di sicurezza. Non limitare l'accesso a un sistema comunicativo già consolidato.

Riferimenti tecnici: [noise_meter 5.0.2](https://pub.dev/packages/noise_meter/versions/5.0.2), [sensors_plus 6.1.0](https://pub.dev/packages/sensors_plus/versions/6.1.0), [flutter_tts](https://pub.dev/packages/flutter_tts).
