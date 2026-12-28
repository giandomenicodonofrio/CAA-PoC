# CAA-PoC — Comunicatore adattivo

Proof of concept Flutter per Android, in italiano. Comunicazione aumentativa e alternativa (CAA), con sei bisogni base personalizzabili, sintesi vocale e una modalità compatta a due opzioni. **Non è un dispositivo clinicamente validato, un rilevatore di stress o un sistema di emergenza.** Destinato a sviluppo e test tecnici con adulti, non a sostituire una CAA già in uso.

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

- Griglia di sei bisogni, sempre recuperabile, con icone Material o pittogrammi ARASAAC selezionati esplicitamente.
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

Le soglie sono configurabili, illustrative e non validate. Lo smartphone misura il proprio movimento, non lo stimming del bambino. Nessuna garanzia di latenza zero. NFC, Health Connect, profili multipli e supporto iOS sono fuori dal perimetro di questa versione. Prima di test con minori: coinvolgere un professionista CAA, definire consenso, accessibilità, protocollo e criteri di sicurezza. Non limitare l'accesso a un sistema comunicativo già consolidato.

Riferimenti tecnici: [noise_meter 5.0.2](https://pub.dev/packages/noise_meter/versions/5.0.2), [sensors_plus 6.1.0](https://pub.dev/packages/sensors_plus/versions/6.1.0), [flutter_tts](https://pub.dev/packages/flutter_tts).


## Versione 0.2.0 — vocabolario e profilo

- Aprire **Profilo e vocabolario** (icona modifica in alto). Toccare una parola per cambiarne etichetta e frase, oppure aggiungerne una. Le sei posizioni base non possono essere cancellate o riordinate; le parole aggiuntive sono eliminabili. Limite: 60 parole.
- In Modifica parola, cercare un termine generico in italiano nel catalogo ARASAAC, scegliere il simbolo corretto e attendere la conferma del download. Confermare la parola e poi **Salva profilo**. L'associazione non è automatica. La griglia mostra le icone Material se manca l'immagine.
- Ricerca e anteprime richiedono Internet, mentre il pittogramma selezionato viene salvato nel deposito privato dell'app e resta disponibile offline. Non inviare nomi o dati personali nella ricerca; il termine e le richieste di immagini vengono trasmessi ad ARASAAC. Le immagini scaricate non vengono eliminate automaticamente quando si modifica una parola.
- Le soglie PCM (40–100), movimento (1–20 m/s²), durata di attivazione (1–10 s) e recupero (3–30 s) sono modificabili e ripristinabili. Salvare il profilo e riattivare il monitoraggio manualmente. Il monitoraggio e l'adattamento restano disattivati all'avvio.
- Configurazione e immagini sono locali, non sincronizzate; disinstallare l'app può cancellarle. In questa versione non sono previsti esportazione o PIN caregiver.
- I pittogrammi appartengono al Governo di Aragona, autore Sergio Palao, fonte ARASAAC (https://arasaac.org), licenza CC BY-NC-SA 4.0. Uso non commerciale; rispettare attribuzione e condivisione con la stessa licenza per materiali derivati. [Condizioni ufficiali](https://arasaac.org/terms-of-use). Non sono inclusi file pittografici nel repository.

### Verifiche aggiuntive su dispositivo

1. Aggiungere "Sì" e "No", modificare una frase e assegnare un pittogramma dopo aver verificato visivamente il risultato.
2. Confermare le modifiche, salvare il profilo, chiudere e riaprire l'app. Verificare che parole e soglie siano mantenute.
3. Disattivare Internet: pittogrammi selezionati e comunicazione devono restare accessibili; una nuova ricerca deve gestire l'errore.
4. Verificare una ricerca senza risultati, annullamento delle modifiche, immagine mancante e ripristino delle soglie.
5. Le soglie sono solo parametri di rilevamento dei segnali del dispositivo. Non calibrarle inducendo disagio in un bambino.

Nota: gli APK debug generati da runner diversi possono avere firme differenti. Se Android rifiuta l'aggiornamento, non disinstallare senza considerare la perdita dei dati locali; una firma stabile e il backup del profilo sono lavori successivi.


## Versione 0.3.0 — NFC, backup e firma di sviluppo

### NFC
Aprire il menu Strumenti → Tessere NFC. Selezionare una parola, leggere una tessera e confermare. Per comunicare, premere Attiva comunicazione NFC e mantenere la schermata aperta, telefono sbloccato. Le tessere note attivano la frase, quelle sconosciute non parlano; ripetizioni dello stesso UID entro tre secondi vengono ignorate. Il lettore si ferma uscendo dalla schermata o in background. NFC è opzionale: la griglia funziona su dispositivi senza chip. Le associazioni usano UID locali, non sono autenticazione; usare tag con UID stabile (es. NTAG213/215/216), non carte bancarie o identificative. Nessuna scrittura sui tag. Le associazioni a parole eliminate vengono rimosse al salvataggio.

### Backup
Strumenti → Backup profilo: esporta/importa un file JSON con parole, soglie, associazioni NFC e immagini disponibili (limite 16 MiB). Usa il selettore file Android, anche per memorie esterne compatibili. Il ripristino sostituisce il profilo dopo validazione; immagini mancanti usano il fallback. File non cifrato: conserva copie private e importa solo file fidati. Non include registrazioni audio o telemetria. Per gli asset ARASAAC valgono le condizioni CC BY-NC-SA 4.0 e attribuzione già indicate.

### Firma persistente (solo sviluppo)
La pipeline supporta il secret repository **CAA_DEBUG_KEYSTORE_B64**. Non inserire la chiave nel codice, nei log o in chat. Per una chiave debug standard già disponibile sul PC, in PowerShell:

```powershell
$key = "$env:USERPROFILE\.android\debug.keystore"
[Convert]::ToBase64String([IO.File]::ReadAllBytes($key)) | gh secret set CAA_DEBUG_KEYSTORE_B64 --repo giandomenicodonofrio/CAA-PoC
```

Serve GitHub CLI autenticata. In alternativa creare manualmente il secret nella pagina Settings → Secrets and variables → Actions. La chiave deve avere alias androiddebugkey e password standard android, esclusivamente per build di test. Non utilizzare chiavi di produzione. Se non esiste, crearla con keytool o far generare la chiave debug da Android Studio. La firma stabile è attiva solo quando il secret è configurato. Una chiave diversa dall'APK già installato richiede migrazione: esportare il profilo prima di disinstallare. Non perdere la chiave. Non usare la firma debug per pubblicazione commerciale.

### Verifica V0.3
Provare associazione di due tag, tag sconosciuto, ripetizioni, stop e background, disattivazione NFC, modifica della frase associata, esportazione/importazione (anche in modalità aereo), file corrotto, migrazione dal profilo v0.2. NFC e SAF sono implementati via canale Android nativo; i test automatici coprono modello e backup, non hardware.


## Versione 0.4.0 — Comunicazione evoluta

- **Componi frase** apre un comunicatore separato dalla griglia dei bisogni, disponibile anche in modalità compatta e senza archivio locale.
- Toccare parole in sequenza (es. Io → Voglio → Acqua), ascoltare con Parla, rimuovere l'ultima parola o cancellare la frase. Massimo 12 elementi. Nessuna correzione grammaticale o predizione automatica: l'ordine è scelto dall'utente.
- Parole base aggiuntive disponibili nel compositore, categorie semantiche e filtro Preferiti. Sì e No sono risposte dirette anche nella home. Non attivano i sensori.
- Dal profilo, ogni parola personalizzabile ha categoria, preferito e frammento di frase distinto dalla frase TTS diretta. Il frammento usa l'etichetta se non compilato.
- I nuovi campi sono opzionali nei vecchi profili e vengono conservati nei backup. Le sei posizioni originali non cambiano. Le parole fisse del compositore non sono modificabili in questa versione e usano icone Material; i pittogrammi assegnati al vocabolario personale sono riutilizzati offline.
- La bozza resta solo in memoria durante la schermata; uscendo si perde. Il monitoraggio viene fermato entrando nel compositore e va riattivato manualmente. Verificare su telefono la leggibilità con testo grande, la selezione delle categorie, i preferiti, l'ordine delle parole, le risposte rapide e la sintesi offline.

Corretto anche un errore di sintassi del modello Profile introdotto nella V0.3, oltre alle segnalazioni di analisi statica. I test NFC e backup restano nella pipeline.


## Versione 0.5.0 — Telemetria sensoriale sperimentale

Strumenti → **Avvia sessione sensoriale**. Seleziona Osservazione o Calibrazione tecnica. La registrazione è esplicita, separata dal semplice monitoraggio; non parte all'avvio. Il comunicatore rimane accessibile. La calibrazione non attiva la semplificazione automatica durante la sessione. Effettuare prove tecniche con adulti, in condizioni ordinarie, senza indurre disagio. Per eventuali studi con minori occorrono consenso appropriato, protocollo e supervisione professionale.

- Un campione nominale al secondo: ultimo valore fresco di rumore PCM non calibrato e magnitudine dell'accelerazione lineare del telefono, non media/RMS del secondo. Timestamp monotono relativo alla sessione. Valori mancanti restano nulli; il rumore durante TTS è escluso. Le transizioni vengono registrate al tick del rilevatore (200 ms).
- Dalla barra di sessione: annotazione manuale del disagio osservato, assenza osservata o incertezza; valutazione una sola volta dell'ultima attivazione (confermata/non confermata/incerta). Non sono verità cliniche e non costituiscono da sole una stima di sensibilità, specificità o falsi positivi.
- Stop manuale, uscita verso altre schermate operative, stop monitoraggio o background terminano la sessione. Limite 15 minuti o 3000 righe; massimo 20 sessioni salvate, senza sovrascrittura automatica. Buffer in memoria durante la sessione, salvataggio a fine sessione (una chiusura forzata può perdere la sessione non salvata).
- Strumenti → **Telemetria e CSV**: elenco, grafici separati per i due segnali, conteggi, validità, mediana/P95 con almeno 30 campioni validi per canale, esportazione tramite selettore Android e cancellazione singola/totale. Nessuna soglia viene applicata automaticamente.
- CSV schema 1: ID casuale, modalità, tempo relativo in ms, tipo di riga (sample/transition/annotation/review/end), metriche, stato, codice evento, ID attivazione, flag TTS, soglie e durate del rilevatore. Celle vuote = dato mancante/non applicabile. Nessun audio, frase comunicata, UID NFC, nome, posizione o timestamp assoluto nel dataset. Le annotazioni possono comunque costituire dati sensibili.
- Archivio privato dell'app, nessuna sincronizzazione implementata; controllare eventuali impostazioni di backup Android. Non incluso nel backup del vocabolario. CSV non cifrato, esportare solo su destinazioni fidate. Le copie esportate non sono cancellate dalla funzione locale.
- Verificare su telefono: sessione senza microfono, stop e background, valori mancanti, TTS, annotazioni, conferme duplicate, grafici, export CSV, cancellazione e limite archivio. I test unitari non verificano il comportamento hardware.

La calibrazione descrive una baseline tecnica del dispositivo; non dimostra che il segnale rilevi stress, emozioni o sovraccarico. Le future analisi devono separare osservazioni indipendenti, sessioni e partecipanti e considerare i dati mancanti.


## Versione 0.6.0 — Health Connect (wearable)

Android SDK minimo 26; Health Connect disponibile da Android 9 (provider installato/aggiornato) o integrato da Android 14. L'app non si connette direttamente a un orologio: un'app del produttore deve scrivere dati in Health Connect. In assenza di dati o permessi, la CAA resta indipendente.

1. Assicurarsi che account, wearable e persona osservata coincidano; non usare i dati del caregiver come dati del bambino.
2. Strumenti → Avvia sessione sensoriale → **Osservazione + wearable**. Confermare l'abilitazione: viene conservato un riferimento temporale assoluto locale solo per questa modalità.
3. Terminare la sessione, sincronizzare il wearable tramite la sua app, aprire Telemetria e CSV → dettaglio sessione → Wearable. Autorizzare separatamente frequenza cardiaca e HRV RMSSD, secondo disponibilità.
4. Importare i dati della finestra, esaminare il numero di campioni e confermare il salvataggio. Si possono ripetere le importazioni per dati arrivati in ritardo; ogni conferma sostituisce la precedente importazione, non somma duplicati. Origini diverse restano separate per pacchetto sorgente; l'origine non certifica l'identità della persona o la qualità del sensore.
5. Il CSV schema 2 estende il precedente con heart_rate_bpm, hrv_rmssd_ms, health_source, age_at_read_ms. Le righe wearable sono distinte e hanno elapsed_ms relativo alla sessione, senza timestamp assoluti esportati. Ordinare per elapsed_ms in analisi; non interpolare valori mancanti senza un protocollo. Età al momento della lettura non equivale alla latenza di sincronizzazione. Se l'orologio del telefono cambia oltre 2 s durante la sessione, il riferimento viene rimosso; l'allineamento resta approssimativo.
6. Rimuovi dati cardiaci e riferimento temporale cancella l'associazione locale, non i dati originali Health Connect. Revoca permessi nelle impostazioni Health Connect; la revoca non elimina copie già salvate. Nessuna lettura in background, nessuna scrittura in Health Connect, nessun invio dati a server dell'app. L'archivio telemetria è escluso dalle regole di backup standard Android. CSV non cifrato. Usare solo con consenso appropriato; test tecnici con adulti.
7. Le sessioni V0.5 restano leggibili ma non hanno timestamp assoluto, quindi non sono associabili retroattivamente. Non viene effettuato alcun adattamento sulla base della frequenza cardiaca o HRV. Non è un sistema clinicamente validato.

Fonti tecniche: https://developer.android.com/health-and-fitness/health-connect/get-started e https://developer.android.com/health-and-fitness/health-connect/read-data .


## Versione 0.7.0 — Adaptive Intelligence (shadow sperimentale)

Telemetria e CSV → sessione di osservazione → Analisi shadow. Selezionare una
calibrazione precedente separata, della stessa persona/dispositivo e contesto.
Il replay usa mediana e MAD (scala minima 2 PCM / 0.2 m/s²) con almeno 60
campioni validi per canale. Finestre causali di 10 s ogni 5 s, minimo 7 campioni
per canale; punteggio RMS delle deviazioni assolute normalizzate, soglia
tecnica 3. Se manca un canale, astensione; nessun valore imputato. CSV
separato per audit. Non modifica interfaccia o voce; non è streaming né
probabilità di disagio. Il replay Android non include HR/HRV.

La cartella research contiene una pipeline Python locale/Colab per confrontare
rumore, movimento, HR, HRV e fusione su annotazioni indipendenti, con
leave-one-participant-out, robust scaling train-only e complete case
comparabili. Vedere research/README.md. Nessun addestramento effettuato su dati
reali, nessun modello distribuito, nessuna validazione clinica.


## Versione 0.8.0 — Stabilizzazione e accessibilità

- Toolchain Android aggiornata per Health Connect 1.1.0: compile SDK 36,
  AGP 8.10.1, Gradle 8.11.1, Kotlin 2.2.20 e NDK 27.0.12077973.
  Flutter resta 3.32.8, Java 17, minSdk 26. Il patcher verifica i campi
  del template e ha test dedicati.
- Home e compositore scrollabili, schede ad alto contrasto con icone,
  ordine stabile, layout a una colonna con caratteri grandi o schermo molto
  stretto. Messaggio visibile anche senza TTS, ripetizione e arresto della voce
  nella home; controlli del compositore sempre disponibili nella barra inferiore.
- Protezioni aggiuntive per lettura NFC durante transizioni e background,
  annotazioni dopo stop, navigazione durante avvio sensori e operazioni
  Health Connect concorrenti con export.
- CI: test unitari/widget, firma APK verificata, smoke test automatico
  installazione, apertura e riapertura dello stesso APK su emulatore API 35.
  Non è un test completo dei sensori o delle funzionalità hardware.
- Checklist di accettazione su dispositivo in docs/qa-v0.8.md.


### CI: Maven Central HTTP 429

La build Android usa la cache persistente Gradle (separata dalla cache Pub)
e un solo workflow attivo per branch. In caso di HTTP 429 nel log di
compilazione, lo script scripts/build_android.py attende 120 secondi e
consente un solo nuovo tentativo esterno a Flutter. Gli errori di compilazione
senza 429 falliscono subito. La cache non elimina il rate limit del provider:
se persiste, ripetere manualmente la build dopo la cessazione del blocco.
Non sono aggiunti mirror o modifiche alle versioni Kotlin/Gradle.


## Versione 0.9.0 — Background Sensory Service

Da Impostazioni → Monitoraggio rumore e movimento, confermare esplicitamente
l'acquisizione in background e concedere microfono e notifiche. Il servizio
Android usa AudioRecord e TYPE_LINEAR_ACCELERATION, un wake lock a durata
limitata, notifica con Stop e START_NOT_STICKY. La UI si riconnette al rientro.
Nessun avvio automatico dopo reboot o arresto forzato. Il servizio termina
dopo 60 minuti, dopo 15 minuti di sessione registrata, o su stop/errore/permesso
revocato. Per mantenere sempre disponibile il comando Stop, il monitoraggio
richiede notifiche abilitate e microfono autorizzato; non è disponibile una
modalità solo movimento in questa versione.

I campioni numerici, non audio, vengono salvati in telemetry-v1 con checkpoint
atomici ogni 5 secondi. Un'interruzione improvvisa lascia l'ultimo checkpoint
completo, marcato interrupted_checkpoint. Export, wearable retrospettivo e
replay rimangono disponibili. Non modificare profilo o ripristinare backup
mentre il servizio è attivo. Il compositore continua a funzionare.

La nuova misura sonora è 20 log10 della media del valore assoluto PCM16 su
buffer a 16 kHz, non SPL calibrato. Le sessioni native hanno signal_version
native-pcm-v1; sessioni precedenti legacy-flutter-v1. Non confrontare baseline
di versioni diverse: effettuare una nuova calibrazione. La pipeline Python
rifiuta dataset misti. Il vecchio valore di soglia è mantenuto come parametro
sperimentale, non validato sulla nuova catena. TTS sopprime il canale rumore;
il servizio interrompe l'acquisizione se manca il completamento vocale per
120 secondi. Nessun rilevamento clinico o allarme in background.

Il foreground service e il wake lock non garantiscono continuità assoluta
sotto restrizioni OEM, arresto forzato, revoche o contesa del microfono.
Consumo energetico, schermo bloccato e hardware richiedono test fisici.


## Versione 0.10.0 — Real-time Biometrics BLE

Il servizio sensoriale della V0.9 integra un client GATT Heart Rate Service
(0x180D / 0x2A37) su Android 12+. Avvia monitoraggio, apri Strumenti →
Sensore cardiaco BLE, autorizza Dispositivi nelle vicinanze e seleziona
esplicitamente il sensore della persona osservata. Ricerca filtrata di 12 s,
nessuna scansione continua in background. La connessione richiede il servizio
sensori attivo. Disconnessione manuale, tre tentativi di riconnessione allo
stesso dispositivo, timeout di connessione e di ricezione. Lo stop del servizio
chiude anche GATT. Nessun MAC/nome viene salvato o esportato.

La lettura live non salva i dati cardiaci; per conservarli scegliere
Osservazione + BLE con conferma separata. Non si può cambiare dispositivo
durante la sessione. I pacchetti sono checkpointati nel formato JSON esistente
(ble_enabled, ble_packets); CSV schema 3 aggiunge colonne ble_bpm,
ble_contact, ble_rr_ticks (intervalli interi separati da | in unità 1/1024 s),
ble_segment, ble_rmssd_ms, ble_rmssd_count e ble_rmssd_span_ms. Le righe
kind=ble sono distinte da kind=wearable (Health Connect). elapsed_ms è il
timestamp monotono di ricezione, non il timestamp fisiologico; ordine dei
campioni RR preservato, nessuna interpolazione.

RMSSD esplorativa su RR ricevuti: finestra massima 60 s, almeno 45 s tra
pacchetti e 30 RR, somma RR 40–65 s, intervalli 250–2500 ms, niente salto
oltre 5 s né contatto dichiarato insufficiente; reset su disconnessione o
inizio sessione. Questi sono gate tecnici non clinici; non garantiscono
identificazione dei battiti normali o assenza di artefatti. HR non disponibile
se manca un pacchetto recente, HR fuori dal filtro tecnico o contatto scarso.
Nessuna influenza automatica sull'interfaccia CAA. Il replay e la pipeline
Python esistenti non utilizzano ancora le colonne BLE; l'analisi sarà estesa
con un protocollo dedicato. Compatibilità reale e consumo da verificare su
hardware, secondo docs/qa-v0.10.md.


## Versione 0.11.0 — Multimodal Data Platform

L'archivio Android usa SQLite privato in noBackupFilesDir, con tabelle
sessions, streams e archive_meta. I checkpoint sono transazioni che
aggiungono nuove righe e sostituiscono il marcatore di fine precedente.
Il database è l'unica fonte produttiva; Flutter usa il bridge nativo.
Il formato JSON di scambio e il CSV schema 3 restano compatibili.
Al primo accesso migrazione dei JSON in telemetry-v1: transazione unica,
poi rimozione dei file migrati e dei loro residui; errori bloccano
l'archivio senza reimportare o sovrascrivere dati. Non cancellare i dati
dell'app per tentare di risolvere una migrazione fallita. Limite 20 sessioni.
Il database è privato ed escluso dal backup automatico, non cifrato
dall'app; secure_delete non garantisce cancellazione fisica su flash.

Telemetria → Azioni sessione → Assegna partecipante: creare o selezionare
un codice casuale, senza nome/anagrafica. Nessuna assegnazione automatica.
I gruppi non assegnati restano disponibili per consultazione; il replay
filtra le baseline per versione del motore e codice partecipante.
La qualità mostra copertura per bin di un secondo, TTS, dati mancanti,
annotazioni e sessioni parziali. Esporta dataset ZIP selettivamente:
manifest.csv, quality.csv e CSV delle sessioni assegnate. File non cifrati,
sensibili e pseudonimizzati; nessun upload automatico.

Il valutatore Python ora supporta separatamente sorgenti BLE e Health Connect.
Il manifest richiede una scelta della sorgente; l'export precompila BLE per
sessioni BLE autorizzate e none altrimenti. L'analisi non usa valori futuri,
non interpola, non tratta le attivazioni automatiche come etichette.
Non sono ancora introdotte inferenza live o personalizzazione automatica.
Vedere docs/qa-v0.11.md per la verifica su dispositivo.


## Versione 0.12.0 — Real-time Inference Engine (shadow)

Registrare una Calibrazione oppure Calibrazione + BLE, terminarla normalmente
e assegnarla a un partecipante. Avviare Osservazione shadow live, selezionare
esplicitamente la baseline della stessa persona e confermare la configurazione:
environment, environment_hr o environment_hr_rmssd. Le modalità cardiache
richiedono un sensore BLE connesso e una calibrazione con BLE. Nessuna
assegnazione automatica; l'identità selezionata e il modello sono congelati
per la sessione. Una sessione shadow assegnata erroneamente va eliminata.
I profili comunicativi restano separati.

Il motore robust-window-v1 usa feature causali su 10 s (rumore, movimento, HR)
e la stima RMSSD BLE con supporto entro 60 s; richiede almeno 7 bin ambientali
validi e freschezza 1,5 s, HR su almeno due timestamp validi, singolo segmento
e gap non oltre 5 s. Nessuna imputazione né degradazione automatica a un
modello con meno canali. Baseline su almeno 6 finestre disgiunte di 10 s o
3 finestre di 60 s per RMSSD, tutte complete; mediana e MAD scalata
(1,4826) con minimi 2 PCM, 0,2 m/s², 5 bpm, 5 ms. Score RMS delle deviazioni
assolute normalizzate; soglia sperimentale 3. Astensione se manca una feature.
Prima stima dopo almeno 10 s, successive distanziate almeno 5 s. La schermata
diagnostica mostra lo stato tecnico, non emozioni o probabilità.
Shadow non modifica la CAA; auto-compattazione euristica sospesa durante
la sessione shadow. I segnali non misurano intenzione o disagio clinico.

SQLite conserva shadow_model (snapshot) e shadow_points (stream). Il replay
usa esattamente i prefissi di righe/pacchetti disponibili a ogni stima;
il risultato riporta discrepanze, senza scrivere nuove inferenze.
CSV schema 4 mantiene colonne precedenti e aggiunge shadow_*:
righe kind=shadow, feature e deviazioni in ordine noise|motion|hr|rmssd,
campi vuoti per assenza, snapshot JSON in Base64 URL-safe (non cifratura),
indici di prefisso, status e score. Modello presente anche sulla riga end.
Il framework statistico non usa score shadow come feature/target.
Le soglie sono scelte tecniche non validate. Stessa persona, contesto e
catena sensoriale devono essere confermati dall'operatore.


## V0.13.0 — Research Framework

Protocollo in `research/PROTOCOL-v0.13.md`, notebook Colab `research/CAA_PoC_V013.ipynb`, CLI `research/study.py`. Confronto primario predefinito BLE HR + ambiente vs ambiente (logistic LOSO, complete-case, macro BA per partecipante), ablation ambientale, RMSSD e HC separati, random forest a parametri fissi. Audit esclusioni, metriche per soggetto, IC bootstrap condizionale, sign-flip esplorativo e provenienza. Dataset sintetico per verifica software; nessun risultato clinico o modello distribuito. Colab salva i risultati in Drive se autorizzato e attivato. Per dati reali, protocollo etico, osservatori indipendenti, coorte esterna e adeguata numerosità sono prerequisiti.
