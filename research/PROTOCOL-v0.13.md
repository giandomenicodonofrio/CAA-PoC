# CAA-PoC — protocollo esplorativo V0.13

Identificativo: caa-v013-2026-12-28. Bozza da congelare prima di esaminare
dati reali. Non è una preregistrazione, un protocollo approvato da un comitato
etico o una validazione clinica.

## Domanda e endpoint

La frequenza cardiaca BLE aggiunge informazione alle metriche ambientali
nell'associazione retrospettiva con annotazioni indipendenti di osservatori?
Endpoint primario: differenza nella balanced accuracy macro per partecipante
(fusione ambiente+HR meno ambiente), logistic regression con soglia 0,5,
su identiche finestre complete, LOSO. Unità del confronto: partecipante con
entrambe le classi nelle righe complete. Almeno 10 partecipanti valutabili
e 60 righe complete è un gate tecnico, NON una giustificazione di numerosità.
Analisi secondarie descrittive: rumore vs movimento vs entrambi; HR da sola;
fusione con RMSSD; random forest a parametri fissi; Health Connect analizzato
separatamente. Nessuna scelta di modello o soglia basata sui risultati test.
L'obiettivo non è riconoscere intenzioni, emozioni o diagnosi.

## Raccolta e consenso

1. Prima di coinvolgere persone: definire responsabile dei dati, finalità,
   consenso, minimizzazione, accesso, conservazione e cancellazione.
   Prima di una ricerca su minori o persone vulnerabili, ottenere le
   autorizzazioni e valutazioni etiche applicabili, consenso dei responsabili
   e assenso quando possibile, con supervisione appropriata.
2. Iniziare con adulti consenzienti e fattibilità tecnica: dispositivo e
   versione app, posizione/orientamento del telefono, sorgente cardiaca,
   contesto, qualità della connessione, durata e osservazioni. Tenere eventuali
   registri di contesto separati dai dati identificativi; usare pseudonimi
   stabili fra sessioni e dispositivi della stessa persona.
3. Nessuna esposizione intenzionale a rumore, disagio o altre condizioni
   avversive. Fermare immediatamente se richiesto o se emerge malessere.
   La comunicazione assistiva rimane accessibile; nessuna decisione delegata
   al modello. Sessioni ordinarie fino a 15 minuti, in giorni/contesti
   documentati, senza ricavare etichette dalle attivazioni automatiche.
4. Definire operativamente le annotazioni prima della raccolta, con
   professionisti e utenti/caregiver: osservato disagio, nessun disagio
   osservato, incerto; non equiparare movimento/HR ad uno stato interno.
   Annotare a tempi pianificati indipendentemente dai segnali (es. griglia
   di almeno 60 s stabilita prima), eventualmente eventi spontanei in un
   registro separato. Osservatore non vede diagnostica, score o alert;
   usare un secondo osservatore indipendente ove fattibile e misurare
   accordo inter-rater con protocollo separato. Non cambiare label dopo
   aver esaminato lo score. Disattivare auto-compattazione. Se l'osservatore
   ha visto indicatori o alert, documentare la contaminazione e non usare
   quelle sessioni nel confronto primario.
5. Il software non può verificare cecità, reale identità, qualità clinica
   delle label o consenso: l'operatore deve verificare il manifest prima
   dell'analisi. Non caricare dati sensibili su GitHub. Colab/Drive solo
   se autorizzati; esecuzione locale preferibile.

## Analisi congelata

- CSV di motore native-pcm-v1; sessione observation con unico end normale.
  Baseline, versioni precedenti, interruzioni, sessioni shadow (incluse quelle
  con modello sulla riga end) escluse dal principale. La variante
  --include-shadow è una sensibilità separata e non confermativa.
- Soltanto annotazioni esplicite; esclusione di tutte le annotazioni
  simultanee multiple, incluse incerte; warm-up >60 s; almeno 60 s fra
  annotazioni conservate; campioni con tempo strettamente minore della
  label. No interpolazione. 7 bin ambientali distinti su 10 s,
  ultima misura entro 1,5 s; TTS escluso. HR/RMSSD con gate della pipeline
  esistente e assenza di gap BLE >5 s nella finestra HR.
- Cardiac_origin esplicita, BLE e HC separati; RMSSD sperimentale, non
  identificazione validata di intervalli NN. Timestamp BLE di ricezione.
- Stesse righe complete per tutti i modelli in ciascun confronto; confronti
  diversi possono usare coorti diverse. Report copertura ed esclusioni.
  Nessuna feature derivata da shadow, transizioni, review o identificativo.
- LOSO: solo training degli altri partecipanti, scaling robusto nel fold,
  logistic fissa o RF fissa, soglia 0,5. Nessun tuning. Le metriche macro
  usano partecipanti con entrambe le classi. FPR = frazione di annotazioni
  negative classificate positive, NON tasso di allarmi/ora o specificità
  clinica. AUC pooled descrittiva.
- Delta BA per soggetto, bootstrap di 10.000 campioni di partecipanti sui
  risultati out-of-fold fissi, IC percentile 95% condizionale; non rifà
  il training, non cattura la dipendenza dovuta a training fold sovrapposti.
  Sign-flip bilaterale esplorativo (esatto fino a 16 soggetti, Monte Carlo
  con correzione +1 oltre) assume scambiabilità dei segni, non garantita
  dal disegno osservazionale. Solo per endpoint primario, nessuna
  dichiarazione di significatività confermativa. Secondari senza p-value.
- Mancanza di evidenza non dimostra equivalenza. Campioni incompleti
  possono introdurre selection bias. Analisi di sensibilità e revisione
  di confondenti (movimento del dispositivo, attività, contesto, farmaci,
  caratteristiche del sensore) richiedono dati e protocollo adeguati.
- Risultati: report JSON/Markdown, audit, feature, predizioni, metriche
  per soggetto e provenienza (hash input/codice, seed, versioni librerie,
  commit). I risultati individuali restano sensibili.

## Gate successivo

Prima della personalizzazione automatica: stabilità su hardware, raccolta
prospettica indipendente e ceca, piano di potenza/numerosità, endpoint
pre-registrati, valutazione su coorte indipendente e accettabilità degli
errori, inclusi falsi positivi e astensioni. Nessun esito di questo framework
è sufficiente, da solo, per il rilascio clinico.
