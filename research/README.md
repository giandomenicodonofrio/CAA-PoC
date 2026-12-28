# CAA-PoC V0.7 — exploratory research

No clinical classification. The Android shadow feature is a retrospective replay
of environmental channels only; the Python code tests statistical associations
with independent observer annotations, not prospective predictions.

Use only appropriately consented data. Do not upload pediatric or otherwise
sensitive datasets to public GitHub or Colab unless explicitly authorized by the
applicable study protocol and data protection arrangements. Local execution is
preferred for sensitive data.

## Run locally

```bash
python -m pip install -r research/requirements.txt
python research/evaluate.py --manifest research/manifest.csv --output research/results
```

Copy the example manifest to manifest.csv and fill it locally. Each CSV must
appear once and belong to one participant; multiple sessions from the same
participant must use the same pseudonymous participant_id. Paths are relative
to the manifest. Choose a single verified source per cardiac metric; leave
blank for unavailable metrics. Never substitute session IDs for participant IDs.

## Colab

For synthetic or explicitly authorized research data, clone the repository,
install the requirements, put the CSVs and manifest in a private directory,
then run the same CLI in a cell with !python. Set --output to a mounted private
Drive directory if persistent storage is authorized. No automatic uploads.

## Analysis protocol

- Labels only explicit observer annotations (observed_discomfort and
  observed_no_discomfort). Uncertain and detector-triggered reviews are excluded.
- Causal 10-second environmental / HR windows; sparse HRV uses a 60-second
  window. At least 7 environmental samples per channel, 2 distinct HR times,
  and 1 HRV observation. Missingness remains missing; no interpolation.
- One retained annotation per 60 seconds; ambiguous simultaneous labels are
  excluded. Observations are not independent within participants.
- Three separate comparisons: noise vs movement vs environmental fusion;
  environment vs HR vs fusion; environment vs HR+HRV vs fusion. Identical
  complete-case rows within each comparison. Coverage and exclusions reported.
- Leave-one-participant-out logistic regression with train-only robust scaling.
  Fixed hyperparameters, no tuning on held-out data. Minimum gate: 5 participants,
  30 complete annotations, both classes; folds without both training classes
  skipped. This is a technical gate, NOT a sample-size calculation.
- Report pooled balanced accuracy/AUC and macro balanced accuracy over
  participants with both labels. No confidence intervals, no hypothesis test,
  no clinical performance claim. Different comparisons may use different rows.
- Output: features.csv, audit.csv, predictions.csv, report.json. No model is
  deployed. Synthetic unit tests do not establish effectiveness.

Before confirmatory research, pre-register endpoints, recruitment and
annotation protocol, account for device/person variability, use independent
labeling, justify sample size, quantify uncertainty at participant level,
and reserve a genuinely independent prospective test cohort.


## V0.11: dataset ZIP e sorgenti cardiache

Estrarre lo ZIP esportato dall'app in una cartella privata, conservando
manifest.csv, quality.csv e sessions/. Controllare i codici partecipante:
devono essere coerenti fra sessioni e dispositivi; non usare un ID di sessione
come partecipante. Revisionare eventuali checkpoint parziali prima di
includerli nel manifest. Il report quality.csv è descrittivo, non un criterio
di qualità clinico.

Il manifest supporta cardiac_origin=none, ble o health_connect. I manifest
precedenti restano leggibili (origine HC se una sorgente è specificata).
Per HC selezionare esplicitamente le sorgenti; per BLE lasciare heart_source
e hrv_source vuoti. Le analisi cardiache sono eseguite separatamente per
origine e su righe complete identiche all'interno di ogni confronto.
HR BLE usa solo pacchetti recenti, non attraversa segmenti di connessione,
esclude contatto scarso; RMSSD usa l'ultima stima valida e verifica i RR
ricevuti e il supporto temporale causale. Il tempo BLE è ricezione,
non tempo fisiologico. Nessuna interpolazione. I criteri sono esplorativi;
non dimostrano validità clinica. Le annotazioni indipendenti restano
l'unico target. Una sessione parziale viene segnalata nell'audit;
l'inclusione è responsabilità del protocollo, non automatica in app.


### V0.12: shadow live

CSV schema 4 include kind=shadow, con modello congelato e prefissi delle
misure disponibili alla stima. I vettori separati da | seguono l'ordine
noise, motion, hr, rmssd; vuoto indica assenza. shadow_model_b64 è JSON
codificato Base64 URL-safe, non cifrato. Il replay nativo usa la precisione
dei dati in SQLite; i CSV ambientali e RMSSD sono arrotondati a tre decimali,
quindi non garantiscono parità numerica bit-per-bit. Non usare score o
stato shadow come etichetta indipendente o per selezionare annotazioni.
Il valutatore esistente ignora le righe shadow. Protocollo e validazione
delle soglie rimangono il prossimo sviluppo.


## V0.13 — protocollo e notebook

Usare [PROTOCOL-v0.13.md](PROTOCOL-v0.13.md) e [CAA_PoC_V013.ipynb](CAA_PoC_V013.ipynb). La nuova CLI è separata da evaluate.py; i risultati precedenti rimangono esplorativi.

```bash
python -m pip install -r research/requirements.txt
python research/synthetic_study.py --output research/data/synthetic-v013
python research/study.py --manifest research/data/synthetic-v013/manifest.csv --output research/results/synthetic-v013 --synthetic
```

Per dataset autorizzati: estrarre con `python research/prepare_dataset.py --zip percorso.zip --output research/data/run01`, controllare il manifest secondo il protocollo, quindi usare study.py senza --synthetic. Il notebook salva su Drive se abilitato; la CLI salva solo localmente. Directory di output nuove, mai sovrascritte. I gate minimi non sono una giustificazione di numerosità. Il bootstrap è condizionale a predizioni out-of-fold fisse; sign-flip esplorativo, non test confermativo. Nessuna personalizzazione automatica.
